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

## 0.3.1 – Intel Macs (done)

- [x] Universal build: the preview DMG runs on Apple Silicon and Intel Macs (the build check verifies both architectures)

## 0.3.2 – Reading fixes (done)

- [x] Abbreviations such as wt.%, Gew.-%, p. ex., c.-à-d., ad es. or n.º stay in one phrase and get their spoken form
- [x] Captions in French, Italian, Spanish and Portuguese (Tableau, Figura, Tabella, Tabla, Tabela) are not read, and their figures are shown when the text mentions them
- [x] A figure mentioned in a sentence that runs across a page break is shown

## 0.3.3 – Abbreviations, units and beta conveniences (done)

- [x] German: Mio., Mrd., i. d. R., u. U., v. a., z. T., bzgl., insb., Std., Aufl., Jh. and others; also "Z. B.", "Vgl." and the like at the start of a sentence
- [x] English pp., viz., a.k.a.; Italian ecc., pag.; Spanish and Portuguese pág., núm.; Portuguese séc.; vol. in all four Romance languages
- [x] Units: Hz, Pa, N/m, N/mm², kN/m², kg/m³, g/cm³, m/s², rad/s, ppm, °F and others; also without the superscript (N/mm2)
- [x] Also released with 0.3.3: in-app updates, Help > Voice Benchmark…, a sample of the chosen voice in the settings, quitting when the last window is closed, donation links

## 0.3.4 – Activity log (done)

- [x] A local activity log without file names or document text, attached to problem reports; offer to report after an unexpected quit; macOS crash and hang reports; Copy Report and Help > Show Log in Finder

## 0.4 – Voices for every language and Mac

Only open-source, free voices that run on the Mac. No cloud voices, no voices under non-commercial or use-restricted licences (such as OpenRAIL).

- [x] Device benchmark first (Help > Voice Benchmark…): chip, RAM and real-time factor per voice on Apple Silicon and Intel; recommends the best voice per language
- [ ] Text normaliser for German and English: numbers, units, abbreviations (Verbalis, MIT)
- [ ] German neural voices, compared by ear: Kitten TTS 2 Mini (Lena, Greta, Jonas, Felix; Apache-2.0) and Pocket TTS German (CC BY 4.0); Piper Thorsten (CC0) as fallback
- [ ] English: compare Phonon 31m (Apache-2.0) with Kokoro; via audio.cpp, since its Swift package needs macOS 15
- [ ] Keep Kokoro for English, French, Italian, Spanish and Portuguese
- [ ] Phonemise Kokoro's non-English text in Falario with eSpeak NG, so sherpa-onnx can move past 1.13.8 (2.x dropped eSpeak NG)
- [ ] ONNX Runtime: stay on 1.28 or switch telemetry off (on by default on macOS from 1.29)
- [ ] Credits in the app for CC BY models and voices
- [ ] Model management: overview, sizes, removal; download from Falario's own release assets where the licence allows

## 0.5 – More

- [ ] Export a chapter as audio (M4A)

Dropped: Chatterbox as a top voice tier (retired upstream in August 2026; larger open models were too slow on an M1 or not openly licensed in December 2026).

## Public beta

The 0.x builds are published as betas, unsigned, before 1.0.

- [x] Marked as beta (app, releases, README) with install instructions
- [x] Third-party notices and licence in the DMG
- [x] Problem reports no longer offer a PDF excerpt, as issues are public
- [x] In-app updates (Sparkle), so the beta does not have to be installed by hand again
- [ ] Repository public
- [x] Donation links (GitHub Sponsors, Ko-fi)

## 0.9 – Ready to publish

- [ ] Signing and notarisation (Apple Developer Program)
- [ ] Separate public feedback repository (only if the issues of this one get too crowded)
- [ ] User guide on the web (and translated), linked from the Help menu

## 1.0 – First public release

## Wishlist

Ideas without a version or date; not a commitment. Priority: macOS first, then Linux, then Windows.

- [ ] Linux version
- [ ] Windows version
