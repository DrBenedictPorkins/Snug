import CoreGraphics
import Foundation
import ImageIO
import Metal
import SceneKit
import simd
import UIKit
import UniformTypeIdentifiers

enum ThumbnailError: LocalizedError {
    case noMetalDevice
    case sceneLoadFailed(String)
    case emptyScene
    case renderFailed
    case imageReadFailed
    case encodeFailed

    var errorDescription: String? {
        switch self {
        case .noMetalDevice: "No Metal device for off-screen rendering."
        case .sceneLoadFailed(let s): "The model could not be loaded for the thumbnail: \(s)"
        case .emptyScene: "The model has no visible geometry."
        case .renderFailed: "The thumbnail render produced no image."
        case .imageReadFailed: "The image could not be read."
        case .encodeFailed: "The thumbnail PNG could not be written."
        }
    }
}

/// Square PNG thumbnails for scan cards. Off-screen; no view is needed.
enum ScanThumbnail {
    static let pixelSize = 512
    /// Camera azimuth from +Z towards +X, and elevation above the horizontal.
    static let azimuthDegrees: Double = 45
    static let elevationDegrees: Double = 30
    static let fieldOfViewDegrees: Double = 30
    /// Bounding sphere fills 1 / margin of the frame height.
    static let margin: Double = 1.15
    /// Bump when the rendering changes; ScanPostProcessor re-renders model thumbnails that record another value.
    static let styleVersion = 2
    /// Ambient light intensity (SceneKit lumens; 1000 is neutral) on top of the default key light.
    static let ambientIntensity: CGFloat = 250

    // MARK: Model

    /// Renders the model at `url` (USDZ/USD) with SceneKit's SCNRenderer.
    /// The framing uses the scene's own bounds, so the file's units do not matter.
    static func renderModel(url: URL) throws -> CGImage {
        guard let device = MTLCreateSystemDefaultDevice() else { throw ThumbnailError.noMetalDevice }
        let scene: SCNScene
        do { scene = try SCNScene(url: url, options: nil) } catch {
            throw ThumbnailError.sceneLoadFailed(error.localizedDescription)
        }
        let (lo, hi) = scene.rootNode.boundingBox
        let min = SIMD3<Double>(Double(lo.x), Double(lo.y), Double(lo.z))
        let max = SIMD3<Double>(Double(hi.x), Double(hi.y), Double(hi.z))
        let size = max - min
        guard size.x.isFinite, size.y.isFinite, size.z.isFinite, simd_length(size) > 0 else {
            throw ThumbnailError.emptyScene
        }
        let center = (min + max) / 2
        let radius = simd_length(size) / 2

        let az = azimuthDegrees * .pi / 180, el = elevationDegrees * .pi / 180
        let dir = SIMD3<Double>(sin(az) * cos(el), sin(el), cos(az) * cos(el))
        let fov = fieldOfViewDegrees * .pi / 180
        let distance = radius * margin / sin(fov / 2)
        let eye = center + dir * distance

        let camera = SCNCamera()
        camera.fieldOfView = fieldOfViewDegrees
        camera.projectionDirection = .vertical
        camera.zNear = Swift.max(distance - radius * 2, distance * 0.01)
        camera.zFar = distance + radius * 2
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.simdPosition = SIMD3<Float>(eye)
        cameraNode.simdLook(at: SIMD3<Float>(center), up: [0, 1, 0], localFront: [0, 0, -1])
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = ambientIntensity
        scene.rootNode.addChildNode(ambient)
        scene.background.contents = Theme.UIColors.thumbnailWell

        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        renderer.autoenablesDefaultLighting = true
        // Upload geometry, textures and shaders before the snapshot.
        // Note: SceneKit polygon (quad) primitives rendered blank or partly in the
        // simulator, run to run; triangle meshes (Object Capture output) render
        // the same every time.
        guard renderer.prepare(scene, shouldAbortBlock: nil) else { throw ThumbnailError.renderFailed }
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: pixelSize, height: pixelSize),
                                      antialiasingMode: .multisampling4X)
        guard let cg = image.cgImage else { throw ThumbnailError.renderFailed }
        return try redraw(cg, crop: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    }

    // MARK: Image

    /// First image by file name, centre-cropped to a square, scaled to `pixelSize`.
    static func renderFirstImage(in folder: URL) throws -> CGImage {
        guard let url = firstImage(in: folder) else { throw ThumbnailError.imageReadFailed }
        return try renderImage(url: url)
    }

    static func firstImage(in folder: URL) -> URL? {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.first
    }

    static func renderImage(url: URL) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ThumbnailError.imageReadFailed }
        // Decode with the EXIF orientation applied; long side large enough that the
        // short side is at least pixelSize after the crop.
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard w > 0, h > 0 else { throw ThumbnailError.imageReadFailed }
        let long = Swift.max(w, h), short = Swift.min(w, h)
        let maxPixel = Swift.min(long, Int((Double(pixelSize) * Double(long) / Double(short)).rounded(.up)))
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            throw ThumbnailError.imageReadFailed
        }
        let side = Swift.min(decoded.width, decoded.height)
        let crop = CGRect(x: (decoded.width - side) / 2, y: (decoded.height - side) / 2, width: side, height: side)
        return try redraw(decoded, crop: crop)
    }

    /// Draws `crop` of `image` into a pixelSize x pixelSize sRGB bitmap.
    private static func redraw(_ image: CGImage, crop: CGRect) throws -> CGImage {
        guard let cropped = image.cropping(to: crop),
              let ctx = CGContext(data: nil, width: pixelSize, height: pixelSize, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ThumbnailError.renderFailed
        }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        guard let out = ctx.makeImage() else { throw ThumbnailError.renderFailed }
        return out
    }

    // MARK: Write

    static func writePNG(_ image: CGImage, to url: URL) throws {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw ThumbnailError.encodeFailed
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw ThumbnailError.encodeFailed }
        try (data as Data).write(to: url, options: .atomic)
    }
}
