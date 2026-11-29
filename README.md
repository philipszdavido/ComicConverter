# Comic Converter

A small, native macOS app that converts comic archives (`.cbz`, `.cbr`) into PDFs, or extracts their page images.

## Features

- Drag and drop one or many `.cbz` / `.cbr` files
- Output as **PDF**, **Images**, or **PDF + Images**
- Read generated PDFs in the app
- Pages are naturally sorted (page 2 before page 10)
- Save next to each comic or to a folder of your choice
- No dependencies: extraction uses macOS's built-in `bsdtar`
  (optional fallback to [`unar`](https://theunarchiver.com/command-line) for unusual RAR files)

## Build

Requires macOS 13+ and Xcode or the Command Line Tools (`xcode-select --install`).
The build produces a universal app for both Apple Silicon (`arm64`) and Intel
(`x86_64`) Macs, plus a compressed DMG with an Applications shortcut.

```bash
./build.sh
open ComicConverter-universal.dmg
```

Drag Comic Converter to Applications from the mounted disk image. The app is
ad-hoc signed; it is not notarized, so macOS may require approval the first time
you open it.

The icon is generated from `AppIcon.png`. To regenerate it: `python3 make_icon.py` (requires Pillow).

Source files are organized under `Sources/` by app entry point, models, services,
view models, and SwiftUI views.

## Author

[Nnamdi Chidume](https://github.com/philipszdavido)
