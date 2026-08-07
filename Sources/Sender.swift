import AppKit
import ScreenCaptureKit   // capture the screen and system audio · захват экрана и системного звука
import VideoToolbox        // hardware H.264 video compression · аппаратное сжатие видео
import CoreMedia
import AVFoundation
import Network

// ============================================================================
//  THE SENDER (MacBook).
//  Grabs the screen → compresses to H.264 → sends over the cable to the iMac.
//  Also: shows a local preview and captures system audio.
//
//  ОТПРАВИТЕЛЬ (MacBook). Снимает экран → сжимает → отправляет по кабелю на iMac.
// ============================================================================

final class SenderViewController: NSViewController, SCStreamDelegate, SCStreamOutput {

    // --- What's on screen · что видно в окне ---
    private let preview = VideoDisplayView(frame: .zero)                      // preview of own screen · предпросмотр
    private let statusLabel = NSTextField(labelWithString: t("Запускаю захват экрана…", "Starting screen capture…"))   // status line
    private var qualitySeg: NSSegmentedControl!                               // quality switch · переключатель качества (создаём в loadView)
    // Панель управления iMac: громкость, яркость, синхро звука · remote controls for the iMac
    private let volSlider  = NSSlider(value: 1.0, minValue: 0,    maxValue: 1.0, target: nil, action: nil)
    private let briSlider  = NSSlider(value: 1.0, minValue: 0.15, maxValue: 1.0, target: nil, action: nil)
    private let syncSlider = NSSlider(value: 0,   minValue: 0,    maxValue: 0.5, target: nil, action: nil)  // audio delay, sec · задержка звука
    private var audioDelaySec: Double = 0

    // --- Screen capture + encoder · захват экрана и кодек ---
    var mode: SourceMode = .virtual                          // mirror or new virtual display · зеркало или новый монитор
    private var stream: SCStream?                             // the capture stream · сам поток захвата
    private var vdID: CGDirectDisplayID = 0                   // virtual display we capture · наш виртуальный дисплей
    private let captureQueue = DispatchQueue(label: "capture.queue")   // background thread for capture · отдельный поток
    private var encoder: VTCompressionSession?               // the H.264 compressor · «сжиматель» в H.264
    private var outW: Int32 = 1920                           // width · ширина
    private var outH: Int32 = 1080                           // height · высота
    private var fps = 30                                     // frames per second · кадров в секунду
    private var bitrateMbps = 16                            // bitrate: higher = sharper & heavier · битрейт

    // Quality presets: each mode has its own width, fps and bitrate.
    // Пресеты качества: у каждого режима своя ширина, кадры и битрейт.
    enum Quality: Int { case smooth = 0, balance = 1, sharp = 2, max = 3 }
    private var quality: Quality = .balance                  // default · по умолчанию «Баланс»
    private func preset() -> (w: Int32, fps: Int, br: Int) {
        switch quality {
        case .smooth:  return (1280, 30, 8)    // smooth, least lag · плавно
        case .balance: return (1920, 30, 16)   // sweet spot · золотая середина
        case .sharp:   return (2560, 60, 40)   // sharp · чётко
        case .max:     return (2560, 60, 80)   // everything maxed (needs cable) · все соки
        }
    }

    // --- Network · сеть ---
    private var listener: NWListener?                        // waits for the iMac to connect · ждёт iMac
    private var pending: [NWConnection] = []                // incoming connection attempts · входящие попытки
    private var active: NWConnection?                       // the chosen working connection · рабочее соединение
    private var forceKeyframe = false                       // "make next frame a keyframe" · следующий кадр — ключевой
    private var sendInFlight = false                        // a send is in progress? · идёт отправка?
    private var frameCount = 0                              // frame counter (for logs) · счётчик кадров

    // --- Build the window · построение окна ---
    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
        preview.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .right
        qualitySeg = NSSegmentedControl(labels: qualityLabels(), trackingMode: .selectOne, target: nil, action: nil)
        qualitySeg.selectedSegment = quality.rawValue        // highlight current mode · подсветить режим
        qualitySeg.target = self
        qualitySeg.action = #selector(qualityChanged)        // on switch → qualityChanged() · при переключении
        qualitySeg.translatesAutoresizingMaskIntoConstraints = false

