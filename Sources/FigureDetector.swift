import CoreGraphics
import Foundation
import PDFKit

// A page area that is shown in the figure panel instead of being read aloud:
// a picture or drawing, a table, or a display formula.
struct PageFigure: Identifiable {
    enum Kind { case figure, table, formula }

    var id: Int
    let pageIndex: Int
    // PDF user space of the page (origin bottom left), padded for display.
    var rect: CGRect
    let kind: Kind
    // Paragraph during which the figure is shown (see TextChunk.paragraphID).
    var paragraphID: Int = 0
    // Caption label ("figure 4", "table 2"), so the text can refer to it.
    var label: String?
}

// A line of page text with its position, as seen by figure detection.
struct PageLine {
    let range: NSRange   // trimmed line, UTF-16 range in page.string
    let text: String
    let rect: CGRect     // .null when PDFKit reports no character bounds
    // Text of a figure, table or formula: skipped when reading.
    var isFigureText = false
    var isFormula = false
}

// Finds figures, tables and display formulas on a page. Graphics come from
// the page's content stream (images and painted paths, clustered into
// regions); text lines decide what a region is, e.g. a shaded box full of
// prose is not a figure and stays readable.
enum FigureDetector {

    struct GraphicRegion {
        var rect: CGRect
        var imageCount: Int
        var hLines: Int   // hairline rules, typical of tables
        var vLines: Int
    }

    // MARK: - Graphic regions

    // Regions per page. Graphics that recur at the same spot on three or more
    // pages (logos, header rules) are dropped.
    static func graphicRegions(in doc: PDFDocument) -> [[GraphicRegion]] {
        var perPage: [[GraphicRegion]] = []
        var counts: [String: Int] = [:]
        for i in 0..<doc.pageCount {
            let regions = doc.page(at: i).map { graphicRegions(on: $0) } ?? []
            perPage.append(regions)
            for sig in Set(regions.map(signature)) { counts[sig, default: 0] += 1 }
        }
        guard doc.pageCount >= 3 else { return perPage }
        return perPage.map { regions in regions.filter { counts[signature($0), default: 0] < 3 } }
    }

    private static func signature(_ region: GraphicRegion) -> String {
        let r = region.rect
        return "\(Int(r.minX / 4))-\(Int(r.minY / 4))-\(Int(r.width / 4))-\(Int(r.height / 4))"
    }

    static func graphicRegions(on page: PDFPage) -> [GraphicRegion] {
        guard let cgPage = page.pageRef else { return [] }
        let pageRect = page.bounds(for: .mediaBox)
        guard pageRect.width > 0, pageRect.height > 0 else { return [] }
        let pageArea = pageRect.width * pageRect.height
        let gap: CGFloat = 4

        var regions: [GraphicRegion] = []
        for item in PageGraphicsScanner.scan(cgPage) {
            // Give hairlines some thickness so touching rules intersect.
            let rect = item.rect.insetBy(dx: -0.5, dy: -0.5).intersection(pageRect)
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { continue }
            // Page backgrounds, full-page scans and page frames are not figures;
            // tiny pictures are bullets or icons.
            if rect.width * rect.height > pageArea * 0.6 { continue }
            if !item.isImage && (rect.width > pageRect.width * 0.85 || rect.height > pageRect.height * 0.85) { continue }
            if item.isImage && (rect.width < 16 || rect.height < 16) { continue }

            var region = GraphicRegion(
                rect: rect,
                imageCount: item.isImage ? 1 : 0,
                hLines: !item.isImage && rect.height <= 3 && rect.width >= 8 ? 1 : 0,
                vLines: !item.isImage && rect.width <= 3 && rect.height >= 6 ? 1 : 0
            )
            // Absorb every region this one touches, repeating while it grows.
            while let k = regions.firstIndex(where: { $0.rect.insetBy(dx: -gap, dy: -gap).intersects(region.rect) }) {
                let other = regions.remove(at: k)
                region.rect = region.rect.union(other.rect)
                region.imageCount += other.imageCount
                region.hLines += other.hLines
                region.vLines += other.vLines
            }
            regions.append(region)
        }
        return regions.filter {
            $0.rect.width >= 24 && $0.rect.height >= 24 && $0.rect.width * $0.rect.height <= pageArea * 0.6
        }
    }

