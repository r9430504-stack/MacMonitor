import AppKit
import ScreenCaptureKit   // ScreenCaptureKit — захват экрана и системного звука
import VideoToolbox        // VideoToolbox — аппаратное сжатие видео в H.264
import CoreMedia
import AVFoundation
import Network

// ============================================================================
//  ОТПРАВИТЕЛЬ (MacBook).
//  Что делает: снимает экран → сжимает в H.264 → отправляет по кабелю на iMac.
//  Плюс: показывает предпросмотр в окне и захватывает системный звук.
// ============================================================================

final class SenderViewController: NSViewController, SCStreamDelegate, SCStreamOutput {

    // --- Что видно в окне ---
    private let preview = VideoDisplayView(frame: .zero)                      // предпросмотр своего экрана
    private let statusLabel = NSTextField(labelWithString: "Запускаю захват экрана…")   // строка состояния
    private let qualitySeg = NSSegmentedControl(labels: ["Плавно", "Баланс", "Чётко", "Макс"],  // переключатель качества
                                                trackingMode: .selectOne, target: nil, action: nil)

    // --- Захват экрана и кодек (сжатие) ---
    private var stream: SCStream?                             // сам "поток" захвата экрана
    private let captureQueue = DispatchQueue(label: "capture.queue")   // отдельная очередь-поток для захвата
    private var encoder: VTCompressionSession?               // "сжиматель" в H.264
    private var outW: Int32 = 1920                           // ширина картинки
    private var outH: Int32 = 1080                           // высота
    private var fps = 30                                     // кадров в секунду
    private var bitrateMbps = 16                            // битрейт (чем больше — тем чётче и тяжелее)

    // Пресеты качества. Каждый режим — свои ширина, кадры и битрейт.
    enum Quality: Int { case smooth = 0, balance = 1, sharp = 2, max = 3 }
    private var quality: Quality = .balance                  // по умолчанию — "Баланс"
    private func preset() -> (w: Int32, fps: Int, br: Int) {
        switch quality {
        case .smooth:  return (1280, 30, 8)    // плавно, минимум лага
        case .balance: return (1920, 30, 16)   // золотая середина
        case .sharp:   return (2560, 60, 40)   // чётко
        case .max:     return (2560, 60, 80)   // все соки (нужен кабель)
        }
    }

    // --- Сеть ---
    private var listener: NWListener?                        // "слушатель": ждёт подключения iMac
    private var pending: [NWConnection] = []                // входящие попытки подключения
    private var active: NWConnection?                       // выбранное рабочее соединение с iMac
    private var forceKeyframe = false                       // флаг "пошли следующий кадр ключевым"
    private var sendInFlight = false                        // сейчас идёт отправка? (чтобы не копить задержку)
    private var frameCount = 0                              // счётчик кадров (для логов)

    // --- Построение окна ---
    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
        preview.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .right
        qualitySeg.selectedSegment = quality.rawValue        // подсветить текущий режим
        qualitySeg.target = self
        qualitySeg.action = #selector(qualityChanged)        // при переключении вызвать qualityChanged()
        qualitySeg.translatesAutoresizingMaskIntoConstraints = false

