<div align="center">
  <img src="WordSnip/Assets.xcassets/AppIcon.appiconset/icon_512@2x.png" alt="Word Snip icon: white text viewfinder on a blue rounded square" width="200">

  <h1>Word Snip</h1>

  <p>because my girlfriend asked for it...</p>
  <p>
    <a href="https://github.com/Ajtn05/Word-Snip/releases/tag/v1.9.5"><img alt="Release v1.9.5" src="https://img.shields.io/badge/release-v1.9.5-2f6feb"></a>
    <a href="https://github.com/Ajtn05/Word-Snip/releases/download/v1.9.5/Word-Snip-v1.9.5-macOS.zip"><img alt="Download for macOS" src="https://img.shields.io/badge/macOS-download%20ZIP-3fb950?logo=apple&logoColor=white"></a>
    <img alt="Requires macOS 14 or newer" src="https://img.shields.io/badge/macOS-14%2B-555555">
    <img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Macs-Apple%20silicon%20%2B%20Intel-555555">
  </p>

  <p><strong>Copy text and QR links from anywhere on your Mac with a rectangle or freehand selection.</strong></p>
  <p>Select an area of your screen. Word Snip recognizes text or reads a QR code and copies the result. Choose QR link previews or automatic browser opening, or enable translation to read selected text in an overlay (macOS 15+).</p>
  <p><a href="https://word-snip.vercel.app">Product site</a> · <a href="#scan-a-qr-code">Scan a QR code</a> · <a href="#scan-text">Scan text</a> · <a href="#settings">Settings</a></p>
</div>

## Scan a QR code

1. Press **⌃⇧2** for a rectangle or **⌃⇧3** for a freehand outline.
2. Enclose one full QR code and release the mouse.
3. When **QR code copied** appears, paste the code's contents, such as a link.

<p align="center">
  <a href="https://word-snip.vercel.app">
    <img src="assets/word-snip-product-qr.png" alt="Word Snip selecting a QR code that opens the product site" width="560">
  </a>
</p>

## Scan text

1. Press **⌃⇧2** for a rectangle or **⌃⇧3** for a freehand outline.
2. Enclose the text and release the mouse. Press **Esc** to cancel a selection.
3. When **Text copied** appears, paste the recognized text.

[![Word Snip selecting text from a book page and pasting the recognized text into a note](assets/word-snip-demo.gif)](assets/word-snip-demo.mp4)

[Watch the full text scanning demo](assets/word-snip-demo.mp4).

## Settings

Word Snip can launch at login and has an optional menu bar icon. Its menu includes both capture modes. **⌃⌥,** opens Settings even when the icon is hidden.

Word Snip detects the text language automatically. Depending on your macOS version, you can capture text in languages such as Chinese, Japanese, Korean, Thai, Russian, and Ukrainian. If a short or ambiguous selection comes out wrong, choose its language under **Settings → Text language** and capture it again.

In Settings, turn on **Single-line text** to copy OCR results as one continuous line. It replaces line breaks and repeated whitespace with single spaces, making the text easier to paste into a document.

For addresses and lists, turn off **Single-line text** and turn on **Collapse extra spaces**. Word Snip replaces runs of spaces with one space and keeps the line breaks. With both settings off, Word Snip preserves the recognized spacing and trims whitespace from the outside of the result.

To set either capture shortcut, open Settings, click its current shortcut, then press a key with **Command**, **Control**, or **Option**. Press **Esc** to cancel recording. If another app or the other capture mode already uses that combination, Word Snip keeps your previous shortcut.

For QR codes that contain web links, choose an action under **Settings → QR code action**: **Copy only** (default) keeps the current copy-only behavior; **Preview link** opens a small window with the full selectable URL and an **Open in default browser** button; **Open in browser** opens the link immediately. The link is always copied to the clipboard first. Only `http`/`https` links with a host use these actions; other QR payloads keep the usual **QR code copied** feedback.

