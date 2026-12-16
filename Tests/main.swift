import AVFoundation

var loop = Loop()
loop.click()
for index in 0..<4 { loop.append(Data([UInt8(index)]), at: 100 + Double(index) / 30) }
loop.click()
for (offset, expected) in [2,1,0,1,2,3,2,1,0].enumerated() {
    precondition(loop.playback(at: 100 + Double(offset + 4) / 30) == Data([UInt8(expected)]))
}
loop.click()
precondition(loop.mode == .live && loop.duration == 0 && !loop.ready)
loop.click()
for index in 0..<900 {
    loop.append(Data([UInt8(index % 256)]), at: Double(index) / 30)
    if index < 899 { precondition(loop.mode == .recording) }
}
precondition(loop.mode == .playing && loop.duration < 30)
precondition(loop.playback(at: 30) == Data([UInt8(898 % 256)]))
loop.click()
loop.click()
loop.append(Data([0]), at: 0)
loop.append(Data([1]), at: 0.1)
loop.append(Data([2]), at: 0.3)
loop.click()
precondition(loop.playback(at: 0.49) == Data([1]))
precondition(loop.playback(at: 0.61) == Data([0]))
print("Loop timing, endpoints, dropped frames, automatic playback and reset passed.")

let processor = Processor()
var pixel: CVPixelBuffer?
CVPixelBufferCreate(nil, Video.width, Video.height, kCVPixelFormatType_32BGRA,
                    [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary, &pixel)
let live = pixel!
CVPixelBufferLockBaseAddress(live, [])
for y in 0..<720 {
    let line = CVPixelBufferGetBaseAddress(live)!.advanced(by: y * CVPixelBufferGetBytesPerRow(live)).assumingMemoryBound(to: UInt8.self)
    for x in 0..<1280 {
        line[x*4] = UInt8(truncatingIfNeeded: x + y)
        line[x*4+1] = UInt8(truncatingIfNeeded: y)
        line[x*4+2] = UInt8(truncatingIfNeeded: x)
        line[x*4+3] = 255
    }
}
CVPixelBufferUnlockBaseAddress(live, [])
let encoded = processor.encode(live)!
print("Synthetic 720p frame size", encoded.count)
func measure(_ name: String, _ body: () -> Void) {
    var ms = [Double]()
    for i in 0..<130 {
        let start = DispatchTime.now().uptimeNanoseconds
        autoreleasepool { body() }
        if i >= 10 { ms.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6) }
    }
    ms.sort()
    print(name, "median", ms[60], "ms, p95", ms[114], "ms")
}
measure("Live sample preparation") {
    let fitted = processor.fit(live)!
    precondition(fitted === live)
    precondition(Video.sample(fitted, at: CMClockGetTime(CMClockGetHostTimeClock())) != nil)
}
measure("Recording encode") { precondition(processor.encode(live) != nil) }
measure("Loop decode") {
    let image = processor.decode(encoded)!
    CVPixelBufferLockBaseAddress(image, .readOnly)
    let p = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self)
    precondition(abs(Int(p[400+2]) - 100) < 10)
    CVPixelBufferUnlockBaseAddress(image, .readOnly)
}

var black: CVPixelBuffer?
CVPixelBufferCreate(nil, Video.width, Video.height, kCVPixelFormatType_32BGRA, nil, &black)
CVPixelBufferLockBaseAddress(black!, [])
let blackBytes = CVPixelBufferGetBaseAddress(black!)!.assumingMemoryBound(to: UInt32.self)
for i in 0..<(CVPixelBufferGetDataSize(black!) / 4) { blackBytes[i] = 0xff000000 }
CVPixelBufferUnlockBaseAddress(black!, [])
let blend = processor.dissolve(from: black!, to: live, fraction: 0.5)!
CVPixelBufferLockBaseAddress(blend, .readOnly)
let mixed = CVPixelBufferGetBaseAddress(blend)!.assumingMemoryBound(to: UInt8.self)[402]
CVPixelBufferUnlockBaseAddress(blend, .readOnly)
precondition(mixed > 0 && mixed < 100)
print("Return-to-live dissolve passed.")

final class FakeCamera: VideoOutput {
    var values: [UInt8] = []
    var previous = CMTime.zero
    func close() {}
    func send(_ sample: CMSampleBuffer) -> Bool {
        precondition(sample.presentationTimeStamp > previous)
        previous = sample.presentationTimeStamp
        let image = sample.imageBuffer!
        CVPixelBufferLockBaseAddress(image, .readOnly)
        values.append(CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self)[402])
        CVPixelBufferUnlockBaseAddress(image, .readOnly)
        return true
    }
}
let camera = FakeCamera()
let engine = Engine(output: camera)
func push(_ pixels: CVPixelBuffer, _ index: Int) {
    engine.work.sync { engine.process(pixels, at: Double(index) / 30) }
}
push(black!, 0)
engine.click()
push(black!, 1)
push(live, 2)
push(black!, 3)
engine.click()
push(black!, 4)
push(live, 5)
push(black!, 6)
engine.click()
push(black!, 7)
push(black!, 8)
push(black!, 9)
push(black!, 10)
let v = camera.values
precondition(v.count == 11 && v[0] == 0 && v[2] == 100 && v[4] > 90 && v[5] < 10 && v[6] > 90)
precondition(v[6] > v[7] && v[7] > v[8] && v[9] == 0 && v[10] == 0)
print("Frame pipeline passed. Output red channel:", v)
