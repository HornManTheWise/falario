import PDFKit
import SwiftUI

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument?
    let readingHighlight: PDFSelection?
    let cursorHighlight: PDFSelection?
    let destination: PDFDestination?
    // Scale the page so its text column fills the view width.
    var zoomToText = false
    var onClickedPage: ((Int, Int) -> Void)?
    // Frame of the reading highlight in view coordinates (origin top left),
    // updated on changes and scrolling; nil without a highlight.
    var onReadingFrameChange: ((CGRect?) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> PDFView {
        let view = FlexiblePDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .controlBackgroundColor
        context.coordinator.pdfView = view
        context.coordinator.startMonitoring()
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        if view.document !== document {
            view.document = document
            coord.lastScrolledReadingRange = nil
        }
        coord.observeScrolling(of: view)

        if coord.isZoomedToText != zoomToText {
            coord.isZoomedToText = zoomToText
            coord.lastScrolledReadingRange = nil
            if zoomToText {
                if readingHighlight == nil, let page = view.currentPage {
                    coord.zoomToText(view, page: page, line: nil)
                }
            } else {
                view.autoScales = true
            }
        }

        if let dest = destination, dest != coord.lastDestination {
            view.go(to: dest)
            coord.lastDestination = dest
        }

        var highlights: [PDFSelection] = []
        if let cursor = cursorHighlight {
            cursor.color = NSColor.systemOrange.withAlphaComponent(0.4)
            highlights.append(cursor)
        }
        if let reading = readingHighlight {
            reading.color = NSColor.controlAccentColor.withAlphaComponent(0.35)
            highlights.append(reading)
            if destination == nil {
                let signature = readingSelectionSignature(reading)
                if signature != coord.lastScrolledReadingRange {
                    if zoomToText, let page = reading.pages.first {
                        coord.zoomToText(view, page: page, line: reading.bounds(for: page))
                    } else {
                        view.go(to: reading)
                    }
                    coord.lastScrolledReadingRange = signature
                }
            }
        }
        view.highlightedSelections = highlights.isEmpty ? nil : highlights
        coord.reportReadingFrame()
    }

    private func readingSelectionSignature(_ selection: PDFSelection) -> String {
        guard let page = selection.pages.first else { return "" }
        let bounds = selection.bounds(for: page)
        return "\(ObjectIdentifier(page).hashValue)-\(Int(bounds.minY))"
    }

    static func dismantleNSView(_ nsView: PDFView, coordinator: Coordinator) {
        coordinator.stopMonitoring()
    }

    // MARK: - Coordinator

    @MainActor
    class Coordinator: NSObject {
        var parent: PDFKitView
        weak var pdfView: PDFView?
        var lastScrolledReadingRange: String?
        var lastDestination: PDFDestination?
        var isZoomedToText = false
        private var downMonitor: Any?
        private var upMonitor: Any?
        private var mouseDownLocation: NSPoint?
        private var observesScrolling = false
        private var lastReportedFrame: CGRect?
        private var textColumns: [ObjectIdentifier: CGRect] = [:]

        init(parent: PDFKitView) {
            self.parent = parent
            super.init()
        }

        func startMonitoring() {
            downMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.mouseDownLocation = event.locationInWindow
                return event
            }
            upMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                self?.handleMouseUp(event)
                return event
            }
        }

        func stopMonitoring() {
            if let m = downMonitor { NSEvent.removeMonitor(m); downMonitor = nil }
            if let m = upMonitor { NSEvent.removeMonitor(m); upMonitor = nil }
            NotificationCenter.default.removeObserver(self)
        }

        // MARK: Zoom to text

        // Scales the page so its text column fills the view width and, when
        // the line is not comfortably in view, scrolls it to the upper third.
        // Without a line, keeps the vertical position.
        func zoomToText(_ view: PDFView, page: PDFPage, line: CGRect?) {
            let column = textColumn(of: page)
            let padding: CGFloat = 16
            guard view.bounds.width > 0, column.width > 0 else { return }
            view.autoScales = false
            let scale = view.bounds.width / (column.width + 2 * padding)
            if abs(view.scaleFactor - scale) > 0.005 { view.scaleFactor = scale }

            let visible = view.convert(view.bounds, to: page)
            let columnInView = visible.minX <= column.minX - padding + 1
                && visible.maxX >= column.maxX + padding - 1
            let comfortable = visible.insetBy(dx: 0, dy: visible.height * 0.15)
            if let line, columnInView, comfortable.minY <= line.minY, line.maxY <= comfortable.maxY {
                return
            }

            let top = line.map { $0.maxY + visible.height * 0.3 } ?? visible.maxY
            let target = CGRect(x: column.minX - padding, y: top - visible.height,
                                width: column.width + 2 * padding, height: visible.height)
            if let documentView = view.documentView {
                let inView = view.convert(target, from: page)
                documentView.scrollToVisible(documentView.convert(inView, from: view))
            } else {
                view.go(to: target, on: page)
            }
        }

        // Horizontal extent of the page's text (all of it, so the column is
        // the same for every line of the page).
        private func textColumn(of page: PDFPage) -> CGRect {
            let key = ObjectIdentifier(page)
            if let cached = textColumns[key] { return cached }
            let crop = page.bounds(for: .cropBox)
            let text = page.selection(for: crop)?.bounds(for: page) ?? .null
            let column = text.isNull || text.width < crop.width * 0.2 ? crop : text
            textColumns[key] = column
            return column
        }

        // MARK: Reading frame

        func observeScrolling(of view: PDFView) {
            guard !observesScrolling, let scrollView = Self.scrollView(in: view) else { return }
            observesScrolling = true
            scrollView.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(viewDidScroll(_:)),
                                                   name: NSView.boundsDidChangeNotification,
                                                   object: scrollView.contentView)
        }

        @objc private func viewDidScroll(_ notification: Notification) {
            reportReadingFrame()
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            for subview in view.subviews {
                if let scrollView = subview as? NSScrollView { return scrollView }
                if let nested = scrollView(in: subview) { return nested }
            }
            return nil
        }

        // Reported asynchronously: this also runs during SwiftUI view updates.
        func reportReadingFrame() {
            var frame: CGRect?
            if let view = pdfView, let reading = parent.readingHighlight, let page = reading.pages.first {
                var rect = view.convert(reading.bounds(for: page), from: page)
                if !view.isFlipped { rect.origin.y = view.bounds.height - rect.maxY }
                frame = rect
            }
            if let old = lastReportedFrame, let new = frame,
               abs(old.minY - new.minY) < 2, abs(old.maxY - new.maxY) < 2 { return }
            if lastReportedFrame == nil && frame == nil { return }
            lastReportedFrame = frame
            DispatchQueue.main.async { [weak self] in
                self?.parent.onReadingFrameChange?(frame)
            }
        }

        // MARK: Clicks

        private func handleMouseUp(_ event: NSEvent) {
            guard let pdfView = pdfView else { return }
            guard let window = pdfView.window, event.window === window else { return }

            // Ignore if this was a drag (text selection), not a click
            let upPoint = event.locationInWindow
            if let down = mouseDownLocation {
                let dx = upPoint.x - down.x
                let dy = upPoint.y - down.y
                if (dx * dx + dy * dy) > 9 { mouseDownLocation = nil; return }
            }
            mouseDownLocation = nil

            guard let hitView = window.contentView?.hitTest(upPoint),
                  hitView === pdfView || hitView.isDescendant(of: pdfView) else { return }

            let viewPoint = pdfView.convert(upPoint, from: nil)
            guard let page = pdfView.page(for: viewPoint, nearest: false),
                  let doc = pdfView.document else { return }

            let pageIndex = doc.index(for: page)
            let pagePoint = pdfView.convert(viewPoint, to: page)
            let charIndex = page.characterIndex(at: pagePoint)

            parent.onClickedPage?(pageIndex, charIndex)
        }
    }
}

// A PDFView without an intrinsic size. Zoomed in, PDFView reports the whole
// document as its preferred size, and the split view then squeezes the
// outline sidebar to nothing.
final class FlexiblePDFView: PDFView {
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
}
