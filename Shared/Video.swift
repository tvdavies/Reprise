import CoreMedia
import CoreMediaIO
import CoreVideo
import Foundation

enum Video {
    // Read-only Core Media I/O property, global scope and master element.
    static let demand = CMIOExtensionProperty(rawValue: "4cc_rpvu_glob_0000")
    static let name = "Reprise Camera"
    static let id = "32F62D78-68D8-4423-B58A-77D674E005BC"
    static let frame = CMTime(value: 1, timescale: 30)
    static let width = 1280, height = 720
    static let format: CMVideoFormatDescription = {
        var desc: CMVideoFormatDescription?
        precondition(CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCVPixelFormatType_32BGRA,
            width: Int32(width), height: Int32(height), extensions: nil, formatDescriptionOut: &desc) == 0)
        return desc!
    }()
    static func sample(_ pixels: CVPixelBuffer, at time: CMTime) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(duration: frame, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateForImageBuffer(allocator: nil, imageBuffer: pixels, dataReady: true,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: format, sampleTiming: &timing,
            sampleBufferOut: &sample) == noErr else { return nil }
        return sample
    }
}
