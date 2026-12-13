# NotchShelf

A native Swift and AppKit menu-bar shelf for macOS 14+ on Intel and Apple Silicon. Uses only Apple frameworks and tools. All data stays local.

## Install

Drag NotchShelf from the DMG to Applications, eject and launch. This personal build is ad hoc signed. If macOS blocks it, open System Settings → Privacy & Security → Open Anyway for NotchShelf and confirm. [Apple’s instructions](https://support.apple.com/en-us/102445)

## Use

- Click or hover at the top center, or press Control–Option–Space on the desired display. The layers menu offers display selection, Settings and Quit.
- In Settings choose the folder used by Command–Shift–5 → Options → Save To. The shelf shows up to 48 recent images there, including other images. Click to copy, drag to share or pin a Vault copy. Enable clipboard history for clipboard-only shots.
- Drag files to Tray or click a target. Link stores a path and breaks if the original moves. Keep a copy stores an independent copy under `~/Library/Application Support/NotchShelf/`. The Vault has no separate encryption. Command-click to select multiple files, drag out to copy, or right-click to remove a link or trash a managed copy.
- Clipboard search keeps up to 60 entries per session. Click or press Return to copy. Pause stops collection. Clear, disable or quit to erase history. Images use temporary local files, capped at 24 MiB each and 48 MiB total. The one-second check can miss rapid copies. Unmarked sensitive data can appear despite private-type filtering.
- Start Music or Spotify and connect in Settings. Allow Automation for controls and playback position. Progress between events is approximate. Music can supply local artwork. Spotify uses a glyph to avoid downloads.
- Optional banner mirroring requires Accessibility access. After granting access click Reconnect. Only visible text macOS exposes can appear. Some systems expose no banners, including Mail or WhatsApp. Up to 20 entries stay in memory until cleared or quit.

## Build

Use a logged-in Mac with Xcode selected. Tested with Xcode 26.6. Run `./test.sh` for isolated smoke checks, then `./build.sh` for the optimized, ad hoc signed universal app and verified compressed DMG under `build/`. Use `./build.sh --app` for the app only.
