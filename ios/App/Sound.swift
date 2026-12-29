// Records with the iPhone's own microphone and plays the English voice wherever it is wanted.
import AVFoundation
import UIKit

final class Sound: @unchecked Sendable {
    /// Messages to the page: open, route, pcm, paused, error, log.
    var tell: (String, Any) -> Void = { _, _ in }

    private struct Trouble: Error { let text: String }
    private let session = AVAudioSession.sharedInstance()
    private let queue = DispatchQueue(label: "sound", qos: .userInitiated)          // changing the sound setup can take a moment, the screen shouldn't wait for it
    private let voice = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var way = "pods"
    private var recording = false                                                   // the page wants the microphone
    private var running = false
    private var tapped = false
    private var round = 0
    private var settled = Date.distantPast
    private var bumps = 0                                                           // how often iOS has stopped the engine in a row
    private var tried = Date.distantPast
    private var broken = false                                                      // the last attempt to only play failed
    private var plain = false                                                       // echo removal doesn't hold on this phone
    private var there = false                                                       // headphones are connected, whether or not the voice gets there

    init() {
        observe(AVAudioSession.interruptionNotification) { me, note, _ in me.interrupted(note) }
        observe(AVAudioSession.routeChangeNotification) { me, note, at in me.rerouted(note, at) }
        observe(AVAudioSession.mediaServicesWereResetNotification) { me, _, _ in me.again("the sound service was reset") }
        observe(Notification.Name.AVAudioEngineConfigurationChange) { me, _, _ in me.changed() }
        observe(UIApplication.didBecomeActiveNotification) { me, _, _ in if me.recording, !me.engine.isRunning { me.again("back in the app") } }
    }

