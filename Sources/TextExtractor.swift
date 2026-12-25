import AppKit
import Foundation
import PDFKit

struct TextChunk {
    let text: String
    let pageIndex: Int
    let rangeInPage: NSRange
    let isHeading: Bool
    // UTF-16 ranges within `text` that are italic in the source document.
    let italicRanges: [NSRange]
    // Paragraph the chunk belongs to. Chunks never span paragraphs; a heading
    // is a paragraph of its own. Figures are shown per paragraph.
    let paragraphID: Int
    // The paragraph is a quotation; it gets a longer pause around it.
    var isQuote = false
    // A drop cap opens the text: this many UTF-16 units, then the line
    // break before the rest of the word ("S\nteel"). Spoken as one word.
    var dropCapLength = 0
    // A footnote, placed after the paragraph that refers to it; read or
    // skipped as the user chooses.
    var isFootnote = false
    // UTF-16 ranges within `text` left out of speech: footnote markers in
    // the text, the marker at the start of a footnote.
    var omittedRanges: [NSRange] = []
}

// A footnote on a page: its marker ("1", "*"), the range of its text and
// the length of the marker (with the space after) at its start.
struct Footnote {
    let key: String
    let range: NSRange
    let markerLength: Int
    let lineIndices: [Int]
}

struct ExtractionResult {
    let chunks: [TextChunk]
    let figures: [PageFigure]
}

// Pure text-processing layer. All methods are nonisolated so extraction can run
// off the main thread; PDFDocument/PDFPage read access is thread-safe.
enum TextExtractor {

    // MARK: - Chunk extraction

