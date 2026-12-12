import XCTest
@testable import Stomacher

/// Bildet Quick Look-utvidelsene viser i Filer.
final class PreviewTests: XCTestCase {
    func testPreviewKeepsPatternProportions() {
        var document = PatternDocument()
        document.width = 400
        document.height = 20
        let size = PatternPDFExporter.previewSize(document: document, fitting: CGSize(width: 200, height: 200))
        XCTAssertEqual(size, CGSize(width: 200, height: 10))
    }

    func testPreviewImageShowsPaintedCells() throws {
        var document = PatternDocument()
        document.technique = .satinStitch
        document.width = 10
        document.height = 10
        let swatch = try XCTUnwrap(document.palette.first { $0.hex.uppercased() == "#151515" })
        for y in 0..<10 {
            for x in 0..<10 {
                document.cells[GridCoordinate(x: x, y: y)] = swatch.id
            }
        }

        let image = PatternPDFExporter().previewImage(document: document, maximumSize: CGSize(width: 100, height: 100))
        XCTAssertEqual(image.size, CGSize(width: 100, height: 100))

        // Midtpunktet skal være mørkt (sort sateng), ikke hvit bakgrunn.
        let cgImage = try XCTUnwrap(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: -50, y: -50, width: 100, height: 100))
        XCTAssertLessThan(Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]), 150)
    }
}
