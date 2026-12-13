<div align="center">

  # ReVanced Extended builds (lavinhoque33)

  [![CI](https://github.com/lavinhoque33/revanced-extended-builds/actions/workflows/ci.yml/badge.svg?event=schedule)](https://github.com/lavinhoque33/revanced-extended-builds/actions/workflows/ci.yml)
  [![Release date](https://img.shields.io/github/release-date/lavinhoque33/revanced-extended-builds)](https://github.com/lavinhoque33/revanced-extended-builds/releases)
  [![Release version](https://img.shields.io/github/v/release/lavinhoque33/revanced-extended-builds?display_name=release)](https://github.com/lavinhoque33/revanced-extended-builds/releases/latest)
  [![License](https://img.shields.io/github/license/lavinhoque33/revanced-extended-builds)](LICENSE)
</div>

---

<!-- Modified by lavin33, 2026-12-04. -->
New [releases](https://github.com/lavinhoque33/revanced-extended-builds/releases/latest) contain only
**ARM64 root modules** for the recommended YouTube and YouTube Music versions.
Flash the matching ZIP in Magisk or KernelSU. It installs the original Google-signed app and mounts
the patched app over it. The builder publishes both modules together.

Both ZIPs include the same signed RVX Runtime. Flash either or both as usual and reboot.
You do not need a separate module. Removing one app module leaves the runtime available to the other.
If you mount your own patched apps with a Manager instead, use the optional
[standalone runtime](https://github.com/lavinhoque33/revanced-patches/tree/runtime).

For non-root installations or older app versions, use
[RVX Patches](https://github.com/lavinhoque33/revanced-patches) with Morphe Manager or UP Manager.
There are no new standalone APKs or 32-bit modules.

## 📌 Configuration

| | YouTube RVX | YouTube Music RVX |
|---|---|---|
| App version | 21.49.128 (Android 10+) | 9.50.51 (Android 9+) |
| Extra included patches | Visual preferences icons for YouTube, Return YouTube Username | Visual preferences icons for YouTube Music, Return YouTube Username, Disable music video in album |
| Excluded patches | GmsCore support, Custom branding | GmsCore support, Custom branding |
| Light theme background | #FFF9F9F9 | – |

Settings are in [`config.toml`](config.toml); see [CONFIG.md](CONFIG.md) for every option.

## 🔄 Updates

- CI checks every hour. It builds when a new release of the [patches fork](https://github.com/lavinhoque33/revanced-patches/releases) is out or when that release supports a newer app version.
- Magisk modules update from the Magisk app (they point at this repository's `update` branch).
- Root: use [zygisk-detach](https://github.com/j-hc/zygisk-detach) so the Play Store does not replace the patched apps.

## 🙏 Credits

- [j-hc](https://github.com/j-hc) for the [ReVanced Magisk module builder](https://github.com/j-hc/revanced-magisk-module) and [zygisk-detach](https://github.com/j-hc/zygisk-detach)
- [ev3rlin](https://github.com/ev3rlin) for the [ReVanced Extended version](https://github.com/ev3rlin/ReVanced-Extended) of the builder this repository is forked from
- [anddea](https://github.com/anddea) for the [ReVanced Extended patches](https://github.com/anddea/revanced-patches)
- [Morphe](https://github.com/MorpheApp) for Morphe CLI and [MicroG-RE](https://github.com/MorpheApp/MicroG-RE)