    static func extract(from doc: PDFDocument) -> ExtractionResult {
        var result: [TextChunk] = []
        var figures: [PageFigure] = []
        let recurringLines = detectRecurringHeadersFooters(doc: doc)
        let bodyFontSize = detectBodyFontSize(doc: doc)
        let graphics = FigureDetector.graphicRegions(in: doc)

        // Reading state carried across pages.
        var paragraphID = 0
        var continuesFromPreviousPage = false
        // Figures not yet passed in reading order (end of a page).
        var carried: [PageFigure] = []
        // A drop cap waiting for the first line of its paragraph.
        var pendingDropCap: NSRange?
        // Footnotes waiting for their paragraph to end.
        var pendingFootnotes: [(paragraphID: Int, chunk: TextChunk)] = []

        // Footnotes are read once their paragraph is over, before the next
        // paragraph starts.
        func appendChunk(_ chunk: TextChunk) {
            let due = pendingFootnotes.filter { $0.paragraphID < chunk.paragraphID }
            if !due.isEmpty {
                result += due.map(\.chunk)
                pendingFootnotes.removeAll { $0.paragraphID < chunk.paragraphID }
            }
            result.append(chunk)
        }

        for pageIdx in 0..<doc.pageCount {
            guard let page = doc.page(at: pageIdx) else { continue }
            let fullPageText = page.string ?? ""
            let ns = fullPageText as NSString

            // Pass 1: non-empty lines with their position.
            var lines = pageLines(page: page, text: fullPageText)

            // Pass 2: figures, tables and formulas; their text is not read.
            let pageFigures = FigureDetector.figures(
                on: page, pageIndex: pageIdx, regions: graphics[pageIdx],
                lines: &lines, mathFontIndices: mathFontIndices(for: page)
            )
            var pending = pageFigures.sorted { $0.rect.maxY > $1.rect.maxY }
            guard !lines.isEmpty else {
                carried += pending
                continue
            }

            let smallFontRanges = bodyFontSize.map { smallFontIndices(for: page, bodySize: $0) } ?? IndexSet()
            let largeFontRanges = bodyFontSize.map { largeFontIndices(for: page, bodySize: $0) } ?? IndexSet()
            let italicPageRanges = italicIndices(for: page)
            let metrics = paragraphMetrics(lines.filter { !$0.isFigureText })
            let (footnoteMarkers, pageFootnotes) = footnotes(on: page, ns: ns, lines: lines,
                                                             smallFontRanges: smallFontRanges,
                                                             recurringLines: recurringLines)
            var unplacedFootnotes = pageFootnotes

            // The footnote as a chunk of its own; the marker is not spoken.
            func footnoteChunk(_ note: Footnote, paragraphID: Int) -> TextChunk {
                TextChunk(text: ns.substring(with: note.range), pageIndex: pageIdx,
                          rangeInPage: note.range, isHeading: false,
                          italicRanges: localizedItalicRanges(pageItalics: italicPageRanges, chunkRange: note.range),
                          paragraphID: paragraphID, isFootnote: true,
                          omittedRanges: [NSRange(location: 0, length: note.markerLength)])
            }

            var currentStart = -1
            var currentEnd = -1
            var currentDropCapLength = 0

            func flushCurrent() {
                guard currentStart >= 0, currentEnd > currentStart else {
                    currentStart = -1; currentEnd = -1; currentDropCapLength = 0; return
                }
                let range = NSRange(location: currentStart, length: currentEnd - currentStart)
                let text = ns.substring(with: range)
                let italics = localizedItalicRanges(pageItalics: italicPageRanges, chunkRange: range)
                // Footnote markers in this chunk: not spoken, and their
                // footnotes follow the paragraph.
                let markers = footnoteMarkers.filter { NSLocationInRange($0.range.location, range) }
                let omitted = markers.map { NSRange(location: $0.range.location - range.location, length: $0.range.length) }
                appendChunk(TextChunk(text: text, pageIndex: pageIdx,
                                      rangeInPage: range, isHeading: false,
                                      italicRanges: italics, paragraphID: paragraphID,
                                      dropCapLength: currentDropCapLength, omittedRanges: omitted))
                for marker in markers {
                    guard let i = unplacedFootnotes.firstIndex(where: { $0.key == marker.key }) else { continue }
                    pendingFootnotes.append((paragraphID, footnoteChunk(unplacedFootnotes.remove(at: i), paragraphID: paragraphID)))
                }
                currentStart = -1; currentEnd = -1; currentDropCapLength = 0
            }

            // A figure belongs to the paragraph being read when reading passes
            // its top edge; figures carried over from the previous page belong
            // to the first paragraph read on this one.
            func anchorFigures(at line: PageLine, to id: Int) {
                for var f in carried {
                    f.paragraphID = id
                    figures.append(f)
                }
                carried = []
                guard !line.rect.isNull else { return }
                while let f = pending.first, line.rect.midY < f.rect.maxY {
                    var anchored = f
                    anchored.paragraphID = id
                    figures.append(anchored)
                    pending.removeFirst()
                }
            }

            var previousBody: PageLine?
            var afterHeading = false
            var figureSincePreviousBody = false

            for (lineIndex, line) in lines.enumerated() {
                let contentRange = line.range
                let contentStart = contentRange.location
                let contentLen = contentRange.length
                let trimmed = line.text

                if line.isFigureText {
                    flushCurrent()
                    figureSincePreviousBody = true
                    continue
                }

                let lineIdx = IndexSet(integersIn: contentStart..<(contentStart + contentLen))
                let smallOverlap = smallFontRanges.intersection(lineIdx).count
                let largeOverlap = largeFontRanges.intersection(lineIdx).count
                let inSmallFont = smallOverlap * 2 > contentLen && contentLen > 0
                let inLargeFont = largeOverlap * 2 > contentLen && contentLen > 0

                if inSmallFont
                    || shouldSkipLine(trimmed)
                    || recurringLines.contains(normalizeForHeaderMatch(trimmed)) {
                    flushCurrent()
                    pendingDropCap = nil
                    continue
                }

                // A drop cap is set large, so it would pass as a heading.
                if isDropCap(line, before: lines[(lineIndex + 1)...].first(where: { !$0.isFigureText })) {
                    flushCurrent()
                    pendingDropCap = contentRange
                    continue
                }

                if detectHeading(trimmed) || inLargeFont {
                    flushCurrent()
                    pendingDropCap = nil
                    // A figure just before a heading stays with the paragraph
                    // that precedes it.
                    anchorFigures(at: line, to: max(paragraphID, 1))
                    // Merge with the previous heading chunk if it's immediately
                    // adjacent on this page (multi-line titles like
                    // "1.4 Average Normal Stress in an / Axially Loaded Bar").
                    if let last = result.last,
                       last.isHeading,
                       last.pageIndex == pageIdx,
                       contentStart - (last.rangeInPage.location + last.rangeInPage.length) <= 3 {
                        let mergedRange = NSRange(
                            location: last.rangeInPage.location,
                            length: contentStart + contentLen - last.rangeInPage.location
                        )
                        let mergedText = ns.substring(with: mergedRange)
                        let italics = localizedItalicRanges(pageItalics: italicPageRanges,
                                                            chunkRange: mergedRange)
                        result[result.count - 1] = TextChunk(
                            text: mergedText, pageIndex: pageIdx,
                            rangeInPage: mergedRange, isHeading: true,
                            italicRanges: italics, paragraphID: last.paragraphID
                        )
                    } else {
                        paragraphID += 1
                        let italics = localizedItalicRanges(pageItalics: italicPageRanges,
                                                            chunkRange: contentRange)
                        appendChunk(TextChunk(text: trimmed, pageIndex: pageIdx,
                                              rangeInPage: contentRange, isHeading: true,
                                              italicRanges: italics, paragraphID: paragraphID))
                    }
                    previousBody = nil
                    afterHeading = true
                    figureSincePreviousBody = false
                    continue
                }

                let startsParagraph: Bool
                if pendingDropCap != nil {
                    startsParagraph = true
                } else if let previous = previousBody {
                    startsParagraph = startsNewParagraph(line, after: previous, metrics: metrics,
                                                         acrossFigure: figureSincePreviousBody)
                } else {
                    startsParagraph = afterHeading || !continuesFromPreviousPage
                }
                if startsParagraph {
                    flushCurrent()
                    paragraphID += 1
                }
                anchorFigures(at: line, to: paragraphID)
                previousBody = line
                afterHeading = false
                figureSincePreviousBody = false

                let sentences = splitSentences(trimmed)
                let trimmedNS = trimmed as NSString
                var inner = 0
                for sentence in sentences {
                    // Short ones count: "The" or "In" at the end of a line starts
                    // the next sentence. Only fragments without letters go.
                    guard sentence.contains(where: \.isLetter) else { continue }
                    let searchRange = NSRange(location: inner, length: trimmedNS.length - inner)
                    let found = trimmedNS.range(of: sentence, options: .literal, range: searchRange)
                    guard found.location != NSNotFound else { continue }
                    inner = found.location + found.length
                    let sentStart = contentStart + found.location
                    let sentEnd = sentStart + found.length

                    if currentStart < 0 {
                        // The drop cap is the first letter of this word.
                        if let dropCap = pendingDropCap, dropCap.location + dropCap.length <= sentStart {
                            currentStart = dropCap.location
                            currentDropCapLength = dropCap.length
                        } else {
                            currentStart = sentStart
                        }
                        pendingDropCap = nil
                        currentEnd = sentEnd
                        continue
                    }
                    let projected = sentEnd - currentStart
                    if projected > 280 {
                        let currentText = ns.substring(with: NSRange(location: currentStart,
                                                                     length: currentEnd - currentStart))
                        if endsWithSentenceTerminator(currentText) {
                            flushCurrent()
                            currentStart = sentStart
                            currentEnd = sentEnd
                            continue
                        }
                    }
                    currentEnd = sentEnd
                }
            }
            flushCurrent()
            pendingDropCap = nil
            // Footnotes whose marker was not found in the text (in a heading,
            // in a figure) follow the page's last paragraph.
            for note in unplacedFootnotes {
                pendingFootnotes.append((paragraphID, footnoteChunk(note, paragraphID: paragraphID)))
            }
            continuesFromPreviousPage = previousBody.map { !endsWithSentenceTerminator($0.text) } ?? false
            carried += pending
        }
        result += pendingFootnotes.map(\.chunk)
        for var f in carried {
            f.paragraphID = paragraphID
            figures.append(f)
        }
        for i in figures.indices { figures[i].id = i }
        markQuotations(&result)
        return ExtractionResult(chunks: result, figures: figures)
    }

    // A paragraph that opens with a quotation mark and closes one near its
    // end (an attribution may follow) is a quotation.
    static func markQuotations(_ chunks: inout [TextChunk]) {
        let opening: Set<Character> = ["\"", "“", "„", "‟", "«", "»"]
        let closing: Set<Character> = ["\"", "”", "“", "»", "«"]
        var start = 0
        while start < chunks.count {
            var end = start
            while end + 1 < chunks.count && chunks[end + 1].paragraphID == chunks[start].paragraphID {
                end += 1
            }
            let head = chunks[start].text.trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = chunks[end].text.trimmingCharacters(in: .whitespacesAndNewlines)
            // The end of the paragraph, without the opening mark itself.
            let ending: Substring = start == end ? head.dropFirst().suffix(60) : tail.suffix(60)
            if !chunks[start].isHeading,
               let first = head.first, opening.contains(first),
               ending.contains(where: { closing.contains($0) }) {
                for i in start...end { chunks[i].isQuote = true }
            }
            start = end + 1
        }
    }

