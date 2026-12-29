# Falario user guide

Falario reads PDFs aloud on your Mac. It understands the structure of a document – headings, paragraphs, figures, tables and formulas – and reads it the way a person would: figures are shown instead of read, chapters get a pause, page breaks don't interrupt a sentence.

Version 0.3.3, public beta. Falario is in development; things may still change. How to install it: see the [README](../README.md#install-beta).

Falario needs macOS 13 or later and runs on Apple Silicon and Intel Macs. On Intel Macs the Kokoro voice is noticeably slower, so the first sentence can take a moment; the macOS voices run well on every Mac.

## Getting started

1. Open a PDF with **Open PDF…** (⌘O) or from the list of recent PDFs (clock icon in the toolbar).
2. Press **▶︎** or the **Space** bar. Falario starts at the beginning, or where you stopped last time.
3. To start somewhere else, **click into the text**: reading continues from there.

The phrase being read is highlighted in blue. An orange mark shows where you clicked.

## Controls

The control bar at the bottom of the window:

| Control | What it does |
|---|---|
| ⏮ / ⏭ | Previous / next section of text |
| ▶︎ / ⏸ | Play / pause |
| ⏹ | Stop and go back to the start (your saved position is kept until you read on) |
| 🔍 Lupe | Zoom to text: the text column fills the window and follows the reading |
| 🌙 Moon | Sleep timer: stop after 15, 30, 45 or 60 minutes, or at the end of the chapter |
| Speed slider | 0.5× to 2× |
| ¶ slider | Pause between paragraphs, 0 to 2 seconds |
| ⚙︎ Gear | Settings (voice, language and more) |

Bottom right you see the current voice and the version of Falario.

Closing the window quits Falario. The reading position is kept.

## Keyboard shortcuts

| Key | Action |
|---|---|
| Space | Play / pause |
| ← | Previous section |
| → | Next section |
| ⌥↑ (Option + up arrow) | Faster |
| ⌥↓ (Option + down arrow) | Slower |
| Z | Zoom to text on / off |
| ⌘O | Open a PDF |

Media keys (F7 ⏮, F8 ⏯, F9 ⏭), headphone buttons, the "Now Playing" controls in Control Centre and the Touch Bar control Falario as well. Help → Keyboard Shortcuts shows this list in the app.

## Navigating

- **Outline:** the sidebar on the left lists the chapters of the PDF (if it has an outline). Click a chapter to jump there; reading continues from its heading. Show or hide the sidebar with the sidebar button in the toolbar.
- **Resume:** Falario remembers for every PDF where you stopped and continues there next time.

## Figures, tables and formulas

Falario does not read the text inside figures, tables and display formulas. Instead, while you listen to the paragraph a figure belongs to, it appears in a floating card over the PDF, placed so it does not cover the line being read.

- Close the card with ✕; it comes back with the next figure.
- Turn figures on or off with the picture button in the toolbar.
- Captions ("Figure 4: …") are not read either; they are shown with the figure.
- When the text refers to a figure or table ("see Figure 4", "Abb. 2 zeigt"), that figure is shown for about 20 seconds, even if it is on another page. The reference is matched to the caption.

## How Falario reads

- **Headings** get a pause before them: longer before a new chapter than before a section. Chapter numbers ("2.1") are left out unless you turn on **Read chapter numbers**.
- **Paragraphs** are separated by the pause you set with the ¶ slider.
- **Quotations** get a slightly longer pause around them; quotations inside a sentence a short one.
- **Page breaks** in the middle of a sentence are read without a pause; words hyphenated at a line end are joined.
- **Citations** such as [12] or (Smith, 2020) are skipped. Turn this off in the settings if you want to hear them.
- **Text in brackets** (round or square) is read as an aside: a short pause before and after, and with macOS voices a slightly lower, quicker voice; Kokoro sets it off like commas.
- **Italic** words are read with a slightly raised voice (macOS voices).
- **Drop caps** (a large first letter set beside the paragraph) are read with their word, not as a letter of their own.
- **Units and abbreviations** such as kN, N/mm², kg/m³, e.g., Fig. or the German "Mio." and "i. d. R." are said in full in the document's language. Turn this off in the settings if you prefer the short forms.
- **Footnotes** are read after the paragraph that refers to them, with a short pause before and after; the footnote numbers in the text are not spoken. Choose **Skip** in the settings to leave footnotes out. Falario recognises a footnote by its marker in the text and the matching small-type line at the bottom of the page.
- **Pronunciation:** settings → **Pronunciation…** lets you say how a word is spoken, e.g. an acronym or a name. Matching is exact (upper and lower case count); your entries take precedence over the built-in list, and the highlight still shows the document's text.

## Voices

Open the settings (⚙︎) and choose an engine:

- **macOS:** the voices built into your Mac, in every language. For the best quality, download a *Premium* voice in System Settings → Accessibility → Spoken Content (Falario links there if your language has none).
- **Kokoro:** a natural-sounding voice model that runs entirely on your Mac – nothing is sent anywhere. It needs a one-time download of about 350 MB and speaks English, French, Italian, Spanish and Brazilian Portuguese. For other languages, such as German, Falario uses the macOS voice automatically. You can remove the model in the settings.

The **▶︎** button next to the voice plays a short sample in that voice, at the current speed; click it again to stop. Reading pauses first. The first Kokoro sample takes a moment while the model loads.

**Which voice suits your Mac?** Help → **Voice Benchmark…** measures the voices on your Mac (Kokoro if installed, the best installed macOS voice and the one you chose) in German, English, French, Italian, Spanish and Portuguese and marks the recommended one per language with ✓. Nothing is played; it takes from under a minute to several minutes, longest on older Intel Macs. The table shows the wait before the first sentence and how many times faster than playback the voice is generated: from 2× reading is smooth, below that there can be gaps between sentences. The settings are not changed. The last result is kept; **Copy Results** copies it with the details of your Mac, for comparing Macs or for a problem report.

**Language** is detected automatically; you can set it by hand in the settings.

## Settings

| Setting | Default |
|---|---|
| Engine | macOS |
| Read chapter numbers | Off |
| Skip citations such as [12] or (Smith, 2020) | On |
| Say units and abbreviations in full (kN, e.g.) | On |
| Pronunciation… | No entries |
| Footnotes | Read after the paragraph |
| Language | Automatic |
| Voice | Best available for the language |

## Reporting a problem

Help → **Report a Problem…** opens a form: describe what happened and choose whether to include diagnostics for the current page (page text only if you allow it). You can also attach the activity log (ticked by default). Falario then opens a pre-filled issue on GitHub; nothing is sent until you submit it there. You need a GitHub account; without one, **Copy Report** puts the text on the clipboard so that you can send it another way. A link only holds so much, so the oldest log lines may be left out. **Issues are public:** leave out anything private, and do not attach documents you may not share.

**Activity log.** Falario notes what it does (start and quit, page counts, page numbers while reading, voice and settings, errors, and crash or hang reports from macOS) in a small file on your Mac, at most about 400 kB. It contains no file names and no document text, and it leaves your Mac only inside a report you send. Help → **Show Log in Finder** shows it. If Falario did not quit normally, it offers to report this at the next start.

## Updates

Falario checks once a day for a newer version and shows it in a window: **Install Update** downloads it, replaces Falario and restarts it. Help → **Check for Updates…** asks right away. To have updates installed without asking, tick **Install updates automatically** in the settings (or the box in the update window); they are then installed when you quit Falario. Every update is checked against a signature before it is installed. The first time, macOS may ask whether Falario may change apps; allow it.

Installing by hand still works: quit Falario, drag the new version from the DMG to Applications and choose **Replace** (not Keep Both), eject the disk image and delete the DMG. The builds are not signed by Apple yet, so macOS blocks a version you downloaded yourself once: open System Settings → Privacy & Security and click **Open Anyway**.

## Privacy

Falario works offline. Your PDFs stay on your Mac; page text goes into a problem report only if you tick that box. The activity log stays on your Mac unless you send it in a report. The only network access is the optional download of the Kokoro voice model, the daily check for updates and their download (requests to GitHub that carry no personal data) and, if you report a problem, the GitHub page you submit yourself.
