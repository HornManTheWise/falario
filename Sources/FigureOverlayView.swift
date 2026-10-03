import SwiftUI

// Floating card with the figures, tables and formulas of the paragraph being
// read. ContentView places it above or below the line being read.
struct FigureOverlayView: View {
    let figures: [FigureImage]
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Hide")
            }
            if figures.count == 1, let figure = figures.first {
                image(figure)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(figures) { image($0) }
                    }
                }
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
    }

    private func image(_ figure: FigureImage) -> some View {
        Image(nsImage: figure.image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            // Small figures (formulas) grow at most 2.5x.
            .frame(maxWidth: figure.image.size.width * 2.5, maxHeight: figure.image.size.height * 2.5)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var title: String {
        var kinds: [PageFigure.Kind] = []
        for figure in figures where !kinds.contains(figure.kind) { kinds.append(figure.kind) }
        return kinds.map { label(for: $0) }.joined(separator: " · ")
    }

    private func label(for kind: PageFigure.Kind) -> String {
        switch kind {
        case .figure: return String(localized: "Figure")
        case .table: return String(localized: "Table")
        case .formula: return String(localized: "Formula")
        }
    }
}