    // MARK: - Paragraphs

    struct ParagraphMetrics {
        let typicalGap: CGFloat   // usual space between lines of a paragraph
        let fullWidth: CGFloat    // width of a full line of running text
    }

    static func paragraphMetrics(_ lines: [PageLine]) -> ParagraphMetrics {
        var gaps: [CGFloat] = []
        for (a, b) in zip(lines, lines.dropFirst()) where !a.rect.isNull && !b.rect.isNull {
            let gap = a.rect.minY - b.rect.maxY
            if gap >= 0 && gap < max(a.rect.height, b.rect.height) * 1.5 { gaps.append(gap) }
        }
        let widths = lines.filter { $0.range.length >= 30 && !$0.rect.isNull }.map(\.rect.width).sorted()
        return ParagraphMetrics(
            typicalGap: gaps.isEmpty ? 0 : gaps.sorted()[gaps.count / 2],
            fullWidth: widths.isEmpty ? 0 : widths[min(widths.count - 1, widths.count * 9 / 10)]
        )
    }

    // Footnote markers in the running text and the footnotes they refer to.
    // A marker is a superscript in small type (or a superscript digit) inside
    // a body line; a footnote is a run of small-type lines below the body
    // text opening with the same marker. Only pairs count: a small digit
    // without a footnote on the page is an exponent or an endnote and stays,
    // a numbered small line without a marker is not a footnote.
    static func footnotes(on page: PDFPage, ns: NSString, lines: [PageLine], smallFontRanges: IndexSet,
                          recurringLines: Set<String>) -> (markers: [(range: NSRange, key: String)], notes: [Footnote]) {
        func indexSet(_ range: NSRange) -> IndexSet {
            IndexSet(integersIn: range.location..<(range.location + range.length))
        }
        func isSmall(_ line: PageLine) -> Bool {
            smallFontRanges.intersection(indexSet(line.range)).count * 2 > line.range.length
        }
        let body = lines.filter {
            !$0.isFigureText && !$0.rect.isNull && !isSmall($0) && !shouldSkipLine($0.text)
                && !recurringLines.contains(normalizeForHeaderMatch($0.text))
        }
        guard let bodyBottom = body.map(\.rect.minY).min() else { return ([], []) }

        let superscriptDigits = "¹²³⁴⁵⁶⁷⁸⁹⁰"
        func normalized(_ marker: String) -> String {
            String(marker.map { c -> Character in
                guard let i = superscriptDigits.firstIndex(of: c) else { return c }
                return Array("1234567890")[superscriptDigits.distance(from: superscriptDigits.startIndex, to: i)]
            })
        }
        let markerPattern = #"^(\d{1,3}|[¹²³⁴⁵⁶⁷⁸⁹⁰]{1,3}|[*†‡§¶]{1,3})$"#

        var markers: [(range: NSRange, key: String)] = []
        for line in body where !detectHeading(line.text) {
            var candidates = smallFontRanges.intersection(indexSet(line.range)).rangeView
                .map { NSRange(location: $0.lowerBound, length: $0.count) }
            // Superscript digits are markers whatever their size.
            var search = NSRange(location: line.range.location, length: line.range.length)
            while true {
                let found = ns.range(of: "[¹²³⁴⁵⁶⁷⁸⁹⁰]+", options: .regularExpression, range: search)
                guard found.location != NSNotFound else { break }
                candidates.append(found)
                search = NSRange(location: found.location + found.length,
                                 length: line.range.location + line.range.length - found.location - found.length)
            }
            for range in candidates {
                // Not at the line start (a list number), short, a marker.
                guard range.location > line.range.location, range.length <= 3 else { continue }
                let text = ns.substring(with: range)
                guard text.range(of: markerPattern, options: .regularExpression) != nil else { continue }
                // Where PDFKit gives the glyph's own box, a subscript (CO₂
                // set with a small 2) sits low and is not a marker.
                let box = textBounds(page: page, range: range)
                if !box.isNull, box.height < line.rect.height * 0.9, box.midY <= line.rect.midY { continue }
                markers.append((range, normalized(text)))
            }
        }

        var notes: [Footnote] = []
        var current: (key: String, start: Int, end: Int, marker: Int, lines: [Int])?
        func close() {
            if let c = current {
                notes.append(Footnote(key: c.key, range: NSRange(location: c.start, length: c.end - c.start),
                                      markerLength: c.marker, lineIndices: c.lines))
            }
            current = nil
        }
        let openingPattern = #"^(\d{1,3}|[¹²³⁴⁵⁶⁷⁸⁹⁰]{1,3}|[*†‡§¶]{1,3})\s*(?=[^\d\s])"#
        for (i, line) in lines.enumerated() {
            guard !line.isFigureText, !line.rect.isNull, isSmall(line), !isCaption(line.text),
                  !recurringLines.contains(normalizeForHeaderMatch(line.text)),
                  line.rect.maxY <= bodyBottom + 2 else { close(); continue }
            if let opening = line.text.range(of: openingPattern, options: .regularExpression) {
                close()
                let marker = String(line.text[opening])
                current = (normalized(marker.trimmingCharacters(in: .whitespaces)), line.range.location,
                           line.range.location + line.range.length, marker.utf16.count, [i])
            } else if current != nil, current?.lines.last == i - 1 {
                current?.end = line.range.location + line.range.length
                current?.lines.append(i)
            } else {
                close()
            }
        }
        close()

        let noteKeys = Set(notes.map(\.key))
        markers = markers.filter { noteKeys.contains($0.key) }
        let markerKeys = Set(markers.map(\.key))
        notes = notes.filter { markerKeys.contains($0.key) }
        return (markers, notes)
    }

    // Words that open the caption of a figure or table, as a regex
    // alternation; `isCaption` and `captionLabel` must know the same ones.
    private static let captionLabels = #"Figure|Fig\.|FIGURE|FIG\.|Abbildung|Abb\.|ABBILDUNG|Figura|FIGURA|Table|Tab\.|TABLE|Tabelle|TABELLE|Tableau|TABLEAU|Tabella|TABELLA|Tabela|TABELA|Tabla|TABLA"#

    // "figure 4" for a caption "Figure 4: …" or "Abb. 4 …", "table 2.1" for
    // a table; nil when the line is not a caption.
    static func captionLabel(_ text: String) -> String? {
        let pattern = #"^(\#(captionLabels))\s+\d+(?:[-–.]\d+)*[a-z]?"#
        guard let match = text.range(of: pattern, options: .regularExpression) else { return nil }
        return figureKey(text[match])
    }

