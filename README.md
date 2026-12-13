# NotchShelf

Keep recent screenshots, files and clipboard items at the top of your Mac’s display. Take a screenshot, then drag its preview straight into a message without opening Finder. On displays without a notch, a small handle sits at the top center.

**macOS 14+** · **Apple silicon and Intel** · **Swift + AppKit** · **No third-party dependencies**

[Get started](#get-started) · [Tech stack](#tech-stack) · [Build](#build-from-source) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md)

## Get started

1. Open the DMG, drag **NotchShelf** to **Applications**, eject the disk and launch the app. If you don’t have a DMG, [build one locally](#build-from-source).
2. In **Settings → Screenshots → Choose folder**, select the folder shown under **Shift–Command–5 → Options → Save To**. A dedicated folder keeps unrelated images out of the shelf.
3. Take a screenshot with **Shift–Command–4**. When macOS saves the file, click its preview to copy it, drag it to another app or pin a copy in **File Vault**.

Hover over or click the handle to open Home. **Control–Option–Space** toggles the shelf on the display under the pointer. The layers icon in the menu bar lets you switch displays, reopen Settings or quit.

> Personal builds are ad hoc signed, not notarized. If macOS blocks a build you trust, follow [Apple’s instructions for Open Anyway](https://support.apple.com/en-us/102445).

## Using the shelf

| Feature | How to use it |
| --- | --- |
| Screenshots | Browse up to 48 recent images from the watched folder. Right-click a thumbnail to pin a copy or reveal the file in Finder. |
| File Vault | Drag files onto **Tray** or click a drop target. Command-click to select multiple items, then drag them into another app. |
| Clipboard | Enable **Keep session history** for text, links, images and files. Search, then click an item or press Return to copy the first result on the current page. Clipboard-only screenshots need this setting. |
| Playback | Open Music or Spotify, select the player in Settings and allow **Automation** for controls and timing. Progress between player events is approximate. Spotify uses an icon instead of downloading artwork. |
| Notifications | Enable **Mirror visible banners**, grant **Accessibility** access and click **Reconnect**. Only text exposed by Notification Center is available. Mail, WhatsApp and other banners may be missing. |

### Link or keep a copy?

**Link** records the original path without duplicating the file. Edits to the original are visible, but moving or deleting it breaks the link. Right-click and choose **Remove link** to forget the path without touching the original.

**Keep a copy** saves a separate file that survives deletion of the original. **Move Vault copy to Trash** removes only that copy. Pinned screenshots use this mode.

## Privacy and resource use

NotchShelf runs locally without an account, analytics or a sync service. It reads saved images rather than recording the screen. Folder watching, clipboard history and banner mirroring are off by default.

- **Vault:** The index and managed copies live under `~/Library/Application Support/NotchShelf/`. The Vault does not add its own encryption.
- **Clipboard:** History holds up to 60 entries. Images use `~/Library/Caches/NotchShelf/Clipboard/` with a 24 MiB per-image limit and a 48 MiB total budget. Pause stops collection; clearing history, disabling it or quitting normally removes the session history. Unmarked sensitive data can appear despite filtering.
- **Banners:** Up to 20 entries stay in memory. Clear them, disable mirroring or quit to discard them.

The folder watcher responds to filesystem events. Image previews are downsampled to 224 pixels on the longest edge, with cache limits of 36 entries and 4 MiB. Active clipboard history checks for changes about once a second, so rapid copies can be missed. Monitoring pauses on sleep, screen lock or user switching.

## Tech stack

| Component | Apple frameworks and tools | Implementation |
| --- | --- | --- |
| Menu bar, panels and shortcut | Swift, AppKit, Carbon HIToolbox | [App](Sources/App.swift), [Shelf](Sources/Shelf.swift), [Views](Sources/Views.swift) |
| Layout and drag-and-drop | AppKit, Uniform Type Identifiers | [Layout](Sources/Layout.swift), [Collections](Sources/Collections.swift) |
| Folder events and thumbnails | Grand Central Dispatch, Image I/O, `NSCache` | [Captures](Sources/Captures.swift) |
| Clipboard history | `NSPasteboard`, `Timer` | [Clipboard](Sources/Clipboard.swift) |
| File storage | Foundation `FileManager`, `Codable`, atomic JSON writes | [Vault](Sources/Vault.swift) |
| Music and Spotify | Distributed notifications, AppleScript via `osascript` | [Media](Sources/Media.swift) |
| Banner mirroring | ApplicationServices Accessibility API (`AXObserver`) | [Banners](Sources/Banners.swift) |

## Build from source

Use a logged-in macOS desktop with Xcode selected as the active developer directory (tested with Xcode 26.6). The scripts use `xcrun` and Swift 5 language mode. No package manager or Xcode project is required.

From the repository root on a branch containing `Sources/`:

```sh
./test.sh
./build.sh --app
open build/NotchShelf.app
```

To package the app instead, run `./build.sh`. It compiles `arm64` and `x86_64`, combines them with `lipo`, verifies the ad hoc signature and writes a verified disk image to `build/NotchShelf.dmg`.

See [Contributing](CONTRIBUTING.md) for test coverage and the branch workflow. For sensitive reports, see [Security](SECURITY.md).

## License

No open-source license has been granted. Ask the repository owner before reusing or redistributing the code.
