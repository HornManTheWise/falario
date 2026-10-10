# Falario roadmap

Versions: 0.x while in development; the minor number goes up when a set of features is done. 1.0 is the first public release. Build numbers (commit count) and the commit are shown bottom right in the app.

## 0.1 – Reading PDFs aloud (done)

- PDF viewer, macOS voices, phrase highlighting, click to start, outline
- Text extraction: headings, paragraphs, captions, italics, running headers
- Figures, tables and formulas: not read, shown in a floating card
- Pauses: paragraphs, chapters, quotations; sentences across page breaks
- Zoom to text, media keys, Now Playing, Touch Bar
- Local Kokoro voices (English, French, Italian, Spanish, Portuguese)
- Problem reports to GitHub, version label, update script

## 0.2 – Everyday use (done)

- [x] Resume where you left off, per PDF
- [x] Sleep timer: 15–60 minutes or end of chapter
- [x] Keyboard shortcuts: ⌥↑ ⌥↓ speed, Z zoom
- [x] Skip citations such as [12] or (Smith, 2020)
- [x] User guide (`docs/USER_GUIDE.md`) and Help > Keyboard Shortcuts
- [x] README on GitHub

## 0.3 – Better listening for study texts (current)

- [x] GPL-3.0 licence
- [x] Automatic builds (GitHub Actions): build check on every pull request, preview DMG on the Releases page for each version tag
- [x] Pronunciation dictionary (abbreviations, units such as kN or MPa)
- [ ] Word-by-word highlighting (macOS voices)
- [x] Footnotes: skip, or read at the end of the paragraph
- [x] Drop caps: a large initial ("S" of "Steel") is its own line and is read with the heading; join it to the first word of the paragraph
- [x] Text in brackets read as an aside
- [x] Update check: Help > Check for Updates… and once a day, with a download bar (installing in the app needs signed builds, see 0.9)
- [x] Show a figure when the text mentions it ("see Figure 4"), for a while, even if it is on another page

## 0.4 – Voices for every language and Mac

- [ ] Piper voices (German and more) via sherpa-onnx
- [ ] Device evaluation: chip, RAM and a short benchmark recommend the best voice per language
- [ ] Model management: overview, sizes, removal

## 0.5 – More

- [ ] Export a chapter as audio (M4A)
- [ ] Chatterbox (MLX, Apple Silicon) as the top voice tier

## 0.9 – Ready to publish

- [ ] Signing and notarisation (Apple Developer Program)
- [ ] Automatic updates (Sparkle)
- [ ] Public feedback repository
- [ ] User guide on the web (and translated), linked from the Help menu

## 1.0 – First public release