    // MARK: - Classification

    // Decides which regions are figures, marks their text and any display
    // formulas in `lines`, and returns the page's figures (ids and paragraph
    // ids are assigned by the caller).
    static func figures(on page: PDFPage, pageIndex: Int, regions: [GraphicRegion],
                        lines: inout [PageLine], mathFontIndices: IndexSet) -> [PageFigure] {
        var result: [PageFigure] = []

        // Graphic regions.
        var lineRegion = [Int?](repeating: nil, count: lines.count)
        if !regions.isEmpty {
            let rects = regions.map(\.rect)
            for i in lines.indices {
                lineRegion[i] = dominantRegion(page: page, range: lines[i].range, regions: rects)
            }
        }
        for (r, region) in regions.enumerated() {
            let inside = lines.indices.filter { lineRegion[$0] == r }.map { lines[$0] }
            let prose = isProse(inside, in: region.rect)
            let kind: PageFigure.Kind
            let mute: Bool
            if region.hLines >= 3 && region.vLines >= 2 {
                kind = .table; mute = true
            } else if region.imageCount > 0 {
                kind = .figure; mute = !prose
            } else {
                // Vector drawing: small boxes and bands behind a line or two
                // (shaded headings) are text decoration, boxes of prose are
                // callouts; all stay readable and are not shown.
                let textHeight = inside.reduce(CGFloat(0)) { $0 + ($1.rect.isNull ? 0 : $1.rect.height) }
                let isTextBand = !inside.isEmpty && inside.count <= 3 && region.rect.height <= textHeight * 3
                guard region.rect.width >= 48, region.rect.height >= 36, !prose, !isTextBand else { continue }
                kind = .figure; mute = true
            }
            var rect = region.rect
            if mute {
                for i in lines.indices where lineRegion[i] == r { lines[i].isFigureText = true }
                // Short labels just outside the drawing (axis titles, legends).
                for i in lines.indices where lineRegion[i] == nil && !lines[i].isFigureText && isLabel(lines[i]) {
                    if rect.insetBy(dx: -14, dy: -14).intersects(lines[i].rect) {
                        lines[i].isFigureText = true
                        rect = rect.union(lines[i].rect)
                    }
                }
            }
            result.append(PageFigure(id: 0, pageIndex: pageIndex, rect: rect, kind: kind))
        }

        result = captionedFigures(on: page, pageIndex: pageIndex, lines: &lines, graphicFigures: result)

        // Captions next to a picture, drawing or table are shown with it.
        for f in result.indices {
            let fig = result[f].rect
            for line in lines where !line.rect.isNull && TextExtractor.isCaption(line.text) {
                let overlapsX = line.rect.maxX > fig.minX && line.rect.minX < fig.maxX
                let below = fig.minY - line.rect.maxY
                let above = line.rect.minY - fig.maxY
                if overlapsX && ((below >= 0 && below <= 24) || (above >= 0 && above <= 24)) {
                    result[f].rect = result[f].rect.union(line.rect)
                    if result[f].label == nil { result[f].label = TextExtractor.captionLabel(line.text) }
                }
            }
        }

        result += formulas(on: page, pageIndex: pageIndex, lines: &lines, mathFontIndices: mathFontIndices)

        let pageRect = page.bounds(for: .mediaBox)
        return result.map {
            var f = $0
            f.rect = f.rect.insetBy(dx: -4, dy: -4).intersection(pageRect)
            return f
        }
    }

