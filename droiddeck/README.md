# TwiceBaked for DroidDeck

Shows the Steam version of Brotato on the bottom screen of a dual-screen Android handheld through [DroidDeck](https://github.com/Droid-Deck/DroidDeck)'s companion packages: health, wave timer, weapons, primary and secondary stats, and items. Read-only; it never changes the game.

## Install

1. Build with `./build.sh`, or take `twicebaked-steam.ddcompanion` from a release.
2. Copy it to `Download/DroidDeck/Companions` on the device.
3. In DroidDeck: **More > Companions**, scroll to the end, **Import**, then turn it on for Brotato.
4. Start Brotato. The bottom screen opens the companion.

No Workshop item and no launch options are needed. DroidDeck puts `override.cfg` and a `twicebaked` folder next to the game and removes them when the companion is turned off. Saves and Steam Cloud are not touched.

## How it works

`override.cfg` is Godot's own settings override. It adds `twicebaked/main.gd` to the scripts the game loads at start. That script does nothing unless DroidDeck started the game with this companion on. It then sends one JSON message per line over loopback TCP, starting with DroidDeck's token, and only while the page is open. The game readers are the same files the Linux panel uses (`../linux/mod`).

A subscribed Workshop placeholder with the Linux mod in it does no harm: that mod only runs under the Linux wrapper.

## Work on the page

    python3 preview/serve.py --sample

Then open <http://127.0.0.1:8099/>. Without `--sample` it listens like DroidDeck does; start the game with `DROIDDECK_COMPANION_TOKEN` and `DROIDDECK_COMPANION_PORT=19428` set to match. DroidDeck's WebView is Chromium 109.
