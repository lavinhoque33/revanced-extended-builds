#!/usr/bin/env bash
# Copyright (C) 2026 lavin33
# Licensed under the GNU General Public License, version 3 or later.
# Written by lavin33, 2026-12-04.
# Modified by lavin33, 2026-12-04.

set -euo pipefail

if [ "$#" -ne 2 ]; then
	printf 'Usage: bash %s <signed-runtime.apk> <empty-output-dir>\n' "$0" >&2
	exit 2
fi

RVX_RUNTIME_APK=$(realpath -- "$1")
mkdir -p -- "$2"
output=$(realpath -- "$2")
if [ -n "$(find "$output" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
	printf 'Output directory must be empty: %s\n' "$output" >&2
	exit 2
fi

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./utils.sh
set_prebuilts

scratch=$(mktemp -d "${TMPDIR:-/tmp}/rvx-runtime.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
TEMP_DIR=$scratch
prepare_runtime_payload
read -r version_code _ < "$RVX_RUNTIME_PAYLOAD/metadata"

badging_tool=$(runtime_aapt2)
badging=$("$badging_tool" dump badging "$RVX_RUNTIME_PAYLOAD/runtime.apk")
package_line=$(sed -n '/^package: /p' <<<"$badging")
version_pattern=" versionName='([0-9]+\.[0-9]+\.[0-9]+)'( |$)"
if ! [[ $package_line =~ $version_pattern ]]; then
	epr 'RVX Runtime APK must have a numeric major.minor.patch versionName'
	exit 1
fi
version=${BASH_REMATCH[1]}

feed=https://raw.githubusercontent.com/lavinhoque33/revanced-patches/runtime
zip_name=rvx-runtime-$version.zip
module=$scratch/module
artifacts=$scratch/artifacts
mkdir -p -- "$module/runtime" "$artifacts"
cp -a -- "$RVX_RUNTIME_PAYLOAD/." "$module/runtime/"
cp -a -- module/META-INF "$module/"
cp -- LICENSE runtime/standalone/{customize,service,uninstall}.sh "$module/"
touch -- "$module/skip_mount"

cat > "$module/module.prop" <<EOF
id=rvx-runtime
name=RVX Runtime
version=$version
versionCode=$version_code
author=lavin33
description=Shared Runtime companion for supported root RVX YouTube and YouTube Music builds.
updateJson=$feed/update.json
EOF

(
	cd -- "$module"
	zip -q -r "$artifacts/$zip_name" .
)

cat > "$artifacts/update.json" <<EOF
{
  "version": "$version",
  "versionCode": $version_code,
  "zipUrl": "$feed/$zip_name",
  "changelog": "$feed/changelog.md"
}
EOF

for doc in README.md changelog.md; do
	sed "s/@VERSION@/$version/g" "runtime/standalone/$doc" > "$artifacts/$doc"
done
mv -- "$artifacts/"* "$output/"
