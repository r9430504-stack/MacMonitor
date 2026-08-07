import AppKit
import Network
import CoreMedia
import AVFoundation    // used here to play the audio (AVAudioEngine) · для воспроизведения звука

// ============================================================================
//  THE RECEIVER (iMac).
//  Finds the MacBook over the cable → receives H.264 frames → shows them
//  full-screen. Also plays the incoming audio.
//
//  ПРИЁМНИК (iMac). Находит MacBook по кабелю → принимает кадры → показывает
//  на весь экран. И проигрывает пришедший звук.
// ============================================================================

final class ReceiverViewController: NSViewController {

    private let videoView = VideoDisplayView(frame: .zero)      // draw video here · сюда рисуем видео
    private let dim = NSView()                                  // dimming overlay for "brightness" · затемнение для «яркости»
    private let hint = NSTextField(labelWithString: t(
        "Ищу MacBook по кабелю…\nПроверь, что Маки соединены сетевым кабелем,\nи на MacBook выбрано «Это MacBook».",
        "Looking for the MacBook over the cable…\nMake sure the Macs are joined by a network cable\nand “This MacBook” is selected on the MacBook."))   // hint shown until the picture arrives · подсказка

    private var browser: NWBrowser?                            // finds the MacBook in the network · «искалка»
    private var connection: NWConnection?                      // connection to the MacBook · соединение
    private let netQueue = DispatchQueue(label: "receiver.net")   // background thread for networking · поток для сети

    private var buffer = [UInt8]()                            // collect incoming bytes here · копим байты
    private var format: CMVideoFormatDescription?             // video settings (arrive first) · настройки видео
    private var didAutoFull = false                          // already went full-screen? · уже развернули?

    // --- Audio · Звук ---
    private let engine = AVAudioEngine()                      // audio engine · звуковой движок
    private let player = AVAudioPlayerNode()                  // plays chunks of audio · проигрыватель кусочков
    private var audioFormat: AVAudioFormat?                   // audio format (rate/channels) · формат звука

