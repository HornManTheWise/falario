import PDFKit
import SwiftUI

struct OutlineView: View {
    let outline: PDFOutline
    let onSelect: (PDFDestination) -> Void

    var body: some View {
        List {
            OutlineChildren(node: outline, onSelect: onSelect)
        }
        .listStyle(.sidebar)
    }
}

struct OutlineChildren: View {
    let node: PDFOutline
    let onSelect: (PDFDestination) -> Void

    var body: some View {
        ForEach(0..<node.numberOfChildren, id: \.self) { i in
            if let child = node.child(at: i) {
                OutlineRow(node: child, onSelect: onSelect)
            }
        }
    }
}

struct OutlineRow: View {
    let node: PDFOutline
    let onSelect: (PDFDestination) -> Void

    var body: some View {
        if node.numberOfChildren > 0 {
            DisclosureGroup {
                OutlineChildren(node: node, onSelect: onSelect)
            } label: {
                rowLabel
            }
        } else {
            rowLabel
        }
    }

    private var rowLabel: some View {
        Button {
            if let dest = node.destination {
                onSelect(dest)
            }
        } label: {
            Text(node.label ?? "–")
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