    // A captioned figure fills the band between its caption and the nearest
    // running text on the figure's side (above for figures, below for
    // tables), however it is drawn. This catches labels of drawings the
    // graphics scan misses. Graphic figures in the band merge into it.
    private static func captionedFigures(on page: PDFPage, pageIndex: Int, lines: inout [PageLine],
                                         graphicFigures: [PageFigure]) -> [PageFigure] {
        var figures = graphicFigures
        let measured = lines.filter { !$0.rect.isNull }
        guard let columnMinX = measured.map(\.rect.minX).min(),
              let columnMaxX = measured.map(\.rect.maxX).max() else { return figures }
        let widths = measured.filter { $0.range.length >= 30 }.map(\.rect.width).sorted()
        let fullWidth = widths.isEmpty ? 0 : widths[min(widths.count - 1, widths.count * 9 / 10)]
        let pageRect = page.bounds(for: .cropBox)

        for c in lines.indices where !lines[c].rect.isNull && TextExtractor.isCaption(lines[c].text) {
            // Caption lines that wrap belong to the caption.
            var captionRect = lines[c].rect
            var captionLines: Set<Int> = [c]
            var last = c
            while last + 1 < lines.count, captionLines.count < 4,
                  !TextExtractor.endsWithSentenceTerminator(lines[last].text) {
                let next = lines[last + 1].rect
                guard !next.isNull, captionRect.minY - next.maxY <= max(next.height, 1) * 1.5,
                      next.maxY <= captionRect.maxY else { break }
                last += 1
                captionLines.insert(last)
                captionRect = captionRect.union(next)
            }

            func isRunningText(_ line: PageLine) -> Bool {
                if fullWidth > 0 && line.range.length >= 30 && line.rect.width >= fullWidth * 0.6 { return true }
                if line.range.length >= 15, let end = line.text.last, ".!?:".contains(end) { return true }
                return TextExtractor.detectHeading(line.text) || TextExtractor.isCaption(line.text)
            }
            let others = lines.indices.filter {
                !captionLines.contains($0) && !lines[$0].rect.isNull && !lines[$0].isFigureText
            }
            let above = others.filter { lines[$0].rect.minY >= captionRect.maxY - 1 }
            let below = others.filter { lines[$0].rect.maxY <= captionRect.minY + 1 }
            let topLimit = above.filter { isRunningText(lines[$0]) }.map { lines[$0].rect.minY }.min()
                ?? pageRect.maxY
            let bottomLimit = below.filter { isRunningText(lines[$0]) }.map { lines[$0].rect.maxY }.max()
                ?? pageRect.minY

            let minGap = max(lines[c].rect.height, 1) * 3
            let gapAbove = topLimit - captionRect.maxY
            let gapBelow = captionRect.minY - bottomLimit
            let isTable = lines[c].text.lowercased().hasPrefix("tab")
            let figureAbove: Bool
            if isTable {
                if gapBelow >= minGap { figureAbove = false } else if gapAbove >= minGap { figureAbove = true } else { continue }
            } else {
                if gapAbove >= minGap { figureAbove = true } else if gapBelow >= minGap { figureAbove = false } else { continue }
            }
            let maxHeight = pageRect.height * 0.6
            let band = figureAbove
                ? CGRect(x: columnMinX, y: captionRect.minY, width: columnMaxX - columnMinX,
                         height: min(topLimit - 2, captionRect.maxY + maxHeight) - captionRect.minY)
                : CGRect(x: columnMinX, y: max(bottomLimit + 2, captionRect.minY - maxHeight),
                         width: columnMaxX - columnMinX,
                         height: captionRect.maxY - max(bottomLimit + 2, captionRect.minY - maxHeight))

            for i in lines.indices where !lines[i].isFigureText && !lines[i].rect.isNull {
                let mid = CGPoint(x: lines[i].rect.midX, y: lines[i].rect.midY)
                if captionLines.contains(i)
                    || (band.contains(mid) && !TextExtractor.detectHeading(lines[i].text)) {
                    lines[i].isFigureText = true
                }
            }

            var rect = band
            var kind: PageFigure.Kind = isTable ? .table : .figure
            figures.removeAll { f in
                guard f.kind != .formula, f.rect.intersects(band) else { return false }
                rect = rect.union(f.rect)
                if f.kind == .table { kind = .table }
                return true
            }
            figures.append(PageFigure(id: 0, pageIndex: pageIndex, rect: rect, kind: kind,
                                      label: TextExtractor.captionLabel(lines[c].text)))
        }
        return figures
    }

