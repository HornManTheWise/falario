import PDFKit
import SwiftUI

struct ContentView: View {
    @StateObject private var vm = PDFViewModel()
    @State private var showOutline = true
    @AppStorage("showFigurePanel") private var showFigurePanel = true

    var body: some View {
        VStack(spacing: 0) {
            if vm.pdfDocument == nil {
                emptyState
            } else {
                mainContent
            }
            Divider()
            ControlBarView(vm: vm)
        }
        .navigationTitle(vm.fileName)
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
                        withAnimation { showFigurePanel.toggle() }
                    } label: {
                        Image(systemName: "sidebar.right")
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
                onClickedPage: { pageIndex, charIndex in
                    vm.handleClickOnPage(pageIndex: pageIndex, characterIndex: charIndex)
                }
            )
            .onChange(of: vm.pendingDestination) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    vm.pendingDestination = nil
                }
            }

            // Stays open while the document has figures, so the PDF view
            // doesn't rescale every time a paragraph with a figure starts.
            if showFigurePanel && vm.hasFigures {
                FigurePanelView(figures: vm.activeFigures)
                    .frame(minWidth: 220, idealWidth: 340, maxWidth: 700)
            }
        }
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
