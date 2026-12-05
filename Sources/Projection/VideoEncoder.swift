import VideoToolbox
import CoreVideo
import CoreMedia

/// H.264/H.265 编码器：按九号 5 寸投屏规格出帧
/// （848×480@30、Baseline、1.5Mbps、0.5s 一关键帧、无 B 帧、RealTime）。
/// 协议参数参考公开逆向资料（CarWithin 项目文档），本实现为独立重写，未复制其代码。
final class VideoEncoder {
    struct Config {
        var width: Int = 848
        var height: Int = 480
        var fps: Int = 30
        var bitrate: Int = 1_500_000
        /// 关键帧间隔（帧数）：0.5s × 30fps = 15
        var keyframeInterval: Int = 15
        /// 整帧 Annex-B 访问单元（含起始码；关键帧前部内嵌 SPS/PPS）
        var onAccessUnit: (_ annexB: Data, _ isKeyFrame: Bool) -> Void
    }

    private var session: VTCompressionSession?
    private let config: Config
    private var frameIndex: Int64 = 0

    init(config: Config) {
        self.config = config
    }

    func start() throws {
        var sess: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(config.width),
            height: Int32(config.height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &sess
        )
        guard status == noErr, let sess else {
            throw NSError(domain: "VideoEncoder", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "VTCompressionSessionCreate failed \(status)"])
        }
        session = sess
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AverageBitRate, value: config.bitrate as CFNumber)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: config.fps as CFNumber)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: config.keyframeInterval as CFNumber)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: 0.5 as CFNumber)
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
        // 码率峰值 ≈ 1.5× 均值（1 秒窗口）
        let limits: [CFNumber] = [(config.bitrate / 8 * 3 / 2) as CFNumber, 1 as CFNumber]
        VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_DataRateLimits, value: limits as CFArray)
    }

    func stop() {
        if let session {
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(session)
        }
        session = nil
    }

    func encode(pixelBuffer: CVPixelBuffer) throws {
        guard let session else { throw NSError(domain: "VideoEncoder", code: -1) }
        let pts = CMTime(value: frameIndex, timescale: CMTimeScale(config.fps))
        frameIndex += 1

        // 新版 VideoToolbox API 用 outputHandler 回调交付编码结果，这里同步等待当前帧，
        // 保证「一帧进、一帧出」的时序（RealTime + 关闭重排序，回调必然逐帧触发）。
        let box = SampleBufferBox()
        let done = DispatchSemaphore(value: 0)
        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: pts,
            duration: CMTime(value: 1, timescale: CMTimeScale(config.fps)),
            frameProperties: nil,
            infoFlagsOut: nil,
            outputHandler: { status, _, sb in
                if status == noErr { box.buffer = sb }
                done.signal()
            }
        )
        guard status == noErr else {
            throw NSError(domain: "VideoEncoder", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "EncodeFrame failed \(status)"])
        }
        _ = done.wait(timeout: .now() + 0.2)
        guard let sb = box.buffer else { return }   // 该帧被编码器丢弃
        emit(sb)
    }

    private func emit(_ sb: CMSampleBuffer) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[CFString: Any]]
        let isKey = !(attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)

        var parts: [Data] = []
        if isKey, let fmt = CMSampleBufferGetFormatDescription(sb) {
            // 关键帧前部内嵌 SPS/PPS（Annex-B 起始码），下标 0=SPS、1=PPS
            var spsPtr: UnsafePointer<UInt8>?
            var spsSize = 0
            let spsStatus = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                fmt, parameterSetIndex: 0, parameterSetPointerOut: &spsPtr,
                parameterSetSizeOut: &spsSize, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
            if spsStatus == noErr, let p = spsPtr, spsSize > 0 {
                parts.append(Data([0, 0, 0, 1]))
                parts.append(Data(bytes: p, count: spsSize))
            }

            var ppsPtr: UnsafePointer<UInt8>?
            var ppsSize = 0
            let ppsStatus = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                fmt, parameterSetIndex: 1, parameterSetPointerOut: &ppsPtr,
                parameterSetSizeOut: &ppsSize, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
            if ppsStatus == noErr, let p = ppsPtr, ppsSize > 0 {
                parts.append(Data([0, 0, 0, 1]))
                parts.append(Data(bytes: p, count: ppsSize))
            }
        }
        for nal in nalUnits(from: sb) {
            parts.append(Data([0, 0, 0, 1]))
            parts.append(nal)
        }
        guard !parts.isEmpty else { return }
        config.onAccessUnit(parts.reduce(into: Data()) { $0.append($1) }, isKey)
    }

    /// AVCC 长度前缀 → 原始 NAL 数组
    private func nalUnits(from sb: CMSampleBuffer) -> [Data] {
        guard let block = CMSampleBufferGetDataBuffer(sb) else { return [] }
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
        guard let dataPointer, length > 4 else { return [] }
        let bytes = UnsafeRawPointer(dataPointer)
        var nals: [Data] = []
        var offset = 0
        while offset + 4 <= length {
            var len32: UInt32 = 0
            memcpy(&len32, bytes + offset, 4)
            let nalLen = Int(CFSwapInt32BigToHost(len32))
            offset += 4
            guard nalLen > 0, offset + nalLen <= length else { break }
            nals.append(Data(bytes: bytes + offset, count: nalLen))
            offset += nalLen
        }
        return nals
    }
}

/// 在 VideoToolbox 的 outputHandler 闭包里回传编码结果（跨线程可变容器）
final class SampleBufferBox: @unchecked Sendable {
    var buffer: CMSampleBuffer?
}
