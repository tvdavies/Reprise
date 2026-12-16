import AVFoundation

// Independent client for the installed virtual camera. Only examine format and timing.
#if !REPRISE_HOST
@main
#endif
final class Receiver: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private var timestamps = [Double]()
    private let session = AVCaptureSession()
    private let video = AVCaptureVideoDataOutput()
    static func main() throws {
        guard let device = AVCaptureDevice(uniqueID: Video.id), device.localizedName == Video.name else {
            print("Reprise Camera is not visible to AVFoundation.")
            exit(2)
        }
        print("Found Reprise Camera.")
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            print("The test client has no camera permission.")
            exit(3)
        }
        let receiver = Receiver()
        try receiver.start(device)
        withExtendedLifetime(receiver) { RunLoop.main.run(until: Date().addingTimeInterval(8)) }
        print("Timed out waiting for 60 virtual camera frames.")
        exit(4)
    }
    func start(_ device: AVCaptureDevice) throws {
        let input = try AVCaptureDeviceInput(device: device)
        session.addInput(input)
        session.addOutput(video)
        video.setSampleBufferDelegate(self, queue: DispatchQueue(label: "Reprise.test"))
        session.startRunning()
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let image = sample.imageBuffer, CVPixelBufferGetWidth(image) == Video.width,
              CVPixelBufferGetHeight(image) == Video.height else { print("Unexpected format"); exit(5) }
        let time = sample.presentationTimeStamp.seconds
        guard time.isFinite, time > (timestamps.last ?? -.infinity) else { print("Invalid timestamp"); exit(6) }
        timestamps.append(time)
        if timestamps.count == 60 {
            let fps = 59 / (time - timestamps[0])
            print(String(format: "Received 60 frames at 1280 × 720 with increasing timestamps, %.2f fps.", fps))
            exit(0)
        }
    }
}
