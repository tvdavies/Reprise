import Foundation
import CoreMediaIO
import IOKit.audio

final class Endpoint: NSObject, CMIOExtensionStreamSource {
    var stream: CMIOExtensionStream!
    let input: Bool
    weak var owner: Webcam?
    init(input: Bool, owner: Webcam) {
        self.input = input
        self.owner = owner
        super.init()
        stream = CMIOExtensionStream(localizedName: input ? "Reprise Input" : Video.name,
            streamID: UUID(uuidString: input ? "BFB40542-63C6-44C7-B2AB-8E99858D5974" : "D04EF755-D959-4833-B239-501FEE5E32B0")!,
            direction: input ? .sink : .source, clockType: .hostTime, source: self)
    }
    let formats = [CMIOExtensionStreamFormat(formatDescription: Video.format,
        maxFrameDuration: Video.frame, minFrameDuration: Video.frame, validFrameDurations: nil)]
    var availableProperties: Set<CMIOExtensionProperty> {
        var result: Set<CMIOExtensionProperty> = [.streamActiveFormatIndex, .streamFrameDuration]
        if input { result.formUnion([.streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup]) }
        return result
    }
    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let p = CMIOExtensionStreamProperties(dictionary: [:])
        p.activeFormatIndex = 0
        p.frameDuration = Video.frame
        if input { p.sinkBufferQueueSize = 1; p.sinkBuffersRequiredForStartup = 1 }
        return p
    }
    func setStreamProperties(_ properties: CMIOExtensionStreamProperties) throws {}
    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        !input || stream.streamingClients.isEmpty
    }
    func startStream() throws { if input { owner?.start() } else { owner?.viewerChanged(1) } }
    func stopStream() throws { if input { owner?.stop() } else { owner?.viewerChanged(-1) } }
}

final class Webcam: NSObject, CMIOExtensionDeviceSource {
    var device: CMIOExtensionDevice!
    private var source: Endpoint!
    private var sink: Endpoint!
    private var timer: DispatchSourceTimer?
    private var generation = 0
    private var pending = false

    override init() {
        super.init()
        device = CMIOExtensionDevice(localizedName: Video.name, deviceID: UUID(uuidString: Video.id)!,
            legacyDeviceID: Video.id, source: self)
        source = Endpoint(input: false, owner: self)
        sink = Endpoint(input: true, owner: self)
        try! device.addStream(source.stream)
        try! device.addStream(sink.stream)
    }
    private var viewers = 0
    private var viewerState: CMIOExtensionPropertyState<AnyObject> {
        CMIOExtensionPropertyState(value: (viewers > 0 ? "1" : "0") as NSString)
    }
    func viewerChanged(_ delta: Int) {
        let wasActive = viewers > 0
        viewers = max(0, viewers + delta)
        if wasActive != (viewers > 0) {
            device.notifyPropertiesChanged([Video.demand: viewerState])
        }
    }
    let availableProperties: Set<CMIOExtensionProperty> = [.deviceTransportType, .deviceModel, Video.demand]
    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let p = CMIOExtensionDeviceProperties(dictionary: [:])
        p.transportType = kIOAudioDeviceTransportTypeVirtual
        p.model = Video.name
        if properties.contains(Video.demand) { p.setPropertyState(viewerState, forProperty: Video.demand) }
        return p
    }
    func setDeviceProperties(_ properties: CMIOExtensionDeviceProperties) throws {}

    // Provider callbacks and the pump share the main queue. Allow only one outstanding read.
    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(4), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.read() }
        timer = t
        t.resume()
    }
    func stop() {
        timer?.cancel()
        timer = nil
        generation += 1
        pending = false
    }
    private func read() {
        guard !pending, let client = sink.stream.streamingClients.first else { return }
        pending = true
        let token = generation
        sink.stream.consumeSampleBuffer(from: client) { [weak self] sample, sequence, flags, more, error in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.pending = false
                guard let sample, error == nil else { return }
                let now = CMClockGetTime(CMClockGetHostTimeClock())
                let ns = UInt64(now.seconds * 1e9)
                if !self.source.stream.streamingClients.isEmpty, let pixels = sample.imageBuffer,
                   let frame = Video.sample(pixels, at: now) {
                    self.source.stream.send(frame, discontinuity: flags, hostTimeInNanoseconds: ns)
                }
                self.sink.stream.notifyScheduledOutputChanged(CMIOExtensionScheduledOutput(sequenceNumber: sequence, hostTimeInNanoseconds: ns))
                if more { self.read() }
            }
        }
    }
}

final class Provider: NSObject, CMIOExtensionProviderSource {
    let webcam = Webcam()
    var provider: CMIOExtensionProvider!
    override init() {
        super.init()
        provider = CMIOExtensionProvider(source: self, clientQueue: .main)
        try! provider.addDevice(webcam.device)
    }
    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) {}
    let availableProperties: Set<CMIOExtensionProperty> = [.providerManufacturer]
    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let p = CMIOExtensionProviderProperties(dictionary: [:])
        p.manufacturer = "Reprise"
        return p
    }
    func setProviderProperties(_ properties: CMIOExtensionProviderProperties) throws {}
}

let service = Provider()
#if CHECK_CAMERA
let endpoints = service.webcam.device.streams
precondition(endpoints.count == 2)
precondition(endpoints[0].direction == .source && endpoints[1].direction == .sink)
precondition(endpoints[1].source!.formats.first!.formatDescription.dimensions.width == 1280)
print("Camera provider, device, source and sink constructed.")
#else
CMIOExtensionProvider.startService(provider: service.provider)
dispatchMain()
#endif
