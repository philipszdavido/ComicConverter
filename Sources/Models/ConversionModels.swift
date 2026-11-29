import Foundation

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
