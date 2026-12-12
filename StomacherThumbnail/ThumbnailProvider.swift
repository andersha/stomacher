import QuickLookThumbnailing
import UIKit

/// Miniatyrbilde av .stom-filer i Filer, så man ser mønsteret i stedet for et tekstikon.
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        do {
            let document = try PatternFileReader.read(request.fileURL)
            let size = PatternPDFExporter.previewSize(document: document, fitting: request.maximumSize)
            handler(QLThumbnailReply(contextSize: size, currentContextDrawing: {
                PatternPDFExporter().drawPreview(document: document, in: CGRect(origin: .zero, size: size))
                return true
            }), nil)
        } catch {
            handler(nil, error)
        }
    }
}

enum PatternFileReader {
    static func read(_ url: URL) throws -> PatternDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PatternDocument.self, from: Data(contentsOf: url))
    }
}
