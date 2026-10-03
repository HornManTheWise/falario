import PDFKit
import SwiftUI

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument?
    let readingHighlight: PDFSelection?
    let cursorHighlight: PDFSelection?
    let destination: PDFDestination?
    var onClickedPage: ((Int, Int) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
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
                    view.go(to: reading)
                    coord.lastScrolledReadingRange = signature
                }
            }
        }
        view.highlightedSelections = highlights.isEmpty ? nil : highlights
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
    class Coordinator {
        var parent: PDFKitView
        weak var pdfView: PDFView?
        var lastScrolledReadingRange: String?
        var lastDestination: PDFDestination?
        private var downMonitor: Any?
        private var upMonitor: Any?
        private var mouseDownLocation: NSPoint?

        init(parent: PDFKitView) {
            self.parent = parent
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
        }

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
