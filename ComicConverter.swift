import SwiftUI
import PDFKit
import AppKit
import UniformTypeIdentifiers

// MARK: - Constants

enum AppInfo {
    static let name = "Comic Converter"
    static let author = "Nnamdi Chidume"
    static let authorURL = URL(string: "https://github.com/philipszdavido")!
    static let repoURL = URL(string: "https://github.com/philipszdavido/ComicConverter")!
}

// MARK: - Models

enum OutputMode: String, CaseIterable, Identifiable {
    case pdf = "PDF"
    case images = "Images"
    case both = "PDF + Images"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .pdf: return "Combine all pages into a single PDF."
        case .images: return "Extract the page images into a folder."
        case .both: return "Create a PDF and keep the extracted images."
        }
    }
}

struct ConversionResult {
    let message: String
    let reveal: URL
}

struct ComicItem: Identifiable {
    enum Status {
        case pending
        case working
        case done(ConversionResult)
        case failed(String)
    }

    let id = UUID()
    let url: URL
    let sizeText: String
    var status: Status = .pending

    init(url: URL) {
        self.url = url
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        self.sizeText = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

enum ComicError: LocalizedError {
    case extractionFailed(String)
    case noImages
    case pdfWriteFailed

    var errorDescription: String? {
        switch self {
        case .extractionFailed(let detail):
            let d = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Could not extract archive. \(d)"
        case .noImages:
            return "No images found in archive."
        case .pdfWriteFailed:
            return "Could not write the PDF."
        }
    }
}

// MARK: - Conversion logic

enum ComicConverter {
    static let archiveExts: Set<String> = ["cbz", "cbr", "cb7", "cbt", "zip", "rar", "7z"]
    static let imageExts: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "tif", "tiff", "bmp", "heic"]

    /// Runs on a background thread.
    static func process(archive: URL, mode: OutputMode, outputDir: URL?) throws -> ConversionResult {
        let fm = FileManager.default
        let destDir = outputDir ?? archive.deletingLastPathComponent()
        let base = archive.deletingPathExtension().lastPathComponent
        let keepImages = mode != .pdf

        let workDir: URL
        if keepImages {
            workDir = uniqueURL(in: destDir, name: base, ext: nil)
        } else {
            workDir = fm.temporaryDirectory.appendingPathComponent("ComicConverter-\(UUID().uuidString)")
        }
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        var succeeded = false
        defer {
            if !keepImages || !succeeded { try? fm.removeItem(at: workDir) }
        }

        try extract(archive, to: workDir)
        let images = imageFiles(in: workDir)
        guard !images.isEmpty else { throw ComicError.noImages }

        let result: ConversionResult
        if mode == .images {
            result = ConversionResult(
                message: "\(images.count) images saved to “\(workDir.lastPathComponent)”",
                reveal: workDir)
        } else {
            let pdfURL = uniqueURL(in: destDir, name: base, ext: "pdf")
            try makePDF(from: images, to: pdfURL)
            result = ConversionResult(
                message: "\(pdfURL.lastPathComponent) · \(images.count) pages",
                reveal: pdfURL)
        }
        succeeded = true
        return result
    }

    // MARK: Extraction

    /// Uses macOS's built-in bsdtar (libarchive), which reads ZIP and RAR.
    /// Falls back to `unar` if it is installed (brew install unar).
    static func extract(_ archive: URL, to dest: URL) throws {
        var errors: [String] = []

        let first = run("/usr/bin/bsdtar", ["-xf", archive.path, "-C", dest.path])
        if first.ok { return }
        errors.append(first.stderr)

        for tool in ["/opt/homebrew/bin/unar", "/usr/local/bin/unar"]
        where FileManager.default.isExecutableFile(atPath: tool) {
            let r = run(tool, ["-q", "-D", "-f", "-o", dest.path, archive.path])
            if r.ok { return }
            errors.append(r.stderr)
        }

        let hint = archive.pathExtension.lowercased().hasSuffix("r")
            ? " If this is a newer RAR file, try: brew install unar"
            : ""
        throw ComicError.extractionFailed((errors.last ?? "") + hint)
    }

    static func run(_ exe: String, _ args: [String]) -> (ok: Bool, stderr: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let errPipe = Pipe()
        p.standardError = errPipe
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let data = errPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(data: data, encoding: .utf8) ?? "")
    }

    // MARK: Images