Press **⌃⇧5** to select an area for translation, or choose **Translate Selection** from the menu bar. Translation has its own configurable shortcut under **Settings → Translation shortcut**; rectangle and freehand capture continue copying text and scanning QR codes. The source language is detected automatically and the target defaults to English. The translation surface scales text compactly to fit the selected area and extends only when the translated output is longer than the original text. A compact toolbar above it holds the language menu and a dedicated **X** button. The toolbar moves below the selection near the top of the screen. For selections that fill the screen, the controls sit inside the overlay. The translated text is selectable and scrollable. Press **Esc** or click **X** to close the overlay. Changing the target retranslates the original capture and saves your preference. Translation uses Apple's on-device framework on macOS 15 or later; language downloads may require internet access and permission on first use. The shortcut and target control are disabled on macOS 14.

<p align="center">
  <img src="assets/word-snip-settings-1.7.png" alt="Word Snip 1.7 Settings showing the Text language picker set to Automatic and both capture shortcuts" width="420">
</p>
 
## Download and install

Word Snip runs on Apple silicon and Intel Macs with macOS 14 or newer.

1. [Download Word Snip 1.9.5 for macOS](https://github.com/Ajtn05/Word-Snip/releases/download/v1.9.5/Word-Snip-v1.9.5-macOS.zip).
2. Open the downloaded ZIP file, then drag `Word Snip.app` into your **Applications** folder.
3. Open **Word Snip** from **Applications**.

**If macOS blocks the app:** This build is development signed and not notarized. After trying to open it, go to **System Settings → Privacy & Security**, click **Open Anyway** for Word Snip, and confirm that you want to open it. Only do this if you trust the download.

**When asked for screen access:** Allow **Screen & System Audio Recording**. Then fully quit Word Snip and open it again so the permission takes effect.

## Build and test from source

Requires macOS 14 or newer, Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and an Apple Development signing identity. For a first build, set `WORD_SNIP_DEVELOPMENT_TEAM` to the certificate's team ID. The test script reuses the team ID from an existing signed test app on later builds. Set `WORD_SNIP_SIGNING_IDENTITY` to choose a specific identity if needed.

```sh
xcodegen generate
./scripts/test-app.sh run
```

The script builds and runs the signed development copy at `build/testing/Word Snip Testing.app`. Its name and bundle identifier differ from the release app, so each has its own Screen Recording permission. The test app stays at that path across rebuilds; grant permission to **Word Snip Testing** once, then fully quit and reopen it. Use `./scripts/test-app.sh build` to build without launching, `check` to verify the bundle, or `stop` to close it.

To test a capture, run the script, then use **⌃⇧2** for a rectangle and **⌃⇧3** for a freehand outline. Check that copied text pastes correctly and that content outside the freehand outline is excluded. Select a QR code with a known link and check that the link pastes exactly as encoded. `check` validates the app bundle and signing; the capture check is manual.

This workflow does not install or replace anything in `/Applications`. Prepare a release bundle only when a release is requested. Distribution to other Macs with normal Gatekeeper approval requires Developer ID signing and notarization.

## Screen Recording permission

For development, use only `build/testing/Word Snip Testing.app`. If macOS asks again after a rebuild, confirm that **Word Snip Testing** is enabled in **System Settings → Privacy & Security → Screen & System Audio Recording** and that the running process came from this path. Fully quit and reopen the test app after granting permission. The release app uses a separate permission entry.

## License

Copyright (c) 2026 Aldrin Nellas.

Word Snip is licensed under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`).

You may use, modify, and redistribute Word Snip, including commercially, under GPLv3. If you distribute the app or a modified version, you must provide the corresponding source code under GPLv3 and preserve the required copyright and license notices. The software is provided without warranty.

Versions previously released under the MIT License remain available under their original MIT terms. This change does not revoke those permissions.

To verify native translation on a Mac with the French, English, and Spanish language models installed, run `./scripts/test-translation.sh`. This signed integration harness checks exact overlay dimensions for small, wide, and tall selections, toolbar placement at screen edges and the visible close button, independent shortcut registration and collision rejection, OCR of a French image, automatic French-to-English translation through the production SwiftUI overlay, changing the target to Spanish, and same-language handling.
