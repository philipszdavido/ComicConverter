import AppKit
import Foundation
import PDFKit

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
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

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
