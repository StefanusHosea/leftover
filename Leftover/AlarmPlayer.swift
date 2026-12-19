import AVFoundation
import CoreAudio

final class AlarmPlayer {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var enforceTimer: Timer?
    private var configObserver: NSObjectProtocol?

    private var savedDevice: AudioDeviceID?
    private var savedVolumes: [UInt32: Float32] = [:]
    private var savedMutes: [UInt32: UInt32] = [:]

    private var phase: Double = 0
    private var clock: Double = 0
    private let sampleRate: Double = 44_100

    private(set) var isPlaying = false

    // MARK: Public

    func start() {
        guard !isPlaying else { return }
        isPlaying = true

        savedDevice = defaultOutputDevice()
        if let builtIn = builtInOutputDevice(), builtIn != savedDevice {
            setDefaultOutputDevice(builtIn)
        }
        saveLevels()
        forceMaxLevels()
        buildEngine()

        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.enforce() }
        RunLoop.main.add(t, forMode: .common)
        enforceTimer = t

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in self?.restartEngineIfNeeded() }
    }

    func stop() {
        guard isPlaying else { return }
        isPlaying = false
        enforceTimer?.invalidate(); enforceTimer = nil
        if let o = configObserver { NotificationCenter.default.removeObserver(o); configObserver = nil }
        engine.stop()
        if let node = sourceNode { engine.detach(node); sourceNode = nil }
        restoreLevels()
        if let dev = savedDevice { setDefaultOutputDevice(dev) }
        savedDevice = nil
    }

    // MARK: Engine

    private func buildEngine() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frames, bufferList in
            guard let self else { return noErr }
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            for frame in 0..<Int(frames) {
                // Triangle sweep 750-1650 Hz, 1.6 sweeps per second.
                let ramp = (self.clock * 1.6).truncatingRemainder(dividingBy: 1)
                let tri = abs(ramp * 2 - 1)
                let freq = 750 + 900 * tri
                self.phase += 2 * Double.pi * freq / self.sampleRate
                if self.phase > 2 * Double.pi { self.phase -= 2 * Double.pi }
                self.clock += 1 / self.sampleRate
                // Soft clipping pushes the sine toward a square wave for higher perceived loudness.
                let sample = Float(tanh(3.0 * sin(self.phase)) / tanh(3.0))
                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = sample
                }
            }
            return noErr
        }
        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 1.0
        engine.prepare()
        try? engine.start()
    }

    private func restartEngineIfNeeded() {
        guard isPlaying else { return }
        if !engine.isRunning { try? engine.start() }
    }

    private func enforce() {
        guard isPlaying else { return }
        if let builtIn = builtInOutputDevice(), defaultOutputDevice() != builtIn {
            setDefaultOutputDevice(builtIn)
        }
        forceMaxLevels()
        engine.mainMixerNode.outputVolume = 1.0
        restartEngineIfNeeded()
    }

    // MARK: Levels

    private let elements: [UInt32] = [0, 1, 2]

    private func saveLevels() {
        let dev = defaultOutputDevice()
        for el in elements {
            if let v: Float32 = getValue(dev, kAudioDevicePropertyVolumeScalar, el) { savedVolumes[el] = v }
            if let m: UInt32 = getValue(dev, kAudioDevicePropertyMute, el) { savedMutes[el] = m }
        }
    }

    private func forceMaxLevels() {
        let dev = defaultOutputDevice()
        for el in elements {
            setValue(dev, kAudioDevicePropertyMute, el, UInt32(0))
            setValue(dev, kAudioDevicePropertyVolumeScalar, el, Float32(1.0))
        }
    }

    private func restoreLevels() {
        let dev = defaultOutputDevice()
        for (el, v) in savedVolumes { setValue(dev, kAudioDevicePropertyVolumeScalar, el, v) }
        for (el, m) in savedMutes { setValue(dev, kAudioDevicePropertyMute, el, m) }
        savedVolumes = [:]; savedMutes = [:]
    }

    // MARK: CoreAudio helpers

    private func address(_ selector: AudioObjectPropertySelector, _ element: UInt32,
                         scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private func getValue<T>(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ element: UInt32) -> T? {
        var addr = address(selector, element)
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        let raw = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { raw.deallocate() }
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, raw) == noErr else { return nil }
        return raw.pointee
    }

    private func setValue<T>(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ element: UInt32, _ value: T) {
        var addr = address(selector, element)
        guard AudioObjectHasProperty(dev, &addr) else { return }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue else { return }
        var v = value
        _ = withUnsafePointer(to: &v) {
            AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
    }

    private func defaultOutputDevice() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private func setDefaultOutputDevice(_ id: AudioDeviceID) {
        var dev = id
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil,
                                   UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
    }

    private func builtInOutputDevice() -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.first { transportType($0) == kAudioDeviceTransportTypeBuiltIn && hasOutput($0) }
    }

    private func transportType(_ dev: AudioDeviceID) -> UInt32 {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value)
        return value
    }

    private func hasOutput(_ dev: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                              mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, raw) == noErr else { return false }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) } > 0
    }
}
