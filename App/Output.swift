import CoreMediaIO
import Foundation

protocol VideoOutput {
    func close()
    func send(_ sample: CMSampleBuffer) -> Bool
}

final class Output: VideoOutput {
    private let localPreview = Bundle.main.object(forInfoDictionaryKey: "RepriseLocalPreview") as? Bool == true
    private var device: CMIODeviceID = 0
    private var stream: CMIOStreamID = 0
    private var queue: CMSimpleQueue?
    private var lastAttempt = -Double.infinity
    private var lastWrite = 0.0

    private static func ids(_ object: CMIOObjectID, _ selector: CMIOObjectPropertySelector,
                     _ scope: CMIOObjectPropertyScope = CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal)) -> [UInt32] {
        var address = CMIOObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == 0, size > 0 else { return [] }
        var result = [UInt32](repeating: 0, count: Int(size) / 4)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, &result) == 0 else { return [] }
        return result
    }
    static func findDevice() -> CMIODeviceID? {
        for id in ids(CMIOObjectID(kCMIOObjectSystemObject), CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices)) {
            var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: 0)
            var uid: Unmanaged<CFString>?
            var used: UInt32 = 0
            guard CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout.size(ofValue: uid)), &used, &uid) == 0,
                  let name = uid?.takeRetainedValue() as String?, name.uppercased() == Video.id else { continue }
            return id
        }
        return nil
    }
    private func connect() {
        guard let id = Self.findDevice(),
              let sink = Self.ids(id, CMIOObjectPropertySelector(kCMIODevicePropertyStreams),
                                 CMIOObjectPropertyScope(kCMIODevicePropertyScopeOutput)).first else { return }
        var buffers: Unmanaged<CMSimpleQueue>?
        guard CMIOStreamCopyBufferQueue(sink, { _,_,_ in }, nil, &buffers) == 0,
              let q = buffers?.takeRetainedValue(), CMIODeviceStartStream(id, sink) == 0 else { return }
        device = id
        stream = sink
        queue = q
    }
    func close() {
        if queue != nil { CMIODeviceStopStream(device, stream) }
        queue = nil
        lastAttempt = -.infinity
    }
    func send(_ sample: CMSampleBuffer) -> Bool {
        guard !localPreview else { return false }
        let now = sample.presentationTimeStamp.seconds
        if queue == nil, now - lastAttempt >= 2 {
            lastAttempt = now
            connect()
            lastWrite = now
        }
        guard let queue else { return false }
        if now - lastWrite > 2 { close(); return false }
        guard CMSimpleQueueGetCount(queue) == 0 else { return true }
        let retained = Unmanaged.passRetained(sample)
        if CMSimpleQueueEnqueue(queue, element: retained.toOpaque()) != 0 {
            retained.release()
            return false
        }
        lastWrite = now
        return true
    }
    deinit { close() }
}

// The sink belongs to Reprise itself. Only source-stream clients count as viewers.
final class ViewerMonitor {
    enum State { case unavailable, idle, watching }
    private var address = CMIOObjectPropertyAddress(mSelector: 0x72707675, // rpvu
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: 0)
    private var device: CMIODeviceID?
    private lazy var listener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }
    var changed: ((State) -> Void)?
    private(set) var state: State?

    func refresh() {
        let found = Output.findDevice()
        if device != found {
            if let device { CMIOObjectRemovePropertyListenerBlock(device, &address, .main, listener) }
            device = found
            if let device { CMIOObjectAddPropertyListenerBlock(device, &address, .main, listener) }
        }
        let next = read()
        if next != state {
            state = next
            changed?(next)
        }
    }
    private func read() -> State {
        guard let device else { return .unavailable }
        var value: Unmanaged<CFString>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout.size(ofValue: value))
        guard CMIOObjectGetPropertyData(device, &address, 0, nil, size, &used, &value) == 0,
              used == size, let string = value?.takeRetainedValue() as String? else { return .unavailable }
        return string == "1" ? .watching : .idle
    }
    deinit {
        if let device { CMIOObjectRemovePropertyListenerBlock(device, &address, .main, listener) }
    }
}