    // Region holding most of the line's characters, if any.
    private static func dominantRegion(page: PDFPage, range: NSRange, regions: [CGRect]) -> Int? {
        let samples = min(range.length, 24)
        guard samples > 0 else { return nil }
        var hits = [Int](repeating: 0, count: regions.count)
        var counted = 0
        for s in 0..<samples {
            let index = range.location + s * range.length / samples
            let bounds = TextExtractor.textBounds(page: page, range: NSRange(location: index, length: 1))
            guard !bounds.isNull else { continue }
            counted += 1
            let mid = CGPoint(x: bounds.midX, y: bounds.midY)
            if let k = regions.firstIndex(where: { $0.insetBy(dx: -2, dy: -2).contains(mid) }) {
                hits[k] += 1
            }
        }
        guard counted > 0,
              let best = hits.indices.max(by: { hits[$0] < hits[$1] }),
              hits[best] * 2 > counted else { return nil }
        return best
    }

    // Running text: mostly long lines that span the region.
    private static func isProse(_ lines: [PageLine], in rect: CGRect) -> Bool {
        let total = lines.reduce(0) { $0 + $1.range.length }
        guard total > 0 else { return false }
        let prose = lines.filter {
            $0.range.length >= 30 && !$0.rect.isNull && $0.rect.width >= rect.width * 0.55
        }
        let proseChars = prose.reduce(0) { $0 + $1.range.length }
        return (prose.count >= 2 && proseChars * 2 >= total)
            || (prose.count == 1 && proseChars * 10 >= total * 7)
    }

    private static func isLabel(_ line: PageLine) -> Bool {
        guard !line.rect.isNull, line.range.length <= 30, let last = line.text.last else { return false }
        return !".!?:;,".contains(last) && !TextExtractor.detectHeading(line.text)
    }

    // MARK: - Formulas

    // Display formulas: lines set mostly in math fonts or math symbols, plus
    // adjacent short lines without letters (numerators, equation numbers).
    private static func formulas(on page: PDFPage, pageIndex: Int, lines: inout [PageLine],
                                 mathFontIndices: IndexSet) -> [PageFigure] {
        var flags = [Bool](repeating: false, count: lines.count)
        var letterless = [Bool](repeating: false, count: lines.count)
        for i in lines.indices where !lines[i].isFigureText {
            let (math, letters) = mathScore(lines[i], mathFontIndices: mathFontIndices)
            flags[i] = letters > 0 && math * 2 >= letters
            letterless[i] = letters == 0 && lines[i].range.length <= 15
        }
        guard flags.contains(true) else { return [] }

        func close(_ a: Int, _ b: Int) -> Bool {
            let ra = lines[a].rect, rb = lines[b].rect
            guard !ra.isNull, !rb.isNull else { return false }
            let lineHeight = max(ra.height, rb.height, 1)
            let distance = max(ra.minY - rb.maxY, rb.minY - ra.maxY, 0)
            return distance <= lineHeight * 2
        }
        for i in lines.indices.dropFirst() where letterless[i] && flags[i - 1] && close(i - 1, i) {
            flags[i] = true
        }
        for i in lines.indices.dropLast().reversed() where letterless[i] && flags[i + 1] && close(i, i + 1) {
            flags[i] = true
        }

        var result: [PageFigure] = []
        var group: CGRect = .null
        var previous: Int?
        for i in lines.indices where flags[i] {
            lines[i].isFigureText = true
            lines[i].isFormula = true
            if let p = previous, p == i - 1, close(p, i) {
                group = group.union(lines[i].rect)
            } else {
                if !group.isNull { result.append(PageFigure(id: 0, pageIndex: pageIndex, rect: group, kind: .formula)) }
                group = lines[i].rect
            }
            previous = i
        }
        if !group.isNull { result.append(PageFigure(id: 0, pageIndex: pageIndex, rect: group, kind: .formula)) }
        return result
    }

    private static func mathScore(_ line: PageLine, mathFontIndices: IndexSet) -> (math: Int, letters: Int) {
        var math = 0
        var letters = 0
        var offset = line.range.location
        for scalar in line.text.unicodeScalars {
            let symbol = isMathSymbol(scalar)
            if symbol || scalar.properties.isAlphabetic {
                letters += 1
                if symbol || mathFontIndices.contains(offset) { math += 1 }
            }
            offset += scalar.utf16.count
        }
        return (math, letters)
    }

