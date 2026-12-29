import AppKit
import Combine
import Foundation
import NaturalLanguage
import PDFKit

@MainActor
final class PDFViewModel: ObservableObject {
    @Published var pdfDocument: PDFDocument?
    @Published var chunks: [TextChunk] = []
    @Published var currentChunkIndex: Int = 0 {
        didSet {
            updateReadingHighlight()
            updateActiveFigures()
            updateNowPlaying()
            saveReadingPosition()
        }
    }
    // Figures, tables and formulas of the paragraph being read.
    @Published private(set) var activeFigures: [FigureImage] = []
    @Published private(set) var hasFigures = false
    @Published var readingHighlight: PDFSelection?
    @Published var cursorHighlight: PDFSelection?
    @Published var pendingDestination: PDFDestination?
    @Published var isPlaying: Bool = false {
        didSet {
            if oldValue != isPlaying {
                updateNowPlaying()
                readerTouchBar.update()
            }
        }
    }
    @Published var speed: Double = 1.0 {
        didSet { UserDefaults.standard.set(speed, forKey: "speed") }
    }
    // Silence between paragraphs, in seconds; quotations get a bit more.
    @Published var paragraphPause: Double = 0.4 {
        didSet { UserDefaults.standard.set(paragraphPause, forKey: "paragraphPause") }
    }
    // Leave out citations such as "[12]" or "(Smith, 2020)"; on by default.
    @Published var skipCitations: Bool = true {
        didSet { UserDefaults.standard.set(skipCitations, forKey: "skipCitations") }
    }
    // Say units and abbreviations in full ("kN", "e.g."); on by default.
    @Published var expandAbbreviations: Bool = true {
        didSet { UserDefaults.standard.set(expandAbbreviations, forKey: "expandAbbreviations") }
    }
    // The user's own spoken forms, applied in every language.
    @Published var pronunciationEntries: [PronunciationEntry] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(pronunciationEntries) {
                UserDefaults.standard.set(data, forKey: "pronunciationEntries")
            }
        }
    }
    // Compiled replacements for the current language and entries.
    private var pronunciation: (key: String, rules: [Pronunciation.Rule]) = ("", [])
    // Footnotes: read after their paragraph, or passed over.
    @Published var footnoteMode: FootnoteMode = .afterParagraph {
        didSet { UserDefaults.standard.set(footnoteMode.rawValue, forKey: "footnoteMode") }
    }
    // Stops playback after a while or at the end of the chapter.
    @Published var sleepTimer: SleepTimer = .off {
        didSet {
            if case .minutes(let minutes) = sleepTimer {
                sleepDeadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
            } else {
                sleepDeadline = nil
            }
        }
    }
    @Published private(set) var sleepDeadline: Date?
    // Read "1.1" in "1.1 Complex projects"; off by default.
    @Published var readChapterNumbers: Bool = false {
        didSet { UserDefaults.standard.set(readChapterNumbers, forKey: "readChapterNumbers") }
    }
    // Zoom so the text column fills the view width and follow the reading.
    @Published var zoomToText: Bool = false {
        didSet {
            UserDefaults.standard.set(zoomToText, forKey: "zoomToText")
            readerTouchBar.update()
        }
    }
    @Published var fileName: String = "Falario"
    @Published var debugClickInfo: String = ""
    @Published var errorMessage: String?

    @Published var detectedLanguage: String?
    @Published var manualLanguage: String? {
        didSet {
            UserDefaults.standard.set(manualLanguage, forKey: "manualLanguage")
            updateFilteredVoices()
        }
    }
    @Published var allVoices: [VoiceInfo] = []
    @Published var filteredVoices: [VoiceInfo] = []
    @Published var selectedVoiceID: String? {
        didSet {
            UserDefaults.standard.set(selectedVoiceID, forKey: "selectedVoiceID")
            macOSEngine.voiceIdentifier = selectedVoiceID
            if oldValue != selectedVoiceID { stopSample() }
        }
    }
    @Published var engineType: EngineType = .macOS {
        didSet {
            UserDefaults.standard.set(engineType.rawValue, forKey: "engineType")
            if oldValue != engineType {
                EventLog.shared.info("Engine: \(engineType.rawValue)")
                stopAllEngines()
            }
        }
    }
    @Published var recentPDFs: [RecentPDF] = []
    // Chosen Kokoro voice; a language without it falls back to its first voice.
    @Published var kokoroVoice: String = KokoroVoice.defaultCode {
        didSet {
            UserDefaults.standard.set(kokoroVoice, forKey: "kokoroVoice")
            if oldValue != kokoroVoice { stopSample() }
        }
    }

    var effectiveLanguage: String? { manualLanguage ?? detectedLanguage }

    var availableLanguages: [(code: String, name: String)] {
        let codes = Set(allVoices.map { String($0.language.prefix(2)) })
        return codes
            .compactMap { code -> (String, String)? in
                guard let name = Locale.current.localizedString(forLanguageCode: code) else { return nil }
                return (code, name)
            }
            .sorted { $0.name < $1.name }
    }

    let macOSEngine = MacOSTTSEngine()
    let kokoroModel = KokoroModel()
    lazy var kokoroEngine = KokoroTTSEngine(model: kokoroModel)
    private var playTask: Task<Void, Never>?
    // A sample of the chosen voice, played from the settings.
    @Published private(set) var isPlayingSample = false
    private var sampleTask: Task<Void, Never>?
    // Set while the voice benchmark runs: media keys must not start playback.
    var isBenchmarking = false
    // Media keys, headphones, Control Centre and Touch Bar playback controls.
    private var nowPlaying: NowPlaying?
    lazy var readerTouchBar = ReaderTouchBar(vm: self)
    // Last state shown, to skip identical updates.
    private var nowPlayingShown: String?

    // Kokoro when chosen, installed and able to speak the document's
    // language; otherwise the macOS voices.
    var usesKokoro: Bool {
        engineType == .kokoro && kokoroModel.state == .installed
            && KokoroTTSEngine.supports(effectiveLanguage ?? "en")
    }
    private var activeEngine: TTSEngine { usesKokoro ? kokoroEngine : macOSEngine }

    // Kokoro voices for the document's language and the one in use.
    var kokoroVoicesForLanguage: [String] { KokoroVoice.voices(for: effectiveLanguage) }
    var effectiveKokoroVoice: String {
        let voices = kokoroVoicesForLanguage
        return voices.contains(kokoroVoice) ? kokoroVoice : (voices.first ?? KokoroVoice.defaultCode)
    }
    private var activeScopedURL: URL?
    // File of the open document, key for its saved reading position.
    private var documentPath: String?
    private var figuresByParagraph: [Int: [PageFigure]] = [:]
    private var figureImageCache: [Int: NSImage] = [:]
    // Figures by caption label ("figure 4"), for references in the text.
    private var figuresByLabel: [String: PageFigure] = [:]
    // A figure the text referred to, shown for a while wherever it is.
    private var mentionedFigure: PageFigure?
    private var mentionTask: Task<Void, Never>?
    private static let mentionSeconds = 20

    init() {
        allVoices = VoiceInfo.loadAll()
        filteredVoices = allVoices

        let defaults = UserDefaults.standard
        if let savedSpeed = defaults.object(forKey: "speed") as? Double { speed = savedSpeed }
        zoomToText = defaults.bool(forKey: "zoomToText")
        readChapterNumbers = defaults.bool(forKey: "readChapterNumbers")
        if defaults.object(forKey: "skipCitations") != nil {
            skipCitations = defaults.bool(forKey: "skipCitations")
        }
        if defaults.object(forKey: "expandAbbreviations") != nil {
            expandAbbreviations = defaults.bool(forKey: "expandAbbreviations")
        }
        if let data = defaults.data(forKey: "pronunciationEntries"),
           let entries = try? JSONDecoder().decode([PronunciationEntry].self, from: data) {
            pronunciationEntries = entries
        }
        if let raw = defaults.string(forKey: "footnoteMode"), let mode = FootnoteMode(rawValue: raw) {
            footnoteMode = mode
        }
        if let savedPause = defaults.object(forKey: "paragraphPause") as? Double { paragraphPause = savedPause }
        manualLanguage = defaults.string(forKey: "manualLanguage")
        if let raw = defaults.string(forKey: "engineType"),
           let engine = EngineType(rawValue: raw) { engineType = engine }

        let savedVoice = defaults.string(forKey: "selectedVoiceID")
        if let saved = savedVoice, allVoices.contains(where: { $0.id == saved }) {
            selectedVoiceID = saved
        } else {
            selectedVoiceID = allVoices.first?.id
        }

        macOSEngine.voiceIdentifier = selectedVoiceID

        if let savedKokoroVoice = defaults.string(forKey: "kokoroVoice"),
           KokoroVoice.codes.contains(savedKokoroVoice) {
            kokoroVoice = savedKokoroVoice
        }

        loadRecents()
        nowPlaying = NowPlaying(vm: self)
    }

    // MARK: - Reading position

    private var keepSavedPosition = false
    private static let positionsKey = "readingPositions"

    // Page and character offset of the current chunk, per file. Offsets
    // survive changes to how chunks are cut, unlike chunk indices.
    private func saveReadingPosition() {
        guard !keepSavedPosition, let path = documentPath, currentChunkIndex < chunks.count else { return }
        let chunk = chunks[currentChunkIndex]
        var positions = UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: [Int]] ?? [:]
        positions[path] = [chunk.pageIndex, chunk.rangeInPage.location]
        UserDefaults.standard.set(positions, forKey: Self.positionsKey)
    }

    private func restoreReadingPosition() {
        guard let path = documentPath,
              let saved = (UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: [Int]])?[path],
              saved.count == 2 else { return }
        let page = saved[0], offset = saved[1]
        // The chunk at or just before the saved spot.
        guard let index = chunks.lastIndex(where: {
            $0.pageIndex < page || ($0.pageIndex == page && $0.rangeInPage.location <= offset)
        }), index > 0 else { return }
        currentChunkIndex = index
    }

    // Shows the document and the chapter being read; only touches the
    // system when something changed.
    private func updateNowPlaying() {
        guard let nowPlaying else { return }
        var chapter: String?
        if currentChunkIndex < chunks.count,
           let heading = chunks[...currentChunkIndex].last(where: \.isHeading) {
            chapter = TextExtractor.normalizeForSpeech(heading.text)
        }
        let shown = "\(fileName)|\(chapter ?? "")|\(isPlaying)"
        guard shown != nowPlayingShown else { return }
        nowPlayingShown = shown
        nowPlaying.update(title: fileName, chapter: chapter, isPlaying: isPlaying)
    }

    func removeKokoroModel() {
        stopAllEngines()
        kokoroEngine.unload()
        kokoroModel.remove()
    }

    private func stopAllEngines() {
        stopSample()
        playTask?.cancel()
        playTask = nil
        macOSEngine.stop()
        kokoroEngine.stop()
        isPlaying = false
    }

    func refreshVoices() {
        allVoices = VoiceInfo.loadAll()
        updateFilteredVoices()
    }

    // MARK: - PDF loading

    func openPDF() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        rememberRecent(url: url)
        loadPDF(from: url)
    }

    func openRecent(_ recent: RecentPDF) {
        guard let url = recent.resolveURL() else {
            EventLog.shared.error("Recent PDF: bookmark no longer resolves")
            errorMessage = String(localized: "File no longer available: \(recent.displayName)")
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            EventLog.shared.error("Recent PDF: access denied")
            errorMessage = String(localized: "No access to: \(recent.displayName)")
            return
        }
        if let old = activeScopedURL { old.stopAccessingSecurityScopedResource() }
        activeScopedURL = url
        rememberRecent(url: url)
        loadPDF(from: url)
    }

    func clearRecents() {
        recentPDFs = []
        UserDefaults.standard.removeObject(forKey: "recentPDFs")
    }

    private func rememberRecent(url: URL) {
        guard let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else { return }

        let entry = RecentPDF(
            displayName: url.deletingPathExtension().lastPathComponent,
            path: url.path,
            bookmark: bookmark
        )
        var updated = recentPDFs.filter { $0.path != url.path }
        updated.insert(entry, at: 0)
        if updated.count > 10 { updated = Array(updated.prefix(10)) }
        recentPDFs = updated
        saveRecents()
    }

    private func saveRecents() {
        if let data = try? JSONEncoder().encode(recentPDFs) {
            UserDefaults.standard.set(data, forKey: "recentPDFs")
        }
    }

    private func loadRecents() {
        guard let data = UserDefaults.standard.data(forKey: "recentPDFs"),
              let list = try? JSONDecoder().decode([RecentPDF].self, from: data)
        else { return }
        recentPDFs = list
    }

    private func loadPDF(from url: URL) {
        guard let doc = PDFDocument(url: url) else {
            EventLog.shared.error("PDF could not be opened")
            return
        }
        EventLog.shared.info("PDF opened: \(doc.pageCount) pages\(doc.isLocked ? ", locked" : ""); extracting text")
        stop()
        documentPath = nil
        Self.stripInternalGoToLinks(doc)
        pdfDocument = doc
        fileName = url.deletingPathExtension().lastPathComponent
        chunks = []
        figuresByParagraph = [:]
        figuresByLabel = [:]
        figureImageCache = [:]
        clearMentionedFigure()
        hasFigures = false
        currentChunkIndex = 0
        cursorHighlight = nil

        // Text extraction happens off-main. We re-open the PDF in the detached
        // task so we don't capture the non-Sendable PDFDocument instance — the
        // bytes are cached by the OS so this is cheap.
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let bgDoc = PDFDocument(url: url) else { return }
            let sample = Self.sampleText(doc: bgDoc, maxChars: 2000)
            let lang = Self.detectLanguageStatic(from: sample)
            let extraction = Self.extractStatic(from: bgDoc)
            // A direct call, not a MainActor.run closure: capturing the weak
            // self in a closure that is sent to the main actor is a data-race
            // error for some Swift compilers.
            await self?.extractionFinished(extraction, language: lang, path: url.path)
        }
    }

    private func extractionFinished(_ extraction: ExtractionResult, language: String?, path: String) {
        EventLog.shared.info("Text extracted: \(extraction.chunks.count) chunks, "
            + "\(extraction.figures.count) figures, language \(language ?? "unknown")")
        if extraction.chunks.isEmpty { EventLog.shared.error("No readable text in the PDF (scan?)") }
        detectedLanguage = language
        manualLanguage = nil
        updateFilteredVoices()
        chunks = extraction.chunks
        figuresByParagraph = Dictionary(grouping: extraction.figures, by: \.paragraphID)
        figuresByLabel = [:]
        for figure in extraction.figures {
            guard let label = figure.label, figuresByLabel[label] == nil else { continue }
            figuresByLabel[label] = figure
        }
        hasFigures = !extraction.figures.isEmpty
        documentPath = path
        restoreReadingPosition()
        updateActiveFigures()
    }

    // Remove internal GoTo link annotations so clicking a chapter heading in the
    // body doesn't jump back to the table of contents. External URL links are
    // preserved.
    private static func stripInternalGoToLinks(_ doc: PDFDocument) {
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for annot in page.annotations where annot.type == "Link" {
                if annot.action is PDFActionGoTo {
                    page.removeAnnotation(annot)
                }
            }
        }
    }

    private nonisolated static func sampleText(doc: PDFDocument, maxChars: Int) -> String {
        var sample = ""
        for i in 0..<min(doc.pageCount, 8) {
            if let page = doc.page(at: i), let text = page.string {
                sample += text + "\n"
                if sample.count > maxChars { break }
            }
        }
        return String(sample.prefix(maxChars))
    }

    private nonisolated static func detectLanguageStatic(from text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue
    }

    private nonisolated static func extractStatic(from doc: PDFDocument) -> ExtractionResult {
        TextExtractor.extract(from: doc)
    }

    private func updateFilteredVoices() {
        guard let lang = effectiveLanguage else {
            filteredVoices = allVoices; autoSelectBestVoice(); return
        }
        filteredVoices = allVoices.filter { $0.language.hasPrefix(lang) }
        if filteredVoices.isEmpty { filteredVoices = allVoices }
        autoSelectBestVoice()
    }

    private func autoSelectBestVoice() {
        if let current = selectedVoiceID, filteredVoices.contains(where: { $0.id == current }) { return }
        selectedVoiceID = filteredVoices.first?.id
    }

    // MARK: - Highlights

    private func selectionForRange(pageIndex: Int, range: NSRange) -> PDFSelection? {
        guard let page = pdfDocument?.page(at: pageIndex) else { return nil }
        return page.selection(for: range)
    }

    private func updateReadingHighlight() {
        guard currentChunkIndex < chunks.count else { readingHighlight = nil; return }
        let chunk = chunks[currentChunkIndex]
        readingHighlight = selectionForRange(pageIndex: chunk.pageIndex, range: chunk.rangeInPage)
    }

    private func phraseSelection(_ chunk: TextChunk, offset: Int, length: Int) -> PDFSelection? {
        let available = max(0, chunk.rangeInPage.length - offset)
        let range = NSRange(location: chunk.rangeInPage.location + offset, length: min(length, available))
        return selectionForRange(pageIndex: chunk.pageIndex, range: range)
    }

    // MARK: - Figures

    private func updateActiveFigures() {
        let paragraph = currentChunkIndex < chunks.count ? chunks[currentChunkIndex].paragraphID : nil
        var wanted = paragraph.flatMap { figuresByParagraph[$0] } ?? []
        if let mentioned = mentionedFigure, !wanted.contains(where: { $0.id == mentioned.id }) {
            wanted.insert(mentioned, at: 0)
        }
        guard wanted.map(\.id) != activeFigures.map(\.id) else { return }
        activeFigures = wanted.compactMap { figure in
            figureImage(for: figure).map { FigureImage(id: figure.id, kind: figure.kind, image: $0) }
        }
    }

    // "See Figure 4": the figure with that caption is shown for a while,
    // even if it is on another page. A new reference replaces it.
    private func noteFigureMentions(in text: String) {
        guard !figuresByLabel.isEmpty else { return }
        for key in TextExtractor.figureMentions(in: text) {
            guard let figure = figuresByLabel[key] else { continue }
            mentionTask?.cancel()
            mentionedFigure = figure
            updateActiveFigures()
            mentionTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.mentionSeconds))
                guard !Task.isCancelled, let self, self.mentionedFigure?.id == figure.id else { return }
                self.mentionedFigure = nil
                self.updateActiveFigures()
            }
            return
        }
    }

    private func clearMentionedFigure() {
        mentionTask?.cancel()
        mentionTask = nil
        mentionedFigure = nil
    }

    // Renders the figure's page area at 3x for a sharp panel image.
    private func figureImage(for figure: PageFigure) -> NSImage? {
        if let cached = figureImageCache[figure.id] { return cached }
        guard let cgPage = pdfDocument?.page(at: figure.pageIndex)?.pageRef else { return nil }
        let rect = figure.rect
        let scale: CGFloat = 3
        let width = Int((rect.width * scale).rounded(.up))
        let height = Int((rect.height * scale).rounded(.up))
        guard width > 0, height > 0, width * height <= 25_000_000,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        ctx.clip(to: rect)
        ctx.drawPDFPage(cgPage)
        guard let cgImage = ctx.makeImage() else { return nil }
        let image = NSImage(cgImage: cgImage, size: rect.size)
        figureImageCache[figure.id] = image
        return image
    }

    // Copies a report of how the current chunk's page is analysed, so a
    // misdetected figure can be diagnosed without the PDF.
    func copyPageDiagnostics() {
        guard let report = pageDiagnostics(includeText: true) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Falario \(AppVersion.label)\n" + report, forType: .string)
        debugClickInfo = "Diagnostics for page \(currentPageIndex + 1) copied"
    }

    var currentPageIndex: Int {
        currentChunkIndex < chunks.count ? chunks[currentChunkIndex].pageIndex : 0
    }

    // Report for the current chunk's page; nil without a document.
    func pageDiagnostics(includeText: Bool) -> String? {
        guard let doc = pdfDocument else { return nil }
        let pageIndex = currentPageIndex
        var report = TextExtractor.diagnostics(for: doc, pageIndex: pageIndex, includeText: includeText)
        report += "Chunks on page:\n"
        for (i, chunk) in chunks.enumerated() where chunk.pageIndex == pageIndex {
            let text = includeText ? String(chunk.text.prefix(60)) : "<\(chunk.text.count) chars>"
            let kind = (chunk.isHeading ? " heading" : "") + (chunk.isQuote ? " quote" : "")
            report += "  \(i) paragraph \(chunk.paragraphID)\(kind): \(text)\n"
        }
        let figures = figuresByParagraph.values.flatMap { $0 }.filter { $0.pageIndex == pageIndex }
        report += "Figures on page: " + figures.map { "\($0.kind) -> paragraph \($0.paragraphID)" }.joined(separator: ", ") + "\n"
        return report
    }

    // Settings and state that help reproduce a problem; no document content.
    var environmentSummary: String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        var lines = [
            "Falario \(AppVersion.label)",
            "macOS \(os)",
            "Engine: \(usesKokoro ? "Kokoro" : "macOS") (chosen: \(engineType.rawValue), Kokoro model: \(kokoroModel.state == .installed ? "installed" : "not installed")), "
                + "voice: \(usesKokoro ? effectiveKokoroVoice : (selectedVoiceID ?? "none"))",
            "Mac: \(ProcessInfo.processInfo.processorCount) cores, \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB RAM",
            "Language: \(effectiveLanguage ?? "unknown")\(manualLanguage == nil ? " (detected)" : " (manual)")",
            "Speed: \(speed), paragraph pause: \(paragraphPause) s, zoom to text: \(zoomToText ? "on" : "off")",
        ]
        if let doc = pdfDocument {
            lines.append("Document: \(doc.pageCount) pages, \(chunks.count) chunks, "
                         + "\(figuresByParagraph.values.reduce(0) { $0 + $1.count }) figures, "
                         + "current page \(currentPageIndex + 1)")
        } else {
            lines.append("No document open")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Click handling

    // Offset within the starting chunk (UTF-16) — set when the user clicks into
    // the middle of a chunk. play() skips phrases that end before this offset.
    private var startOffsetInFirstChunk: Int = 0

    func handleClickOnPage(pageIndex: Int, characterIndex: Int) {
        let pageChunks = chunks.enumerated()
            .filter { $0.element.pageIndex == pageIndex }
            .map { (offset: $0.offset, chunk: $0.element) }

        guard !pageChunks.isEmpty else {
            debugClickInfo = "Seite \(pageIndex): keine Chunks"
            return
        }

        var best = pageChunks[0]
        for pc in pageChunks {
            let range = pc.chunk.rangeInPage
            if characterIndex >= range.location && characterIndex < range.location + range.length {
                best = pc
                break
            }
            if characterIndex >= range.location {
                best = pc
            }
        }

        debugClickInfo = "S.\(pageIndex) Chunk \(best.offset): \(String(best.chunk.text.prefix(40)))…"

        if let page = pdfDocument?.page(at: pageIndex),
           let pageText = page.string {
            let len = min(50, max(0, (pageText as NSString).length - characterIndex))
            if len > 0 {
                cursorHighlight = page.selection(for: NSRange(location: characterIndex, length: len))
            }
        }

        let offsetInChunk = max(0, characterIndex - best.chunk.rangeInPage.location)
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        currentChunkIndex = best.offset
        startOffsetInFirstChunk = offsetInChunk
        if wasPlaying { play() }
    }

    // MARK: - Outline navigation

    func navigateTo(destination: PDFDestination) {
        pendingDestination = destination
        guard let page = destination.page, let doc = pdfDocument else { return }
        let pageIndex = doc.index(for: page)
        let destY = destination.point.y

        // Score each chunk on the page by vertical distance to destination,
        // biased toward heading chunks when they're reasonably close.
        var bestIdx: Int?
        var bestScore = CGFloat.infinity
        for (idx, chunk) in chunks.enumerated() where chunk.pageIndex == pageIndex {
            guard let sel = page.selection(for: chunk.rangeInPage) else { continue }
            let bounds = sel.bounds(for: page)
            let dist: CGFloat
            if destY > bounds.maxY { dist = destY - bounds.maxY }
            else if destY < bounds.minY { dist = bounds.minY - destY }
            else { dist = 0 }
            // Headings within ~100pt of destination get a strong preference.
            let score = (chunk.isHeading && dist < 100) ? dist - 60 : dist
            if score < bestScore {
                bestScore = score
                bestIdx = idx
            }
        }
        let targetIdx = bestIdx ?? chunks.firstIndex(where: { $0.pageIndex == pageIndex })
        guard let idx = targetIdx else { return }

        let wasPlaying = isPlaying
        if isPlaying { pause() }
        currentChunkIndex = idx
        startOffsetInFirstChunk = 0
        if wasPlaying { play() }
    }

    // MARK: - Playback

    func togglePlayPause() { isPlaying ? pause() : play() }

    func play() {
        guard !chunks.isEmpty, !isBenchmarking else { return }
        stopSample()
        isPlaying = true
        cursorHighlight = nil
        kokoroEngine.language = effectiveLanguage ?? "en"
        kokoroEngine.voice = effectiveKokoroVoice

        let startOffset = startOffsetInFirstChunk
        startOffsetInFirstChunk = 0
        let startIndex = currentChunkIndex

        EventLog.shared.info("Play: \(usesKokoro ? "Kokoro \(effectiveKokoroVoice)" : "macOS voice \(selectedVoiceID ?? "none")"), "
            + "language \(effectiveLanguage ?? "unknown"), speed \(speed), page \(currentPageIndex + 1)")

        playTask = Task {
            var loggedPage = currentPageIndex
            // Phrases of the current chunk already spoken with the previous
            // chunk's last phrase (a sentence running on across a page break).
            var spokenAhead = 0
            while currentChunkIndex < chunks.count {
                if Task.isCancelled { break }
                let chunk = chunks[currentChunkIndex]
                if chunk.pageIndex != loggedPage {
                    loggedPage = chunk.pageIndex
                    EventLog.shared.info("Reading page \(chunk.pageIndex + 1)")
                }
                if chunk.isFootnote && footnoteMode == .skip {
                    currentChunkIndex += 1
                    continue
                }
                let phrases = speakablePhrases(of: chunk)
                let skipBelow = currentChunkIndex == startIndex ? startOffset : 0
                let skipCount = spokenAhead
                spokenAhead = 0
                let nextChunk = nextSpokenChunk(after: currentChunkIndex)
                let runsOn = nextChunk.map { Self.sentenceRunsOn(from: chunk, to: $0) } ?? false

                for (index, phrase) in phrases.enumerated() {
                    if Task.isCancelled { break }
                    let offset = phrase.offset
                    let length = phrase.length
                    if index < skipCount { continue }
                    // Skip phrases that end before the user's click offset
                    if offset + length <= skipBelow { continue }

                    var highlight = phraseSelection(chunk, offset: offset, length: length)
                    var segments = TextExtractor.segments(
                        chunkText: chunk.text,
                        phraseOffsetInChunk: offset,
                        phraseLength: length,
                        italicRanges: chunk.italicRanges,
                        dropCapLength: chunk.dropCapLength,
                        omittedRanges: chunk.omittedRanges
                    )
                    // Speak the sentence's continuation in the same utterance,
                    // so a page break causes no pause.
                    if runsOn, index == phrases.count - 1, let next = nextChunk,
                       let first = speakablePhrases(of: next).first {
                        segments = Self.joined(segments, chunk: chunk, continuedBy: next, phrase: first)
                        if let more = phraseSelection(next, offset: first.offset, length: first.length) {
                            if let highlight { highlight.add(more) } else { highlight = more }
                        }
                        spokenAhead = 1
                    }
                    // Everything in this utterance, also what was joined from
                    // the next chunk ("see Figure" / "4 on the next page").
                    if hasFigures { noteFigureMentions(in: segments.map(\.text).joined()) }
                    segments = speech(segments)
                    readingHighlight = highlight
                    let nextFirst = nextChunk.flatMap { speakablePhrases(of: $0).first }
                    if let upcoming = Self.upcomingSegments(after: index, of: phrases, in: chunk,
                                                            next: nextChunk, nextFirst: nextFirst, runsOn: runsOn) {
                        activeEngine.prefetch(segments: speech(upcoming), speed: speed)
                    }

                    do {
                        try await activeEngine.speak(segments: segments, speed: speed)
                    } catch {
                        if Task.isCancelled { break }
                        EventLog.shared.error("Speech failed (\(usesKokoro ? "Kokoro" : "macOS")) on page "
                            + "\(chunk.pageIndex + 1): \(EventLog.describe(error))")
                        if usesKokoro {
                            errorMessage = String(localized: "Kokoro could not speak this text — switching to macOS speech.")
                            engineType = .macOS
                        } else {
                            errorMessage = String(localized: "Speech failed: \(error.localizedDescription)")
                        }
                        isPlaying = false
                        return
                    }
                }

                if Task.isCancelled { break }

                if sleepTimerElapsed(before: nextChunk, runsOn: runsOn) {
                    sleepTimer = .off
                    isPlaying = false
                    playTask = nil
                    currentChunkIndex += 1
                    return
                }

                if let next = nextChunk, !runsOn {
                    let gap = silence(after: chunk, before: next)
                    if gap > 0 {
                        try? await Task.sleep(for: .milliseconds(Int(gap * 1000)))
                        if Task.isCancelled { break }
                    }
                }

                currentChunkIndex += 1
            }
            if !Task.isCancelled && currentChunkIndex >= chunks.count {
                currentChunkIndex = 0
                isPlaying = false
            }
        }
    }

    // Silence between two chunks, in seconds: the paragraph pause (longer
    // around quotations and before headings, longest before a chapter), at
    // least a moment after a heading and at a page change.
    private func silence(after chunk: TextChunk, before next: TextChunk) -> Double {
        var seconds = 0.0
        if chunk.paragraphID != next.paragraphID {
            seconds = paragraphPause
            if chunk.isQuote || next.isQuote { seconds += 0.4 }
        }
        if chunk.isHeading { seconds = max(seconds, 0.4) }
        // A footnote is set off from its paragraph like a paragraph of its own.
        if chunk.isFootnote != next.isFootnote { seconds = max(seconds, paragraphPause, 0.3) }
        if next.isHeading {
            // A new chapter gets the longest pause, a section a bit less.
            let extra = TextExtractor.headingLevel(next.text) == 1 ? 1.0 : 0.5
            seconds = max(seconds, paragraphPause + extra)
        }
        if chunk.pageIndex != next.pageIndex { seconds = max(seconds, 0.25) }
        return seconds
    }

    // Text as spoken: citations left out when chosen, units and the user's
    // words in their spoken form. Applied to both the phrase and its
    // prefetch, so the prepared audio matches.
    private func speech(_ segments: [SpeechSegment]) -> [SpeechSegment] {
        let rules = pronunciationRules()
        guard skipCitations || !rules.isEmpty else { return segments }
        return segments.compactMap { segment in
            var segment = segment
            if skipCitations { segment.text = TextExtractor.removingCitations(segment.text) }
            segment.text = Pronunciation.apply(rules, to: segment.text)
            return segment.text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : segment
        }
    }

    // Rebuilt when the language, the setting or the entries change.
    private func pronunciationRules() -> [Pronunciation.Rule] {
        let entries = pronunciationEntries.map { "\($0.word)=\($0.spoken)" }.joined(separator: "\u{1F}")
        let key = "\(effectiveLanguage ?? "")|\(expandAbbreviations)|\(entries)"
        if pronunciation.key != key {
            pronunciation = (key, Pronunciation.rules(language: effectiveLanguage,
                                                      builtIn: expandAbbreviations,
                                                      custom: pronunciationEntries))
        }
        return pronunciation.rules
    }

    // Time is up, or the next chunk opens a new chapter. Checked between
    // chunks, never in the middle of a sentence.
    private func sleepTimerElapsed(before next: TextChunk?, runsOn: Bool) -> Bool {
        guard !runsOn else { return false }
        switch sleepTimer {
        case .off:
            return false
        case .minutes:
            return sleepDeadline.map { Date() >= $0 } ?? false
        case .endOfChapter:
            guard let next, next.isHeading else { return false }
            return TextExtractor.headingLevel(next.text) <= 1
        }
    }

    private typealias Phrase = (phrase: String, offset: Int, length: Int)

    private static func segments(of phrase: Phrase, in chunk: TextChunk) -> [SpeechSegment] {
        TextExtractor.segments(chunkText: chunk.text, phraseOffsetInChunk: phrase.offset,
                               phraseLength: phrase.length, italicRanges: chunk.italicRanges,
                               dropCapLength: chunk.dropCapLength, omittedRanges: chunk.omittedRanges)
    }

    // A chunk's last phrase joined with the first phrase of the chunk its
    // sentence runs on into.
    private static func joined(_ segments: [SpeechSegment], chunk: TextChunk,
                               continuedBy next: TextChunk, phrase: Phrase) -> [SpeechSegment] {
        TextExtractor.joinAcrossBreak(segments, Self.segments(of: phrase, in: next),
                                      hyphenated: TextExtractor.isHyphenatedBreak(chunk.text, next.text))
    }

    // Speech of the phrase after `index`, prepared while this one plays.
    private static func upcomingSegments(after index: Int, of phrases: [Phrase], in chunk: TextChunk,
                                         next: TextChunk?, nextFirst: Phrase?, runsOn: Bool) -> [SpeechSegment]? {
        let following = index + 1
        if following < phrases.count {
            let segments = Self.segments(of: phrases[following], in: chunk)
            guard runsOn, following == phrases.count - 1, let next, let nextFirst else { return segments }
            return joined(segments, chunk: chunk, continuedBy: next, phrase: nextFirst)
        }
        // The next chunk's first phrase, unless it was spoken with this one.
        guard let next, !runsOn, let nextFirst else { return nil }
        return Self.segments(of: nextFirst, in: next)
    }

    // Phrases to speak; a heading's leading number ("1.1", "A.2", "IV.")
    // is left out unless chapter numbers are read.
    private func speakablePhrases(of chunk: TextChunk) -> [Phrase] {
        var phrases = TextExtractor.splitPhrases(chunk.text, atCommas: !usesKokoro)
        let skip = chunk.isHeading && !readChapterNumbers ? TextExtractor.headingNumberLength(chunk.text) : 0
        guard skip > 0 else { return phrases }
        phrases = phrases.compactMap { phrase -> Phrase? in
            guard phrase.offset < skip else { return phrase }
            let cut = min(skip - phrase.offset, phrase.length)
            guard phrase.length - cut > 0 else { return nil }
            let ns = chunk.text as NSString
            let range = NSRange(location: phrase.offset + cut, length: phrase.length - cut)
            return (ns.substring(with: range), range.location, range.length)
        }
        return phrases
    }

    // The sentence continues in the next chunk: same paragraph and no
    // sentence end, e.g. across a page break or a skipped figure.
    private static func sentenceRunsOn(from chunk: TextChunk, to next: TextChunk) -> Bool {
        !chunk.isHeading && !next.isHeading && !chunk.isFootnote && !next.isFootnote
            && chunk.paragraphID == next.paragraphID
            && !TextExtractor.endsWithSentenceTerminator(chunk.text)
    }

    // The chunk read after `index`; footnotes are passed over when skipped.
    private func nextSpokenChunk(after index: Int) -> TextChunk? {
        var i = index + 1
        while i < chunks.count {
            if !(chunks[i].isFootnote && footnoteMode == .skip) { return chunks[i] }
            i += 1
        }
        return nil
    }

    func pause() {
        stopSample()
        playTask?.cancel()
        playTask = nil
        activeEngine.stop()
        isPlaying = false
    }

    // Speaks a short sentence with the voice that would read the document, at
    // the current speed; a second call stops it. Pauses reading first.
    func toggleVoiceSample() {
        if isPlayingSample {
            stopSample()
            return
        }
        guard !isBenchmarking else { return }
        pause()
        let engine = activeEngine
        let language: String
        if usesKokoro {
            language = effectiveLanguage ?? "en"
            kokoroEngine.language = language
            kokoroEngine.voice = effectiveKokoroVoice
        } else {
            language = allVoices.first { $0.id == selectedVoiceID }?.language ?? effectiveLanguage ?? "en"
        }
        let text = VoiceSample.text(for: language)
        isPlayingSample = true
        sampleTask = Task {
            do {
                try await engine.speak(text: text, speed: speed)
            } catch {
                if !Task.isCancelled {
                    errorMessage = String(localized: "Speech failed: \(error.localizedDescription)")
                }
            }
            // A stopped sample must not reset the state of the next one.
            if !Task.isCancelled { isPlayingSample = false }
        }
    }

    func stopSample() {
        guard isPlayingSample else { return }
        sampleTask?.cancel()
        sampleTask = nil
        macOSEngine.stop()
        kokoroEngine.stop()
        isPlayingSample = false
    }

    func stop() {
        pause()
        // Stop rewinds to the start; the saved position stays.
        keepSavedPosition = true
        currentChunkIndex = 0
        keepSavedPosition = false
        cursorHighlight = nil
        clearMentionedFigure()
        updateActiveFigures()
    }

    func jumpTo(index: Int) {
        let wasPlaying = isPlaying
        pause()
        currentChunkIndex = index
        if wasPlaying { play() }
    }

    func skipForward() {
        guard currentChunkIndex < chunks.count - 1 else { return }
        jumpTo(index: currentChunkIndex + 1)
    }

    func skipBack() {
        guard currentChunkIndex > 0 else { return }
        jumpTo(index: currentChunkIndex - 1)
    }

}

enum FootnoteMode: String, CaseIterable {
    case skip
    case afterParagraph
}

enum SleepTimer: Hashable {
    case off
    case endOfChapter
    case minutes(Int)
}

struct FigureImage: Identifiable {
    let id: Int
    let kind: PageFigure.Kind
    let image: NSImage
}

struct RecentPDF: Codable, Identifiable, Equatable {
    var id: String { path }
    let displayName: String
    let path: String
    let bookmark: Data

    func resolveURL() -> URL? {
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return nil }
        return url
    }
}
