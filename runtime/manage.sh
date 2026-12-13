#!/system/bin/sh
# Copyright (C) 2026 lavin33
# Licensed under the GNU General Public License, version 3 or later.
# Written by lavin33, 2026-12-04.
# Modified by lavin33, 2026-12-04.

runtime_package=com.lavin33.rvx.runtime
state_dir=/data/adb/rvx-runtime
owner_file=$state_dir/owner
cleanup_hook=/data/adb/service.d/rvx-runtime-cleanup.sh
script=$(readlink -f "$0") || exit 1
runtime_dir=${script%/*}

report() {
	printf 'RVXRuntime: %s\n' "$*"
	/system/bin/log -t RVXRuntime "$*" || :
}

lock_runtime() {
	# Android mksh closes shell-created FDs across exec. Let flock open and own the lock.
	for busybox in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
		if [ -x "$busybox" ]; then
			exec "$busybox" flock -x "$state_dir/lock" /system/bin/sh "$script" --locked "$@"
		fi
	done
	exec flock -x "$state_dir/lock" /system/bin/sh "$script" --locked "$@"
}

apk_digest() {
	checksum=$(sha256sum < "$1") || return 1
	printf '%s\n' "${checksum%% *}"
}

read_payload() {
	apk=$runtime_dir/runtime.apk
	[ -f "$apk" ] && read -r payload_version payload_digest < "$runtime_dir/metadata" || return 1
	case "$payload_version" in ''|*[!0-9]*) return 1 ;; esac
	case "$payload_digest" in *[!a-f0-9]*) return 1 ;; esac
	[ "${#payload_digest}" -eq 64 ]
}

read_installed_apk() {
	installed_path=
	installed_digest=
	package_path=$(/system/bin/cmd package path --user 0 "$runtime_package") || return 1
	case "$package_path" in
		*'
'*) return 1 ;; # A split install is not the standalone runtime.
		package:/data/app/*/base.apk) ;;
		*) return 1 ;;
	esac
	installed_path=${package_path#package:}
	installed_digest=$(apk_digest "$installed_path")
}

is_owned() {
	[ -n "$installed_digest" ] && [ -f "$owner_file" ] || return 1
	read -r owned_version owned_digest owned_path < "$owner_file" || return 1
	[ "$installed_path" = "$owned_path" ] && [ "$installed_digest" = "$owned_digest" ]
}

connect_runtime() {
	if /system/bin/am broadcast --user 0 --include-stopped-packages -n "$runtime_package/.VisibilityReceiver" \
		-a "$runtime_package.CONNECT" >/dev/null; then
		report 'Visibility broadcast sent'
	else
		report 'Could not send visibility broadcast'
		return 1
	fi
}

install_payload() {
	[ "$(apk_digest "$apk")" = "$payload_digest" ] || { report 'Runtime payload integrity check failed'; return 1; }
	apk_size=$(stat -c '%s' "$apk") || return 1
	# A descriptor for a module file cannot be passed to Package Manager on enforcing devices.
	install_result=$(cat "$apk" | /system/bin/cmd package install "$1" --user 0 --pkg "$runtime_package" \
		-S "$apk_size" 2>&1) || { report 'Android rejected runtime installation'; return 1; }
	[ "$install_result" = Success ] || { report 'Runtime installation did not report success'; return 1; }

	if ! read_installed_apk || [ "$installed_digest" != "$payload_digest" ]; then
		report 'Installed runtime could not be verified; not recording ownership'
		return 1
	fi
	printf '%s %s %s\n' "$payload_version" "$installed_digest" "$installed_path" > "$owner_file.new" || return 1
	mv -f "$owner_file.new" "$owner_file" || return 1
	report "Installed module-owned runtime version $payload_version"
	connect_runtime
}

