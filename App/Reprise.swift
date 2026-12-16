import SwiftUI
import AVFoundation
import SystemExtensions

final class Model: NSObject, ObservableObject, OSSystemExtensionRequestDelegate {
    let localPreview = Bundle.main.object(forInfoDictionaryKey: "RepriseLocalPreview") as? Bool == true
    let monitor = Monitor()
    let engine = Engine()
    private let viewers = ViewerMonitor()
    @Published var demand = ViewerMonitor.State.unavailable
    private var requesting = false
    private var activeInput: String?
    @Published var devices: [AVCaptureDevice] = []
    @Published var selected = ""
    @Published var mode = Loop.Mode.live
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var ready = false
    @Published var receiving = false
    @Published var connected = false
    @Published var message = "Waiting for camera access"
    @Published var setup = ""
    @Published var installing = false
    private var lastFrame = Date.distantPast
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        engine.preview = { [weak self] frame, live in
            if let frame { self?.monitor.show(frame, live: live) } else { self?.monitor.clear() }
        }
        engine.report = { [weak self] mode, position, duration, ready, connected in
            guard let self, self.activeInput != nil else { return }
            self.lastFrame = Date()
            if !self.receiving { self.receiving = true }
            if self.mode != mode { self.mode = mode }
            if self.ready != ready { self.ready = ready }
            if self.connected != connected { self.connected = connected }
            if self.position != position { self.position = position }
            if self.duration != duration { self.duration = duration }
        }
        engine.failure = { [weak self] error in self?.message = error }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification,
                     NSApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in self?.refresh()
            })
        }
        viewers.changed = { [weak self] state in
            guard let self else { return }
            self.demand = state
            NSLog("Reprise viewer state %@", String(describing: state))
            self.refresh()
        }
        // Recover from device replacement or a missed property notification.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.viewers.refresh()
            guard let self, self.receiving, Date().timeIntervalSince(self.lastFrame) > 2 else { return }
            self.receiving = false
            self.message = "Camera paused. Check the connection."
            self.monitor.clear()
        }
        if !localPreview && CommandLine.arguments.contains("--enable-camera") {
            DispatchQueue.main.async { self.install() }
        }
        viewers.refresh()
    }
    func refresh() {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        if permission == .notDetermined && demand == .watching && !requesting {
            requesting = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.requesting = false
                    self?.refresh()
                }
            }
        }
        if permission == .authorized {
            devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                mediaType: .video, position: .unspecified).devices.filter { $0.localizedName != Video.name && $0.uniqueID != Video.id }
            if !devices.contains(where: { $0.uniqueID == selected }) {
                let preference = UserDefaults.standard.string(forKey: "input")
                let pick = devices.first { $0.uniqueID == preference } ?? (preference == nil ? devices.first : nil)
                selected = pick?.uniqueID ?? ""
                if let pick { UserDefaults.standard.set(pick.uniqueID, forKey: "input") }
            }
        } else {
            devices = []
            selected = ""
        }
        reconcile()
    }
    func choose(_ id: String) {
        selected = id
        if !id.isEmpty { UserDefaults.standard.set(id, forKey: "input") }
        reconcile(retry: true)
    }
    private func reconcile(retry: Bool = false) {
        let input = demand == .watching ? devices.first { $0.uniqueID == selected } : nil
        NSLog("Reprise capture requested %d, input available %d", demand == .watching ? 1 : 0, input == nil ? 0 : 1)
        if input?.uniqueID != activeInput || (retry && input != nil) {
            activeInput = input?.uniqueID
            mode = .live
            receiving = false
            ready = false
            connected = false
            position = 0
            duration = 0
            monitor.clear()
            message = "Starting camera…"
            engine.select(input)
        }
        if demand != .watching {
            message = "Camera off. Select Reprise Camera in a video app to start."
        } else if AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
            message = "Allow Reprise to access your camera."
        } else if input == nil {
            message = devices.isEmpty ? "Connect a camera to begin." : "Choose a connected camera."
        }
    }

    func install() {
        guard Bundle.main.bundleURL.path.hasPrefix("/Applications/") else {
            setup = "Move Reprise to Applications and reopen it to enable the virtual camera."
            return
        }
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: "com.tvdavies.Reprise.Camera", queue: .main)
        request.delegate = self
        installing = true
        setup = "Enabling Reprise Camera…"
        OSSystemExtensionManager.shared.submitRequest(request)
    }
    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        setup = "Approve Reprise under General → Login Items & Extensions → Camera Extensions."
    }
    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        NSLog("Reprise activation failed: %@", error as NSError)
        setup = error.localizedDescription
        installing = false
    }
    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        setup = result == .completed ? "Camera enabled. Waiting for video…" : "Restart your Mac to finish setup."
        installing = false
    }
    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
                 withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }
}