        // Раскладка: сверху предпросмотр, снизу переключатель качества и статус
        root.addSubview(preview)
        root.addSubview(qualitySeg)
        root.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: root.topAnchor),
            preview.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: qualitySeg.topAnchor, constant: -8),
            qualitySeg.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            qualitySeg.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),
            statusLabel.leadingAnchor.constraint(equalTo: qualitySeg.trailingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: qualitySeg.centerYAnchor),
        ])
        self.view = root
    }

    // Пользователь нажал другую кнопку качества → перезапускаем захват с новыми настройками.
    @objc private func qualityChanged() {
        guard let q = Quality(rawValue: qualitySeg.selectedSegment) else { return }
        quality = q
        status("Меняю качество на «\(["Плавно","Баланс","Чётко","Макс"][q.rawValue])»…")
        restartCapture()
    }

    // Останавливаем старый захват/кодек и запускаем заново под выбранное качество.
    private func restartCapture() {
        Task {
            if let s = stream { try? await s.stopCapture(); stream = nil }
            if let enc = encoder { VTCompressionSessionInvalidate(enc); encoder = nil }
            await startCapture()
            forceKeyframe = true          // сразу отправим ключевой кадр, чтобы картинка появилась мгновенно
        }
    }

    // Окно появилось на экране → начинаем слушать сеть и захватывать экран.
    override func viewDidAppear() {
        super.viewDidAppear()
        startListener()                   // ждём iMac
        Task { await startCapture() }     // начинаем снимать экран
    }

    // Обновить строку состояния (обязательно на главном потоке — там рисуется интерфейс).
    private func status(_ t: String) { DispatchQueue.main.async { self.statusLabel.stringValue = t } }


    // ---- СЕТЬ: ждём подключения iMac и объявляем себя по кабелю ----
    private func startListener() {
        do {
            let l = try NWListener(using: makeNetParams())      // только кабель (см. Protocol.swift)
            let name = Host.current().localizedName ?? "MacBook"
            l.service = NWListener.Service(name: name, type: kServiceType)   // объявляем "позывной" в сети

            // Когда iMac подключается (иногда сразу по нескольким проводным путям):
            l.newConnectionHandler = { [weak self] conn in
                guard let self else { return }
                mlog("newConnection from \(String(describing: conn.endpoint))")
                self.pending.append(conn)                       // запоминаем попытку
                conn.stateUpdateHandler = { st in
                    switch st {
                    case .ready:
                        // Соединение реально заработало → делаем его рабочим, остальные закрываем.
                        if self.active !== conn {
                            mlog("connection READY -> \(String(describing: conn.endpoint))")
                            let old = self.active
                            self.active = conn
                            self.forceKeyframe = true
                            old?.cancel()
                            for c in self.pending where c !== conn { c.cancel() }
                            self.pending = [conn]
                            self.status("iMac подключён — идёт трансляция ✅")
                        }
                    case .failed(let e):                        // связь оборвалась
                        mlog("connection failed: \(e)")
                        self.pending.removeAll { $0 === conn }
                        if self.active === conn { self.active = nil; self.status("Связь прервалась, жду iMac…") }
                    case .cancelled:
                        self.pending.removeAll { $0 === conn }
                        if self.active === conn { self.active = nil }
                    default: break
                    }
                }
                conn.start(queue: self.captureQueue)
            }

            l.stateUpdateHandler = { [weak self] st in
                mlog("listener state = \(st)")
                if case .ready = st {
                    if let port = l.port { mlog("listening on port \(port)") }
                    self?.status("Жду iMac в сети… (открой MacMonitor на iMac)")
                }
            }
            l.start(queue: self.captureQueue)                   // запускаем слушатель
            listener = l
        } catch {
            status("Не удалось открыть сеть: \(error.localizedDescription)")
        }
    }

    // Отправить данные на iMac. allowDrop = можно ли пропустить (для видео — да, чтобы
    // не копить задержку, если сеть не успевает; для звука — нет).
    private func sendData(_ data: Data, allowDrop: Bool) {
        guard let conn = active, conn.state == .ready else { return }
        if allowDrop && sendInFlight { return }     // предыдущая отправка ещё идёт — пропускаем кадр
        sendInFlight = true
        conn.send(content: data, completion: .contentProcessed { [weak self] err in
            if let err { mlog("SEND ERROR: \(err)") }
            self?.sendInFlight = false               // отправка завершена — можно слать следующее
        })
    }

    // Звук отправляем всегда, без пропусков (иначе будут щелчки и провалы).
    private func sendAudio(_ data: Data) {
        guard let conn = active, conn.state == .ready else { return }
        conn.send(content: data, completion: .contentProcessed { _ in })
    }

    // Пришёл кусок системного звука → упаковываем и отправляем.
    // Формат пакета: [частота][число каналов][число сэмплов][звук по каналам, float32].
    private func handleAudio(_ sb: CMSampleBuffer) {
        guard active?.state == .ready,
              let fmtDesc = CMSampleBufferGetFormatDescription(sb),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmtDesc)?.pointee else { return }
        let sr = UInt32(asbd.mSampleRate)                        // частота (обычно 48000)
        let channels = Int(asbd.mChannelsPerFrame)              // каналов (обычно 2 — стерео)
        guard channels > 0 else { return }
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        do {
            try sb.withAudioBufferList { abl, _ in
                var planes = [Data]()                            // звук, разложенный по каналам
                var frames = 0
                if nonInterleaved {                              // каналы уже отдельными "дорожками"
                    for b in abl {
                        if let d = b.mData { planes.append(Data(bytes: d, count: Int(b.mDataByteSize))) }
                    }
                    frames = planes.first.map { $0.count / 4 } ?? 0
                } else {                                         // каналы чередуются — разделяем сами
                    guard let b = abl.first, let d = b.mData else { return }
                    frames = Int(b.mDataByteSize) / 4 / channels
                    let src = d.assumingMemoryBound(to: Float.self)
                    for ch in 0..<channels {
                        var plane = [Float](repeating: 0, count: frames)
                        for i in 0..<frames { plane[i] = src[i * channels + ch] }
                        plane.withUnsafeBytes { planes.append(Data($0)) }
                    }
                }
                guard frames > 0, planes.count == channels else { return }
                var payload = Data()
                withUnsafeBytes(of: sr.bigEndian) { payload.append(contentsOf: $0) }
                payload.append(UInt8(min(channels, 255)))
                withUnsafeBytes(of: UInt32(frames).bigEndian) { payload.append(contentsOf: $0) }
                for p in planes { payload.append(p) }
                sendAudio(packMessage(.audio, payload))
            }
        } catch { }
    }


    // ---- ЗАХВАТ ЭКРАНА ----
    private func startCapture() async {
        do {
            // Спрашиваем у системы список экранов и берём главный.
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first else { status("Не найден экран для захвата"); return }

            // Берём настройки из выбранного пресета качества.
            let p = preset()
            outW = p.w; fps = p.fps; bitrateMbps = p.br
            // Высоту считаем по пропорциям экрана (чётное число — требование кодека).
            let ratio = Double(display.height) / Double(display.width)
            outH = Int32((Double(outW) * ratio / 2).rounded() * 2)
            mlog("quality \(quality.rawValue): \(outW)x\(outH) @\(fps)fps \(bitrateMbps)Mbps")

            setupEncoder()                                       // готовим сжиматель H.264

            // Настраиваем сам захват экрана.
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(outW)
            config.height = Int(outH)
            config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(fps))   // сколько кадров в секунду
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 5
            config.showsCursor = true                            // показывать курсор мыши
            // Системный звук:
            config.capturesAudio = true
            config.sampleRate = 48000
            config.channelCount = 2
            config.excludesCurrentProcessAudio = true            // не захватывать звук самого приложения

            // Запускаем поток захвата. Кадры и звук будут приходить в stream(...didOutputSampleBuffer...).
            let s = SCStream(filter: filter, configuration: config, delegate: self)
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)   // видео
            try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: captureQueue)    // звук
            try await s.startCapture()
            stream = s
            mlog("capture STARTED \(outW)x\(outH)")
            status("Захват идёт. Жду iMac в сети…")
        } catch {
            // Скорее всего не выдано разрешение "Запись экрана" — покажем понятную подсказку.
            mlog("capture ERROR: \(error)")
            showPermissionHelp()
        }
    }

    // Экран-подсказка, если система не дала доступ к записи экрана.
    private func showPermissionHelp() {
        DispatchQueue.main.async {
            let title = NSTextField(labelWithString: "Нужно разрешить «Запись экрана»")
            title.font = .systemFont(ofSize: 20, weight: .semibold); title.alignment = .center
            let steps = NSTextField(labelWithString:
                "1. Нажми кнопку ниже\n2. Включи MacMonitor в списке\n3. Закрой приложение (⌘Q) и открой снова")
            steps.alignment = .center; steps.font = .systemFont(ofSize: 15)
            steps.textColor = .secondaryLabelColor; steps.maximumNumberOfLines = 0

            // Кнопка открывает нужный раздел системных настроек
            let btn = ClosureButton {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            btn.title = "Открыть настройки записи экрана"
            btn.bezelStyle = .rounded
            btn.controlSize = .large

            let stack = NSStackView(views: [title, steps, btn])
            stack.orientation = .vertical; stack.spacing = 20; stack.alignment = .centerX
            stack.translatesAutoresizingMaskIntoConstraints = false

            let box = GlassBackground()
            box.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                stack.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, multiplier: 0.85),
            ])
            let holder = NSViewController(); holder.view = box
            self.view.window?.contentViewController = holder
        }
    }


    // ---- КОДЕК H.264 (аппаратное сжатие) ----
    private func setupEncoder() {
        var session: VTCompressionSession?
        VTCompressionSessionCreate(                              // создаём "сжиматель" нужного размера
            allocator: kCFAllocatorDefault, width: outW, height: outH,
            codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        guard let session else { status("Не удалось создать кодек"); return }
        // Настройки под "живую" трансляцию с низкой задержкой:
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)            // реальное время
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse) // без перестановки кадров
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitrateMbps * 1_000_000))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: fps * 4))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: NSNumber(value: 2))
        VTCompressionSessionPrepareToEncodeFrames(session)
        encoder = session
    }

    // ---- СЮДА ПРИХОДЯТ КАДРЫ ЭКРАНА И ЗВУК ----
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio { handleAudio(sampleBuffer); return }   // звук — в свою функцию
        // Дальше — кадр видео:
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer),
              let pixel = CMSampleBufferGetImageBuffer(sampleBuffer),
              let encoder else { return }

        // Показываем этот же кадр в предпросмотре у себя
        DispatchQueue.main.async { self.preview.enqueue(sampleBuffer) }

        // Если надо — просим сделать следующий кадр ключевым (полным).
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        var props: CFDictionary? = nil
        if forceKeyframe {
            forceKeyframe = false
            props = [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue!] as CFDictionary
        }
        // Отдаём кадр на сжатие. Когда сожмётся — вызовется замыкание с готовым кадром.
        VTCompressionSessionEncodeFrame(
            encoder, imageBuffer: pixel, presentationTimeStamp: pts, duration: .invalid,
            frameProperties: props, infoFlagsOut: nil) { [weak self] status, _, sbuf in
            guard status == noErr, let sbuf, let self else { return }
            self.captureQueue.async { self.handleEncoded(sbuf) }   // сжатый кадр → отправляем
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        status("Захват остановлен: \(error.localizedDescription)")
    }

    // ---- СЖАТЫЙ КАДР ГОТОВ → ОТПРАВЛЯЕМ В СЕТЬ ----
    private func handleEncoded(_ sbuf: CMSampleBuffer) {
        guard active?.state == .ready else { return }
        let key = isKeyframe(sbuf)                               // это ключевой (полный) кадр?
        frameCount += 1
        if key || frameCount % 60 == 0 { mlog("encoded frame #\(frameCount) key=\(key) -> sending") }
        var out = Data()
        // К ключевому кадру прикладываем настройки (SPS/PPS), чтобы iMac мог начать декод.
        if key, let fmt = CMSampleBufferGetFormatDescription(sbuf), let (sps, pps) = extractParams(fmt) {
            out.append(packMessage(.params, packParams(sps: sps, pps: pps)))
        }
        if let avcc = avccData(sbuf) {                          // сами байты кадра
            out.append(packMessage(.frame, avcc))
        }
        if !out.isEmpty { sendData(out, allowDrop: !key) }      // ключевые не пропускаем, обычные можно
    }

    // Ключевой кадр — это полный кадр (без него картинку не начать). Проверяем метку "NotSync".
    private func isKeyframe(_ sbuf: CMSampleBuffer) -> Bool {
        guard let arr = CMSampleBufferGetSampleAttachmentsArray(sbuf, createIfNecessary: false),
              CFArrayGetCount(arr) > 0 else { return true }
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(arr, 0), to: CFDictionary.self)
        if let raw = CFDictionaryGetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque()) {
            let val = Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue()
            return !CFBooleanGetValue(val)
        }
        return true
    }

    // Достаём из кадра настройки SPS и PPS (нужны приёмнику для распаковки).
    private func extractParams(_ fmt: CMFormatDescription) -> (Data, Data)? {
        var spsPtr: UnsafePointer<UInt8>? = nil; var spsSize = 0; var count = 0; var nalLen: Int32 = 0
        let s1 = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            fmt, parameterSetIndex: 0, parameterSetPointerOut: &spsPtr,
            parameterSetSizeOut: &spsSize, parameterSetCountOut: &count, nalUnitHeaderLengthOut: &nalLen)
        var ppsPtr: UnsafePointer<UInt8>? = nil; var ppsSize = 0
        let s2 = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            fmt, parameterSetIndex: 1, parameterSetPointerOut: &ppsPtr,
            parameterSetSizeOut: &ppsSize, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
        guard s1 == noErr, s2 == noErr, let sp = spsPtr, let pp = ppsPtr else { return nil }
        return (Data(bytes: sp, count: spsSize), Data(bytes: pp, count: ppsSize))
    }

    // Достаём из кадра сами сжатые байты (формат AVCC).
    private func avccData(_ sbuf: CMSampleBuffer) -> Data? {
        guard let bb = CMSampleBufferGetDataBuffer(sbuf) else { return nil }
        var total = 0; var lenAt = 0; var ptr: UnsafeMutablePointer<Int8>? = nil
        guard CMBlockBufferGetDataPointer(bb, atOffset: 0, lengthAtOffsetOut: &lenAt,
                                          totalLengthOut: &total, dataPointerOut: &ptr) == kCMBlockBufferNoErr,
              let p = ptr else { return nil }
        return Data(bytes: p, count: total)
    }
}