install_runtime() {
	read_payload || { report 'Missing or invalid runtime payload metadata'; return 1; }
	packages=$(/system/bin/cmd package list packages -u --user 0 "$runtime_package") || return 1
	if ! printf '%s\n' "$packages" | grep -Fxq "package:$runtime_package"; then
		# Do not replace anything if an independent installer beat the package listing.
		install_payload -R
		return
	fi

	if read_installed_apk; then
		if is_owned; then
			if [ "$payload_version" -gt "$owned_version" ]; then
				# Update without downgrade or signature-bypass flags; Android verifies the signer.
				install_payload -r
			else
				report "Keeping module-owned runtime version $owned_version"
				connect_runtime
			fi
			return
		fi
		if [ "$installed_digest" = "$payload_digest" ]; then
			report 'Keeping matching preinstalled runtime without taking ownership'
			connect_runtime
			return
		fi
	fi
	report 'Runtime package already exists with unknown ownership; leaving it untouched'
	return 1
}

has_other_modules() {
	for module in /data/adb/modules/* /data/adb/modules_update/*; do
		[ "$module" = "$1" ] && continue
		# Disabled modules and staged updates still need the runtime.
		if [ -f "$module/runtime/runtime.apk" ]; then return 0; fi
	done
	return 1
}

remove_owned_runtime() {
	[ -f "$owner_file" ] || return 0
	if ! read_installed_apk || ! is_owned; then
		report 'Runtime ownership could not be verified; leaving the package untouched'
		return 1
	fi

	uninstall_result=$(/system/bin/cmd package uninstall --user 0 --versionCode "$owned_version" "$runtime_package")
	if [ "$uninstall_result" = Success ]; then
		rm -f "$owner_file" || return 1
		report 'Removed module-owned runtime for user 0'
	else
		report 'Android did not remove the module-owned runtime'
		return 1
	fi
}

remove_runtime() {
	[ -f "$owner_file" ] || return 0
	if [ "$(getprop sys.boot_completed)" = 1 ]; then
		if ! has_other_modules "${runtime_dir%/*}"; then remove_owned_runtime; fi
		return
	fi

	# Module removal can run in post-fs-data, before Package Manager starts.
	# Queue a single late-start job; don't block post-fs-data or install a permanent boot script.
	mkdir -p "${cleanup_hook%/*}" || return 1
	pending=$(mktemp "${cleanup_hook%/*}/.rvx-runtime.XXXXXX") || return 1
	if ! cp "$script" "$pending" || ! chmod 700 "$pending" || ! mv -f "$pending" "$cleanup_hook"; then
		rm -f "$pending"
		return 1
	fi
	report 'Scheduled one-time runtime cleanup for late start'
}

[ "$(id -u)" = 0 ] || { report 'Runtime helper requires root'; exit 1; }
umask 077
if [ "$script" = "$cleanup_hook" ] && [ "${1-}" != --locked ]; then
	# Wait for Package Manager outside the lock so this cannot delay another module's installer.
	export ready=false
	if timeout 60 /system/bin/cmd -w package list packages --user 0 "$runtime_package" >/dev/null; then
		ready=true
	fi
fi
mkdir -p "$state_dir" || exit 1
if [ "${1-}" != --locked ]; then
	lock_runtime "$@"
	exit 1
fi
shift

if [ "$script" = "$cleanup_hook" ]; then
	rm -f "$cleanup_hook" || exit 1
	if ! has_other_modules ''; then
		if [ "$ready" = true ]; then
			remove_owned_runtime
		else
			report 'Runtime cleanup could not reach the installed package; leaving it untouched'
			exit 1
		fi
	fi
	exit $?
fi

case "${1-}" in
	install) install_runtime ;;
	connect)
		if read_payload && read_installed_apk && { is_owned || [ "$installed_digest" = "$payload_digest" ]; }; then
			connect_runtime
		fi
		;;
	remove) remove_runtime ;;
	*) printf 'Usage: sh %s {install|connect|remove}\n' "$0" >&2; exit 2 ;;
esac