    // --- Build the window: black background + full-screen video + centered hint ---
    // --- Построение окна: чёрный фон + видео + подсказка по центру ---
    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 640))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor

        videoView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(videoView)

        // Затемняющий слой над видео — это наша «яркость» (0.15…1.0).
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.cgColor
        dim.alphaValue = 0                                      // 0 = полная яркость
        dim.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(dim)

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
            dim.topAnchor.constraint(equalTo: root.topAnchor),
            dim.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            dim.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hint.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])

        // Click the screen to toggle full-screen · клик по экрану — полноэкранный режим
        root.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggleFull)))
        self.view = root
    }

    @objc private func toggleFull() { view.window?.toggleFullScreen(nil) }

    // Window appeared → start looking for the MacBook · окно появилось → ищем MacBook
    override func viewDidAppear() {
        super.viewDidAppear()
        startBrowsing()
    }

    // Show/hide the hint (nil = hide). Always on the main thread. · показать/спрятать подсказку
    private func setHint(_ text: String?) {
        DispatchQueue.main.async {
            self.hint.stringValue = text ?? ""
            self.hint.isHidden = (text == nil)
        }
    }

    // ---- FIND THE MacBook over the cable (Bonjour) · ПОИСК MacBook по кабелю ----
    private func startBrowsing() {
        let b = NWBrowser(for: .bonjour(type: kServiceType, domain: nil), using: makeNetParams())   // cable only · только кабель
        b.browseResultsChangedHandler = { [weak self] results, _ in
            // Found the MacBook and not connected yet → connect to the first one.
            // Нашли MacBook и ещё не подключены → подключаемся к первому.
            guard let self, self.connection == nil, let first = results.first else { return }
            self.connect(to: first.endpoint)
        }
        b.stateUpdateHandler = { [weak self] st in
            if case .failed(let e) = st { self?.setHint(t("Ошибка поиска: ", "Search error: ") + e.localizedDescription) }
        }
        b.start(queue: netQueue)
        browser = b
    }

    // Connect to the found MacBook · подключаемся к найденному MacBook
    private func connect(to endpoint: NWEndpoint) {
        setHint(t("Нашёл MacBook, подключаюсь…", "Found the MacBook, connecting…"))
        let conn = NWConnection(to: endpoint, using: makeNetParams())
        conn.stateUpdateHandler = { [weak self] st in
            switch st {
            case .ready:  mlog("receiver: подключено к MacBook"); self?.setHint(t("Подключено. Жду картинку…", "Connected. Waiting for the picture…"))
            case .failed(let e): self?.setHint(t("Связь оборвалась: ", "Connection lost: ") + e.localizedDescription + t(". Ищу заново…", ". Searching again…")); self?.reset()
            case .cancelled: self?.reset()
            default: break
            }
        }
        connection = conn
        conn.start(queue: netQueue)
        receiveLoop(conn)                 // start reading data · начинаем читать данные
    }

    // Reset if the link is lost — so we can find the MacBook again.
    // Сброс, если связь пропала — чтобы найти MacBook заново.
    private func reset() {
        connection = nil
        buffer.removeAll()
        format = nil
    }

    // ---- READ BYTES FROM THE NETWORK (in a loop) · ЧИТАЕМ БАЙТЫ (по кругу) ----
    private func receiveLoop(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.appendAndParse(data) }         // parse what arrived · разбираем
            if error != nil || isComplete { self.setHint(t("Соединение закрыто. Ищу MacBook заново…", "Connection closed. Looking for the MacBook again…")); self.reset(); return }
            self.receiveLoop(conn)                                          // wait for the next chunk · ждём ещё
        }
    }

    // Add bytes to the buffer and cut out whole messages (by our "envelope" header).
    // Складываем байты в буфер и вырезаем целые сообщения по «конверту».
    private func appendAndParse(_ data: Data) {
        buffer.append(contentsOf: data)
        var offset = 0
        while buffer.count - offset >= 5 {                     // enough for the 5-byte header? · хватает на заголовок?
            let type = buffer[offset]                           // what kind of message · что за сообщение
            let len = (Int(buffer[offset+1]) << 24) | (Int(buffer[offset+2]) << 16) |    // data length · длина данных
                      (Int(buffer[offset+3]) << 8) | Int(buffer[offset+4])
            let total = 5 + len
            if buffer.count - offset < total { break }          // message not complete yet — wait · пришло не целиком
            let payload = Array(buffer[(offset+5)..<(offset+total)])
            handle(type: type, payload: payload)                // process one message · обрабатываем сообщение
            offset += total
        }
        if offset > 0 { buffer.removeFirst(offset) }            // drop what's already parsed · выбрасываем разобранное
    }

    // Handle a message by its type: settings / video frame / audio.
    // Разбираем сообщение по типу: настройки / кадр видео / звук.
    private func handle(type: UInt8, payload: [UInt8]) {
        if type == MsgType.params.rawValue {
            parseParams(payload)                                // remember the video settings · запомнили настройки
        } else if type == MsgType.frame.rawValue {
            // We have the settings and the frame is assembled — show it.
            // Есть настройки и кадр собрался — показываем.
            guard let fmt = format, let sb = makeSampleBuffer(avcc: Data(payload), format: fmt) else { return }
            DispatchQueue.main.async {
                self.hint.isHidden = true                       // hide the hint · прячем подсказку
                self.videoView.enqueue(sb)                      // show the frame · показываем кадр
                if !self.didAutoFull {                          // first frame → go full-screen · первый кадр → на весь экран
                    self.didAutoFull = true
                    mlog("receiver: ПЕРВЫЙ КАДР показан ✅")
                    self.view.window?.toggleFullScreen(nil)
                }
            }
        } else if type == MsgType.audio.rawValue {
            playAudio(payload)                                  // play the audio · проигрываем звук
        } else if type == MsgType.control.rawValue {
            // Управление от источника: [громкость 0..100][яркость 0..100]
            guard payload.count >= 2 else { return }
            let vol = Float(payload[0]) / 100.0
            let bri = CGFloat(payload[1]) / 100.0
            DispatchQueue.main.async {
                self.engine.mainMixerNode.outputVolume = vol     // громкость звука на iMac
                self.dim.alphaValue = 1 - bri                    // яркость = затемнение поверх видео
            }
        }
    }

    // ---- AUDIO · ЗВУК ----
    // Set up the audio engine once (when we learn the rate and channel count).
    // Готовим звуковой движок один раз (узнав частоту и число каналов).
    private func ensureAudio(sampleRate: Double, channels: AVAudioChannelCount) {
        guard audioFormat == nil,
              let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                      sampleRate: sampleRate, channels: channels, interleaved: false)
        else { return }
        audioFormat = fmt
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)   // player → speakers · player → колонки
        do { try engine.start(); player.play(); mlog("receiver: ЗВУК запущен \(Int(sampleRate))Hz \(channels)ch ✅") }
        catch { mlog("receiver: ошибка звука: \(error)") }
    }

    // An audio packet arrived → unpack it and queue it for playback.
    // Пришёл пакет звука → распаковываем и ставим в очередь на воспроизведение.
    private func playAudio(_ p: [UInt8]) {
        guard p.count >= 9 else { return }                     // need the 9-byte header · нужен заголовок
        let sr = (UInt32(p[0]) << 24) | (UInt32(p[1]) << 16) | (UInt32(p[2]) << 8) | UInt32(p[3])   // sample rate · частота
        let channels = Int(p[4])                                                                    // channels · каналов
        let frames = Int((UInt32(p[5]) << 24) | (UInt32(p[6]) << 16) | (UInt32(p[7]) << 8) | UInt32(p[8]))  // samples · сэмплов
        guard channels > 0, frames > 0, p.count >= 9 + channels * frames * 4 else { return }
        ensureAudio(sampleRate: Double(sr), channels: AVAudioChannelCount(channels))
        guard let fmt = audioFormat,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        var idx = 9
        let byteCount = frames * 4
        for ch in 0..<channels {                               // copy audio per channel · копируем звук по каналам
            guard let dst = buf.floatChannelData?[ch] else { break }
            p.withUnsafeBytes { raw in
                _ = memcpy(dst, raw.baseAddress!.advanced(by: idx), byteCount)
            }
            idx += byteCount
        }
        player.scheduleBuffer(buf, completionHandler: nil)     // queue for playback · на воспроизведение
    }

    // Parse video settings: [length][sps][length][pps] → build the decode format.
    // Разбираем настройки видео → собираем формат для декодирования.
    private func parseParams(_ p: [UInt8]) {
        guard p.count >= 2 else { return }
        let spsLen = (Int(p[0]) << 8) | Int(p[1]); var i = 2
        guard p.count >= i + spsLen + 2 else { return }
        let sps = Data(p[i..<i+spsLen]); i += spsLen
        let ppsLen = (Int(p[i]) << 8) | Int(p[i+1]); i += 2
        guard p.count >= i + ppsLen else { return }
        let pps = Data(p[i..<i+ppsLen])
        format = makeFormat(sps: sps, pps: pps)                // now we can decode frames · теперь можем декодировать
    }
}
