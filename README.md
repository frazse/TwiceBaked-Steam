# TwiceBaked Steam (Linux fork)

A native Qt companion for the original Steam copy of Brotato on Linux, tested on the AYN Thor Max running ArmadaOS in Game Mode. Version 0.2.0 adds a responsive bottom-screen dashboard with live health, weapon icons and ranks, and stats. The game continues to launch through Steam; no Android runtime or separate Steam account login is needed.

## Install on ArmadaOS (Steam version)

1. Download the `TwiceBaked-Steam-linux-aarch64` artifact from the [Linux Companion workflow](https://github.com/frazse/TwiceBaked-Steam/actions/workflows/linux-companion.yml) (choose the latest successful build). The [tested v0.2.0 build](https://github.com/frazse/TwiceBaked-Steam/actions/runs/50654042096) is also available while its artifacts have not expired.
2. Follow the [complete Linux installation and upgrade guide](linux/README.md#install-on-armadaos), including the Workshop mod installation and Steam launch options.
3. Enable the second screen in Armada Control and launch Brotato normally through Steam.

See the [Linux guide](linux/README.md) for troubleshooting, uninstallation and building from source. Steam Cloud and achievements have not yet been independently verified with the mod.

---

The original Android project is preserved below. Its APK installation instructions do **not** apply to ArmadaOS.

# TwiceBaked

*Brotato, twice baked: the game's own files, served on a Godot runtime rebuilt for Android.*

Play your Steam copy of **Brotato** natively on Android handhelds and phones — with
Steam Workshop mods and a live second-screen panel on dual-screen devices like the
AYN Thor.

> TwiceBaked contains **no game files**. You need to own Brotato on Steam. It signs in
> to your Steam account with a QR code (scan it in the Steam mobile app — your password
> is never entered), downloads only the files your account owns, and runs them.

[<img src="https://raw.githubusercontent.com/ImranR98/Obtainium/main/assets/graphics/badge_obtainium.png"
      alt="Get it on Obtainium" height="54">](https://apps.obtainium.imranr.dev/redirect?r=obtainium://add/https://github.com/minic00pers/TwiceBaked)


Inspired by [ff7-recomp-android](https://github.com/bhuiyah/ff7-recomp-android).
Unlike FF7, Brotato is a Godot game, so there's no machine code to recompile: TwiceBaked
runs the game's own `Brotato.pck` on a Godot 3 runtime built for Android ARM64.

<p align="center">
  <img src="docs/screenshots/game2.jpg" width="62%" alt="Brotato running on the AYN Thor's top screen">
  <img src="docs/screenshots/panel2.jpg" width="34%" alt="TwiceBaked's live stats panel on the bottom screen">
</p>
<p align="center">
  <img src="docs/screenshots/game.jpg" width="62%" alt="A character that uses materials instead of HP">
  <img src="docs/screenshots/panel.jpg" width="34%" alt="The panel follows the game and hides the HP bar for that character">
</p>

*Top screen on the left, the AYN Thor's bottom screen on the right. The panel shows live stats from the game.*

## Install

Download the APK from [Releases](../../releases) (or add the repo to Obtainium, above),
install it, sign in with the Steam QR
code, and download the game from the Play tab. Requires Android 10+ on ARM64 and your
own copy of Brotato on Steam.

## Features

- **Steam sign-in by QR code**: scan it with the Steam mobile app. Your password is never
  entered, and the sign-in is remembered.
- **Game download from your own Steam account**, with resume and repair. Pick a Steam
  branch (public, beta, ...); the home screen shows which branch and build is installed
  and offers to switch or update. Owned DLC (Abyssal Terrors, Primal Dread) is detected
  and enabled.
- **Native Godot 3 runtime** built for Android ARM64 from the engine branch Brotato
  uses, with a few small patches (see [`engine/patches/`](engine/patches/README.md)).
- **Steam Workshop mods**: search and sort the Workshop, install, enable/disable,
  reorder and remove mods. They're loaded by the game's own Godot Mod Loader.
- **Second screen** on dual-screen handhelds (AYN Thor): a live panel in the game's own
  style with the HP bar (and Tardigrade shields), wave and timer, equipped weapons as
  icons, and the full Primary / Secondary stats. Outside a run it shows the title logo.
  Touching it never takes the controller away from the game.
- **Controller and touch** support.
- Progress and achievements (Brotato's challenges) are saved on the device and kept
  separate from Steam Cloud and Steam achievements. Export and import saves from
  Settings, or [bring your PC saves over](../../wiki/Moving-PC-saves-to-TwiceBaked).

Guides and how-tos are in the [wiki](../../wiki).

## Status

Playable. Tested on an **AYN Thor** (Android 13, dual screen): full runs with the base
game and both DLCs, controller play, Workshop mods, and the second-screen panel.
Other Android devices (Android 10+, ARM64) should work but haven't been tested; the
"Compatibility renderer (GLES2)" setting is there for GPUs that struggle with GLES3.

Known limits:
- Beta branches that need a password aren't supported.
- A future Brotato build on a newer Godot engine may need TwiceBaked's engine updated first.
- Single-screen devices get the game only; the stats panel needs a second display.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for how it works.

## Layout

| Path | What |
|---|---|
| `app/` | Launcher + game host (Kotlin, Jetpack Compose) |
| `app/.../steam/` | QR sign-in, ownership check, depot download, Workshop (JavaSteam) |
| `app/.../game/` | `GameActivity` (Godot host), `SecondScreenPresentation` (bottom screen) |
| `godot-plugin/` | Godot Android plugin: `TwiceBakedCompanion` bridge, `Steam` stub |
| `companion-mod/` | GDScript mod that feeds the second screen (zipped into the APK) |
| `engine/` | Builds `godot-lib.release.aar` from the matching Godot 3.x commit |
| `tools/` | Notes from inspecting the game on PC; app icon source and scripts |

## Building

Requirements: JDK 17, Android SDK (platform 36, build-tools 36.1.0, NDK 29.0.14206865), Python 3 + SCons.

```bash
bash engine/build_godot_lib.sh        # once: fetches Godot 3.x, applies patches, builds the AAR
bash companion-mod/build_zip.sh
./gradlew :app:assembleDebug
```

## License

TwiceBaked's own code is under the [MIT License](LICENSE). It uses Godot and JavaSteam,
both also MIT. The app icon is a public-domain photo by ZooFari on Wikimedia Commons (see
[`tools/icon/`](tools/icon/README.md)). Releases are built as described in
[`docs/RELEASING.md`](docs/RELEASING.md).

## Legal

Brotato is © Blobfish. TwiceBaked is an unofficial fan project, not affiliated with
Blobfish or Valve. An [official mobile version of Brotato](https://play.google.com/store/search?q=brotato&c=apps)
exists; TwiceBaked is for players who own the Steam version and want its Workshop mods and
handheld features.
