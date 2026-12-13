# Contributing to NotchShelf

Keep changes focused on one feature. For a new integration, dependency or background task, discuss the use case, permissions and idle cost with the maintainer before implementing it.

## Choose a branch

Start from the feature branch closest to the change. Create a short-lived topic branch and open a pull request back to that feature branch. The owner decides when the combined build is ready for `main`.

| Area | Base branch |
| --- | --- |
| Notch, display placement and controls | `feature/notch-ui` |
| Folder watching and screenshot previews | `feature/screenshots` |
| Clipboard history and search | `feature/clipboard` |
| Tray, file links and managed copies | `feature/vault` |
| Music and Spotify | `feature/music` |
| Notification banners | `feature/notifications` |

For example, to work on clipboard search:

```sh
git fetch origin
git switch --no-track -c fix/clipboard-search origin/feature/clipboard
```

For changes that span multiple features, agree on the integration branch with the maintainer first.

## Build and test

Follow the [build instructions](README.md#build-from-source) on a logged-in Mac. Quit any running copy before launching your local build; otherwise the app activates the existing instance.

[`./test.sh`](test.sh) compiles and runs [the smoke suite](Tests/main.swift) for the host architecture. It uses temporary files and a separate pasteboard to check capture events, Vault persistence, clipboard handling and panel layout. It also compiles the Music scripts, but does not exercise live playback or notification delivery.

Check the affected behavior in the app as well:

- **UI:** Test hover and click separately. Check that adjacent menu items remain usable.
- **Screenshots and clipboard:** Use synthetic images and text. Check preview, search, copy-back and clearing.
- **Vault:** Try both drop targets from Finder. Relaunch, drag a file out and verify that removing the item preserves the original.
- **Integrations:** Check behavior with permissions denied and granted. State which player or banner source you tested.

## Before opening a pull request

- Keep AppKit updates on the main thread. Prefer events over new polling timers.
- Add a regression check when practical. Report what ran and what still needs a real device.
- For resource changes, compare idle CPU and memory with the same settings before and after.
- Keep `build/`, installers and personal data out of commits. Use synthetic content for UI examples.

Use the bug report template for reproducible issues. [Report sensitive problems privately](SECURITY.md).
