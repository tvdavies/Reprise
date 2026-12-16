import AVFoundation
import AppKit

final class Monitor: NSView {
    let output = AVSampleBufferDisplayLayer()
    let ghost = AVSampleBufferDisplayLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for video in [output, ghost] {
            video.videoGravity = .resizeAspectFill
            layer?.addSublayer(video)
        }
        ghost.opacity = 0.38
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        output.frame = bounds
        ghost.frame = bounds
    }
    func show(_ sample: CMSampleBuffer, live: CMSampleBuffer?) {
        func display(_ sample: CMSampleBuffer, on layer: AVSampleBufferDisplayLayer) {
            let renderer = layer.sampleBufferRenderer
            if renderer.status == .failed { renderer.flush() }
            if renderer.isReadyForMoreMediaData { renderer.enqueue(sample) }
        }
        display(sample, on: output)
        ghost.isHidden = live == nil
        if let live { display(live, on: ghost) }
    }
    func clear() {
        for video in [output, ghost] { video.sampleBufferRenderer.flush(removingDisplayedImage: true) }
    }
}

final class Engine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let work = DispatchQueue(label: "Reprise.frames", qos: .userInteractive, autoreleaseFrequency: .workItem)
    private let session = AVCaptureSession()
    private let output: VideoOutput
    init(output: VideoOutput = Output()) {
        self.output = output
        super.init()
    }
    private let processor = Processor()
    private var loop = Loop()
    private var lastLoopFrame: CVPixelBuffer?
    private var returnTime = 0.0
    private var lastTime = -Double.infinity
    private var previewBusy = false
    private var previewing = false
    var report: ((Loop.Mode, Double, Double, Bool, Bool) -> Void)?
    var preview: ((CMSampleBuffer?, CMSampleBuffer?) -> Void)?
    var failure: ((String) -> Void)?

    func monitor(_ enabled: Bool) { work.async { self.previewing = enabled } }
    func click() {
        work.async {
            if self.loop.mode == .playing { self.returnTime = self.lastTime }
            else { self.lastLoopFrame = nil }
            self.loop.click()
        }
    }
    func select(_ device: AVCaptureDevice?) {
        work.async {
            self.session.stopRunning()
            self.session.inputs.forEach(self.session.removeInput)
            self.session.outputs.forEach(self.session.removeOutput)
            self.loop = Loop()
            self.lastLoopFrame = nil
            self.lastTime = -.infinity
            self.output.close()
            DispatchQueue.main.async { self.preview?(nil, nil) }
            guard let device else { return }
            do {
                let input = try AVCaptureDeviceInput(device: device)
                let video = AVCaptureVideoDataOutput()
                video.alwaysDiscardsLateVideoFrames = true
                guard self.session.canAddInput(input) else { throw Failure.unavailable }
                self.session.addInput(input)
                if self.session.canSetSessionPreset(.hd1280x720) { self.session.sessionPreset = .hd1280x720 }
                guard self.session.canAddOutput(video) else { throw Failure.unavailable }
                self.session.addOutput(video)
                video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:] as NSDictionary]
                if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
                    try device.lockForConfiguration()
                    device.activeVideoMinFrameDuration = Video.frame
                    device.activeVideoMaxFrameDuration = Video.frame
                    device.unlockForConfiguration()
                }
                video.setSampleBufferDelegate(self, queue: self.work)
                self.session.startRunning()
                if !self.session.isRunning { throw Failure.unavailable }
            } catch {
                DispatchQueue.main.async { self.failure?(error.localizedDescription) }
            }
        }
    }
    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Camera unavailable. Try another input." }
    }

    func captureOutput(_ captureOutput: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard session.outputs.first === captureOutput, let pixels = sample.imageBuffer else { return }
        process(pixels, at: sample.presentationTimeStamp.seconds)
    }

    func process(_ pixels: CVPixelBuffer, at time: Double) {
        guard time.isFinite, time - lastTime >= 0.030 else { return }
        lastTime = time
        guard let live = processor.fit(pixels) else { return }
        let playing = loop.mode == .playing
        let sent: CVPixelBuffer
        if playing {
            guard let frame = loop.playback(at: time), let decoded = processor.decode(frame) else { return }
            sent = decoded
            lastLoopFrame = decoded
        } else if let lastLoopFrame, time - returnTime < 0.1 {
            // Mix the current camera frame immediately, reaching full live in three frames.
            sent = processor.dissolve(from: lastLoopFrame, to: live, fraction: (time - returnTime) / 0.1) ?? live
        } else {
            lastLoopFrame = nil
            sent = live
        }
        let stamp = CMClockGetTime(CMClockGetHostTimeClock())
        guard let result = Video.sample(sent, at: stamp) else { return }
        let connected = output.send(result)
        if previewing && !previewBusy {
            previewBusy = true
            let overlay = playing ? Video.sample(live, at: stamp) : nil
            DispatchQueue.main.async {
                self.preview?(result, overlay)
                self.work.async { self.previewBusy = false }
            }
        }
        // Capture work follows delivery. No lookahead or recording queue on the live path.
        if loop.canAppend {
            if let data = processor.encode(live) { loop.append(data, at: time) }
            else { loop = Loop() }
        }
        let state = (loop.mode, loop.position, loop.duration, loop.ready, connected)
        DispatchQueue.main.async { self.report?(state.0, state.1, state.2, state.3, state.4) }
    }
}
