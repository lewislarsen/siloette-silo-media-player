# Silo Media Player

A standalone macOS desktop app for your Silo media server.

## What it does

- Opens Silo in its own app window instead of a browser tab
- Asks for your server IP or hostname on first launch and remembers it
- Keeps you signed in across restarts
- Supports Mac keyboard media keys, Control Center playback controls, and AirPlay
- Keeps your display awake while video is playing
- Remembers your window size, position, and fullscreen preference

## Setup

1. Open `Silo Media Player.app` (or move it to `/Applications`).
2. Enter your server hostname or IP address (like `silo.example.com` or `10.10.0.2:8090`) and click **Connect**.
   - `http://` is assumed if you don't type a scheme. Include `https://` if your server uses HTTPS.
3. To switch servers later, press `Cmd+,`, go to **Silo Media Player > Change Server...** in the menu bar, or click **Change Server...** on the connection error screen.

> If macOS Gatekeeper blocks the app on first launch, right-click `Silo Media Player.app` and choose **Open**, or run `xattr -cr "Silo Media Player.app"`.

## Shortcuts and launch flags

- `Cmd+,`: Change server
- `Cmd+R`: Reload
- `Cmd+Shift+H`: Go back to your server's home page
- `Ctrl+Cmd+F`: Toggle fullscreen
- `Cmd+Q`: Quit

You can also set (and save) a server from the terminal:

```bash
open "Silo Media Player.app" --args --url silo.example.com
SILO_URL="https://silo.example.com" open "Silo Media Player.app"
```

## Building

Needs macOS 13+ and Xcode Command Line Tools:

```bash
./scripts/build.sh
./scripts/release-dmg.sh
```
