import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Model: ObservableObject {
    @Published var items: [ComicItem] = []
    @Published var mode: OutputMode = .pdf
    @Published var outputDir: URL? = nil
    @Published var isRunning = false
    @Published var targeted = false
    @Published var readingPDF: URL? = nil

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