    private static func isMathSymbol(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00B1, 0x00D7, 0x00F7,   // ± × ÷
             0x2200...0x22FF,          // mathematical operators
             0x2308...0x230B,          // ceiling, floor
             0x27C0...0x27EF,          // miscellaneous mathematical symbols A
             0x2980...0x2AFF,          // miscellaneous mathematical symbols B, supplemental operators
             0x1D400...0x1D7FF:        // mathematical alphanumeric symbols
            return true
        default:
            return false
        }
    }
}

// Walks a page's content stream and records the bounding box of everything
// painted: images and filled or stroked paths, including those inside form
// XObjects. Text is ignored; PDFKit provides it with positions.
final class PageGraphicsScanner {
    struct Item {
        let rect: CGRect   // PDF user space
        let isImage: Bool
    }

    private let table: CGPDFOperatorTableRef
    private var items: [Item] = []
    private var ctm = CGAffineTransform.identity
    private var ctmStack: [CGAffineTransform] = []
    private var pathMinX = CGFloat.infinity
    private var pathMinY = CGFloat.infinity
    private var pathMaxX = -CGFloat.infinity
    private var pathMaxY = -CGFloat.infinity
    private var formDepth = 0
    private static let maxItems = 20_000

    private init(table: CGPDFOperatorTableRef) {
        self.table = table
    }

    static func scan(_ page: CGPDFPage) -> [Item] {
        guard let table = makeOperatorTable() else { return [] }
        defer { CGPDFOperatorTableRelease(table) }
        let scanner = PageGraphicsScanner(table: table)
        let stream = CGPDFContentStreamCreateWithPage(page)
        defer { CGPDFContentStreamRelease(stream) }
        scanner.run(stream)
        return scanner.items
    }

    private func run(_ stream: CGPDFContentStreamRef) {
        let info = Unmanaged.passUnretained(self).toOpaque()
        let scanner = CGPDFScannerCreate(stream, table, info)
        _ = CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
    }

    // MARK: State

    private func saveState() { ctmStack.append(ctm) }

    private func restoreState() {
        if let last = ctmStack.popLast() { ctm = last }
    }

    private func concat(_ m: CGAffineTransform) { ctm = m.concatenating(ctm) }

    private func addPoint(_ x: CGFloat, _ y: CGFloat) {
        let p = CGPoint(x: x, y: y).applying(ctm)
        pathMinX = min(pathMinX, p.x); pathMaxX = max(pathMaxX, p.x)
        pathMinY = min(pathMinY, p.y); pathMaxY = max(pathMaxY, p.y)
    }

    private func endPath(painted: Bool) {
        if painted && pathMinX <= pathMaxX && items.count < Self.maxItems {
            items.append(Item(rect: CGRect(x: pathMinX, y: pathMinY,
                                           width: pathMaxX - pathMinX, height: pathMaxY - pathMinY),
                              isImage: false))
        }
        pathMinX = .infinity; pathMinY = .infinity
        pathMaxX = -.infinity; pathMaxY = -.infinity
    }

    private func paintImage() {
        guard items.count < Self.maxItems else { return }
        items.append(Item(rect: CGRect(x: 0, y: 0, width: 1, height: 1).applying(ctm), isImage: true))
    }

    private func drawForm(_ stream: CGPDFStreamRef, dict: CGPDFDictionaryRef, parent: CGPDFContentStreamRef) {
        guard formDepth < 8 else { return }
        var matrix = CGAffineTransform.identity
        var array: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(dict, "Matrix", &array), let array, CGPDFArrayGetCount(array) == 6 {
            var v = [CGFloat](repeating: 0, count: 6)
            for i in 0..<6 {
                var n: CGPDFReal = 0
                _ = CGPDFArrayGetNumber(array, i, &n)
                v[i] = n
            }
            matrix = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
        }
        var resources: CGPDFDictionaryRef?
        if !CGPDFDictionaryGetDictionary(dict, "Resources", &resources) { resources = nil }
        // Without own resources, lookups fall back to the parent stream.
        let formStream = CGPDFContentStreamCreateWithStream(stream, resources ?? dict, parent)
        defer { CGPDFContentStreamRelease(formStream) }

        saveState()
        concat(matrix)
        endPath(painted: false)
        formDepth += 1
        run(formStream)
        formDepth -= 1
        restoreState()
    }

