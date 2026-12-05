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
        var sb: CMSampleBuffer?
        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: pts,
            duration: CMTime(value: 1, timescale: CMTimeScale(config.fps)),
            frameProperties: nil,
            infoFlagsOut: nil,
            sampleBufferOut: &sb
        )
        guard status == noErr, let sb else {
            throw NSError(domain: "VideoEncoder", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "EncodeFrame failed \(status)"])
        }
        emit(sb)
    }

    private func emit(_ sb: CMSampleBuffer) {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[CFString: Any]]
        let isKey = !(attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)

        var parts: [Data] = []
        if isKey, let fmt = CMSampleBufferGetFormatDescription(sb) {
            for i in 0..<3 {
                var ptr: UnsafePointer<UInt8>?
                var size = 0
                var count = 0
                var headerLen = 0
                CMFormatDescriptionGetH264ParameterSetAtIndex(fmt, Int32(i), &ptr, &size, &count, &headerLen)
                if let ptr, size > 0 {
                    parts.append(Data([0, 0, 0, 1]))
                    parts.append(Data(bytes: ptr, count: size))
                }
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
