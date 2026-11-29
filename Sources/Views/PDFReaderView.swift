import PDFKit
import SwiftUI

struct PDFReaderView: View {
    @Environment(\.dismiss) private var dismiss
    private let url: URL
    private let document: PDFDocument?

    init(url: URL) {
        self.url = url
        self.document = PDFDocument(url: url)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(url.lastPathComponent)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let document {
                    Text("\(document.pageCount) pages")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)

            Divider()

            if let document {
                PDFDocumentView(document: document)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.slash")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Couldn’t Open PDF")
                        .font(.headline)
                    Text(url.lastPathComponent)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 700, minHeight: 600)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct PDFDocumentView: NSViewRepresentable {
    let document: PDFDocument

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .windowBackgroundColor
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document !== document {
            view.document = document
        }
    }
}
