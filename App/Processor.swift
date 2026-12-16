import AVFoundation
import CoreImage

final class Processor {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let color = CGColorSpaceCreateDeviceRGB()
    private let bounds = CGRect(x: 0, y: 0, width: Video.width, height: Video.height)
    private var pool: CVPixelBufferPool?
    init() {
        let options: [CFString: Any] = [kCVPixelBufferWidthKey: Video.width, kCVPixelBufferHeightKey: Video.height,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary]
        CVPixelBufferPoolCreate(nil, nil, options as CFDictionary, &pool)
    }
    private func render(_ image: CIImage) -> CVPixelBuffer? {
        var result: CVPixelBuffer?
        let limit = [kCVPixelBufferPoolAllocationThresholdKey: 12] as CFDictionary
        guard let pool, CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &result) == 0,
              let result else { return nil }
        context.render(image, to: result, bounds: bounds, colorSpace: color)
        return result
    }
    func fit(_ pixels: CVPixelBuffer) -> CVPixelBuffer? {
        if CVPixelBufferGetWidth(pixels) == Video.width && CVPixelBufferGetHeight(pixels) == Video.height &&
            CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA { return pixels }
        let image = CIImage(cvPixelBuffer: pixels)
        let scale = max(bounds.width / image.extent.width, bounds.height / image.extent.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return render(scaled.transformed(by: CGAffineTransform(translationX: bounds.midX - scaled.extent.midX,
                                                               y: bounds.midY - scaled.extent.midY)))
    }
    func dissolve(from last: CVPixelBuffer, to live: CVPixelBuffer, fraction: Double) -> CVPixelBuffer? {
        let image = CIImage(cvPixelBuffer: last).applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: CIImage(cvPixelBuffer: live), kCIInputTimeKey: fraction
        ])
        return render(image)
    }
    func encode(_ pixels: CVPixelBuffer) -> Data? {
        context.jpegRepresentation(of: CIImage(cvPixelBuffer: pixels), colorSpace: color,
            options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.9])
    }
    func decode(_ data: Data) -> CVPixelBuffer? {
        guard let image = CIImage(data: data) else { return nil }
        return render(image)
    }
}
