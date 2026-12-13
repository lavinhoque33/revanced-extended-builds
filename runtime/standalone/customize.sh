#!/system/bin/sh
# Copyright (C) 2026 lavin33
# Licensed under the GNU General Public License, version 3 or later.
# Written by lavin33, 2026-12-04.
# Modified by lavin33, 2026-12-04.

if [ "${BOOTMODE:-false}" != true ]; then
	ui_print '* RVX Runtime will be set up after Android boots.'
	return
fi

ui_print '* Setting up RVX Runtime'
if ! /system/bin/sh "$MODPATH/runtime/manage.sh" install; then
	/system/bin/sh "$MODPATH/runtime/manage.sh" defer-remove || ui_print '! Could not queue RVX Runtime cleanup'
	abort 'ERROR: RVX Runtime setup failed; see RVXRuntime in logcat'
fi
