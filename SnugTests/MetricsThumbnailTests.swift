import XCTest
import UIKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Snug

final class MetricsThumbnailTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "MetricsThumbnailTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    /// RGBA8 pixels of an image, row 0 at the top.
    static func pixels(_ image: CGImage) -> [SIMD4<UInt8>] {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return stride(from: 0, to: buf.count, by: 4).map { SIMD4(buf[$0], buf[$0 + 1], buf[$0 + 2], buf[$0 + 3]) }
    }

    static func readPNG(_ url: URL) throws -> CGImage {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(src) as String?, UTType.png.identifier)
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    private func writeJPEG(width: Int, height: Int, to url: URL, fill: (CGContext) -> Void) throws {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        fill(ctx)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    @MainActor
    func testModelThumbnailIsSquareAndNotFlat() async throws {
        let src = try MetricsFixtures.triangleCubeUSDA(in: tmp, metersPerUnit: 0.01, size: 10)
        let usdz = tmp.appending(path: "model.usdz")
        try MetricsFixtures.writeUSDZ(from: src, to: usdz)
        let out = tmp.appending(path: "thumbnail.png")
        let image = try ScanThumbnail.renderModel(url: usdz)
        try ScanThumbnail.writePNG(image, to: out)

        let read = try Self.readPNG(out)
        XCTAssertEqual(read.width, 512)
        XCTAssertEqual(read.height, 512)
        let px = Self.pixels(read)
        let colours = Set(px).count
        print("model thumbnail: \(colours) distinct colours, \(try Data(contentsOf: out).count) bytes")
        XCTAssertGreaterThan(colours, 1, "flat image: the model did not render")
        // The corner is the thumbnail well colour; the centre is the model.
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, al: CGFloat = 0
        Theme.UIColors.thumbnailWell.getRed(&r, green: &g, blue: &b, alpha: &al)
        let corner = px[0], centre = px[256 * 512 + 256]
        XCTAssertEqual(Int(corner.x), Int((r * 255).rounded()), accuracy: 4)
        XCTAssertEqual(Int(corner.y), Int((g * 255).rounded()), accuracy: 4)
        XCTAssertEqual(Int(corner.z), Int((b * 255).rounded()), accuracy: 4)
        XCTAssertNotEqual(corner, centre)
        // Local check only: write the render for a visual look when the folder exists.
        let look = URL(fileURLWithPath: "/private/tmp/claude-503/-Users-makram-Swift-Snug/b08b64d7-bbee-40d1-bbe9-f9e3c2b7298d/scratchpad/style-capture")
        if FileManager.default.fileExists(atPath: look.path) {
            try? FileManager.default.copyItem(at: out, to: look.appending(path: "cube-\(UUID().uuidString.prefix(6)).png"))
        }
    }

    /// 800 x 400: left half red, right half blue. The centre square is x 200...600,
    /// so the thumbnail's left half is red and right half blue.
    func testImageThumbnailCentreCrop() throws {
        let url = tmp.appending(path: "a.jpg")
        try writeJPEG(width: 800, height: 400, to: url) { ctx in
            ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); ctx.fill(CGRect(x: 400, y: 0, width: 400, height: 400))
        }
        let image = try ScanThumbnail.renderImage(url: url)
        XCTAssertEqual(image.width, 512)
        XCTAssertEqual(image.height, 512)
        let px = Self.pixels(image)
        let left = px[256 * 512 + 64], right = px[256 * 512 + 448]
        XCTAssertGreaterThan(left.x, 200); XCTAssertLessThan(left.z, 50)
        XCTAssertGreaterThan(right.z, 200); XCTAssertLessThan(right.x, 50)
    }

    func testFirstImageByName() throws {
        let images = tmp.appending(path: "Images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try writeJPEG(width: 64, height: 64, to: images.appending(path: "IMG_0002.jpg")) { ctx in
            ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        try writeJPEG(width: 64, height: 64, to: images.appending(path: "IMG_0001.jpg")) { ctx in
            ctx.setFillColor(red: 0, green: 1, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        XCTAssertEqual(ScanThumbnail.firstImage(in: images)?.lastPathComponent, "IMG_0001.jpg")
        let px = Self.pixels(try ScanThumbnail.renderFirstImage(in: images))
        XCTAssertGreaterThan(px[0].y, 200)
        XCTAssertLessThan(px[0].z, 50)
    }
}