        // --- Панель управления iMac: громкость, яркость, синхро звука ---
        func labeled(_ emoji: String, _ slider: NSSlider, _ action: Selector) -> NSStackView {
            slider.target = self; slider.action = action; slider.isContinuous = true
            let lbl = NSTextField(labelWithString: emoji); lbl.font = .systemFont(ofSize: 15)
            let s = NSStackView(views: [lbl, slider]); s.orientation = .horizontal; s.spacing = 6
            slider.widthAnchor.constraint(equalToConstant: 90).isActive = true
            return s
        }
        let controls = NSStackView(views: [
            labeled("🔊", volSlider, #selector(controlChanged)),
            labeled("☀️", briSlider, #selector(controlChanged)),
            labeled("🎚", syncSlider, #selector(syncChanged)),
        ])
        controls.orientation = .horizontal; controls.spacing = 18; controls.alignment = .centerY
        controls.translatesAutoresizingMaskIntoConstraints = false

        // Layout: preview on top, then controls, then quality + status
        root.addSubview(preview)
        root.addSubview(controls)
        root.addSubview(qualitySeg)
        root.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: root.topAnchor),
            preview.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: controls.topAnchor, constant: -8),
            controls.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            controls.bottomAnchor.constraint(equalTo: qualitySeg.topAnchor, constant: -8),
            qualitySeg.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            qualitySeg.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),
            statusLabel.leadingAnchor.constraint(equalTo: qualitySeg.trailingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: qualitySeg.centerYAnchor),
        ])
        self.view = root
    }

    // Ползунки громкости/яркости → отправляем значения на iMac.
    @objc private func controlChanged() { sendControl() }
    // Ползунок синхро → локальная задержка звука (аудио уходит позже, догоняя картинку).
    @objc private func syncChanged() { audioDelaySec = syncSlider.doubleValue }

    // Пакет управления: [громкость 0..100][яркость 0..100].
    private func sendControl() {
        guard let conn = active, conn.state == .ready else { return }
        let v = UInt8(max(0, min(100, volSlider.doubleValue * 100)))
        let b = UInt8(max(0, min(100, briSlider.doubleValue * 100)))
        conn.send(content: packMessage(.control, Data([v, b])), completion: .contentProcessed { _ in })
    }

    // User picked a different quality → restart capture with new settings.
    // Пользователь выбрал другое качество → перезапускаем захват с новыми настройками.
    @objc private func qualityChanged() {
        guard let q = Quality(rawValue: qualitySeg.selectedSegment), q != quality else { return }
        mlog("qualityChanged -> \(q.rawValue)")
        quality = q
        status(t("Меняю качество на «\(qualityLabels()[q.rawValue])»…", "Switching quality to “\(qualityLabels()[q.rawValue])”…"))
        restartCapture()
    }

    // Stop the old capture/encoder and start again with the chosen quality.
    // Останавливаем старый захват/кодек и запускаем заново под выбранное качество.
    private func restartCapture() {
        Task {
            if let s = stream { try? await s.stopCapture(); stream = nil }
            if let enc = encoder { VTCompressionSessionInvalidate(enc); encoder = nil }
            await startCapture()
            forceKeyframe = true          // send a keyframe right away · сразу отправим ключевой кадр
        }
    }

    // Window appeared → start listening and capturing · окно появилось → слушаем сеть и снимаем экран
    override func viewDidAppear() {
        super.viewDidAppear()
        startListener()                   // wait for the iMac · ждём iMac
        Task { await startCapture() }     // start capturing the screen · начинаем захват
    }

    // Update the status line (must be on the main thread — that's where UI is drawn).
    // Обновить строку состояния (обязательно на главном потоке).
    private func status(_ t: String) { DispatchQueue.main.async { self.statusLabel.stringValue = t } }


    // ---- NETWORK: wait for the iMac and advertise ourselves over the cable ----
    // ---- СЕТЬ: ждём iMac и объявляем себя по кабелю ----
    private func startListener() {
        do {
            let l = try NWListener(using: makeNetParams())      // cable only (see Protocol.swift) · только кабель
            let name = Host.current().localizedName ?? "MacBook"
            l.service = NWListener.Service(name: name, type: kServiceType)   // advertise our call sign · объявляем позывной

            // When the iMac connects (sometimes via several wired paths at once):
            // Когда iMac подключается (иногда сразу по нескольким проводным путям):
            l.newConnectionHandler = { [weak self] conn in
                guard let self else { return }
                mlog("newConnection from \(String(describing: conn.endpoint))")
                self.pending.append(conn)                       // remember the attempt · запоминаем попытку
                conn.stateUpdateHandler = { st in
                    switch st {
                    case .ready:
                        // This connection actually works → make it active, cancel the rest.
                        // Связь реально заработала → делаем рабочей, остальные закрываем.
                        if self.active !== conn {
                            mlog("connection READY -> \(String(describing: conn.endpoint))")
                            let old = self.active
                            self.active = conn
                            self.forceKeyframe = true
                            old?.cancel()
                            for c in self.pending where c !== conn { c.cancel() }
                            self.pending = [conn]
                            self.status(t("iMac подключён — идёт трансляция ✅", "iMac connected — streaming ✅"))
                            self.sendControl()               // send current volume/brightness · шлём начальные громкость/яркость
                        }
                    case .failed(let e):                        // connection dropped · связь оборвалась
                        mlog("connection failed: \(e)")
                        self.pending.removeAll { $0 === conn }
                        if self.active === conn { self.active = nil; self.status(t("Связь прервалась, жду iMac…", "Connection lost, waiting for iMac…")) }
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
                    self?.status(t("Жду iMac по кабелю… (открой MacMonitor на iMac)", "Waiting for iMac over the cable… (open MacMonitor on the iMac)"))
                }
            }
            l.start(queue: self.captureQueue)                   // start the listener · запускаем слушатель
            listener = l
        } catch {
            status(t("Не удалось открыть сеть: ", "Could not open the network: ") + error.localizedDescription)
        }
    }

    // Send data to the iMac. allowDrop = may we skip it? For video yes (avoid
    // building up latency if the network can't keep up); for audio no.
    //
    // Отправить данные. allowDrop = можно ли пропустить (видео — да, звук — нет).
    private func sendData(_ data: Data, allowDrop: Bool) {
        guard let conn = active, conn.state == .ready else { return }
        if allowDrop && sendInFlight { return }     // previous send still running — skip · пропускаем кадр
        sendInFlight = true
        conn.send(content: data, completion: .contentProcessed { [weak self] err in
            if let err { mlog("SEND ERROR: \(err)") }
            self?.sendInFlight = false               // send done — can send next · можно слать следующее
        })
    }

    // Audio is always sent, never dropped (otherwise clicks and gaps).
    // Звук отправляем всегда, без пропусков (иначе щелчки и провалы).
    private func sendAudio(_ data: Data) {
        guard let conn = active, conn.state == .ready else { return }
        conn.send(content: data, completion: .contentProcessed { _ in })
    }

    // A chunk of system audio arrived → pack and send it.
    // Packet: [sampleRate][channels][frames][audio per channel, float32].
    //
    // Пришёл кусок системного звука → упаковываем и отправляем.
    private func handleAudio(_ sb: CMSampleBuffer) {
        guard active?.state == .ready,
              let fmtDesc = CMSampleBufferGetFormatDescription(sb),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmtDesc)?.pointee else { return }
        let sr = UInt32(asbd.mSampleRate)                        // sample rate (usually 48000) · частота
        let channels = Int(asbd.mChannelsPerFrame)              // channels (usually 2 = stereo) · каналов
        guard channels > 0 else { return }
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        do {
            try sb.withAudioBufferList { abl, _ in
                var planes = [Data]()                            // audio split per channel · звук по каналам
                var frames = 0
                if nonInterleaved {                              // channels are already separate tracks · отдельные дорожки
                    for b in abl {
                        if let d = b.mData { planes.append(Data(bytes: d, count: Int(b.mDataByteSize))) }
                    }
                    frames = planes.first.map { $0.count / 4 } ?? 0
                } else {                                         // channels interleaved — split them · чередуются — разделяем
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
                let msg = packMessage(.audio, payload)
                // «Синхро»: задержим звук, чтобы он догнал картинку (видео дольше из-за кодека).
                if audioDelaySec > 0 {
                    let d = audioDelaySec
                    captureQueue.asyncAfter(deadline: .now() + d) { [weak self] in self?.sendAudio(msg) }
                } else {
                    sendAudio(msg)
                }
            }
        } catch { }
    }


    // ---- SCREEN CAPTURE · ЗАХВАТ ЭКРАНА ----
    private func startCapture() async {
        do {
            // In "virtual" mode create a separate display once — macOS renders the desktop
            // on it natively (crisp, not upscaled). In "mirror" mode we skip that.
            // В режиме «виртуальный» создаём отдельный дисплей (нативная картинка);
            // в режиме «зеркало» — не создаём, берём текущий экран.
            if mode == .virtual, vdID == 0 {
                vdID = CGDirectDisplayID(MMCreateVirtualDisplay(2560, 1440, 0))
                mlog("virtual display id=\(vdID)")
            }

            // Pick the display to capture · выбираем, какой экран снимать
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let display = (mode == .virtual ? content.displays.first(where: { $0.displayID == vdID }) : content.displays.first)
                          ?? content.displays.first
            guard let display else { status(t("Не найден экран для захвата", "No display found to capture")); return }

            let p = preset()
            fps = p.fps; bitrateMbps = p.br
            if mode == .virtual {
                // capture the virtual display at its native size · снимаем в родном разрешении
                outW = Int32(display.width / 2 * 2)
                outH = Int32(display.height / 2 * 2)
            } else {
                // mirror: scale the real screen to the preset width · зеркало: масштабируем под пресет
                outW = p.w
                let ratio = Double(display.height) / Double(display.width)
                outH = Int32((Double(outW) * ratio / 2).rounded() * 2)
            }
            mlog("mode=\(mode) quality \(quality.rawValue): capturing \(outW)x\(outH) @\(fps)fps \(bitrateMbps)Mbps")

            setupEncoder()                                       // prepare the H.264 compressor · готовим кодек

            // Configure the capture itself · настраиваем захват
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(outW)
            config.height = Int(outH)
            config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(fps))   // frames per second · кадров/сек
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 5
            config.showsCursor = true                            // show the mouse cursor · показывать курсор
            // System audio · системный звук:
            config.capturesAudio = true
            config.sampleRate = 48000
            config.channelCount = 2
            config.excludesCurrentProcessAudio = true            // don't capture our own sound · не захватывать свой звук

            // Start capturing. Frames and audio arrive in stream(...didOutputSampleBuffer...).
            // Запускаем захват. Кадры и звук приходят в stream(...didOutputSampleBuffer...).
            let s = SCStream(filter: filter, configuration: config, delegate: self)
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)   // video · видео
            try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: captureQueue)    // audio · звук
            try await s.startCapture()
            stream = s
            mlog("capture STARTED \(outW)x\(outH)")
            status(t("Захват идёт. Жду iMac по кабелю…", "Capturing. Waiting for iMac over the cable…"))
        } catch {
            // Most likely Screen Recording permission is missing — show a clear hint.
            // Скорее всего не выдано разрешение «Запись экрана» — покажем подсказку.
            mlog("capture ERROR: \(error)")
            showPermissionHelp()
        }
    }

    // Help screen shown if the system didn't grant screen recording access.
    // Экран-подсказка, если система не дала доступ к записи экрана.
    private func showPermissionHelp() {
        DispatchQueue.main.async {
            let title = NSTextField(labelWithString: t("Нужно разрешить «Запись экрана»", "Screen Recording permission is needed"))
            title.font = .systemFont(ofSize: 20, weight: .semibold); title.alignment = .center
            let steps = NSTextField(labelWithString: t(
                "1. Нажми «Открыть настройки» и включи MacMonitor в списке\n2. Вернись сюда и нажми «Я включил — перезапустить»\n\n(если macOS сама предложит «Завершить и снова открыть» — можно нажать «Позже» и использовать нашу кнопку)",
                "1. Click “Open Settings” and turn on MacMonitor in the list\n2. Come back here and click “I enabled it — restart”\n\n(if macOS offers its own “Quit & Reopen”, you can click “Later” and use our button)"))
            steps.alignment = .center; steps.font = .systemFont(ofSize: 15)
            steps.textColor = .secondaryLabelColor; steps.maximumNumberOfLines = 0

            // Button 1: open the right System Settings pane · открыть нужный раздел настроек
            let btn = ClosureButton {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            btn.title = t("Открыть настройки записи экрана", "Open Screen Recording settings")
            btn.bezelStyle = .rounded
            btn.controlSize = .large

            // Button 2: clean restart (reliable, unlike macOS auto-relaunch) · чистый перезапуск
            let restart = ClosureButton { relaunchApp() }
            restart.title = t("Я включил — перезапустить", "I enabled it — restart")
            restart.bezelStyle = .rounded
            restart.controlSize = .large
            restart.keyEquivalent = "\r"                     // Enter triggers it · Enter нажимает её

            let stack = NSStackView(views: [title, steps, btn, restart])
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


    // ---- H.264 ENCODER (hardware) · КОДЕК H.264 ----
    private func setupEncoder() {
        var session: VTCompressionSession?
        VTCompressionSessionCreate(                              // create a compressor of the given size · создаём сжиматель
            allocator: kCFAllocatorDefault, width: outW, height: outH,
            codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        guard let session else { status(t("Не удалось создать кодек", "Could not create the encoder")); return }
        // Settings tuned for low-latency live streaming · настройки для «живой» трансляции:
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)            // real time · реальное время
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse) // no reordering · без перестановки
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitrateMbps * 1_000_000))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: fps * 4))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: NSNumber(value: 2))
        VTCompressionSessionPrepareToEncodeFrames(session)
        encoder = session
    }

    // ---- FRAMES OF SCREEN AND AUDIO ARRIVE HERE · СЮДА ПРИХОДЯТ КАДРЫ И ЗВУК ----
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio { handleAudio(sampleBuffer); return }   // audio → its own function · звук — в свою функцию
        // Otherwise it's a video frame · дальше — кадр видео:
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer),
              let pixel = CMSampleBufferGetImageBuffer(sampleBuffer),
              let encoder else { return }

        // Show the same frame in our own preview · показываем кадр в предпросмотре
        DispatchQueue.main.async { self.preview.enqueue(sampleBuffer) }

        // If needed, ask for the next frame to be a keyframe (full frame).
        // Если надо — просим сделать следующий кадр ключевым (полным).
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        var props: CFDictionary? = nil
        if forceKeyframe {
            forceKeyframe = false
            props = [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue!] as CFDictionary
        }
        // Send the frame to be compressed. When done, the closure runs with the ready frame.
        // Отдаём кадр на сжатие. Когда сожмётся — вызовется замыкание с готовым кадром.
        VTCompressionSessionEncodeFrame(
            encoder, imageBuffer: pixel, presentationTimeStamp: pts, duration: .invalid,
            frameProperties: props, infoFlagsOut: nil) { [weak self] status, _, sbuf in
            guard status == noErr, let sbuf, let self else { return }
            self.captureQueue.async { self.handleEncoded(sbuf) }   // compressed frame → send · сжатый кадр → отправляем
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        status(t("Захват остановлен: ", "Capture stopped: ") + error.localizedDescription)
    }

    // ---- COMPRESSED FRAME READY → SEND IT · СЖАТЫЙ КАДР ГОТОВ → ОТПРАВЛЯЕМ ----
    private func handleEncoded(_ sbuf: CMSampleBuffer) {
        guard active?.state == .ready else { return }
        let key = isKeyframe(sbuf)                               // is it a keyframe (full frame)? · ключевой кадр?
        frameCount += 1
        if key || frameCount % 60 == 0 { mlog("encoded frame #\(frameCount) key=\(key) -> sending") }
        var out = Data()
        // Attach settings (SPS/PPS) to keyframes so the iMac can start decoding.
        // К ключевому кадру прикладываем настройки (SPS/PPS), чтобы iMac начал декод.
        if key, let fmt = CMSampleBufferGetFormatDescription(sbuf), let (sps, pps) = extractParams(fmt) {
            out.append(packMessage(.params, packParams(sps: sps, pps: pps)))
        }
        if let avcc = avccData(sbuf) {                          // the frame bytes · сами байты кадра
            out.append(packMessage(.frame, avcc))
        }
        if !out.isEmpty { sendData(out, allowDrop: !key) }      // never drop keyframes · ключевые не пропускаем
    }

    // A keyframe is a full frame (you can't start the picture without one).
    // We check the "NotSync" attachment.
    //
    // Ключевой кадр — полный кадр (без него картинку не начать).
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

    // Extract the SPS and PPS settings from a frame (the receiver needs them to decode).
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

    // Extract the compressed bytes from a frame (AVCC format).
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
