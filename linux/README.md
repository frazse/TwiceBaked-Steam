# TwiceBaked Steam — Linux companion (experimental)

Run the original Steam copy of Brotato (AppID 1942280) with a read-only second-screen dashboard on ArmadaOS. This is a separate implementation in the TwiceBaked fork; the Android application is unchanged. The source of the telemetry logic is the original MIT-licensed TwiceBaked project by minic00pers and contributors. See the repository LICENSE.

**Status:** experimental. Version 0.1.1 displayed live game telemetry on a physical AYN Thor running ArmadaOS. Version 0.2.0 adds responsive layout and icon transport; those changes still need an on-device check. Steam Cloud and achievements require separate verification. Player one only. UI scales with the window and shows weapon tiers, weapon icons and primary stat icons from the installed game. The icons are sent in-memory via local PNG packets. No game files or downloaded assets are included.

## Install on ArmadaOS

1. Download the ARM64 (`aarch64`) tarball from the Linux Companion GitHub Actions run (or a tagged Linux release when available). Extract to e.g. `~/Games/TwiceBaked-Steam`. The package uses the host Qt 6 Widgets and Network libraries/platform plugin; KDE on ArmadaOS is expected to provide them, but check `ldd bin/twicebaked-panel` for any missing libraries.
2. In Steam, subscribe to Brotato's **[Modders] mode** placeholder Workshop item (ID [3369699033](https://steamcommunity.com/sharedfiles/filedetails/?id=3369699033)). Let Steam download it. This is the documented local-development workaround for recent Brotato versions that accept only Workshop mods ([reference](https://multiworld.gg/tutorial/Brotato/setup_en)). It is not a permanent public Workshop installation.
3. Close Brotato. Locate the existing placeholder folder under the Steam library that contains Brotato: `steamapps/workshop/content/1942280/3369699033`. Copy the supplied companion ZIP into it without extracting or deleting anything else. For example, on a standard installation:

       cd ~/Games/TwiceBaked-Steam
       ./install-mod.sh TwiceBakedSteam-Companion.zip "$HOME/.local/share/Steam/steamapps/workshop/content/1942280/3369699033"

   If Steam installs to another disk, use that library's path. If your Steam client removes the ZIP during Workshop updates, copy it back while the game is closed.
4. In Brotato > Properties > General > Launch Options, set (use your actual absolute path):

       /var/home/armada/Games/TwiceBaked-Steam/launch.sh %command%

   Preserve any existing game launch wrapper before `%command%` (for example `/usr/libexec/armada/armada-game-launch`), and any game arguments after `%command%`. Keep your normal Steam compatibility settings.
5. Enable the bottom screen in Gaming Mode and start Brotato from its existing Steam entry. Start a run. The panel should switch from Waiting for Brotato to live data. The touch tabs switch the dashboard view only; this version does not send game commands.

If the panel does not connect, check the game log for `TwiceBaked Steam: telemetry enabled`. Confirm the mod ZIP is in the subscribed placeholder folder and the launch wrapper is active. The panel defaults to Qt XCB and claims the Gamescope bottom layer; its diagnostics are in `~/.local/state/twicebaked-steam/panel.log`. If the panel fails to launch check host Qt libraries and whether `armada-run-bottom --defaults -- true` succeeds in your gaming session. For desktop smoke testing set `TWICEBAKED_DESKTOP=1` before the wrapper.

## Saves, rollback and privacy

No Steam session replacement, game executable changes, save copying, Steam API patching or achievement injection. Upgrading from 0.1.x requires replacing the Workshop companion ZIP as well as the binary. Only the original Steam game writes saves; enable Steam Cloud as usual. While the wrapper is active the mod publishes a player-one snapshot to the panel on a loopback UDP port with a per-launch token. It sends no account details and implements no incoming game commands. Icon images never leave loopback or touch disk. Confirm Cloud has synced before testing and back up your saves first. Mod loader behavior and Steam achievements themselves remain to be verified.

To uninstall, remove the launch option and remove only `TwiceBakedSteam-Companion.zip` from the Workshop placeholder. Remove the extracted Linux companion directory if desired. Neither step deletes saves. The Android fork is unaffected.

## Build and test

Install CMake, a C++17 compiler, Qt 6 development packages (Widgets and Network), X11 development headers, zip and Python 3 for the mock sender. Example on Ubuntu 24.04: `sudo apt install cmake g++ qt6-base-dev libx11-dev zip python3`.

From the repository root:

    cmake -S linux -B linux/build -DCMAKE_BUILD_TYPE=Release
    cmake --build linux/build -j
    ctest --test-dir linux/build --output-on-failure
    bash linux/scripts/package.sh

To test the dashboard without Brotato:

    TWICEBAKED_TOKEN=demo linux/build/twicebaked-panel --port 19428

In another terminal:

    TWICEBAKED_TOKEN=demo python3 linux/scripts/mock.py

The CI matrix builds on x86_64 and native ARM64 runners, tests JSON protocol filtering, PNG decoding and offscreen rendering, and packages the mod and binary. Tagging `linux-v*` publishes release archives after both builds succeed. These binaries dynamically link Qt and are not AppImages; the host ABI and Qt platform plugin still matter.

## Architecture

Original Brotato + Godot Mod Loader → adapted GDScript snapshot → local UDP (protocol 1) → Qt 6 dashboard launched via `armada-run-bottom`. The wrapper keeps the game under its existing Steam app ID and cleans up the companion when the game command exits. If the bottom screen is unavailable, the game runs normally. The mod is inert without the wrapper's environment variables. No Android bridge or custom Godot runtime is needed.
