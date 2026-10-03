import AppKit
import SwiftUI

// Touch Bar of the Falario window: back, play/pause, forward and zoom to
// text. It is set on the window itself, so it shows whenever the window is
// active; SwiftUI's .touchBar only shows while its view has keyboard focus.
@MainActor
final class ReaderTouchBar: NSObject, NSTouchBarDelegate {
    private static let back = NSTouchBarItem.Identifier("net.senncloud.Falario.back")
    private static let playPause = NSTouchBarItem.Identifier("net.senncloud.Falario.playPause")
    private static let forward = NSTouchBarItem.Identifier("net.senncloud.Falario.forward")
    private static let zoom = NSTouchBarItem.Identifier("net.senncloud.Falario.zoom")

    let touchBar = NSTouchBar()
    // The view model lives as long as the app.
    private let vm: PDFViewModel
    private var playItem: NSButtonTouchBarItem?
    private var zoomItem: NSButtonTouchBarItem?

    init(vm: PDFViewModel) {
        self.vm = vm
        super.init()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [Self.back, Self.playPause, Self.forward, .fixedSpaceLarge, Self.zoom]
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case Self.back:
            return button(identifier, symbol: "backward.fill", action: #selector(skipBack))
        case Self.playPause:
            let item = button(identifier, symbol: vm.isPlaying ? "pause.fill" : "play.fill",
                              action: #selector(togglePlayPause))
            playItem = item
            return item
        case Self.forward:
            return button(identifier, symbol: "forward.fill", action: #selector(skipForward))
        case Self.zoom:
            let item = button(identifier, symbol: "text.magnifyingglass", action: #selector(toggleZoom))
            zoomItem = item
            update()
            return item
        default:
            return nil
        }
    }

    // Reflects play state and zoom; called by the view model.
    func update() {
        playItem?.image = Self.symbol(vm.isPlaying ? "pause.fill" : "play.fill")
        zoomItem?.bezelColor = vm.zoomToText ? .controlAccentColor : nil
    }

    private func button(_ identifier: NSTouchBarItem.Identifier, symbol: String,
                        action: Selector) -> NSButtonTouchBarItem {
        NSButtonTouchBarItem(identifier: identifier, image: Self.symbol(symbol), target: self, action: action)
    }

    private static func symbol(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
    }

    @objc private func skipBack() { vm.skipBack() }
    @objc private func togglePlayPause() { vm.togglePlayPause() }
    @objc private func skipForward() { vm.skipForward() }
    @objc private func toggleZoom() { vm.zoomToText.toggle() }
}

// Puts a Touch Bar on the window that hosts this (invisible) view.
struct WindowTouchBar: NSViewRepresentable {
    let touchBar: NSTouchBar

    func makeNSView(context: Context) -> TouchBarHost {
        let view = TouchBarHost()
        view.bar = touchBar
        return view
    }

    func updateNSView(_ view: TouchBarHost, context: Context) {
        view.bar = touchBar
    }
}

final class TouchBarHost: NSView {
    var bar: NSTouchBar? {
        didSet { if window?.touchBar !== bar { window?.touchBar = bar } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.touchBar = bar
    }
}
