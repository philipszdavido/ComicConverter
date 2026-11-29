import SwiftUI
import PDFKit
import AppKit
import UniformTypeIdentifiers

// MARK: - Models

enum OutputMode: String, CaseIterable, Identifiable {
    case pdf = "Convert to PDF"
    case images = "Extract images"
    case both = "PDF + keep images"
    var id: String { rawValue }
}

struct ComicItem: Identifiable {
    enum Status {
        case pending, working, done(String), failed(String)
    }
    let id = UUID()
    let url: URL
    var status: Status = .pending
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

    /// Runs on a background thread. Returns a short success message.
    static func process(archive: URL, mode: OutputMode, outputDir: URL?) throws -> String {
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

        var message: String
        if mode == .images {
            message = "\(images.count) images saved to \(workDir.lastPathComponent)/"
        } else {
            let pdfURL = uniqueURL(in: destDir, name: base, ext: "pdf")
            try makePDF(from: images, to: pdfURL)
            message = "\(pdfURL.lastPathComponent) (\(images.count) pages)"
        }
        succeeded = true
        return message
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

// MARK: - View model

@MainActor
final class Model: ObservableObject {
    @Published var items: [ComicItem] = []
    @Published var mode: OutputMode = .pdf
    @Published var outputDir: URL? = nil
    @Published var isRunning = false
    @Published var targeted = false

    func add(_ urls: [URL]) {
        for u in urls {
            let ext = u.pathExtension.lowercased()
            guard ComicConverter.archiveExts.contains(ext) else { continue }
            guard !items.contains(where: { $0.url == u }) else { continue }
            items.append(ComicItem(url: u))
        }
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

                let result = await Task.detached(priority: .userInitiated) { () -> Result<String, Error> in
                    Result { try ComicConverter.process(archive: url, mode: mode, outputDir: outDir) }
                }.value

                if let i = items.firstIndex(where: { $0.id == id }) {
                    switch result {
                    case .success(let msg): items[i].status = .done(msg)
                    case .failure(let err): items[i].status = .failed(err.localizedDescription)
                    }
                }
            }
            isRunning = false
        }
    }
}

// MARK: - UI

struct ContentView: View {
    @StateObject private var model = Model()

    var body: some View {
        VStack(spacing: 14) {
            dropArea

            Picker("", selection: $model.mode) {
                ForEach(OutputMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                Text("Save to:").foregroundStyle(.secondary)
                Text(model.outputDir?.path ?? "Same folder as each file")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Choose…") { model.chooseOutputDir() }
                if model.outputDir != nil {
                    Button("Reset") { model.outputDir = nil }
                }
            }

            HStack {
                Button("Add Files…") { model.chooseFiles() }
                Button("Clear") { model.items.removeAll() }
                    .disabled(model.items.isEmpty || model.isRunning)
                Spacer()
                if model.isRunning { ProgressView().controlSize(.small) }
                Button("Convert") { model.convertAll() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.items.isEmpty || model.isRunning)
            }
        }
        .padding(18)
        .frame(minWidth: 560, minHeight: 440)
    }

    private var dropArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    model.targeted ? Color.accentColor : Color.secondary.opacity(0.4),
                    style: StrokeStyle(lineWidth: 2, dash: [7])
                )

            if model.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Drop .cbz / .cbr files here")
                        .foregroundStyle(.secondary)
                }
            } else {
                List {
                    ForEach(model.items) { item in
                        HStack {
                            Image(systemName: "book.closed")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.url.lastPathComponent).lineLimit(1)
                                statusText(item.status)
                            }
                            Spacer()
                            if !model.isRunning {
                                Button {
                                    model.items.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .padding(6)
            }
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

    @ViewBuilder
    private func statusText(_ s: ComicItem.Status) -> some View {
        switch s {
        case .pending:
            Text("Ready").font(.caption).foregroundStyle(.secondary)
        case .working:
            Text("Working…").font(.caption).foregroundStyle(.secondary)
        case .done(let m):
            Text("✓ \(m)").font(.caption).foregroundStyle(.green)
        case .failed(let m):
            Text("✗ \(m)").font(.caption).foregroundStyle(.red)
        }
    }
}

// MARK: - App

@main
struct ComicConverterApp: App {
    var body: some Scene {
        WindowGroup("Comic Converter") {
            ContentView()
        }
    }
}
