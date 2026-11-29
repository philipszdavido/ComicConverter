import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = Model()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            fileArea
                .padding(20)
            Divider()
            controls
                .padding(20)
        }
        .frame(minWidth: 640, minHeight: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: Binding(
            get: { model.readingPDF != nil },
            set: { if !$0 { model.readingPDF = nil } }
        )) {
            if let url = model.readingPDF {
                PDFReaderView(url: url)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name)
                    .font(.system(size: 18, weight: .semibold))
                Text("Turn CBZ and CBR comics into PDFs.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var fileArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(model.targeted
                      ? Color.accentColor.opacity(0.08)
                      : Color(nsColor: .controlBackgroundColor))

            if model.items.isEmpty {
                emptyState
            } else {
                fileList
            }

            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    model.targeted ? Color.accentColor : Color.primary.opacity(0.12),
                    style: StrokeStyle(lineWidth: model.targeted ? 2 : 1,
                                       dash: model.items.isEmpty ? [6, 5] : [])
                )
                .allowsHitTesting(false)
        }
        .frame(maxHeight: .infinity)
        .onDrop(of: [UTType.fileURL], isTargeted: $model.targeted) { providers in
            for p in providers {
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let u = item as? URL {
                        url = u
                    }
                    if let url = url {
                        Task { @MainActor in model.add([url]) }
                    }
                }
            }
            return true
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text("Drop comic files here")
                .font(.system(size: 15, weight: .medium))
            Text("Supports .cbz and .cbr")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Button("Choose Files…") { model.chooseFiles() }
                .controlSize(.regular)
                .padding(.top, 4)
        }
    }

    private var fileList: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.items.count == 1 ? "1 file" : "\(model.items.count) files")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add…") { model.chooseFiles() }
                    .buttonStyle(.borderless)
                    .disabled(model.isRunning)
                Button("Clear") { model.clear() }
                    .buttonStyle(.borderless)
                    .disabled(model.isRunning)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.items) { item in
                        ItemRow(
                            item: item,
                            canRemove: !model.isRunning,
                            onRemove: { model.remove(item.id) },
                            onReadPDF: { model.readingPDF = $0 }
                        )
                        if item.id != model.items.last?.id {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Output")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("", selection: $model.mode) {
                    ForEach(OutputMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(model.mode.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Save to")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .foregroundStyle(.secondary)
                        Text(model.outputDir?.path ?? "Same folder as each comic")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .font(.system(size: 12))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )

                    Button("Change…") { model.chooseOutputDir() }
                    if model.outputDir != nil {
                        Button("Reset") { model.outputDir = nil }
                    }
                }
            }

            HStack {
                Text(statusSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.trailing, 4)
                }
                Button {
                    model.convertAll()
                } label: {
                    Text(convertTitle)
                        .frame(minWidth: 110)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.pendingCount == 0 || model.isRunning)
            }
        }
    }

    private var convertTitle: String {
        if model.isRunning { return "Converting…" }
        switch model.mode {
        case .images: return "Extract"
        default: return "Convert"
        }
    }

    private var statusSummary: String {
        if model.items.isEmpty { return "Add files to get started." }
        if model.isRunning { return "Working…" }
        let pending = model.pendingCount
        if pending == 0 { return "All done." }
        return pending == 1 ? "1 file ready" : "\(pending) files ready"
    }
}
