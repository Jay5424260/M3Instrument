import Foundation
import CommonCrypto
import Security

/// 九号车辆 BLE 帧：`5A A5 | len | src | dst | command | index | payload`
/// len = payload 长度；明文总长 = len+7，加密总长 = len+13（+tag4 +serial2）。
/// 协议事实来源：AGPL 项目 CarWithin 的源码事实提取（未复制代码），见 NINEBOT_BLE_PROTOCOL.md。
struct VehicleBLEFrame {
    static let magic: [UInt8] = [0x5A, 0xA5]
    static let maxPayload = 242
    static let phoneSrc: UInt8 = 0x3E

    var src: UInt8
    var dst: UInt8
    var command: UInt8
    var index: UInt8
    var payload: Data

    func plainData() -> Data {
        var d = Data(Self.magic)
        d.append(UInt8(payload.count & 0xFF))
        d.append(contentsOf: [src, dst, command, index])
        d.append(payload)
        return d
    }

    static func parse(_ data: Data) -> VehicleBLEFrame? {
        guard data.count >= 7, data[0] == magic[0], data[1] == magic[1] else { return nil }
        let len = Int(data[2])
        guard data.count >= 7 + len else { return nil }
        return VehicleBLEFrame(src: data[3], dst: data[4], command: data[5], index: data[6],
                               payload: data.subdata(in: 7..<(7 + len)))
    }
}

/// 已证实的九号指令集（其余 opcode 不存在或未知，勿臆造）
enum NinebotCommand {
    static let authChallenge: UInt8 = 0x5B   // 取挑战：回 authParam(16B)+SN
    static let keyWrite: UInt8 = 0x5C        // 写 32B 候选密钥；回 idx=0 等按 P 键，idx=1 写入确认
    static let auth: UInt8 = 0x5D            // payload=SN；回 idx=1 认证成功
    static let navigation: UInt8 = 0x71      // dst=0x23：[1]开 / [0]停 / idx=0x30 查询 / idx=0xFF 退出
    static let navDst: UInt8 = 0x23
    static let pairDst: UInt8 = 0x04
}

/// 加密封装（协议事实：SHA1 派生 + AES-ECB 掩码 + tag/序号）。待实车验证。
enum NinebotCrypto {
    /// 缺省侧常量（协议事实）
    static let defaultKeyHalf = Data([0x97, 0xCF, 0xB8, 0x02, 0x84, 0x41, 0x43, 0xDE,
                                      0x56, 0x00, 0x2B, 0x3B, 0x34, 0x78, 0x0A, 0x5D])

    /// 密钥派生：SHA1(pad16(first) || pad16(second))[0..<16]
    static func deriveKey(_ first: Data, _ second: Data) -> Data {
        var joined = pad16(first)
        joined.append(pad16(second))
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        joined.withUnsafeBytes { CC_SHA1($0.baseAddress, CC_LONG(joined.count), &digest) }
        return Data(digest.prefix(16))
    }

    private static func pad16(_ d: Data) -> Data {
        d.count >= 16 ? Data(d.prefix(16)) : d + Data(repeating: 0, count: 16 - d.count)
    }

    /// AES-128 单块加密（ECB，无填充）——掩码流/tag 生成的基础
    static func aesBlock(_ key: Data, _ block: Data) -> Data {
        precondition(key.count == 16 && block.count == 16)
        var out = [UInt8](repeating: 0, count: 16)
        var outLen = 0
        _ = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES128),
                    CCOptions(kCCOptionECBMode),
                    key.bytes, 16, nil, block.bytes, 16, &out, 16, &outLen)
        return Data(out)
    }

    /// PRE_COMM（serial=0）：body 与 AES-ECB(key) 掩码异或；校验 `~sum16`；
    /// 尾部 `[0,0,ck_lo,ck_hi,0,0]`（serial=0）。具体块计数语义待实车验证。
    static func preCommBody(key: Data, plain: Data) -> Data {
        var body = plain
        for i in stride(from: 0, to: body.count, by: 16) {
            let mask = aesBlock(key, Data(repeating: UInt8(i / 16), count: 16))
            for j in 0..<min(16, body.count - i) {
                body[body.startIndex + i + j] ^= mask[mask.startIndex + j]
            }
        }
        var sum: UInt16 = 0
        for b in body { sum &+= UInt16(b) }
        let ck = ~sum
        body.append(contentsOf: [0x00, 0x00, UInt8(ck & 0xFF), UInt8(ck >> 8), 0x00, 0x00])
        return body
    }

    /// 序号模式 nonce = serial(BE32) || auth[0..<8]
    static func nonce(serial: UInt32, auth: Data) -> Data {
        Data([UInt8(serial >> 24), UInt8(serial >> 16), UInt8(serial >> 8), UInt8(serial)])
            + auth.prefix(8)
    }
}

