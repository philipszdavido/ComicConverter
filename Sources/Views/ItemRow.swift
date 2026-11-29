import AppKit
import SwiftUI

struct ItemRow: View {
    let item: ComicItem
    let canRemove: Bool
    let onRemove: () -> Void
    let onReadPDF: (URL) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color.accentColor.opacity(0.85))
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.url.lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                subtitle
            }

            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var subtitle: some View {
        switch item.status {
        case .pending:
            Text(item.sizeText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .working:
            Text("Converting…")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .done(let r):
            Text(r.message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        case .failed(let message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch item.status {
        case .pending:
            if canRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .help("Remove")
            }
        case .working:
            ProgressView().controlSize(.small)
        case .done(let r):
            HStack(spacing: 10) {
                if r.reveal.pathExtension.lowercased() == "pdf" {
                    Button {
                        onReadPDF(r.reveal)
                    } label: {
                        Image(systemName: "book.closed")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Read PDF in Comic Converter")
                }

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([r.reveal])
                } label: {
                    Image(systemName: "magnifyingglass.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Show in Finder")

                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}
