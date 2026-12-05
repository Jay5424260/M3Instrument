import Foundation

/// 九号 5 寸仪表投屏线格式（独立重写的干净室实现）。
///
/// 规格来源：公开逆向资料（CarWithin 项目 NinebotProtocol 文档/代码注释，AGPL-3.0）。
/// 线格式/封包规格本身不受版权保护；本文件不包含第三方代码。
/// 注意：参数对 M3 5 寸的适用性需实车验证（公开资料未按 M3 型号标注）。
enum NinebotWire {
    static let videoPort: UInt16 = 5012
    static let controlPort: UInt16 = 5013
    static let defaultClusterIP = "192.168.1.1"
    /// 单包载荷上限
    static let maxPayload = 1380

    // MARK: 视频包（20B 头 + ≤1380B 载荷）

    /// 将一个访问单元（Annex-B）切片封包。
    /// 头部布局：[0]=0x90 [1]=0x20|(末包?0x80) [2..3]=seq BE [4..7]=毫秒时间戳 BE
    ///          [15]=1 [17]=(关键帧?1:2)|(首包?0x10)|(末包?0x08)
    ///          [18..19]=tsExt=((ts&0x3FF)|0x0400) LE
    static func videoPackets(accessUnit: Data, timestampMs: UInt32, isKeyFrame: Bool, seq: inout UInt16) -> [Data] {
        let chunks = accessUnit.chunked(maxPayload)
        var packets: [Data] = []
        packets.reserveCapacity(chunks.count)
        for (i, chunk) in chunks.enumerated() {
            let isFirst = i == 0
            let isLast = i == chunks.count - 1
            var h = Data(count: 20)
            h[0] = 0x90
            h[1] = isLast ? 0xA0 : 0x20
            h[2] = UInt8(truncatingIfNeeded: seq >> 8)
            h[3] = UInt8(truncatingIfNeeded: seq)
            h[4] = UInt8(truncatingIfNeeded: timestampMs >> 24)
            h[5] = UInt8(truncatingIfNeeded: timestampMs >> 16)
            h[6] = UInt8(truncatingIfNeeded: timestampMs >> 8)
            h[7] = UInt8(truncatingIfNeeded: timestampMs)
            h[15] = 0x01
            var flags: UInt8 = isKeyFrame ? 0x01 : 0x02
            if isFirst { flags |= 0x10 }
            if isLast { flags |= 0x08 }
            h[17] = flags
            let tsExt = UInt16(truncatingIfNeeded: timestampMs & 0x3FF) | 0x0400
            h[18] = UInt8(truncatingIfNeeded: tsExt)        // LE 低字节
            h[19] = UInt8(truncatingIfNeeded: tsExt >> 8)   // LE 高字节
            var pkt = h
            pkt.append(chunk)
            packets.append(pkt)
            seq &+= 1
        }
        return packets
    }

    // MARK: 控制口（UDP 5013）

    /// 1Hz 心跳：[0]=0x85 [1]=0xCC [2]=0 [3]=0x04 … [12..15]=counter LE32 [16]=2
    static func heartbeat(counter: UInt32) -> Data {
        var d = Data(count: 20)
        d[0] = 0x85
        d[1] = 0xCC
        d[3] = 0x04
        d[12] = UInt8(truncatingIfNeeded: counter)
        d[13] = UInt8(truncatingIfNeeded: counter >> 8)
        d[14] = UInt8(truncatingIfNeeded: counter >> 16)
        d[15] = UInt8(truncatingIfNeeded: counter >> 24)
        d[16] = 0x02
        return d
    }

    /// 结束信令（发往控制口）
    static func bye() -> Data {
        Data([0x80, 0xCB, 0x00, 0x00])
    }

    /// 心跳回复判定：与心跳同形（前缀 0x85 0xCC）即可视为链路存活
    static func isHeartbeatReply(_ data: Data) -> Bool {
        data.count >= 20 && data[0] == 0x85 && data[1] == 0xCC
    }
}

extension Data {
    func chunked(_ size: Int) -> [Data] {
        guard !isEmpty else { return [] }
        var out: [Data] = []
        var i = startIndex
        while i < endIndex {
            let j = index(i, offsetBy: size, limitedBy: endIndex) ?? endIndex
            out.append(self[i..<j])
            i = j
        }
        return out
    }
}