    private func observe(_ name: Notification.Name, _ act: @escaping (Sound, Notification, Date) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
            let at = Date()
            self?.queue.async { if let me = self { act(me, note, at) } }
        }
    }

    /// AVAudioEngine would end the app when the sound setup changes at the wrong moment, for example while headphones are connecting. Here that is an error like any other.
    private func safely(_ act: () throws -> Void) throws {
        var failed: Error?
        if let text = guarded({ do { try act() } catch { failed = error } }) { throw Trouble(text: text) }
        if let failed { throw failed }
    }

    // MARK: called by the page

    func open(way: String) {
        #if targetEnvironment(simulator)
        if test(way) { return }
        #endif
        queue.async {
            self.way = way
            self.recording = true
            self.plain = false
            AVAudioApplication.requestRecordPermission { allowed in
                self.queue.async {
                    guard self.recording else { return }
                    if allowed { self.start("opened") } else { self.recording = false; self.stop(); self.tell("error", ["name": "NotAllowedError", "message": "the microphone is not allowed"]) }
                }
            }
        }
    }

    /// Sound for the voice: Float32, mono, 24 kHz.
    func play(_ data: Data) {
        #if targetEnvironment(simulator)
        played += data.count / 4
        #endif
        queue.async {
            if !self.recording, !self.running || !self.engine.isRunning { self.onlyPlay() }
            let n = data.count / 4
            guard self.running, n > 0, let buffer = AVAudioPCMBuffer(pcmFormat: self.voice, frameCapacity: AVAudioFrameCount(n)) else { return }
            buffer.frameLength = AVAudioFrameCount(n)
            data.withUnsafeBytes { raw in _ = memcpy(buffer.floatChannelData![0], raw.baseAddress!, n * 4) }
            try? self.safely { self.player.scheduleBuffer(buffer) }
        }
    }

    func clear() { queue.async { if self.running, self.engine.isRunning { try? self.safely { self.player.stop(); self.player.play() } } } }

    func close() {
        queue.async {
            self.recording = false
            self.round += 1
            self.stop()
            try? self.session.setActive(false, options: .notifyOthersOnDeactivation)
            DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    // MARK: the sound setup

    private func start(_ why: String, tries: Int = 0) {
        round += 1
        let mine = round
        stop()
        do {
            try setUp()
            try safely(run)
            settled = Date()
            DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = true }
            tell("open", route(why))
        } catch {
            let text = (error as? Trouble)?.text ?? "\((error as NSError).domain) \((error as NSError).code) \(error.localizedDescription)"
            tell("log", "sound didn’t start (\(why)): \(text)")
            guard tries < 8 else { recording = false; tell("error", ["name": "NotReadableError", "message": text]); return }
            queue.asyncAfter(deadline: .now() + min(0.3 * pow(2, Double(tries)), 4)) { if self.recording, self.round == mine { self.start(why, tries: tries + 1) } }
        }
    }

    /// Bluetooth is allowed for playing only (A2DP), not for calls (HFP). So the AirPods can't offer their microphone, and the iPhone's own one records.
    private func setUp() throws {
        // Asking whether headphones are there takes a second. No need to if the sound already goes there.
        let known = way == "pods" && inHeadphones
        there = known || way == "pods" && headphonesThere()
        try record()
        if there, !wait({ self.inHeadphones }) {
            if known { there = headphonesThere(); try record() }
            if there, !wait({ self.inHeadphones }) { try secondWay() }
        }
        if session.currentRoute.inputs.first?.portType != .builtInMic, let own = session.availableInputs?.first(where: { $0.portType == .builtInMic }) { try session.setPreferredInput(own) }
    }

    private func record() throws {
        try session.setCategory(.playAndRecord, mode: .default, options: way == "ear" ? [] : [.allowBluetoothA2DP])
        try session.setActive(true)
        try session.overrideOutputAudioPort(way == "loud" ? .speaker : .none)
    }

    /// An app that only plays always gets connected headphones, so this tells whether there are any.
    private func headphonesThere() -> Bool {
        try? session.setCategory(.playback)
        try? session.setActive(true)
        return inHeadphones
    }

    /// Headphones are connected, but the voice doesn't get there. So calls are allowed as well, and the iPhone's microphone is chosen by name.
    private func secondWay() throws {
        tell("log", "the headphones are there, but with the microphone on: \(line)")
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, AVAudioSession.CategoryOptions(rawValue: 0x4)])      // 4: Bluetooth for calls, which newer and older tools name differently
        try session.setActive(true)
        if let own = session.availableInputs?.first(where: { $0.portType == .builtInMic }) { try session.setPreferredInput(own) }
        if wait({ self.inHeadphones && self.session.currentRoute.inputs.first?.portType == .builtInMic }) { return tell("log", "the second way works") }
        tell("log", "the second way gives: \(line)")
        try session.setPreferredInput(nil)
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP])
        try session.setActive(true)
        _ = wait { self.inHeadphones }
    }

    private func wait(_ done: () -> Bool) -> Bool {
        for _ in 0..<15 { if done() { return true }; Thread.sleep(forTimeInterval: 0.1) }
        return done()
    }
    private var inHeadphones: Bool { session.currentRoute.outputs.contains { ![.builtInSpeaker, .builtInReceiver].contains($0.portType) } }
    private var line: String {
        let name = { (p: [AVAudioSessionPortDescription]) in p.map { "\($0.portName) (\($0.portType.rawValue))" }.joined(separator: ", ") }
        return "in \(name(session.currentRoute.inputs)) | out \(name(session.currentRoute.outputs))"
    }

    private func run() throws {
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        let input = engine.inputNode
        if way == "loud", !plain { try input.setVoiceProcessingEnabled(true) }        // removes the voice from the recording. It also suppresses distant people, so only when the voice plays out loud
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: voice)
        try listen()
        engine.prepare()
        try engine.start()
        player.play()
        running = true
    }

    private func listen() throws {
        let input = engine.inputNode, from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0 else { throw Trouble(text: "no microphone") }
        let ear = Ear()
        tapped = true
        // No format given: right after headphones went in or out the reported one can be out of date, and iOS stops an app that insists on it.
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(from.sampleRate / 20), format: nil) { [weak self] buffer, _ in
            if let data = ear.hear(buffer) { self?.tell("pcm", data.base64EncodedString()) }
        }
    }

    /// Only the voice, without the microphone, for trying out voices.
    private func onlyPlay() {
        if running || broken, Date().timeIntervalSince(tried) < 1 { return }         // it stopped by itself or doesn't start. Not again for every little piece of the voice
        tried = Date()
        broken = false
        stop()
        do {
            try session.setCategory(.playback)
            try session.setActive(true)
            try safely {
                engine = AVAudioEngine()
                player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: voice)
                engine.prepare()
                try engine.start()
                player.play()
            }
            running = true
        } catch { broken = true; tell("log", "voice didn’t start: \((error as? Trouble)?.text ?? error.localizedDescription)") }
    }

    private func stop() {
        guard running else { return }
        running = false
        let heard = tapped
        tapped = false
        try? safely {
            if heard { engine.inputNode.removeTap(onBus: 0) }
            player.stop()
            engine.stop()
        }
    }

    // MARK: calls, Siri, headphones going in and out

    private func again(_ why: String) { if recording { start(why) } }

    private func interrupted(_ note: Notification) {
        guard recording, let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        if raw == AVAudioSession.InterruptionType.began.rawValue { tell("paused", true) } else { again("after an interruption") }
    }

    private func rerouted(_ note: Notification, _ at: Date) {
        guard recording else { return }
        let reason = AVAudioSession.RouteChangeReason(rawValue: note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0)
        // Starting causes such messages itself. Only later ones are about headphones really going in or out.
        if at.timeIntervalSince(settled) > 0.7, reason == .newDeviceAvailable || reason == .oldDeviceUnavailable { again(reason == .newDeviceAvailable ? "headphones connected" : "headphones gone") } else if running { tell("route", route("changed")) }
    }

    /// iOS stops the engine when the sound setup changes. Changes right after a start are its own doing, and it is only started anew if it really stopped.
    private func changed() {
        guard recording, running, !engine.isRunning else { return }
        let since = Date().timeIntervalSince(settled)
        bumps = since > 5 ? 1 : bumps + 1
        if way == "loud", !plain {                                                   // turning on echo removal is such a change. A new engine would run into it again, the same one doesn't
            if bumps < 4, resume() { return }
            plain = true
            tell("log", "echo removal doesn’t hold, going on without")
            return again("without echo removal")
        }
        if since > 0.5 { again("the sound setup changed") } else { queue.asyncAfter(deadline: .now() + 0.6) { if self.recording, self.running, !self.engine.isRunning { self.again("the sound setup changed") } } }
    }

    private func resume() -> Bool {
        do {
            try safely {
                engine.inputNode.removeTap(onBus: 0)
                tapped = false
                try listen()
                engine.prepare()
                try engine.start()
                player.play()
            }
        } catch { return false }
        settled = Date()
        return true
    }

    private func route(_ why: String) -> [String: Any] {
        let i = session.currentRoute.inputs.first, o = session.currentRoute.outputs.first
        return ["why": why, "input": i?.portName ?? "", "inputType": i?.portType.rawValue ?? "", "output": o?.portName ?? "", "outputType": o?.portType.rawValue ?? "",
                "rate": Int(session.sampleRate), "delay": Int(session.outputLatency * 1000), "there": there]
    }

    #if targetEnvironment(simulator)
    private var played = 0 { didSet { if played / 24_000 != oldValue / 24_000 { print("TEST voice", played / 24_000, "s") } } }
    // The simulator has no AirPods and the build machine no microphone: a recording takes its place.
    private func test(_ way: String) -> Bool {
        guard let path = ProcessInfo.processInfo.environment["TEST_PCM"], let all = FileManager.default.contents(atPath: path) else { return false }
        print("TEST open", way)
        round += 1
        let mine = round
        tell("open", ["why": "test", "input": "iPhone Microphone", "inputType": "MicrophoneBuiltIn", "output": "AirPods Pro", "outputType": "BluetoothA2DPOutput", "rate": 48000, "delay": 160])
        let feed = DispatchQueue(label: "test")
        func next(_ at: Int) {
            guard mine == self.round, at < all.count else { return }
            self.tell("pcm", all.subdata(in: at..<min(at + 6400, all.count)).base64EncodedString())
            feed.asyncAfter(deadline: .now() + 0.1) { next(at + 6400) }
        }
        feed.async { next(0) }
        return true
    }
    #endif
}

/// Turns what the microphone delivers into Float32, mono, 16 kHz.
private final class Ear: @unchecked Sendable {
    private let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var next: AVAudioPCMBuffer?

    func hear(_ buffer: AVAudioPCMBuffer) -> Data? {
        let n = Int(buffer.frameLength), rate = buffer.format.sampleRate
        if converter?.inputFormat.sampleRate != rate, let from = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) {
            converter = AVAudioConverter(from: from, to: to)
            converter?.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        }
        guard n > 0, let heard = buffer.floatChannelData, let converter, let one = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: AVAudioFrameCount(n)),
              let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(n) * to.sampleRate / rate) + 64) else { return nil }
        one.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { one.floatChannelData![0][i] = heard[0][i * buffer.stride] }      // the first channel. With echo removal there can be more, which are of no use here
        next = one
        converter.convert(to: out, error: nil) { _, status in
            guard let one = self.next else { status.pointee = .noDataNow; return nil }
            self.next = nil
            status.pointee = .haveData
            return one
        }
        guard out.frameLength > 0, let samples = out.floatChannelData?[0] else { return nil }
        return Data(bytes: samples, count: Int(out.frameLength) * 4)
    }
}
