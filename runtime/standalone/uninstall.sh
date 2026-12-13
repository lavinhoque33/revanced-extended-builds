#!/system/bin/sh
# Copyright (C) 2026 lavin33
# Licensed under the GNU General Public License, version 3 or later.
# Written by lavin33, 2026-12-04.
# Modified by lavin33, 2026-12-04.

MODDIR=${0%/*}
exec /system/bin/sh "$MODDIR/runtime/manage.sh" remove