struct Screen: NSViewRepresentable {
    let monitor: Monitor
    func makeNSView(context: Context) -> Monitor { monitor }
    func updateNSView(_ view: Monitor, context: Context) {}
}

struct Panel: View {
    @ObservedObject var model: Model
    var playing: Bool { model.mode == .playing }
    var recording: Bool { model.mode == .recording }
    var tint: Color { playing ? .cyan : recording ? .red : .mint }
    var body: some View {
        VStack(spacing: 13) {
            HStack {
                Image(systemName: "repeat").font(.title3.bold()).foregroundStyle(.mint)
                Text("Reprise").font(.headline)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            ZStack {
                Color.black
                Screen(monitor: model.monitor).scaleEffect(x: -1, y: 1).opacity(model.receiving ? 1 : 0)
                if model.receiving {
                    VStack {
                        HStack {
                            HStack(spacing: 6) {
                                Circle().fill(tint).frame(width: 7, height: 7)
                                Text(playing ? "LOOP" : recording ? "REC" : "LIVE").font(.caption.bold())
                            }.padding(.horizontal, 9).padding(.vertical, 5).background(.black.opacity(0.65), in: Capsule())
                            Spacer()
                            if playing || recording {
                                Text(String(format: "%.1f / %.1f s", model.position, recording ? 30 : model.duration))
                                    .monospacedDigit().padding(5).background(.black.opacity(0.65), in: Capsule())
                            }
                        }
                        Spacer()
                        if playing || recording {
                            ProgressView(value: min(1, model.position / (recording ? 30 : max(0.001, model.duration)))).tint(tint)
                        }
                    }.padding(10).foregroundStyle(.white)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "video.slash").font(.title)
                        Text(model.message).multilineTextAlignment(.center)
                        if AVCaptureDevice.authorizationStatus(for: .video) == .denied {
                            Button("Open Camera Settings") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                            }
                        } else if model.demand == .watching && !model.selected.isEmpty {
                            Button("Retry") { model.choose(model.selected) }
                        }
                    }.padding().foregroundStyle(.white)
                }
            }.frame(width: 352, height: 198).clipShape(RoundedRectangle(cornerRadius: 12))
            Picker("Camera", selection: Binding(get: { model.selected }, set: model.choose)) {
                if model.selected.isEmpty { Text("Select a camera").tag("") }
                ForEach(model.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }.disabled(playing || recording)
            Button { model.engine.click() } label: {
                Label(playing ? "Return to live" : recording ? "Start loop" : "Record loop",
                      systemImage: playing ? "video.fill" : recording ? "repeat" : "record.circle")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
            }.controlSize(.large).buttonStyle(.borderedProminent).tint(recording ? .red : .accentColor)
                .disabled(!model.receiving || (recording && !model.ready))
            Text(playing ? "The faint live image is visible only to you." :
                recording ? "Playback starts in reverse at 30 seconds or on click." : "Record up to 30 seconds. Audio stays live.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            if model.localPreview {
                Text("Preview build · Virtual camera requires Apple signing")
                    .font(.caption).foregroundStyle(.secondary)
            } else if model.demand == .idle {
                Label("Reprise Camera ready", systemImage: "video.badge.checkmark")
            } else if model.connected {
                Label("Reprise Camera connected", systemImage: "checkmark.circle.fill").foregroundStyle(.mint)
            } else if model.demand == .watching {
                Text("Reprise Camera in use · Waiting for video")
            } else {
                if !model.setup.isEmpty { Text(model.setup).font(.callout).fixedSize(horizontal: false, vertical: true) }
                Button("Enable virtual camera") { model.install() }.disabled(model.installing)
            }
        }.padding(16).frame(width: 384)
        .onAppear { model.engine.monitor(true) }
        .onDisappear { model.engine.monitor(false); model.monitor.clear() }
    }
}

@main
struct Reprise: App {
    init() {
        if CommandLine.arguments.contains("--test-output") {
            do { try Receiver.main() }
            catch { print("Camera check failed: \(error)"); exit(1) }
        }
    }
    @StateObject private var model = Model()
    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(systemName: model.mode == .playing ? "repeat" : model.mode == .recording ? "record.circle.fill" : "video.fill")
                .accessibilityLabel("Reprise")
        }.menuBarExtraStyle(.window)
    }
}
