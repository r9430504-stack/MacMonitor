import AppKit
import Network
import CoreMedia
import AVFoundation    // AVFoundation — здесь для воспроизведения звука (AVAudioEngine)

// ============================================================================
//  ПРИЁМНИК (iMac).
//  Что делает: находит MacBook по кабелю → принимает кадры H.264 → показывает
//  их на весь экран. И проигрывает пришедший звук.
// ============================================================================

final class ReceiverViewController: NSViewController {

    private let videoView = VideoDisplayView(frame: .zero)      // сюда рисуем видео
    private let hint = NSTextField(labelWithString: "Ищу MacBook по кабелю…\nПроверь, что Маки соединены сетевым кабелем,\nи на MacBook выбрано «Это MacBook».")   // подсказка, пока нет картинки

    private var browser: NWBrowser?                            // "искалка" MacBook в сети
    private var connection: NWConnection?                      // соединение с MacBook
    private let netQueue = DispatchQueue(label: "receiver.net")   // отдельный поток для сети

    private var buffer = [UInt8]()                            // сюда копим пришедшие байты
    private var format: CMVideoFormatDescription?             // настройки видео (придут первыми)
    private var didAutoFull = false                          // уже разворачивали на весь экран?

    // --- Звук ---
    private let engine = AVAudioEngine()                      // звуковой движок
    private let player = AVAudioPlayerNode()                  // "проигрыватель" кусочков звука
    private var audioFormat: AVAudioFormat?                   // формат звука (частота/каналы)

    // --- Построение окна: чёрный фон + видео на весь экран + подсказка по центру ---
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