    static func imageFiles(in dir: URL) -> [URL] {
        guard let en = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var files: [URL] = []
        for case let url as URL in en {
            guard imageExts.contains(url.pathExtension.lowercased()) else { continue }
            if url.pathComponents.contains("__MACOSX") { continue }
            if url.lastPathComponent.hasPrefix("._") { continue }
            files.append(url)
        }
        // Natural sort: page2 before page10
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    // MARK: PDF

    static func makePDF(from images: [URL], to output: URL) throws {
        let doc = PDFDocument()
        for url in images {
            autoreleasepool {
                if let img = NSImage(contentsOf: url), let page = PDFPage(image: img) {
                    doc.insert(page, at: doc.pageCount)
                }
            }
        }
        guard doc.pageCount > 0, doc.write(to: output) else {
            throw ComicError.pdfWriteFailed
        }
    }

    // MARK: Helpers

    static func uniqueURL(in dir: URL, name: String, ext: String?) -> URL {
        func make(_ n: String) -> URL {
            if let ext = ext {
                return dir.appendingPathComponent(n).appendingPathExtension(ext)
            }
            return dir.appendingPathComponent(n, isDirectory: true)
        }
        var candidate = make(name)
        var i = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = make("\(name) \(i)")
            i += 1
        }
        return candidate
    }
}

// MARK: - About panel

enum AboutPanel {
    static func show() {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineSpacing = 3

        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: para
        ]

        func link(_ text: String, _ url: URL) -> NSAttributedString {
            var attrs = base
            attrs[.link] = url
            return NSAttributedString(string: text, attributes: attrs)
        }

        let credits = NSMutableAttributedString()
        credits.append(NSAttributedString(
            string: "Convert comic archives (CBZ, CBR) into PDFs.\n\nCreated by ",
            attributes: base))
        credits.append(link(AppInfo.author, AppInfo.authorURL))
        credits.append(NSAttributedString(string: "\n", attributes: base))
        credits.append(link("github.com/philipszdavido/ComicConverter", AppInfo.repoURL))

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: AppInfo.name,
            .applicationVersion: "1.0",
            .version: "1",
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - View model

@MainActor
final class Model: ObservableObject {
    @Published var items: [ComicItem] = []
    @Published var mode: OutputMode = .pdf
    @Published var outputDir: URL? = nil
    @Published var isRunning = false
    @Published var targeted = false

    var pendingCount: Int {
        items.filter {
            switch $0.status {
            case .done: return false
            default: return true
            }
        }.count
    }

    func add(_ urls: [URL]) {
        for u in urls {
            let ext = u.pathExtension.lowercased()
            guard ComicConverter.archiveExts.contains(ext) else { continue }
            guard !items.contains(where: { $0.url == u }) else { continue }
            items.append(ComicItem(url: u))
        }
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    func clear() {
        items.removeAll()
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowsOtherFileTypes = true
        var types: [UTType] = [.zip]
        for e in ComicConverter.archiveExts {
            if let t = UTType(filenameExtension: e) { types.append(t) }
        }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func chooseOutputDir() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK { outputDir = panel.url }
    }

    func convertAll() {
        guard !isRunning else { return }
        isRunning = true
        let mode = self.mode
        let outDir = self.outputDir

        Task {
            for id in items.map(\.id) {
                guard let idx = items.firstIndex(where: { $0.id == id }) else { continue }
                if case .done = items[idx].status { continue }
                items[idx].status = .working
                let url = items[idx].url

                let result = await Task.detached(priority: .userInitiated) { () -> Result<ConversionResult, Error> in
                    Result { try ComicConverter.process(archive: url, mode: mode, outputDir: outDir) }
                }.value

                if let i = items.firstIndex(where: { $0.id == id }) {
                    switch result {
                    case .success(let r): items[i].status = .done(r)
                    case .failure(let e): items[i].status = .failed(e.localizedDescription)
                    }
                }
            }
            isRunning = false
        }
    }
}

// MARK: - Views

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
    }

    // MARK: Header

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

    // MARK: File area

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
                        ItemRow(item: item, canRemove: !model.isRunning) {
                            model.remove(item.id)
                        }
                        if item.id != model.items.last?.id {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
            }
        }
    }

    // MARK: Controls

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

struct ItemRow: View {
    let item: ComicItem
    let canRemove: Bool
    let onRemove: () -> Void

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

// MARK: - App

@main
struct ComicConverterApp: App {
    var body: some Scene {
        WindowGroup(AppInfo.name) {
            ContentView()
        }
        .defaultSize(width: 680, height: 640)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppInfo.name)") { AboutPanel.show() }
            }
            CommandGroup(replacing: .help) {
                Button("\(AppInfo.name) on GitHub") {
                    NSWorkspace.shared.open(AppInfo.repoURL)
                }
            }
        }
    }
}
