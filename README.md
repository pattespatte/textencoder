# TextEncoder

Convert text files between common character encodings on macOS — drag files or
folders onto the window or the Dock icon, preview the result, and convert.

## Screenshot

![TextEncoder window with sample files dropped in](assets/example-view.webp)

## What it does

TextEncoder converts any non-binary text file (`.txt`, `.md`, `.json`, …)
between encodings such as UTF-8, UTF-8 with BOM, UTF-16 LE, UTF-16 BE,
Windows-1252, Mac Roman, ISO 8859-1, DOS Latin-1 (CP850) and ASCII. One app that:

- takes many files and folders at once (folders are walked recursively),
- detects each file's encoding and shows a side-by-side preview before anything
  is written,
- converts line endings optionally (keep / Mac CR / Unix LF / Windows CRLF),
- replaces files or keeps backups (the originals are never overwritten by
  accident),
- keeps the original modification date by default.

Nothing on disk changes until you press Convert.

## Building

Requires Xcode 14 or later (tested with Xcode 27.2 on macOS 27.x). From the
repository root:

```
swift build            # debug build
swift test             # run the unit tests
./scripts/build.sh     # tests, release build, app bundle at dist/TextEncoder.app
                       # (generates the app icon from Resources/AppIcon.svg if missing)
```

The app bundle opens in Xcode as a Swift package (`File → Open` → `Package.swift`).

## Installing with Homebrew

If you use [Homebrew](https://brew.sh), install from the maintainer's tap:

```
brew tap pattespatte/tap
brew install --cask textencoder
```

Updates arrive with `brew upgrade --cask textencoder`. The cask is bumped by hand after each release (see `scripts/update-tap.sh` in this repository), so it can lag slightly behind the newest GitHub release. Homebrew installs casks without the macOS quarantine flag, so there is no Gatekeeper prompt on first launch.

## Installing from GitHub Releases (no build needed)

Download the latest `TextEncoder-<version>-macos.zip` from [GitHub Releases](https://github.com/pattespatte/textencoder/releases), unzip it, and drag `TextEncoder.app` into `/Applications`. Then drop files or folders onto its window or its Dock icon, or use "Open With… → TextEncoder" in Finder.

The app is ad-hoc signed and not notarised (notarisation requires an Apple Developer Program membership and is intentionally out of scope for now), so macOS will show a Gatekeeper warning the first time you open a downloaded copy: right-click TextEncoder.app, choose **Open**, then click Open in the dialog. On macOS Sequoia and Tahoe the right-click → **Open** route may not get past the warning on the first try; in that case open **System Settings → Privacy & Security**, scroll down to the message about TextEncoder being blocked, and click **Open Anyway**, or clear the quarantine flag in Terminal with `xattr -cr /Applications/TextEncoder.app`. After that it launches normally like any other app. These steps only apply to copies downloaded by hand — installing with Homebrew leaves the quarantine flag off.

Requires macOS 14 or later.

## Installing

Drag `dist/TextEncoder.app` into `/Applications`. Then drop files or folders
onto its window or its Dock icon, or use "Open With… → TextEncoder" in Finder.

## Defaults you may want to change

- Bundle identifier: `net.wastlund.TextEncoder` (in `Resources/Info.plist`).
- Output mode: replace originals and keep backups (`name--backup.txt`), which
  can be changed in the app.
- Converted files keep their modification date by default, so sync tools that
  rely on modification dates may not notice the change.

## What is intentionally not included (yet)

Command-line mode, a destination folder for copies, a Finder service, filename
encoding conversion (`convmv`), non-Western encodings, sandboxing, notarisation
and App Store distribution.

## Verification

The unit tests compare the generated encoding tables against `/usr/bin/iconv`
byte for byte and check conversion parity for the common directions
(UTF-8 ↔ Mac Roman, Windows-1252 ↔ UTF-8, Mac Roman ↔ UTF-8).

## License

[MIT](LICENSE)

