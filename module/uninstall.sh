#!/system/bin/sh
# Modified by lavin33, 2026-12-04.

MODDIR=${0%/*}
. "$MODDIR/config"

if [ -f "$MODDIR/runtime/manage.sh" ]; then
	/system/bin/sh "$MODDIR/runtime/manage.sh" remove
fi

rm -f "/data/adb/rvhc/${MODDIR##*/}.apk"
rmdir "/data/adb/rvhc"

rm -f "/data/adb/post-fs-data.d/$PKG_NAME-uninstall.sh"
