import SwiftUI

// Side panel with the figures, tables and formulas of the paragraph being read.
struct FigurePanelView: View {
    let figures: [FigureImage]

    var body: some View {
        Group {
            if figures.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text("Figures, tables and formulas appear here while their paragraph is read.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(figures) { figure in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(label(for: figure.kind))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Image(nsImage: figure.image)
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fit)
                                    // Small figures (formulas) grow at most 2.5x.
                                    .frame(maxWidth: figure.image.size.width * 2.5)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .animation(.easeInOut(duration: 0.2), value: figures.map(\.id))
    }

    private func label(for kind: PageFigure.Kind) -> String {
        switch kind {
        case .figure: return String(localized: "Figure")
        case .table: return String(localized: "Table")
        case .formula: return String(localized: "Formula")
        }
    }
}
