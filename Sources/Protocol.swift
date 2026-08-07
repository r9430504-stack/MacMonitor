import Foundation
import AppKit
import AVFoundation
import CoreMedia
import VideoToolbox
import Network       // Apple's networking: connections, device discovery · сетевые инструменты Apple

// ============================================================================
//  Shared module — used by both the sender and the receiver:
//  the network service name, network settings, data "envelopes", video output.
//
//  Общий модуль — нужен и отправителю, и приёмнику: имя службы в сети,
//  настройки сети, «конверты» для данных и показ видео.
// ============================================================================


// Our service name in the network — the receiver finds the sender by it (like a call sign).
// Имя нашей службы в сети — по нему приёмник находит отправителя (как позывной).
let kServiceType = "_macmonitor._tcp"


// Print to console (visible when run from a terminal). For debugging.
// Печать в консоль (видно при запуске из терминала). Для отладки.
func mlog(_ s: String) {
    FileHandle.standardError.write(Data(("[MM] " + s + "\n").utf8))
}


// Network settings: WIRED ONLY (Ethernet/Thunderbolt), Wi-Fi is forbidden.
// The line requiredInterfaceType = .wiredEthernet is what makes the app "cable-only".
//
// Настройки сети: ТОЛЬКО кабель (Ethernet/Thunderbolt), Wi-Fi запрещён.
func makeNetParams() -> NWParameters {
    let p = NWParameters.tcp
    p.requiredInterfaceType = .wiredEthernet     // ← "wired only" · «только по проводу»
    return p
}


// What we send over the network: video settings, a video frame, or a chunk of audio.
// Что мы пересылаем: настройки видео, кадр картинки или кусок звука.
enum MsgType: UInt8 { case params = 0, frame = 1, audio = 2, control = 3 }   // control = громкость/яркость


// "Put data into an envelope": [1 byte type][4 bytes length][data].
// Those 5 header bytes let the receiver know where a message starts and ends.
//
// «Кладём данные в конверт»: [1 байт тип][4 байта длина][данные].
func packMessage(_ type: MsgType, _ payload: Data) -> Data {
    var out = Data(capacity: payload.count + 5)
    out.append(type.rawValue)                     // message type · тип сообщения
    let n = UInt32(payload.count)                 // data length · длина данных
    out.append(UInt8((n >> 24) & 0xFF)); out.append(UInt8((n >> 16) & 0xFF))   // length, 4 bytes · длина
    out.append(UInt8((n >> 8) & 0xFF));  out.append(UInt8(n & 0xFF))
    out.append(payload)                           // the data itself · сами данные
    return out
}


// Video settings (SPS/PPS): small data the receiver needs to decode the picture.
// Packed as [length][sps][length][pps].
//
// Настройки видео (SPS/PPS): нужны приёмнику, чтобы раскодировать картинку.
func packParams(sps: Data, pps: Data) -> Data {
    var d = Data()
    d.append(UInt8((sps.count >> 8) & 0xFF)); d.append(UInt8(sps.count & 0xFF)); d.append(sps)
    d.append(UInt8((pps.count >> 8) & 0xFF)); d.append(UInt8(pps.count & 0xFF)); d.append(pps)
    return d
}


// From SPS/PPS build a "format description" — the hardware decoder needs it
// to know the picture's size and parameters.
//
// Из настроек SPS/PPS собираем «описание формата» — оно нужно декодеру.
func makeFormat(sps: Data, pps: Data) -> CMVideoFormatDescription? {
    var fmt: CMVideoFormatDescription?
    let status = sps.withUnsafeBytes { (spsRaw: UnsafeRawBufferPointer) -> OSStatus in
        pps.withUnsafeBytes { (ppsRaw: UnsafeRawBufferPointer) -> OSStatus in
            let spsPtr = spsRaw.bindMemory(to: UInt8.self).baseAddress!
            let ppsPtr = ppsRaw.bindMemory(to: UInt8.self).baseAddress!
            let pointers: [UnsafePointer<UInt8>] = [spsPtr, ppsPtr]
            let sizes: [Int] = [sps.count, pps.count]
            return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: 2,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                formatDescriptionOut: &fmt)
        }
    }
    return status == noErr ? fmt : nil            // ok → return format, else nil · получилось → формат, нет → nil
}


// From an incoming compressed frame (avcc) build a "sample buffer" ready to display.
// Essentially: wrap the frame bytes into a box the system understands, tagged "show now".
//
// Из пришедшего сжатого кадра собираем «видео-образец» для показа.
func makeSampleBuffer(avcc: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
    let count = avcc.count
    guard count > 0, let mem = malloc(count) else { return nil }   // allocate memory · выделяем память
    avcc.copyBytes(to: mem.assumingMemoryBound(to: UInt8.self), count: count)

    // Wrap the memory into a CMBlockBuffer (system container for bytes) · оборачиваем в контейнер
    var blockBuffer: CMBlockBuffer?
    let bbStatus = CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault, memoryBlock: mem, blockLength: count,
        blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
        offsetToData: 0, dataLength: count, flags: 0, blockBufferOut: &blockBuffer)
    guard bbStatus == kCMBlockBufferNoErr, let bb = blockBuffer else { free(mem); return nil }

    // Wrap into a CMSampleBuffer (a ready-to-show frame) · оборачиваем в готовый кадр
    var sampleBuffer: CMSampleBuffer?
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
    var sampleSize = count
    let sbStatus = CMSampleBufferCreateReady(
        allocator: kCFAllocatorDefault, dataBuffer: bb, formatDescription: format,
        sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
        sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sampleBuffer)
    guard sbStatus == noErr, let sb = sampleBuffer else { return nil }

    // Tag "display immediately" to keep latency low · помечаем «показать сразу» для низкой задержки
    if let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true),
       CFArrayGetCount(arr) > 0 {
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(arr, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(dict,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sb
}


// A black view that shows the video.
// Inside is a special layer that hardware-decodes and draws H.264 frames.
// We just feed it frames via enqueue().
//
// Вьюшка с чёрным фоном, которая показывает видео (аппаратное декодирование).
final class VideoDisplayView: NSView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor       // black background · чёрный фон
        displayLayer.videoGravity = .resizeAspect            // fit, keep aspect ratio · вписываем, сохраняя пропорции
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {                                  // window resized · окно изменило размер
        super.layout()
        displayLayer.frame = bounds                          // stretch the layer to fill · растягиваем слой
    }

    func enqueue(_ sb: CMSampleBuffer) {                      // show the next frame · показать очередной кадр
        if displayLayer.status == .failed { displayLayer.flush() }   // recover on failure · сброс при сбое
        displayLayer.enqueue(sb)
    }
}
