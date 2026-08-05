import Foundation
import AppKit
import AVFoundation
import CoreMedia
import VideoToolbox
import Network

// ============================================================================
//  Общий модуль: имя сетевой службы, упаковка сообщений, вывод видео.
// ============================================================================

let kServiceType = "_macmonitor._tcp"

// Диагностический вывод в stderr (виден при запуске из терминала)
func mlog(_ s: String) {
    FileHandle.standardError.write(Data(("[MM] " + s + "\n").utf8))
}

// Параметры сети: ТОЛЬКО проводной канал (Ethernet/Thunderbolt). Wi-Fi не используется.
func makeNetParams() -> NWParameters {
    let p = NWParameters.tcp
    p.requiredInterfaceType = .wiredEthernet
    return p
}

// Тип сообщения в потоке
enum MsgType: UInt8 { case params = 0, frame = 1, audio = 2 }

// Упаковка: [1 байт тип][4 байта длина BE][данные]
func packMessage(_ type: MsgType, _ payload: Data) -> Data {
    var out = Data(capacity: payload.count + 5)
    out.append(type.rawValue)
    let n = UInt32(payload.count)
    out.append(UInt8((n >> 24) & 0xFF)); out.append(UInt8((n >> 16) & 0xFF))
    out.append(UInt8((n >> 8) & 0xFF));  out.append(UInt8(n & 0xFF))
    out.append(payload)
    return out
}

// Полезная нагрузка params: [2 байта spsLen][sps][2 байта ppsLen][pps]
func packParams(sps: Data, pps: Data) -> Data {
    var d = Data()
    d.append(UInt8((sps.count >> 8) & 0xFF)); d.append(UInt8(sps.count & 0xFF)); d.append(sps)
    d.append(UInt8((pps.count >> 8) & 0xFF)); d.append(UInt8(pps.count & 0xFF)); d.append(pps)
    return d
}

// --- Собираем CMVideoFormatDescription из SPS/PPS (нужно приёмнику для декода) ---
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
    return status == noErr ? fmt : nil
}

// --- Собираем CMSampleBuffer из сжатого кадра (AVCC) для показа/декода ---
func makeSampleBuffer(avcc: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
    let count = avcc.count
    guard count > 0, let mem = malloc(count) else { return nil }
    avcc.copyBytes(to: mem.assumingMemoryBound(to: UInt8.self), count: count)

    var blockBuffer: CMBlockBuffer?
    let bbStatus = CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault, memoryBlock: mem, blockLength: count,
        blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
        offsetToData: 0, dataLength: count, flags: 0, blockBufferOut: &blockBuffer)
    guard bbStatus == kCMBlockBufferNoErr, let bb = blockBuffer else { free(mem); return nil }

    var sampleBuffer: CMSampleBuffer?
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
    var sampleSize = count
    let sbStatus = CMSampleBufferCreateReady(
        allocator: kCFAllocatorDefault, dataBuffer: bb, formatDescription: format,
        sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
        sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sampleBuffer)
    guard sbStatus == noErr, let sb = sampleBuffer else { return nil }

    // Показать сразу (низкая задержка)
    if let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true),
       CFArrayGetCount(arr) > 0 {
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(arr, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(dict,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sb
}

// --- View с чёрным фоном, показывает видео через слой аппаратного декодера ---
final class VideoDisplayView: NSView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        displayLayer.frame = bounds
    }

    func enqueue(_ sb: CMSampleBuffer) {
        if displayLayer.status == .failed { displayLayer.flush() }
        displayLayer.enqueue(sb)
    }
}
