import Foundation
import AppKit
import AVFoundation
import CoreMedia
import VideoToolbox
import Network       // Network — сетевые инструменты Apple (соединения, поиск устройств)

// ============================================================================
//  Общий модуль. Здесь то, что нужно и отправителю, и приёмнику:
//  имя сетевой службы, настройки сети, "конверты" для данных и показ видео.
// ============================================================================


// Имя нашей службы в сети. По нему приёмник находит отправителя (как позывной).
let kServiceType = "_macmonitor._tcp"


// Печать сообщения в консоль (видно, если запускать из терминала). Для отладки.
func mlog(_ s: String) {
    FileHandle.standardError.write(Data(("[MM] " + s + "\n").utf8))
}


// Настройки сети: работаем ТОЛЬКО по кабелю (Ethernet/Thunderbolt), Wi-Fi запрещён.
// Именно строка requiredInterfaceType = .wiredEthernet делает приложение "кабельным".
func makeNetParams() -> NWParameters {
    let p = NWParameters.tcp
    p.requiredInterfaceType = .wiredEthernet     // ← вот это "только по проводу"
    return p
}


// Что мы пересылаем по сети: настройки видео, кадр картинки или кусок звука.
enum MsgType: UInt8 { case params = 0, frame = 1, audio = 2 }


// "Кладём данные в конверт": [1 байт — что это][4 байта — длина][сами данные].
// По этим 5 байтам приёмник понимает, где начинается и заканчивается сообщение.
func packMessage(_ type: MsgType, _ payload: Data) -> Data {
    var out = Data(capacity: payload.count + 5)
    out.append(type.rawValue)                     // тип сообщения
    let n = UInt32(payload.count)                 // длина данных
    out.append(UInt8((n >> 24) & 0xFF)); out.append(UInt8((n >> 16) & 0xFF))   // длина, 4 байта
    out.append(UInt8((n >> 8) & 0xFF));  out.append(UInt8(n & 0xFF))
    out.append(payload)                           // сами данные
    return out
}


// Настройки видео (SPS/PPS) — небольшие данные, которые нужны приёмнику,
// чтобы понять, как раскодировать картинку. Упаковываем: [длина][sps][длина][pps].
func packParams(sps: Data, pps: Data) -> Data {
    var d = Data()
    d.append(UInt8((sps.count >> 8) & 0xFF)); d.append(UInt8(sps.count & 0xFF)); d.append(sps)
    d.append(UInt8((pps.count >> 8) & 0xFF)); d.append(UInt8(pps.count & 0xFF)); d.append(pps)
    return d
}


// Из настроек SPS/PPS собираем "описание формата" — оно нужно, чтобы декодер
// (аппаратный распаковщик видео) знал размер и параметры картинки.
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
    return status == noErr ? fmt : nil            // получилось — вернём формат, нет — nil
}


// Из пришедшего сжатого кадра (avcc) собираем "видео-образец" (CMSampleBuffer),
// который можно отдать на экран. По сути — упаковываем байты кадра в понятную
// системе коробочку с пометкой "показать немедленно".
func makeSampleBuffer(avcc: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
    let count = avcc.count
    guard count > 0, let mem = malloc(count) else { return nil }   // выделяем память под кадр
    avcc.copyBytes(to: mem.assumingMemoryBound(to: UInt8.self), count: count)

    // Оборачиваем память в CMBlockBuffer (системный контейнер для байтов)
    var blockBuffer: CMBlockBuffer?
    let bbStatus = CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault, memoryBlock: mem, blockLength: count,
        blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
        offsetToData: 0, dataLength: count, flags: 0, blockBufferOut: &blockBuffer)
    guard bbStatus == kCMBlockBufferNoErr, let bb = blockBuffer else { free(mem); return nil }

    // Оборачиваем в CMSampleBuffer (это уже готовый "кадр" для показа)
    var sampleBuffer: CMSampleBuffer?
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
    var sampleSize = count
    let sbStatus = CMSampleBufferCreateReady(
        allocator: kCFAllocatorDefault, dataBuffer: bb, formatDescription: format,
        sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
        sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sampleBuffer)
    guard sbStatus == noErr, let sb = sampleBuffer else { return nil }

    // Помечаем "показать сразу" — чтобы задержка была минимальной
    if let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true),
       CFArrayGetCount(arr) > 0 {
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(arr, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(dict,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sb
}


// --- Вьюшка с чёрным фоном, которая показывает видео ---
// Внутри — специальный слой (displayLayer), который сам аппаратно распаковывает
// и рисует кадры H.264. Мы просто "скармливаем" ему кадры методом enqueue().
final class VideoDisplayView: NSView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor       // чёрный фон
        displayLayer.videoGravity = .resizeAspect            // вписываем картинку, сохраняя пропорции
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {                                  // при изменении размера окна
        super.layout()
        displayLayer.frame = bounds                          // растягиваем слой на всю вьюшку
    }

    func enqueue(_ sb: CMSampleBuffer) {                      // показать очередной кадр
        if displayLayer.status == .failed { displayLayer.flush() }   // если сбой — сбросим и продолжим
        displayLayer.enqueue(sb)
    }
}
