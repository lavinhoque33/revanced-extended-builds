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
	# Let flock own the descriptor: Android mksh closes shell-created descriptors across exec.
	for busybox in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /data/adb/ap/bin/busybox; do
		if [ -x "$busybox" ] && "$busybox" --list | grep -Fxq flock; then
			exec "$busybox" flock -x "$state_dir/lock" /system/bin/sh "$script" --locked "$@"
		fi
	done

	exec flock -x "$state_dir/lock" /system/bin/sh "$script" --locked "$@"
}

apk_digest() {
	checksum=$(sha256sum < "$1") || return 1
	printf '%s\n' "${checksum%% *}"
}

valid_version() {
	case "$1" in ''|0*|*[!0-9]*) return 1 ;; esac
	[ "${#1}" -le 10 ] && [ "$1" -le 2147483647 ]
}

read_payload() {
	apk=$runtime_dir/runtime.apk
	[ -f "$apk" ] && read -r payload_version payload_digest < "$runtime_dir/metadata" || return 1
	valid_version "$payload_version" || return 1
	case "$payload_digest" in *[!a-f0-9]*) return 1 ;; esac
	[ "${#payload_digest}" -eq 64 ]
}

list_runtime() {
	package_list=$(/system/bin/cmd package list packages "$@" --user 0 "$runtime_package") || {
		report 'Could not query Android Package Manager'
		return 1
	}
}

runtime_listed() {
	printf '%s\n' "$package_list" | grep -Fxq "package:$runtime_package"
}

read_installed_apk() {
	# The pm command also supports path on Oreo, where cmd package does not.
	package_path=$(/system/bin/pm path --user 0 "$runtime_package") || return 1
	case "$package_path" in
		'') return 1 ;;
		*'
'*) return 2 ;; # A split install is not the standalone runtime.
		package:/data/app/*/base.apk) ;;
		*) return 2 ;;
	esac
	installed_path=${package_path#package:}
	installed_digest=$(apk_digest "$installed_path")
}

is_owned() {
	[ -f "$owner_file" ] && read -r owned_version owned_digest owned_path < "$owner_file" || return 1
	valid_version "$owned_version" &&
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

	replace=$1
	set --
	if [ "$(getprop ro.build.version.sdk)" -ge 28 ]; then
		set -- --pkg "$runtime_package"
		if [ "$replace" = no ]; then set -- "$@" -R; fi
	elif [ "$replace" = yes ]; then
		# Before Android 9, omitting -r means do not replace.
		set -- -r
	fi

	# A descriptor for a module file cannot be passed to Package Manager on enforcing devices.
	if ! install_result=$(cat "$apk" | /system/bin/cmd package install "$@" --user 0 -S "$apk_size" 2>&1) ||
		[ "$install_result" != Success ]; then
		report "Android rejected runtime installation: $install_result"
		return 1
	fi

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
	list_runtime -u || return 1
	if ! runtime_listed; then
		# Android must also reject replacement if an independent installer raced our package lookup.
		install_payload no
		return
	fi

	if read_installed_apk; then
		if is_owned; then
			if [ "$payload_version" -gt "$owned_version" ]; then
				# Do not use downgrade or signature-bypass flags.
				install_payload yes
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

regrant_runtime() {
	if read_payload && read_installed_apk && { is_owned || [ "$installed_digest" = "$payload_digest" ]; }; then
		connect_runtime
	else
		report 'No verified runtime for this module; cannot regrant visibility'
		return 1
	fi
}

has_dependents() {
	for module in /data/adb/modules/* /data/adb/modules_update/*; do
		[ "$module" = "$1" ] && continue
		# Disabled modules still need their payload when re-enabled. A staged replacement counts separately.
		if [ -f "$module/runtime/runtime.apk" ] && [ ! -e "$module/remove" ]; then return 0; fi
	done
	return 1
}

remove_owned_runtime() {
	[ -f "$owner_file" ] || return 0
	list_runtime || return 1
	if ! runtime_listed; then
		rm -f "$owner_file"
		return
	fi

	path_status=0
	read_installed_apk || path_status=$?
	if [ "$path_status" -eq 1 ]; then
		report 'Runtime installation could not be checked; leaving it untouched'
		return 1
	fi
	if [ "$path_status" -eq 2 ] || ! is_owned; then
		report 'Runtime is no longer module-owned; leaving it untouched'
		rm -f "$owner_file"
		return
	fi

	if ! uninstall_result=$(/system/bin/cmd package uninstall --user 0 --versionCode "$owned_version" \
		"$runtime_package" 2>&1) || [ "$uninstall_result" != Success ]; then
		report "Android did not remove the module-owned runtime: $uninstall_result"
		return 1
	fi

	rm -f "$owner_file" || return 1
	report 'Removed module-owned runtime for user 0'
}

schedule_cleanup() {
	[ -f "$owner_file" ] || return 0
	mkdir -p "${cleanup_hook%/*}" || return 1
	pending=$(mktemp "${cleanup_hook%/*}/.rvx-runtime.XXXXXX") || return 1
	if ! cp "$script" "$pending" || ! chmod 700 "$pending" || ! mv -f "$pending" "$cleanup_hook"; then
		rm -f "$pending"
		return 1
	fi
	report 'Scheduled runtime cleanup for late start'
}

remove_runtime() {
	# Removal can run during post-fs-data or recovery, before Package Manager starts.
	if [ "$(getprop sys.boot_completed)" != 1 ]; then
		schedule_cleanup
	elif ! has_dependents "${runtime_dir%/*}"; then
		remove_owned_runtime
	fi
}

wait_for_boot() {
	until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
}

[ "$(id -u)" = 0 ] || { report 'Runtime helper requires root'; exit 1; }
umask 077

if [ "${1-}" != --locked ]; then
	if [ "$script" = "$cleanup_hook" ] || [ "${1-}" = boot ]; then
		# Do not hold the lifecycle lock while waiting for Android or its credential-protected storage.
		wait_for_boot
	fi
	if [ "${1-}" = boot ]; then
		until [ "$(/system/bin/am get-started-user-state 0)" = RUNNING_UNLOCKED ]; do sleep 2; done
	fi
	mkdir -p "$state_dir" || exit 1
	lock_runtime "$@"
	exit 1
fi
shift

if [ "$script" = "$cleanup_hook" ]; then
	if ! has_dependents ''; then remove_owned_runtime || exit 1; fi
	rm -f "$cleanup_hook"
	exit $?
fi

case "${1-}" in
	install|boot) install_runtime ;;
	connect) regrant_runtime ;;
	remove) remove_runtime ;;
	defer-remove) schedule_cleanup ;;
	*) printf 'Usage: sh %s {install|boot|connect|remove|defer-remove}\n' "$0" >&2; exit 2 ;;
esac