    // Figures and tables the text refers to ("see Figure 4", "Abb. 2 zeigt"),
    // as caption labels.
    static func figureMentions(in text: String) -> [String] {
        let pattern = #"\b(Figures?|Figs?\.|Abbildung(?:en)?|Abb\.|Figur[ae]s?|Tables?|Tab\.|Tabellen?|Tabell[ae]|Tableaux?|Tabelas?|Tablas?)\s+\d+(?:[-–.]\d+)*[a-z]?"#
        var keys: [String] = []
        var search = text.startIndex..<text.endIndex
        while let match = text.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: search) {
            if let key = figureKey(text[match]), !keys.contains(key) { keys.append(key) }
            search = match.upperBound..<text.endIndex
        }
        return keys
    }

    // Kind and number: "figure 4", "table 2-1".
    private static func figureKey(_ mention: Substring) -> String? {
        let parts = mention.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2, let word = parts.first?.lowercased(), let number = parts.last else { return nil }
        let kind = word.hasPrefix("tab") ? "table" : "figure"
        return kind + " " + number.replacingOccurrences(of: "–", with: "-")
    }

    // A drop cap: one large letter (a quotation mark may precede it) on a
    // line of its own, next to the first line of its paragraph, which starts
    // in lower case and comes right after it in the page text.
    static func isDropCap(_ line: PageLine, before next: PageLine?) -> Bool {
        guard let next, !line.rect.isNull, !next.rect.isNull,
              line.text.range(of: #"^[“"„«‘']?\p{Lu}$"#, options: .regularExpression) != nil,
              next.text.first?.isLowercase == true,
              next.range.location >= line.range.location + line.range.length,
              next.range.location - (line.range.location + line.range.length) <= 3,
              line.rect.height >= next.rect.height * 1.8,
              next.rect.minX >= line.rect.maxX - 2,
              next.rect.minY < line.rect.maxY, next.rect.maxY > line.rect.minY
        else { return false }
        return true
    }

    static func startsNewParagraph(_ line: PageLine, after previous: PageLine,
                                   metrics: ParagraphMetrics, acrossFigure: Bool) -> Bool {
        if let first = line.text.first, "•◦▪▫‣●○■□➢►✓".contains(first) { return true }
        let previousEnds = endsWithSentenceTerminator(previous.text)
        // Across a figure or formula the gap says nothing; a sentence that
        // runs on through it stays in its paragraph.
        if acrossFigure { return previousEnds }
        guard !line.rect.isNull, !previous.rect.isNull else { return previousEnds }
        let lineHeight = max(line.rect.height, previous.rect.height, 1)
        let gap = previous.rect.minY - line.rect.maxY
        // Moved up: next column or text out of visual order.
        if gap < -lineHeight { return previousEnds }
        // Extra space between lines.
        if gap > metrics.typicalGap + lineHeight * 0.5 { return true }
        guard previousEnds else { return false }
        // Short last line or indented first line.
        if metrics.fullWidth > 0 && previous.rect.width < metrics.fullWidth * 0.75 { return true }
        return line.rect.minX > previous.rect.minX + 6
    }

    // Non-empty, trimmed lines of the page text with their bounds.
    static func pageLines(page: PDFPage, text: String) -> [PageLine] {
        let ns = text as NSString
        var lines: [PageLine] = []
        var cursor = 0
        for line in text.components(separatedBy: .newlines) {
            let lineNS = line as NSString
            let lineLen = lineNS.length
            let lineStart = cursor
            cursor += lineLen + 1

            let leadingLen = leadingWhitespaceUTF16Length(lineNS)
            let trailingLen = trailingWhitespaceUTF16Length(lineNS)
            guard lineLen > leadingLen + trailingLen else { continue }
            let contentRange = NSRange(location: lineStart + leadingLen,
                                       length: lineLen - leadingLen - trailingLen)
            lines.append(PageLine(range: contentRange,
                                  text: ns.substring(with: contentRange),
                                  rect: lineRect(page: page, range: contentRange)))
        }
        return lines
    }

    // Plain-text report of how a page is analysed, for tuning figure
    // detection from a user's report. Graphic regions are not filtered for
    // recurrence here (that needs the whole document). Without text, lines
    // show only their length.
    static func diagnostics(for doc: PDFDocument, pageIndex: Int, includeText: Bool = true) -> String {
        guard let page = doc.page(at: pageIndex) else { return "No page \(pageIndex + 1)\n" }
        func fmt(_ r: CGRect) -> String {
            r.isNull ? "null" : String(format: "x %.0f-%.0f y %.0f-%.0f", r.minX, r.maxX, r.minY, r.maxY)
        }
        var lines = pageLines(page: page, text: page.string ?? "")
        let items = page.pageRef.map { PageGraphicsScanner.scan($0) } ?? []
        let regions = FigureDetector.graphicRegions(on: page)
        let figures = FigureDetector.figures(on: page, pageIndex: pageIndex, regions: regions,
                                             lines: &lines, mathFontIndices: mathFontIndices(for: page))

        var out = "Page \(pageIndex + 1)/\(doc.pageCount), media \(fmt(page.bounds(for: .mediaBox))), "
            + "crop \(fmt(page.bounds(for: .cropBox))), rotation \(page.rotation)\n"
        out += "Painted items: \(items.count), images: \(items.filter(\.isImage).count)\n"
        out += "Graphic regions: \(regions.count)\n"
        for r in regions {
            out += "  \(fmt(r.rect)) images \(r.imageCount) h \(r.hLines) v \(r.vLines)\n"
        }
        out += "Figures: \(figures.count)\n"
        for f in figures { out += "  \(f.kind) \(fmt(f.rect))" + (f.label.map { " \($0)" } ?? "") + "\n" }
        let smallRanges = detectBodyFontSize(doc: doc).map { smallFontIndices(for: page, bodySize: $0) } ?? IndexSet()
        let (markers, notes) = footnotes(on: page, ns: (page.string ?? "") as NSString, lines: lines,
                                         smallFontRanges: smallRanges,
                                         recurringLines: detectRecurringHeadersFooters(doc: doc))
        out += "Footnote markers: " + markers.map { "\($0.key) at \($0.range.location)" }.joined(separator: ", ") + "\n"
        out += "Footnotes: " + notes.map { "\($0.key) lines \($0.lineIndices.map(String.init).joined(separator: "+"))" }
            .joined(separator: ", ") + "\n"
        let footnoteLines = Set(notes.flatMap(\.lineIndices))
        out += "Lines (F figure text, M formula, C caption, H heading, N footnote): \(lines.count)\n"
        for (i, line) in lines.enumerated() {
            var flags = ""
            if line.isFigureText { flags += "F" }
            if line.isFormula { flags += "M" }
            if isCaption(line.text) { flags += "C" }
            if detectHeading(line.text) { flags += "H" }
            if footnoteLines.contains(i) { flags += "N" }
            let text = includeText ? String(line.text.prefix(70)) : "<\(line.range.length) chars>"
            out += "  \(i) [\(flags)] \(fmt(line.rect)) \(text)\n"
        }
        return out
    }

    // Bounds of a line of page text.
    static func lineRect(page: PDFPage, range: NSRange) -> CGRect {
        textBounds(page: page, range: range)
    }

    // Bounds of a range of page text, from PDFSelection like the reading
    // highlight. PDFPage.characterBounds(at:) does not line up with
    // page.string offsets in some PDFs (the PDP script: a full line came out
    // 11 pt wide), so it is not used.
    static func textBounds(page: PDFPage, range: NSRange) -> CGRect {
        guard range.length > 0, let selection = page.selection(for: range) else { return .null }
        let bounds = selection.bounds(for: page)
        return bounds.width > 0 || bounds.height > 0 ? bounds : .null
    }

    // MARK: - Running headers/footers

    static func detectRecurringHeadersFooters(doc: PDFDocument) -> Set<String> {
        guard doc.pageCount >= 3 else { return [] }
        var counts: [String: Int] = [:]

        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let text = page.string else { continue }
            let lines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard lines.count >= 2 else { continue }
            let candidates = Set<String>([
                lines.first, lines.dropFirst().first,
                lines.last, lines.dropLast().last
            ].compactMap { $0.map(normalizeForHeaderMatch) })
            for c in candidates where c.count >= 3 {
                counts[c, default: 0] += 1
            }
        }
        return Set(counts.filter { $0.value >= 3 }.map { $0.key })
    }

    // MARK: - Font-size heuristic

    static func detectBodyFontSize(doc: PDFDocument) -> CGFloat? {
        var counts: [CGFloat: Int] = [:]
        let sample = stride(from: 0, to: doc.pageCount, by: max(1, doc.pageCount / 30))
        for i in sample {
            guard let page = doc.page(at: i), let attr = page.attributedString else { continue }
            attr.enumerateAttribute(.font,
                                    in: NSRange(location: 0, length: attr.length),
                                    options: []) { value, range, _ in
                guard let font = value as? NSFont else { return }
                let key = (font.pointSize * 10).rounded() / 10
                counts[key, default: 0] += range.length
            }
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    static func smallFontIndices(for page: PDFPage, bodySize: CGFloat) -> IndexSet {
        guard let attr = page.attributedString else { return IndexSet() }
        let threshold = bodySize * 0.9
        var set = IndexSet()
        attr.enumerateAttribute(.font,
                                in: NSRange(location: 0, length: attr.length),
                                options: []) { value, range, _ in
            guard let font = value as? NSFont, font.pointSize < threshold else { return }
            set.insert(integersIn: range.location..<(range.location + range.length))
        }
        return set
    }

    static func italicIndices(for page: PDFPage) -> IndexSet {
        guard let attr = page.attributedString else { return IndexSet() }
        var set = IndexSet()
        attr.enumerateAttribute(.font,
                                in: NSRange(location: 0, length: attr.length),
                                options: []) { value, range, _ in
            guard let font = value as? NSFont,
                  font.fontDescriptor.symbolicTraits.contains(.italic) else { return }
            set.insert(integersIn: range.location..<(range.location + range.length))
        }
        return set
    }

    // Characters set in math fonts (TeX math, Cambria Math, STIX and the like).
    static func mathFontIndices(for page: PDFPage) -> IndexSet {
        guard let attr = page.attributedString else { return IndexSet() }
        let markers = ["cmmi", "cmsy", "cmex", "msam", "msbm", "eufm", "rsfs", "math", "stix", "symbol"]
        var set = IndexSet()
        attr.enumerateAttribute(.font,
                                in: NSRange(location: 0, length: attr.length),
                                options: []) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let name = font.fontName.lowercased()
            guard markers.contains(where: { name.contains($0) }) else { return }
            set.insert(integersIn: range.location..<(range.location + range.length))
        }
        return set
    }

    // Translate italic ranges from page-relative UTF-16 offsets to chunk-relative.
    static func localizedItalicRanges(pageItalics: IndexSet, chunkRange: NSRange) -> [NSRange] {
        guard !pageItalics.isEmpty else { return [] }
        let chunkStart = chunkRange.location
        let chunkEnd = chunkRange.location + chunkRange.length
        let chunkSet = IndexSet(integersIn: chunkStart..<chunkEnd)
        let clipped = pageItalics.intersection(chunkSet)
        return clipped.rangeView.map {
            NSRange(location: $0.lowerBound - chunkStart,
                    length: $0.upperBound - $0.lowerBound)
        }
    }

    static func largeFontIndices(for page: PDFPage, bodySize: CGFloat) -> IndexSet {
        guard let attr = page.attributedString else { return IndexSet() }
        let threshold = bodySize * 1.15
        var set = IndexSet()
        attr.enumerateAttribute(.font,
                                in: NSRange(location: 0, length: attr.length),
                                options: []) { value, range, _ in
            guard let font = value as? NSFont, font.pointSize >= threshold else { return }
            set.insert(integersIn: range.location..<(range.location + range.length))
        }
        return set
    }

    // MARK: - Line classification

    static func shouldSkipLine(_ line: String) -> Bool {
        if line.range(of: #"^\s*(p\.|page|seite|s\.)?\s*\d{1,4}\s*$"#,
                      options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return isCaption(line)
    }

    static func isCaption(_ line: String) -> Bool {
        // Figure/table number can contain hyphens or en-dashes ("1-13", "1–13a").
        // After the full number, require an unambiguous caption separator:
        // a colon (French puts a space before it), a spaced dash, or
        // whitespace + capital letter (description).
        // A bare "." after the number is NOT a caption separator, because inline
        // references like "Fig. 1–13a." end that way.
        let captionPattern = #"^(\#(captionLabels)|Listing|LISTING|Equation|Eq\.|EQUATION|Gleichung|Gl\.)\s+\d+([-–.]\d+)*[a-z]?(\s*:|\s+[—–-]\s+|\s+\p{Lu})"#
        return line.range(of: captionPattern, options: .regularExpression) != nil
    }

    // UTF-16 length of a heading's leading section number and the space
    // after it ("1 ", "1.1 ", "2.3.4. ", "A.1 ", "IV. "); 0 without one.
    static func headingNumberLength(_ heading: String) -> Int {
        let pattern = #"^\s*(\d+(\.\d+)*\.?|[A-Z](\.\d+)+\.?|[IVXLC]+\.)\s+(?=\S)"#
        guard let range = heading.range(of: pattern, options: .regularExpression) else { return 0 }
        return heading[range].utf16.count
    }

    // 1 for a chapter ("2 …", "IV. …"), 2+ for sections ("2.1 …", "A.1 …"),
    // 0 when the heading has no number.
    static func headingLevel(_ heading: String) -> Int {
        let length = headingNumberLength(heading)
        guard length > 0 else { return 0 }
        let number = (heading as NSString).substring(to: length)
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        return number.split(separator: ".").count
    }

    static func detectHeading(_ line: String) -> Bool {
        if line.isEmpty { return false }
        if line.count >= 3 && line == line.uppercased() && line.contains(where: { $0.isLetter }) { return true }
        if line.range(of: #"^\d+(\.\d+)*\s+[A-Z]"#, options: .regularExpression) != nil && line.count < 100 { return true }
        return false
    }

    // MARK: - Sentence / phrase splitting

    static func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            current.append(chars[i])
            if chars[i] == "." || chars[i] == "!" || chars[i] == "?" {
                let prevDigit = i > 0 && chars[i-1].isNumber
                let nextDigit = i + 1 < chars.count && chars[i+1].isNumber
                let ends = chars[i] == "." ? periodEndsSentence(chars, at: i) : !(prevDigit && nextDigit)
                if ends {
                    let t = current.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { sentences.append(t) }
                    current = ""
                }
            }
            i += 1
        }
        let t = current.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { sentences.append(t) }
        return sentences
    }

    // Splits a chunk into the pieces spoken one at a time. With
    // `atCommas` false (Kokoro, which phrases commas itself) only sentence
    // ends and semicolons split. Pieces under four words that do not end a
    // sentence ("However,") join the next one: spoken alone, they leave a
    // gap while the next piece is prepared.
    static func splitPhrases(_ text: String, atCommas: Bool = true) -> [(phrase: String, offset: Int, length: Int)] {
        joiningShortPhrases(rawPhrases(text, atCommas: atCommas), in: text)
    }

    private static func joiningShortPhrases(_ phrases: [(phrase: String, offset: Int, length: Int)],
                                            in text: String) -> [(phrase: String, offset: Int, length: Int)] {
        let ns = text as NSString
        var result: [(phrase: String, offset: Int, length: Int)] = []
        var pendingStart: Int?
        for (i, phrase) in phrases.enumerated() {
            let start = pendingStart ?? phrase.offset
            let isLast = i == phrases.count - 1
            let words = ns.substring(with: NSRange(location: start, length: phrase.offset + phrase.length - start))
                .split(whereSeparator: \.isWhitespace).count
            if !isLast && words < 4 && !endsWithSentenceTerminator(phrase.phrase) {
                pendingStart = start
                continue
            }
            let range = NSRange(location: start, length: phrase.offset + phrase.length - start)
            result.append((ns.substring(with: range), range.location, range.length))
            pendingStart = nil
        }
        return result
    }

    private static func rawPhrases(_ text: String, atCommas: Bool) -> [(phrase: String, offset: Int, length: Int)] {
        let ns = text as NSString
        let chars = Array(text)
        let strongBreak: Set<Character> = atCommas ? [".", "!", "?", ",", ";", ":"] : [".", "!", "?", ";"]
        let dashBreak: Set<Character> = atCommas ? ["—", "–"] : []

        var result: [(String, Int, Int)] = []
        var phraseStartUTF16 = 0
        var curUTF16 = 0
        var i = 0

        func emit(endUTF16: Int) {
            guard endUTF16 > phraseStartUTF16 else { return }
            let raw = ns.substring(with: NSRange(location: phraseStartUTF16,
                                                 length: endUTF16 - phraseStartUTF16))
            let rawNS = raw as NSString
            let leadingWS = leadingWhitespaceUTF16Length(rawNS)
            let trailingWS = trailingWhitespaceUTF16Length(rawNS)
            let trimmedLen = rawNS.length - leadingWS - trailingWS
            guard trimmedLen > 0 else { return }
            let trimmed = rawNS.substring(with: NSRange(location: leadingWS, length: trimmedLen))
            result.append((trimmed, phraseStartUTF16 + leadingWS, trimmedLen))
        }

        while i < chars.count {
            let c = chars[i]
            let cLen = c.utf16.count
            var shouldBreak = false

            if strongBreak.contains(c) {
                let prevDigit = i > 0 && chars[i-1].isNumber
                let nextDigit = i + 1 < chars.count && chars[i+1].isNumber
                // Not inside a number ("1,000"); a full stop only at a sentence end.
                shouldBreak = c == "." ? periodEndsSentence(chars, at: i) : !(prevDigit && nextDigit)
            } else if dashBreak.contains(c) {
                let prevSpace = i > 0 && chars[i-1].isWhitespace
                let nextSpace = i + 1 < chars.count && chars[i+1].isWhitespace
                if prevSpace && nextSpace { shouldBreak = true }
            }

            if shouldBreak {
                let end = curUTF16 + cLen
                emit(endUTF16: end)
                phraseStartUTF16 = end
            }
            curUTF16 += cLen
            i += 1
        }
        emit(endUTF16: ns.length)
        return result
    }

    // Whether the full stop at `i` ends a sentence: not inside a number
    // (3.14), not after a known abbreviation (Fig.), not in a compound one
    // ("wt.%", "p. ex.") and not in a dotted abbreviation of single letters
    // ("i.e.", "e.g.", "z. B.", "U.S.").
    static func periodEndsSentence(_ chars: [Character], at i: Int) -> Bool {
        let prevDigit = i > 0 && chars[i - 1].isNumber
        let nextDigit = i + 1 < chars.count && chars[i + 1].isNumber
        if prevDigit && nextDigit { return false }
        var start = i
        while start > 0 && chars[start - 1].isLetter { start -= 1 }
        let word = String(chars[start..<i])
        if isKnownAbbreviation(word) || isInCompoundAbbreviation(chars, at: i) { return false }
        // An ordinal before "Jh." or "Aufl." ("im 19. Jh.", "3. Aufl.").
        if word.isEmpty && prevDigit {
            let next = String(chars[(i + 1)...].drop(while: { $0.isWhitespace }).prefix(5))
            if next.hasPrefix("Jh.") || next.hasPrefix("Aufl.") { return false }
        }
        // Italian "ecc." often ends a sentence; a capital letter tells.
        if word == "ecc", let next = chars[(i + 1)...].first(where: { !$0.isWhitespace }),
           !next.isUppercase { return false }
        // Spanish "Ec. 3" is an equation, but a modulus "Ec" (or the "EC")
        // may end a sentence: what follows decides.
        if word == "Ec", let next = chars[(i + 1)...].first(where: { !$0.isWhitespace }),
           next.isNumber || next.isLowercase || next == "(" || next == "[" { return false }
        guard word.count == 1 else { return true }
        // A single letter: part of a dotted abbreviation when another
        // dotted letter precedes or follows it (one space allowed).
        var before = start - 1
        if before >= 0 && chars[before] == " " { before -= 1 }
        if before >= 1 && chars[before] == "." && chars[before - 1].isLetter { return false }
        var after = i + 1
        if after < chars.count && chars[after] == " " { after += 1 }
        if after + 1 < chars.count && chars[after].isLetter && chars[after + 1] == "." { return false }
        return true
    }

    // Whether the full stop at `i` belongs to a built-in abbreviation such as
    // "wt.%", "p. ex." or "ad es.". The whole abbreviation has to be there:
    // "at", "ex" and "es" alone are ordinary words that may end a sentence.
    // A line may break inside it.
    private static func isInCompoundAbbreviation(_ chars: [Character], at i: Int) -> Bool {
        Pronunciation.compoundAbbreviations.contains { abbreviation in
            abbreviation.indices.contains { k in
                let start = i - k
                let end = start + abbreviation.count
                guard abbreviation[k] == ".", start >= 0, end <= chars.count,
                      start == 0 || !chars[start - 1].isLetter else { return false }
                return zip(chars[start..<end], abbreviation).allSatisfy { char, expected in
                    expected == " " ? char.isWhitespace : char.lowercased() == String(expected)
                }
            }
        }
    }

    static func isKnownAbbreviation(_ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        let lower = word.lowercased()
        let list: Set<String> = [
            "mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "etc", "cf", "al",
            "fig", "figs", "eq", "eqs", "no", "vol", "chap", "ch", "sec", "tab", "approx", "resp", "incl",
            "bzw", "ca", "ggf", "geb", "ggü", "inkl", "max", "min", "vgl", "bspw", "nr",
            "usw", "ua", "uzw", "evtl", "zb", "dh", "sog", "abb", "gl", "kap",
            "env", "cfr", "aprox", "cap", "éq",
        ]
        // Only in this spelling: ABS, PP, STD, BD and HRSG are ordinary
        // acronyms that may end a sentence.
        let exact: Set<String> = [
            "Mio", "Mrd", "Tsd", "Jh", "bzgl", "Bzgl", "insb", "Insb", "allg", "zzgl", "Std", "Sek",
            "Hrsg", "Aufl", "Bd", "Bsp", "Abs", "Ziff",
            "pp", "viz", "pag", "pág", "págs", "núm", "séc",
        ]
        return list.contains(lower) || exact.contains(word)
    }

    // Build speech segments for a phrase, splitting at italic boundaries.
    // `phraseOffsetInChunk` and `phraseLength` are UTF-16 offsets into `chunkText`.
    static func segments(chunkText: String,
                         phraseOffsetInChunk: Int,
                         phraseLength: Int,
                         italicRanges: [NSRange],
                         dropCapLength: Int = 0,
                         omittedRanges: [NSRange] = []) -> [SpeechSegment] {
        guard phraseLength > 0 else { return [] }
        let ns = chunkText as NSString

        var italic = [Bool](repeating: false, count: phraseLength)
        for r in italicRanges {
            let s = max(r.location - phraseOffsetInChunk, 0)
            let e = min(r.location + r.length - phraseOffsetInChunk, phraseLength)
            if s < e { for i in s..<e { italic[i] = true } }
        }

        // A drop cap takes the style of its word, so they stay one segment.
        let dropCap = phraseOffsetInChunk == 0 ? min(dropCapLength, phraseLength) : 0
        if dropCap > 0 {
            var wordStart = dropCap
            while wordStart < phraseLength && isWhitespace(ns.character(at: wordStart)) { wordStart += 1 }
            if wordStart < phraseLength { for i in 0..<dropCap { italic[i] = italic[wordStart] } }
        }

        // Quotation marks: a segment starts at an opening one and ends after
        // a closing one, so the engine can pause around the quotation.
        var opensQuote = [Bool](repeating: false, count: phraseLength)
        var closesQuote = [Bool](repeating: false, count: phraseLength)
        for k in 0..<phraseLength {
            let index = phraseOffsetInChunk + k
            guard quotationMarks.contains(ns.character(at: index)) else { continue }
            let before: unichar? = index > 0 ? ns.character(at: index - 1) : nil
            let after: unichar? = index + 1 < ns.length ? ns.character(at: index + 1) : nil
            if opensQuotation(after: before) {
                opensQuote[k] = true
            } else if closesQuotation(before: after) {
                closesQuote[k] = true
            }
        }

        // Brackets: text inside ( ) or [ ] is an aside. The depth is counted
        // from the start of the chunk, as a phrase may begin inside brackets.
        var aside = [Bool](repeating: false, count: phraseLength)
        var opensAside = [Bool](repeating: false, count: phraseLength)
        var closesAside = [Bool](repeating: false, count: phraseLength)
        var depth = 0
        for index in 0..<(phraseOffsetInChunk + phraseLength) {
            let unit = ns.character(at: index)
            let isOpen = unit == 0x28 || unit == 0x5B
            let isClose = unit == 0x29 || unit == 0x5D
            if isOpen { depth += 1 }
            let k = index - phraseOffsetInChunk
            if k >= 0 {
                if depth > 0 { aside[k] = true }
                if isOpen && depth == 1 { opensAside[k] = true }
                if isClose && depth == 1 { closesAside[k] = true }
            }
            if isClose && depth > 0 { depth -= 1 }
        }

        var result: [SpeechSegment] = []
        var i = 0
        while i < phraseLength {
            let kind = italic[i]
            let isAside = aside[i]
            var j = i + 1
            while j < phraseLength && italic[j] == kind && aside[j] == isAside
                && !opensQuote[j] && !closesQuote[j - 1] && !opensAside[j] && !closesAside[j - 1] { j += 1 }
            var segText = ns.substring(with: NSRange(location: phraseOffsetInChunk + i, length: j - i))
            if !omittedRanges.isEmpty { segText = removing(omittedRanges, from: segText, at: phraseOffsetInChunk + i) }
            if i == 0 && dropCap > 0 { segText = joiningDropCap(segText, length: dropCap) }
            let cleaned = cleanForSpeech(segText)
            if !cleaned.isEmpty {
                result.append(SpeechSegment(text: cleaned, isItalic: kind, isAside: isAside,
                                            pauseBefore: opensQuote[i] || opensAside[i],
                                            pauseAfter: closesQuote[j - 1] || closesAside[j - 1]))
            }
            i = j
        }
        // Trim outer whitespace-only boundaries by stripping leading/trailing
        // from first/last segment so utterances don't start with bare spaces.
        if !result.isEmpty {
            result[0].text = result[0].text.drop(while: { $0.isWhitespace }).description
            let lastIndex = result.count - 1
            result[lastIndex].text = String(result[lastIndex].text.reversed().drop(while: { $0.isWhitespace }).reversed())
            result = result.filter { !$0.text.isEmpty }
        }
        return result
    }

    // The segment's text without the omitted ranges (chunk-relative;
    // `start` is the segment's offset in the chunk).
    private static func removing(_ omitted: [NSRange], from text: String, at start: Int) -> String {
        let ns = NSMutableString(string: text)
        for range in omitted.sorted(by: { $0.location > $1.location }) {
            let lower = max(range.location - start, 0)
            let upper = min(range.location + range.length - start, ns.length)
            if upper > lower { ns.deleteCharacters(in: NSRange(location: lower, length: upper - lower)) }
        }
        return ns as String
    }

    // "S\nteel" → "Steel": the line break after a drop cap is not a word boundary.
    private static func joiningDropCap(_ text: String, length: Int) -> String {
        let ns = text as NSString
        guard ns.length > length else { return text }
        let rest = ns.substring(from: length).drop(while: { $0.isWhitespace })
        return ns.substring(to: length) + String(rest)
    }

    private static func isWhitespace(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D || unit == 0xA0
    }

    // Double quotation marks of any style: " “ ” „ ‟ « ».
    private static let quotationMarks: Set<unichar> = [0x22, 0x201C, 0x201D, 0x201E, 0x201F, 0xAB, 0xBB]

    // Whether a quotation mark is opening or closing depends on its
    // neighbours, not its shape (German „…“ closes with “).
    private static func opensQuotation(after unit: unichar?) -> Bool {
        guard let unit else { return true }
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return Character(scalar).isWhitespace || "([{–—/".unicodeScalars.contains(scalar)
    }

    private static func closesQuotation(before unit: unichar?) -> Bool {
        guard let unit else { return true }
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return Character(scalar).isWhitespace || ".,;:!?)]}–—".unicodeScalars.contains(scalar)
    }

    // Collapse whitespace and strip zero-width chars, but preserve leading and
    // trailing single spaces so segments can be concatenated without losing
    // word boundaries between italic and non-italic runs. Words hyphenated at
    // a line break are rejoined ("finan-\ncial").
    static func cleanForSpeech(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=\p{L})[-\u00AD][ \t]*\r?\n[ \t]*(?=\p{Ll})"#, with: "",
                                  options: .regularExpression)
            .replacingOccurrences(of: "\u{00AD}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    // Leaves out citations: numeric "[12]", "[3, 5–7]" and author–year
    // "(Smith, 2020)", "(see Müller et al. 2019, p. 4)". Parentheses without
    // a year or starting in lower case ("(founded in 1990)") stay.
    static func removingCitations(_ text: String) -> String {
        let numeric = #"\s?\[\d+(?:\s*[,;–-]\s*\d+)*\]"#
        let authorYear = #"\s?\((?:(?:see|cf\.|vgl\.|siehe|e\.g\.)\s+)?\p{Lu}[^()]{0,80}?\b(?:1[5-9]|20)\d{2}[a-z]?\b[^()]{0,40}\)"#
        return text
            .replacingOccurrences(of: numeric, with: "", options: .regularExpression)
            .replacingOccurrences(of: authorYear, with: "", options: .regularExpression)
    }

    static func normalizeForSpeech(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00AD}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // A word split by a hyphen across the break between two chunks.
    static func isHyphenatedBreak(_ before: String, _ after: String) -> Bool {
        let head = before.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = after.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = head.last, last == "-" || last == "\u{00AD}",
              head.dropLast().last?.isLetter == true,
              tail.first?.isLowercase == true else { return false }
        return true
    }

    // Speech for a phrase that runs on into the next chunk: one utterance
    // where the styles match, with a space or, for a hyphenated word, none.
    static func joinAcrossBreak(_ first: [SpeechSegment], _ second: [SpeechSegment],
                                hyphenated: Bool) -> [SpeechSegment] {
        guard let last = first.last, let head = second.first else { return first + second }
        var lastText = last.text
        if hyphenated && (lastText.hasSuffix("-") || lastText.hasSuffix("\u{00AD}")) {
            lastText.removeLast()
        }
        let separator = hyphenated ? "" : " "
        var result = Array(first.dropLast())
        if last.isItalic == head.isItalic && last.isAside == head.isAside && !last.pauseAfter && !head.pauseBefore {
            var merged = last
            merged.text = lastText + separator + head.text
            merged.pauseAfter = head.pauseAfter
            result.append(merged)
        } else {
            var trimmed = last
            trimmed.text = lastText + separator
            result.append(trimmed)
            result.append(head)
        }
        return result + second.dropFirst()
    }

    static func endsWithSentenceTerminator(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let last = t.last else { return false }
        return last == "." || last == "!" || last == "?"
    }

    // MARK: - Header normalization / whitespace helpers

    static func normalizeForHeaderMatch(_ s: String) -> String {
        let collapsed = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let noTrailingNum = collapsed.replacingOccurrences(
            of: #"[\s·•|‧–—-]*\d{1,4}\s*$"#, with: "", options: .regularExpression
        )
        let noLeadingNum = noTrailingNum.replacingOccurrences(
            of: #"^\s*\d{1,4}[\s·•|‧–—-]+"#, with: "", options: .regularExpression
        )
        return noLeadingNum.trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func leadingWhitespaceUTF16Length(_ s: NSString) -> Int {
        var i = 0
        while i < s.length {
            let c = s.character(at: i)
            guard let scalar = Unicode.Scalar(c),
                  Character(scalar).isWhitespace else { break }
            i += 1
        }
        return i
    }

    static func trailingWhitespaceUTF16Length(_ s: NSString) -> Int {
        var i = s.length
        while i > 0 {
            let c = s.character(at: i - 1)
            guard let scalar = Unicode.Scalar(c),
                  Character(scalar).isWhitespace else { break }
            i -= 1
        }
        return s.length - i
    }
}
