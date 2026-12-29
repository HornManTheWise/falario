import PDFKit
import SwiftUI

struct ContentView: View {
    @StateObject private var vm = PDFViewModel()
    @State private var showOutline = true
    @AppStorage("showFigures") private var showFigures = true
    // Where the line being read is, to keep the figure card off it.
    @State private var readingFrame: CGRect?
    // Figures the user closed; they stay hidden until other figures come up.
    @State private var hiddenFigureIDs: [Int] = []
    @State private var showProblemReport = false
    @State private var showUnexpectedQuit = false
    // Asked once per start, not again for a reopened window.
    private static var askedAboutUnexpectedQuit = false
    @State private var showShortcuts = false
    @State private var showPronunciation = false
    @State private var showVoiceBenchmark = false

    var body: some View {
        VStack(spacing: 0) {
            if vm.pdfDocument == nil {
                emptyState
            } else {
                mainContent
            }
            // A banner, not an alert: a sheet would keep Falario from quitting.
            if showUnexpectedQuit {
                Divider()
                unexpectedQuitBanner
            }
            Divider()
            ControlBarView(vm: vm, model: vm.kokoroModel)
        }
        .onAppear {
            EventLog.shared.info("Window shown")
            guard !Self.askedAboutUnexpectedQuit else { return }
            Self.askedAboutUnexpectedQuit = true
            showUnexpectedQuit = EventLog.shared.previousSessionEndedUnexpectedly
        }
        .navigationTitle(vm.fileName)
        .background(WindowTouchBar(touchBar: vm.readerTouchBar.touchBar))
        .sheet(isPresented: $showProblemReport) {
            ProblemReportView(vm: vm)
        }
        .onReceive(NotificationCenter.default.publisher(for: .reportProblem)) { _ in
            showProblemReport = true
        }
        .sheet(isPresented: $showShortcuts) {
            ShortcutsView()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showShortcuts)) { _ in
            showShortcuts = true
        }
        .sheet(isPresented: $showPronunciation) {
            PronunciationView(vm: vm)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showPronunciation)) { _ in
            showPronunciation = true
        }
        .sheet(isPresented: $showVoiceBenchmark) {
            VoiceBenchmarkView(vm: vm, model: vm.kokoroModel)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showVoiceBenchmark)) { _ in
            showVoiceBenchmark = true
        }
        .alert("Error", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        ), presenting: vm.errorMessage) { _ in
            Button("OK", role: .cancel) { vm.errorMessage = nil }
        } message: { msg in
            Text(msg)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Open PDF…") { vm.openPDF() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            if !vm.recentPDFs.isEmpty {
                ToolbarItem(placement: .navigation) {
                    Menu {
                        ForEach(vm.recentPDFs) { recent in
                            Button(recent.displayName) { vm.openRecent(recent) }
                        }
                        Divider()
                        Button("Clear List", role: .destructive) { vm.clearRecents() }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .help("Recently Opened")
                }
            }
            if vm.pdfDocument?.outlineRoot != nil {
                ToolbarItem(placement: .automatic) {
                    Button {
                        withAnimation { showOutline.toggle() }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .help("Outline")
                }
            }
            if vm.hasFigures {
                ToolbarItem(placement: .automatic) {
                    Button {
                        withAnimation { showFigures.toggle() }
                    } label: {
                        Image(systemName: showFigures ? "photo.fill" : "photo")
                    }
                    .help("Figures")
                }
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        HSplitView {
            if showOutline, let outline = vm.pdfDocument?.outlineRoot {
                OutlineView(outline: outline) { destination in
                    vm.navigateTo(destination: destination)
                }
                .frame(minWidth: 180, idealWidth: 240, maxWidth: 350)
            }

            PDFKitView(
                document: vm.pdfDocument,
                readingHighlight: vm.readingHighlight,
                cursorHighlight: vm.cursorHighlight,
                destination: vm.pendingDestination,
                zoomToText: vm.zoomToText,
                onClickedPage: { pageIndex, charIndex in
                    vm.handleClickOnPage(pageIndex: pageIndex, characterIndex: charIndex)
                },
                onReadingFrameChange: { readingFrame = $0 }
            )
            .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: vm.pendingDestination) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    vm.pendingDestination = nil
                }
            }
            .overlay {
                GeometryReader { geometry in
                    figureOverlay(in: geometry.size)
                }
            }
        }
    }

    private var visibleFigures: [FigureImage] {
        guard showFigures else { return [] }
        let figures = vm.activeFigures
        return figures.map(\.id) == hiddenFigureIDs ? [] : figures
    }

    // Floating card in the larger space above or below the line being read.
    @ViewBuilder
    private func figureOverlay(in size: CGSize) -> some View {
        let figures = visibleFigures
        let spaceAbove = readingFrame.map { $0.minY } ?? 0
        let spaceBelow = readingFrame.map { size.height - $0.maxY } ?? size.height
        let atTop = spaceAbove > spaceBelow
        let maxHeight = min(max((atTop ? spaceAbove : spaceBelow) - 24, 140), size.height * 0.6)
        VStack {
            if !atTop { Spacer(minLength: 0) }
            if !figures.isEmpty {
                FigureOverlayView(figures: figures) {
                    hiddenFigureIDs = figures.map(\.id)
                }
                .frame(maxWidth: min(size.width * 0.6, 640), maxHeight: maxHeight)
                .transition(.opacity)
            }
            if atTop { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(12)
        .animation(.easeInOut(duration: 0.2), value: figures.map(\.id))
        .animation(.easeInOut(duration: 0.2), value: atTop)
        .onChange(of: vm.activeFigures.map(\.id)) { ids in
            if ids != hiddenFigureIDs { hiddenFigureIDs = [] }
        }
    }

    private var unexpectedQuitBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
            VStack(alignment: .leading, spacing: 2) {
                Text("Falario quit unexpectedly last time")
                    .font(.headline)
                Text("A report with the activity log helps to fix this. You see it before anything is sent.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Not Now") { showUnexpectedQuit = false }
            Button("Report a Problem…") {
                showUnexpectedQuit = false
                showProblemReport = true
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text")
                .font(.system(size: 64))
                .foregroundStyle(.tertiary)
            Text("Open a PDF to get started")
                .font(.title2)
                .foregroundStyle(.secondary)
            Button("Open PDF…") { vm.openPDF() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