private extension Data {
    var bytes: [UInt8] { [UInt8](self) }
}

/// 配对/导航状态机（GATT：Nordic UART 6E400001/02/03）。
/// 只做配对认证 + 仪表导航启停；绝不触碰车控（engine_start/stop、bell、open_buck）。
final class NinebotVehicleLink {
    enum Phase: String {
        case idle, challenge, waitingPPress, authenticating, paired, failed
    }

    var onPhase: ((Phase, String) -> Void)?
    private(set) var phase: Phase = .idle
    private var authParam = Data()
    private var serialNumber = Data()
    private var pendingKey = Data()
    private var confirmedKey = Data()
    private var deadline: Date?

    /// 0x5B 取挑战
    func startPairing() {
        phase = .challenge
        deadline = Date().addingTimeInterval(60)
        let frame = VehicleBLEFrame(src: VehicleBLEFrame.phoneSrc, dst: NinebotCommand.pairDst,
                                    command: NinebotCommand.authChallenge, index: 0, payload: Data())
        onPhase?(phase, "发送 0x5B 取挑战（60 秒内完成）")
        send?(frame.plainData())
    }

    /// 生成并下发候选密钥（0x5C，32B）；回 idx=0 后提示按 P 键
    func writeCandidateKey() {
        pendingKey = Self.randomBytes(32)
        let frame = VehicleBLEFrame(src: VehicleBLEFrame.phoneSrc, dst: NinebotCommand.pairDst,
                                    command: NinebotCommand.keyWrite, index: 0, payload: pendingKey)
        phase = .waitingPPress
        onPhase?(phase, "发送 0x5C 候选密钥；收到 idx=0 后请短按车上的 P 键")
        send?(frame.plainData())
    }

    /// 0x5D 认证（payload=SN）
    func authenticate() {
        let frame = VehicleBLEFrame(src: VehicleBLEFrame.phoneSrc, dst: NinebotCommand.pairDst,
                                    command: NinebotCommand.auth, index: 0, payload: serialNumber)
        phase = .authenticating
        onPhase?(phase, "发送 0x5D 认证")
        send?(frame.plainData())
    }

    /// 自动开仪表导航（0x71 → dst=0x23，payload [1]）
    func requestNavigation() {
        let frame = VehicleBLEFrame(src: VehicleBLEFrame.phoneSrc, dst: NinebotCommand.navDst,
                                    command: NinebotCommand.navigation, index: 0,
                                    payload: Data([0x01]))
        onPhase?(phase, "发送 0x71 开启仪表导航")
        send?(frame.plainData())
    }

    func stopNavigation() {
        let frame = VehicleBLEFrame(src: VehicleBLEFrame.phoneSrc, dst: NinebotCommand.navDst,
                                    command: NinebotCommand.navigation, index: 0,
                                    payload: Data([0x00]))
        send?(frame.plainData())
    }

    /// 收帧处理（明文路径；加密帧解析在实车验证阶段接入）
    func handle(_ data: Data) {
        guard let f = VehicleBLEFrame.parse(data) else { return }
        switch f.command {
        case NinebotCommand.authChallenge:
            if f.payload.count >= 16 {
                authParam = f.payload.prefix(16)
                serialNumber = f.payload.dropFirst(16)
                onPhase?(.challenge, "收到 authParam+SN(\(serialNumber.count)B)")
            }
        case NinebotCommand.keyWrite:
            if f.index == 0 {
                phase = .waitingPPress
                onPhase?(phase, "车机就绪：请在 60 秒内短按 P 键")
            } else if f.index == 1 {
                onPhase?(phase, "密钥写入确认，开始认证")
                authenticate()
            }
        case NinebotCommand.auth:
            if f.index == 1 {
                confirmedKey = pendingKey
                phase = .paired
                onPhase?(phase, "认证成功，已配对")
            } else {
                phase = .failed
                onPhase?(phase, "认证被拒（index=\(f.index)）")
            }
        case NinebotCommand.navigation:
            onPhase?(phase, "导航应答 idx=\(f.index) payload=\(f.payload.map { String(format: "%02X", $0) }.joined())")
        default:
            break
        }
    }

    /// 注入发送出口（连到 BLE 写特征 6E400002）
    var send: ((Data) -> Void)?

    private static func randomBytes(_ n: Int) -> Data {
        var d = Data(count: n)
        _ = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, n, $0.baseAddress!) }
        return d
    }
}