        // Клик по экрану — включить/выключить полноэкранный режим.
        root.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggleFull)))
        self.view = root
    }

    @objc private func toggleFull() { view.window?.toggleFullScreen(nil) }

    // Окно появилось → начинаем искать MacBook.
    override func viewDidAppear() {
        super.viewDidAppear()
        startBrowsing()
    }

    // Показать/спрятать подсказку (nil = спрятать). Всегда на главном потоке.
    private func setHint(_ text: String?) {
        DispatchQueue.main.async {
            self.hint.stringValue = text ?? ""
            self.hint.isHidden = (text == nil)
        }
    }

    // ---- ПОИСК MacBook по кабелю (Bonjour) ----
    private func startBrowsing() {
        let b = NWBrowser(for: .bonjour(type: kServiceType, domain: nil), using: makeNetParams())   // только кабель
        b.browseResultsChangedHandler = { [weak self] results, _ in
            // Нашли MacBook и ещё ни к кому не подключены → подключаемся к первому.
            guard let self, self.connection == nil, let first = results.first else { return }
            self.connect(to: first.endpoint)
        }
        b.stateUpdateHandler = { [weak self] st in
            if case .failed(let e) = st { self?.setHint("Ошибка поиска: \(e.localizedDescription)") }
        }
        b.start(queue: netQueue)
        browser = b
    }

    // Подключаемся к найденному MacBook.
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
        receiveLoop(conn)                 // начинаем читать данные
    }

    // Сброс, если связь пропала — чтобы можно было найти MacBook заново.
    private func reset() {
        connection = nil
        buffer.removeAll()
        format = nil
    }

    // ---- ЧИТАЕМ БАЙТЫ ИЗ СЕТИ (по кругу) ----
    private func receiveLoop(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.appendAndParse(data) }         // разбираем пришедшее
            if error != nil || isComplete { self.setHint("Соединение закрыто. Ищу MacBook заново…"); self.reset(); return }
            self.receiveLoop(conn)                                          // ждём следующую порцию
        }
    }

    // Складываем байты в буфер и вырезаем из него целые сообщения (по нашему "конверту").
    private func appendAndParse(_ data: Data) {
        buffer.append(contentsOf: data)
        var offset = 0
        while buffer.count - offset >= 5 {                     // хватает ли на заголовок (5 байт)?
            let type = buffer[offset]                           // что это за сообщение
            let len = (Int(buffer[offset+1]) << 24) | (Int(buffer[offset+2]) << 16) |    // длина данных
                      (Int(buffer[offset+3]) << 8) | Int(buffer[offset+4])
            let total = 5 + len
            if buffer.count - offset < total { break }          // сообщение пришло не целиком — ждём ещё
            let payload = Array(buffer[(offset+5)..<(offset+total)])
            handle(type: type, payload: payload)                // обрабатываем одно сообщение
            offset += total
        }
        if offset > 0 { buffer.removeFirst(offset) }            // выбрасываем уже разобранное
    }

    // Разбираем сообщение по типу: настройки / кадр видео / звук.
    private func handle(type: UInt8, payload: [UInt8]) {
        if type == MsgType.params.rawValue {
            parseParams(payload)                                // запомнили настройки видео
        } else if type == MsgType.frame.rawValue {
            // Есть настройки и кадр собрался — показываем.
            guard let fmt = format, let sb = makeSampleBuffer(avcc: Data(payload), format: fmt) else { return }
            DispatchQueue.main.async {
                self.hint.isHidden = true                       // прячем подсказку
                self.videoView.enqueue(sb)                      // показываем кадр
                if !self.didAutoFull {                          // первый кадр → сразу на весь экран
                    self.didAutoFull = true
                    mlog("receiver: ПЕРВЫЙ КАДР показан ✅")
                    self.view.window?.toggleFullScreen(nil)
                }
            }
        } else if type == MsgType.audio.rawValue {
            playAudio(payload)                                  // проигрываем звук
        }
    }

    // ---- ЗВУК ----
    // Готовим звуковой движок один раз (когда узнаём частоту и число каналов).
    private func ensureAudio(sampleRate: Double, channels: AVAudioChannelCount) {
        guard audioFormat == nil,
              let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                      sampleRate: sampleRate, channels: channels, interleaved: false)
        else { return }
        audioFormat = fmt
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)   // player → колонки
        do { try engine.start(); player.play(); mlog("receiver: ЗВУК запущен \(Int(sampleRate))Hz \(channels)ch ✅") }
        catch { mlog("receiver: ошибка звука: \(error)") }
    }

    // Пришёл пакет звука → распаковываем и ставим в очередь на воспроизведение.
    private func playAudio(_ p: [UInt8]) {
        guard p.count >= 9 else { return }                     // нужен заголовок (9 байт)
        let sr = (UInt32(p[0]) << 24) | (UInt32(p[1]) << 16) | (UInt32(p[2]) << 8) | UInt32(p[3])   // частота
        let channels = Int(p[4])                                                                    // каналов
        let frames = Int((UInt32(p[5]) << 24) | (UInt32(p[6]) << 16) | (UInt32(p[7]) << 8) | UInt32(p[8]))  // сэмплов
        guard channels > 0, frames > 0, p.count >= 9 + channels * frames * 4 else { return }
        ensureAudio(sampleRate: Double(sr), channels: AVAudioChannelCount(channels))
        guard let fmt = audioFormat,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        var idx = 9
        let byteCount = frames * 4
        for ch in 0..<channels {                               // копируем звук по каждому каналу
            guard let dst = buf.floatChannelData?[ch] else { break }
            p.withUnsafeBytes { raw in
                _ = memcpy(dst, raw.baseAddress!.advanced(by: idx), byteCount)
            }
            idx += byteCount
        }
        player.scheduleBuffer(buf, completionHandler: nil)     // отправляем на воспроизведение
    }

    // Разбираем настройки видео: [длина][sps][длина][pps] → собираем формат для декода.
    private func parseParams(_ p: [UInt8]) {
        guard p.count >= 2 else { return }
        let spsLen = (Int(p[0]) << 8) | Int(p[1]); var i = 2
        guard p.count >= i + spsLen + 2 else { return }
        let sps = Data(p[i..<i+spsLen]); i += spsLen
        let ppsLen = (Int(p[i]) << 8) | Int(p[i+1]); i += 2
        guard p.count >= i + ppsLen else { return }
        let pps = Data(p[i..<i+ppsLen])
        format = makeFormat(sps: sps, pps: pps)                // теперь можем декодировать кадры
    }
}