    // MARK: Operator callbacks

    private static func from(_ info: UnsafeMutableRawPointer?) -> PageGraphicsScanner? {
        guard let info else { return nil }
        return Unmanaged<PageGraphicsScanner>.fromOpaque(info).takeUnretainedValue()
    }

    // Pops `count` numbers; operands come off the stack last first.
    private static func popNumbers(_ scanner: CGPDFScannerRef, _ count: Int) -> [CGFloat]? {
        var values = [CGFloat](repeating: 0, count: count)
        for i in stride(from: count - 1, through: 0, by: -1) {
            var v: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &v) else { return nil }
            values[i] = v
        }
        return values
    }

    private static func makeOperatorTable() -> CGPDFOperatorTableRef? {
        guard let table = CGPDFOperatorTableCreate() else { return nil }

        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            PageGraphicsScanner.from(info)?.saveState()
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            PageGraphicsScanner.from(info)?.restoreState()
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            guard let s = PageGraphicsScanner.from(info),
                  let v = PageGraphicsScanner.popNumbers(scanner, 6) else { return }
            s.concat(CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]))
        }
        for op in ["m", "l"] {
            CGPDFOperatorTableSetCallback(table, op) { scanner, info in
                guard let s = PageGraphicsScanner.from(info),
                      let v = PageGraphicsScanner.popNumbers(scanner, 2) else { return }
                s.addPoint(v[0], v[1])
            }
        }
        CGPDFOperatorTableSetCallback(table, "c") { scanner, info in
            guard let s = PageGraphicsScanner.from(info),
                  let v = PageGraphicsScanner.popNumbers(scanner, 6) else { return }
            s.addPoint(v[0], v[1]); s.addPoint(v[2], v[3]); s.addPoint(v[4], v[5])
        }
        for op in ["v", "y"] {
            CGPDFOperatorTableSetCallback(table, op) { scanner, info in
                guard let s = PageGraphicsScanner.from(info),
                      let v = PageGraphicsScanner.popNumbers(scanner, 4) else { return }
                s.addPoint(v[0], v[1]); s.addPoint(v[2], v[3])
            }
        }
        CGPDFOperatorTableSetCallback(table, "re") { scanner, info in
            guard let s = PageGraphicsScanner.from(info),
                  let v = PageGraphicsScanner.popNumbers(scanner, 4) else { return }
            s.addPoint(v[0], v[1]); s.addPoint(v[0] + v[2], v[1])
            s.addPoint(v[0], v[1] + v[3]); s.addPoint(v[0] + v[2], v[1] + v[3])
        }
        for op in ["S", "s", "f", "F", "f*", "B", "B*", "b", "b*"] {
            CGPDFOperatorTableSetCallback(table, op) { _, info in
                PageGraphicsScanner.from(info)?.endPath(painted: true)
            }
        }
        CGPDFOperatorTableSetCallback(table, "n") { _, info in
            PageGraphicsScanner.from(info)?.endPath(painted: false)
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            guard let s = PageGraphicsScanner.from(info) else { return }
            var namePointer: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(scanner, &namePointer), let name = namePointer else { return }
            let content = CGPDFScannerGetContentStream(scanner)
            guard let object = CGPDFContentStreamGetResource(content, "XObject", name) else { return }
            var streamRef: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &streamRef), let stream = streamRef,
                  let dict = CGPDFStreamGetDictionary(stream) else { return }
            var subtypePointer: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dict, "Subtype", &subtypePointer),
                  let subtype = subtypePointer else { return }
            switch String(cString: subtype) {
            case "Image": s.paintImage()
            case "Form": s.drawForm(stream, dict: dict, parent: content)
            default: break
            }
        }
        return table
    }
}
