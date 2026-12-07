# Siloette

An unofficial, standalone macOS client for [Silo](https://siloserver.org).

## What it does

- Opens Silo in its own app window instead of a browser tab
- Asks for your server IP or hostname on first launch and remembers it
- Keeps you signed in across restarts
- Supports Mac keyboard media keys, Control Center playback controls, and AirPlay
- Keeps your display awake while video is playing
- Remembers your window size, position, and fullscreen preference

## Setup

1. Open `Siloette.app` (or move it to `/Applications`).
2. Enter your Silo Server hostname or IP address (like `silo.example.com` or `10.10.0.2:8090`) and click **Connect**.
   - `http://` is assumed if you don't type a scheme. Include `https://` if your server uses HTTPS.
3. To switch servers later, press `Cmd+,`, go to **Siloette > Change Server...** in the menu bar, or click **Change Server...** on the connection error screen.

> If macOS Gatekeeper blocks the app on first launch, right-click `Siloette.app` and choose **Open**, or run `xattr -cr "Siloette.app"`.

## Shortcuts and launch flags

- `Cmd+,`: Change server
- `Cmd+R`: Reload
- `Cmd+Shift+H`: Go back to your server's home page
- `Ctrl+Cmd+F`: Toggle fullscreen
- `Cmd+Q`: Quit

You can also set (and save) a server from the terminal:

```bash
open "Siloette.app" --args --url silo.example.com
SILO_URL="https://silo.example.com" open "Siloette.app"
```

## Building

Needs macOS 13+ and Xcode Command Line Tools:

```bash
./scripts/build.sh
./scripts/release-dmg.sh
```

## FAQ

### Why does Siloette show up as a web browser in Silo?

Siloette uses a built-in macOS web view to load your Silo server, so Silo sees it the same way it would see a browser session. That keeps compatibility high while still giving you a dedicated desktop app.

### Why not use a fully native client?

Silo's web app is the most complete experience right now. Siloette is meant to feel like that web experience in a small, focused Mac app, without getting buried in browser tabs.

## Brand and trademark notice

Siloette is an independent third-party project and is not affiliated with, sponsored by, or endorsed by Silo Media L.L.C.

Silo, Silo Server, and the Silo logo and icon are trademarks of Silo Media L.L.C. (see the [Silo Brand Guidelines](https://siloserver.org/brand) and [TRADEMARK.md](https://github.com/Silo-Server/siloserver.org/blob/main/TRADEMARK.md)).

The icon file in `assets/icon.png` is copyright © 2026 Silo Media L.L.C., all rights reserved (see [assets/NOTICE.txt](assets/NOTICE.txt)), and is not covered by an open-source license. Under Silo's brand policy, official Silo icons may not be used as a third-party app's own icon in public distributions or app stores without written permission from `trademark@siloserver.org`. Replace `assets/icon.png` with your own icon before redistributing publicly without permission.
