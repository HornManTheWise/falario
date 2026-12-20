# Falario

macOS app (SwiftUI) that reads PDFs aloud. Formerly "PDF Read Aloud", renamed 2026-04-18.
Talk to the user in German; code, comments and commit messages in English.

## Build (macOS only)

The Xcode project is generated from `project.yml` by XcodeGen and is not committed.

    xcodegen generate
    xcodebuild -project Falario.xcodeproj -scheme Falario -configuration Debug -derivedDataPath build build

Last verified 2026-10-03 with Xcode 27.0 and XcodeGen 2.45.4. Target macOS 13+, Swift 6 (strict concurrency: minimal), sandboxed (user-selected files read-only, outgoing network).

`scripts/update.sh [branch]` pulls, builds (Debug, into `build/`) and replaces `/Applications/Falario.app`; that is the update path on the Mac. **One version of everything on the owner's Macs** (owner's wish, 17.12.2026): whatever is installed there (Falario, Homebrew tools such as XcodeGen, voice models) exists once, in its current version; upgrade or replace in place and remove the old one, never install side by side. For Falario that means only `/Applications/Falario.app`: `update.sh` deletes the build products (in `build/` and Xcode's DerivedData) after installing and lists any other copy Spotlight finds, and the install instructions (user guide, release notes) say to quit Falario, replace the old version, eject the disk image and delete the DMG. The bottom right of the control bar shows version, build number, git commit and build time. A post-build script writes build number (commit count) and commit (`+` means uncommitted changes) into the built Info.plist. Versioning: 0.x while in development, the minor number goes up when a set of features is done (see `ROADMAP.md`), 1.0 is the first public release (signed, notarised); change it in `project.yml` and `Falario-Info.plist` together, or `xcodegen generate` leaves a diff that makes `update.sh` refuse to run, so it is clear which build is running. Debug builds have a ladybug button that copies a figure-detection report for the current chunk's page; ask the user for it when figure detection misbehaves on a PDF you cannot see.

**Problem reports:** Help > Report a Problem… (`ProblemReportView.swift`) opens a pre-filled new issue in `ProblemReport.repository` (currently this private repo; switch to a public feedback repo before publishing). It contains the comment, an environment summary and, optionally, the page diagnostics (page text only if the user opts in) and a PDF excerpt of the current page and its neighbours, which the user drags into the issue from Finder. Reports are in English. When you analyse a report with a PDF excerpt: download it only to the scratchpad, delete it there afterwards, then edit the issue to remove the attachment link and say so in a comment. GitHub may keep the uploaded file for a while; excerpts therefore must never go to a public repo.

**User documentation:** `README.md` (GitHub start page: short feature list, requirements, build; links instead of repeating details), `docs/USER_GUIDE.md` (all functions, settings, shortcuts) and Help > Keyboard Shortcuts (`ShortcutsView.swift`). Update them whenever a feature, setting or shortcut changes; bump the version in the README with each release and tick off `ROADMAP.md`.

**Licence:** GPL-3.0 (`LICENSE`), required anyway by eSpeak NG. New dependencies must be GPL-3.0-compatible.

**CI:** `.github/workflows/build.yml` builds on every pull request and push to `main` (macOS runner, newest Xcode, ad-hoc signed universal Release for arm64 and x86_64 via `ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64"`; a `lipo -archs` step fails the build if either is missing) and releases automatically: when `main` carries a version (`project.yml`) without a `v<version>` tag, the workflow creates the tag and a GitHub prerelease with an unsigned DMG (a manually pushed `v*` tag works too). So a release is: bump the version in `project.yml` and `Falario-Info.plist`, tick off `ROADMAP.md`, update README/user guide, merge. The build check is the only compile check cloud changes get before the Mac: look at it on every pull request. Cloud sessions cannot push tags themselves.

**Permissions:** `.claude/settings.json` (maintained by Manuel; auto mode does not let Claude extend its own permissions) pre-approves web search and fetch, workflows, Senn-Nexus reading and writing (not deleting or moving), Hugging Face and Google Drive reading, scheduled-task and PR-watch tools, routine git (pushes only to `main-48i13m` and `claude/…` branches) and `gh api` calls on this repository, including merging pull requests, so sessions and unattended night runs are not held up by prompts (owner's decision, 17.12.2026). The merge rule only removes the prompt: merge a pull request only when Manuel has asked for that one in his own words (a scheduled task he set up that says so counts). To get prompts down, write commands in the allowed forms: `gh api repos/HornManTheWise/falario/…` for reads and `--input` POSTs; with the method first, `gh api -X POST repos/HornManTheWise/falario/pulls/…`, `-X PATCH …/issues/…` and `-X PUT …/pulls/N/merge`; `git push -u origin main-48i13m`. Everything else follows the session's permission mode (Auto asks least); environment changes, credentials and computer access always ask.

**Cloud sessions run on Linux: no Xcode and no macOS SDK, so the app cannot be built or run there.** Keep cloud changes small and focused, check AppKit/PDFKit/AVFoundation API usage carefully, and say clearly that a change is unbuilt. The user pulls, builds and tests on the Mac.

## Layout

| File | Role |
|---|---|
| `Sources/FalarioApp.swift` | App entry point |
| `Sources/ContentView.swift` | Window: toolbar (open, recent PDFs, outline and figure toggles), outline sidebar, PDF view with the figure card overlay |
| `Sources/ControlBarView.swift` | Transport controls, zoom-to-text toggle, speed, version label, settings popover (engine, language, voice) |
| `Sources/PDFKitView.swift` | `NSViewRepresentable` around `PDFView`: reading and cursor highlight, click to set the start position, zoom to text (text column fills the width, reading line kept in the upper third), reports where the reading line is on screen |
| `Sources/OutlineView.swift` | PDF outline (table of contents) sidebar |
| `Sources/PDFViewModel.swift` | State, playback loop, navigation, recent PDFs (security-scoped bookmarks), settings in `UserDefaults`, rendering of the active paragraph's figures |
| `Sources/TextExtractor.swift` | PDF text to speakable chunks: headings, paragraphs, caption skipping, italic ranges, speech cleanup |
| `Sources/FigureDetector.swift` | Figures, tables and display formulas: content-stream scan (`CGPDFScanner`) for images and painted paths, clustered into regions and classified by the text inside |
| `Sources/FigureOverlayView.swift` | Floating card with the figures of the paragraph being read; `ContentView` puts it in the larger space above or below the line being read |
| `Sources/TTSEngine.swift` | `TTSEngine` protocol, `SpeechSegment`, voice list and quality tiers |
| `Sources/MacOSTTSEngine.swift` | `AVSpeechSynthesizer` engine; italic segments get a slight pitch lift and short pauses |
| `Sources/KokoroTTSEngine.swift` | Local Kokoro v1.0 via sherpa-onnx (full precision, CPU): generation on a serial queue, prefetch of the next phrase, `AVAudioEngine` playback, voice list |
| `Sources/KokoroModel.swift` | Kokoro model download (sherpa-onnx release archive `kokoro-multi-lang-v1_0`, 350 MB; the int8 build sounds muffled with a high-pitched hiss, so it is not used) into Application Support, extraction with `/usr/bin/tar`, removal |
| `Sources/NowPlaying.swift` | "Now Playing" integration (`MPRemoteCommandCenter`, `MPNowPlayingInfoCenter`): media keys, headphone buttons, Control Centre and Touch Bar system controls; next/previous skip chunks |
| `Sources/ReaderTouchBar.swift` | App Touch Bar (back, play/pause, forward, zoom) set on the window itself, so it shows whenever the window is active (SwiftUI's `.touchBar` needs keyboard focus) |
| `Sources/ShortcutsView.swift` | Help > Keyboard Shortcuts overview |
| `Resources/Localizable.xcstrings` | UI translations |

## Conventions and gotchas

- **Localization:** English literals in code are the keys (`Text("…")`, `Button("…")`, `String(localized:)` for runtime strings). Translations for de, fr, it and pt-PT live in `Resources/Localizable.xcstrings`; add all four when adding a UI string. A new language also goes into `CFBundleLocalizations` in `project.yml`.
- **XcodeGen resources:** asset catalogs and resource folders must be listed under `sources:`. A `resources:` key is silently ignored and nothing gets bundled.
- **PDFKit ranges are UTF-16** (`NSString`/`NSRange`), not Swift `Character` offsets. Get text positions from `page.selection(for:).bounds(for:)` (`TextExtractor.textBounds`); `characterBounds(at:)` does not line up with `page.string` offsets in some PDFs.
- **Caption skipping** (`TextExtractor`): figure numbers contain dashes (`Fig. 1–13a`). A line only counts as a caption when an unambiguous separator follows the number (colon, spaced dash, or whitespace plus capital letter); otherwise inline references like "Fig. 1–13a. This bar is …" get swallowed.
- **Figures** (`FigureDetector`): text inside figures, tables and display formulas is not read. A figure belongs to the paragraph being read when reading passes its top edge and is shown in a floating card while that paragraph is current. Ignored: graphics recurring at the same spot on 3+ pages (logos), anything over 60 % of the page (backgrounds, scans), boxes of prose (callouts) and bands behind a heading. Formulas are found by math fonts (`CMMI`, `Cambria Math`, …) and math symbols. Captioned figures ("Figure 4: …") are also found from the caption: the band between the caption and the nearest running text on the figure's side (above for figures, below for tables) is the figure, whatever it is drawn with. The PDP script needs this: its diagram labels ("Actual", "Target") come last in `page.string` and the graphics scan misses that drawing.
- **Paragraphs** come from line geometry (extra vertical gap, short last line, indented first line, bullets); across a page break or a figure, only a sentence end starts a new one. Chunks never span paragraphs.
- **Phrases** (`TextExtractor.splitPhrases`) are the units spoken and highlighted: split at , ; : and spaced dashes for macOS voices, only at sentence ends and ; for Kokoro (it phrases commas itself, and short pieces left gaps while the next one was generated). Pieces under four words that do not end a sentence join the next one.
- **Sentences across chunk breaks** (page break, skipped figure): the playback loop speaks the last phrase and the next chunk's first phrase as one utterance, highlights both and skips the page-change pause. Words hyphenated at a line or page break are rejoined for speech.
- **Pauses** between chunks come from `PDFViewModel.silence(after:before:)`: the paragraph pause slider (0–2 s) between paragraphs, +0.4 s around quotation paragraphs (`TextChunk.isQuote`), paragraph pause +1.0 s before a chapter heading (level 1, `TextExtractor.headingLevel`) and +0.5 s before other headings, at least 0.4 s after a heading and 0.25 s at a page change; none when a sentence runs on. Quotations inside a sentence get 0.15 s before and after (`SpeechSegment.pauseBefore/After`, macOS engine only; opening and closing marks are told apart by their neighbours, so „…“ works too).
- **Chapter numbers:** a heading's leading number (`TextExtractor.headingNumberLength`: "1", "1.1", "A.1", "IV.") is not spoken unless "Read chapter numbers" is on (`PDFViewModel.speakablePhrases`); the highlight then starts at the title.
- **Reading position** is saved per file (`readingPositions` in `UserDefaults`: page and character offset, not chunk index) and restored after extraction; Stop rewinds without overwriting it.
- **Sleep timer** (`SleepTimer`): minutes or end of chapter (next level-1 or unnumbered heading), checked between chunks only.
- **Citations** (`TextExtractor.removingCitations`, on by default): "[12]", "[3, 5–7]", "(Smith, 2020)" are left out of speech only; the highlight still covers them. Applied to prefetched phrases too so the cache hits.
- **Shortcuts:** Space play/pause, ← → skip, ⌥↑ ⌥↓ speed, Z zoom to text (control bar buttons). Only use keys that exist unmodified on every layout (arrows, letters, Space); [ ] { } / need ⌥ on Swiss and German keyboards and never fire.
- **Multi-line headings** are detected by font size (at least 1.15× body size) and merged when adjacent on the same page.
- **Internal GoTo links are stripped on load**, so clicking a heading in the document does not jump to the table of contents. Outline to document navigation still works and selects the heading chunk for reading.
- **Kokoro** runs locally (sherpa-onnx Swift package, pinned in `project.yml`); the model is downloaded on demand. It speaks English (own lexicon) and, via eSpeak NG, French, Italian, Spanish, Brazilian Portuguese and Hindi, but not German: for other languages the macOS voices are used automatically (`PDFViewModel.usesKokoro`). The language goes per generation in `extra["lang"]`. eSpeak NG is GPL-3, like Falario.
- **TTS roadmap:** only open-source, free, local voices (owner's decision, 17.12.2026): no cloud tier, no non-commercial or OpenRAIL weights, and check the licence of each voice, not only the model (Pocket TTS ships NC voices next to CC BY ones). Next: device benchmark (real-time factor on Apple Silicon and Intel), a German and English text normaliser, then German neural voices (Kitten TTS 2 Mini, Pocket TTS German, Piper Thorsten CC0 as fallback) and Phonon 31m for English, likely through audio.cpp (C API, macOS x64 build). sherpa-onnx stays at 1.13.8, the last version with eSpeak NG, until Falario phonemises Kokoro itself. ONNX Runtime 1.29 and later has macOS telemetry on by default. Chatterbox is dropped (retired upstream). Models are always downloaded on demand, never bundled.
- Never commit PDFs. Test material (e.g. a mechanics textbook) stays local.
