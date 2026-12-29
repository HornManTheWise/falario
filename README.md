<p align="center">
  <img src="Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" alt="Falario icon">
</p>

# Falario

Falario is a macOS app that reads PDFs aloud – and understands them. It follows the structure of a document the way a person would: figures are shown instead of read, chapters get a pause, a page break does not interrupt a sentence. Made for study scripts, textbooks and papers.

**Status: public beta** (version 0.3.4). Falario works, but it is still in development: expect rough edges, and please [report them](#feedback).

## Install (beta)

1. Download the `.dmg` of the newest version from the [Releases](https://github.com/HornManTheWise/falario/releases) page.
2. Open it and drag **Falario** to **Applications**. When replacing an older copy by hand, quit Falario first and choose **Replace**.
3. Eject the disk image and delete the DMG.
4. Open Falario. The beta is not signed by Apple yet, so macOS blocks it the first time (not again for updates installed from within the app). Open **System Settings → Privacy & Security**, scroll down to **Security**, click **Open Anyway** and confirm. On macOS 13 and 14 you can instead right-click the app and choose **Open**.

Only do this for a DMG downloaded from the Releases page above. You can also build Falario yourself (see [Building](#building)).

## Features

- **Reads like a person:** headings, paragraphs and quotations get natural pauses, and asides in brackets are spoken as asides; chapter numbers and citations such as [12] or (Smith, 2020) are skipped; sentences continue across page breaks; hyphenated words are joined; units and abbreviations (kN, e.g.) are said in full, and you can set how a word is pronounced; footnotes are read after their paragraph or skipped. Falario updates itself, at the press of a button or automatically.
- **Figures, tables and formulas** are not read but shown in a floating card while their paragraph is read, without covering the line being read; a figure the text refers to ("see Figure 4") is shown too.
- **Follow along:** the phrase being read is highlighted; zoom to text fills the window with the text column and follows the reading. Click anywhere to start reading there.
- **Voices:** the macOS voices in every language, or **Kokoro**, a natural-sounding neural voice that runs entirely on your Mac (English, French, Italian, Spanish, Portuguese). Play a sample of a voice in the settings; a benchmark recommends the best voice per language for your Mac.
- **Controls:** keyboard shortcuts, media keys, headphone buttons, Control Centre and the Touch Bar; sleep timer; resumes where you left off.
- **Private:** works offline. Your PDFs stay on your Mac; page text goes into a problem report only if you tick that box.
- Interface in English, German, French, Italian and Portuguese.

See the [user guide](docs/USER_GUIDE.md) for all functions, settings and shortcuts.

## Requirements

- macOS 13 or later, Apple Silicon or Intel (the preview DMG is universal from 0.3.1; the Kokoro voice is noticeably slower on Intel Macs)
- To build: Xcode (tested with 27.0) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

```sh
git clone https://github.com/HornManTheWise/falario.git
cd falario
xcodegen generate
xcodebuild -project Falario.xcodeproj -scheme Falario -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/Falario.app
```

The Xcode project is generated from `project.yml` and not committed. The first build downloads the sherpa-onnx package (ONNX Runtime) used for the Kokoro voice.

If Falario is already installed, use `scripts/update.sh` instead: it pulls the latest version, builds it and replaces `/Applications/Falario.app`. It then deletes the build copy and lists any other copy of Falario it finds, so you can remove it and keep exactly one, the latest.

## Roadmap

Planned versions up to the first public release (1.0) are in [ROADMAP.md](ROADMAP.md). Next: better reading of numbers and units in German and English, German neural voices, word-by-word highlighting.

## Feedback

In the app: Help → Report a Problem… opens a pre-filled GitHub issue (with optional diagnostics and an activity log without file names or document text). Issues are public. Nothing is sent until you submit it.

## Support

Falario is free and stays free. If you like it, you can support it on [Ko-fi](https://ko-fi.com/manolly).

## Licence

Copyright © 2026 the Falario authors. Falario is free software under the [GNU General Public License v3.0](LICENSE): you may use, study, share and change it; changed versions you share must stay under the same licence.

Built with [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), [Sparkle](https://sparkle-project.org) and the [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) voice model. See [third-party notices](THIRD_PARTY_NOTICES.md).
