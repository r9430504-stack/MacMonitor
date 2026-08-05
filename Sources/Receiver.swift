import AppKit
import Network
import CoreMedia
import AVFoundation

// ============================================================================
//  Приёмник (iMac): находит MacBook по Bonjour → принимает H.264 → показывает
// ============================================================================

final class ReceiverViewController: NSViewController {

    private let videoView = VideoDisplayView(frame: .zero)
    private let hint = NSTextField(labelWithString: "Ищу MacBook по кабелю…\nПроверь, что Маки соединены сетевым кабелем,\nи на MacBook выбрано «Это MacBook».")

    private var browser: NWBrowser?
    private var connection: NWConnection?
    private let netQueue = DispatchQueue(label: "receiver.net")

    private var buffer = [UInt8]()
    private var format: CMVideoFormatDescription?
    private var didAutoFull = false

    // звук
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var audioFormat: AVAudioFormat?

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 640))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor

        videoView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(videoView)

        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.alignment = .center
        hint.font = .systemFont(ofSize: 17)
        hint.textColor = .white
        hint.maximumNumberOfLines = 0
        root.addSubview(hint)

        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: root.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            videoView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hint.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])

        // клик по экрану — переключить полноэкранный режим
        root.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggleFull)))
        self.view = root
    }

    @objc private func toggleFull() { view.window?.toggleFullScreen(nil) }

    override func viewDidAppear() {
        super.viewDidAppear()
        startBrowsing()
    }

    private func setHint(_ text: String?) {
        DispatchQueue.main.async {
            self.hint.stringValue = text ?? ""
            self.hint.isHidden = (text == nil)
        }
    }

    // -- Поиск MacBook по Bonjour --
    private func startBrowsing() {
        let b = NWBrowser(for: .bonjour(type: kServiceType, domain: nil), using: makeNetParams())
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.connection == nil, let first = results.first else { return }
            self.connect(to: first.endpoint)
        }
        b.stateUpdateHandler = { [weak self] st in
            if case .failed(let e) = st { self?.setHint("Ошибка поиска: \(e.localizedDescription)") }
        }
        b.start(queue: netQueue)
        browser = b
    }

    private func connect(to endpoint: NWEndpoint) {
        setHint("Нашёл MacBook, подключаюсь…")
        let conn = NWConnection(to: endpoint, using: makeNetParams())
        conn.stateUpdateHandler = { [weak self] st in
            switch st {
            case .ready:  mlog("receiver: подключено к MacBook"); self?.setHint("Подключено. Жду картинку…")
            case .failed(let e): self?.setHint("Связь оборвалась: \(e.localizedDescription). Ищу заново…"); self?.reset()
            case .cancelled: self?.reset()
            default: break
            }
        }
        connection = conn
        conn.start(queue: netQueue)
        receiveLoop(conn)
    }

    private func reset() {
        connection = nil
        buffer.removeAll()
        format = nil
    }

    // -- Приём байтов --
    private func receiveLoop(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.appendAndParse(data) }
            if error != nil || isComplete { self.setHint("Соединение закрыто. Ищу MacBook заново…"); self.reset(); return }
            self.receiveLoop(conn)
        }
    }

    private func appendAndParse(_ data: Data) {
        buffer.append(contentsOf: data)
        var offset = 0
        while buffer.count - offset >= 5 {
            let type = buffer[offset]
            let len = (Int(buffer[offset+1]) << 24) | (Int(buffer[offset+2]) << 16) |
                      (Int(buffer[offset+3]) << 8) | Int(buffer[offset+4])
            let total = 5 + len
            if buffer.count - offset < total { break }
            let payload = Array(buffer[(offset+5)..<(offset+total)])
            handle(type: type, payload: payload)
            offset += total
        }
        if offset > 0 { buffer.removeFirst(offset) }
    }

    private func handle(type: UInt8, payload: [UInt8]) {
        if type == MsgType.params.rawValue {
            parseParams(payload)
        } else if type == MsgType.frame.rawValue {
            guard let fmt = format, let sb = makeSampleBuffer(avcc: Data(payload), format: fmt) else { return }
            DispatchQueue.main.async {
                self.hint.isHidden = true
                self.videoView.enqueue(sb)
                if !self.didAutoFull {          // первый кадр → сразу на весь экран
                    self.didAutoFull = true
                    mlog("receiver: ПЕРВЫЙ КАДР показан ✅")
                    self.view.window?.toggleFullScreen(nil)
                }
            }
        } else if type == MsgType.audio.rawValue {
            playAudio(payload)
        }
    }

    // --- Звук ---
    private func ensureAudio(sampleRate: Double, channels: AVAudioChannelCount) {
        guard audioFormat == nil,
              let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                      sampleRate: sampleRate, channels: channels, interleaved: false)
        else { return }
        audioFormat = fmt
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        do { try engine.start(); player.play(); mlog("receiver: ЗВУК запущен \(Int(sampleRate))Hz \(channels)ch ✅") }
        catch { mlog("receiver: ошибка звука: \(error)") }
    }

    private func playAudio(_ p: [UInt8]) {
        guard p.count >= 9 else { return }
        let sr = (UInt32(p[0]) << 24) | (UInt32(p[1]) << 16) | (UInt32(p[2]) << 8) | UInt32(p[3])
        let channels = Int(p[4])
        let frames = Int((UInt32(p[5]) << 24) | (UInt32(p[6]) << 16) | (UInt32(p[7]) << 8) | UInt32(p[8]))
        guard channels > 0, frames > 0, p.count >= 9 + channels * frames * 4 else { return }
        ensureAudio(sampleRate: Double(sr), channels: AVAudioChannelCount(channels))
        guard let fmt = audioFormat,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        var idx = 9
        let byteCount = frames * 4
        for ch in 0..<channels {
            guard let dst = buf.floatChannelData?[ch] else { break }
            p.withUnsafeBytes { raw in
                _ = memcpy(dst, raw.baseAddress!.advanced(by: idx), byteCount)
            }
            idx += byteCount
        }
        player.scheduleBuffer(buf, completionHandler: nil)
    }

    private func parseParams(_ p: [UInt8]) {
        guard p.count >= 2 else { return }
        let spsLen = (Int(p[0]) << 8) | Int(p[1]); var i = 2
        guard p.count >= i + spsLen + 2 else { return }
        let sps = Data(p[i..<i+spsLen]); i += spsLen
        let ppsLen = (Int(p[i]) << 8) | Int(p[i+1]); i += 2
        guard p.count >= i + ppsLen else { return }
        let pps = Data(p[i..<i+ppsLen])
        format = makeFormat(sps: sps, pps: pps)
    }
}
