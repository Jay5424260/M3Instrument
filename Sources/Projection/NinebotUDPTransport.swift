import Foundation
import Network

/// 仪表投屏 UDP 传输：视频 → 5012，心跳/bye → 5013（仪表默认 192.168.1.1）。
/// 手机本地 bind 5012/5013（与官方 App 同约定；被占用时启动失败并提示）。
final class NinebotUDPTransport {
    struct Config {
        var host: String = NinebotWire.defaultClusterIP
        var videoPort: UInt16 = NinebotWire.videoPort
        var controlPort: UInt16 = NinebotWire.controlPort
        /// 4s 未收到心跳回复 → 链路判定为断开
        var replyTimeout: TimeInterval = 4
    }

    enum TransportError: Error {
        case localPortBusy(UInt16)
        case notReady
    }

    private let config: Config
    private let queue = DispatchQueue(label: "m3.ninebot.udp")
    private var videoConn: NWConnection?
    private var controlConn: NWConnection?
    private var heartbeatTimer: DispatchSourceTimer?
    private var heartbeatCounter: UInt32 = 0
    private var lastReplyAt: TimeInterval = 0
    /// >12 包/帧时每 8 包限速 750µs（对齐公开资料的发送节奏）
    private var packetsThisBurst = 0

    /// 链路状态回调（主线程）
    var onLinkStatus: ((Bool) -> Void)?

    init(config: Config = Config()) {
        self.config = config
    }

    func start() throws {
        lastReplyAt = Date().timeIntervalSince1970
        videoConn = try makeConnection(port: config.videoPort, localPort: config.videoPort)
        controlConn = try makeConnection(port: config.controlPort, localPort: config.controlPort)
        startReplyLoop()
        startHeartbeat()
    }

    func stop() {
        send(NinebotWire.bye(), to: controlConn)
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        videoConn?.cancel()
        controlConn?.cancel()
        videoConn = nil
        controlConn = nil
    }

    /// 发送一个访问单元（内部切片封包）
    func sendAccessUnit(_ annexB: Data, timestampMs: UInt32, isKeyFrame: Bool) {
        queue.async { [weak self] in
            guard let self, let conn = self.videoConn else { return }
            var seq = self.seqState
            let packets = NinebotWire.videoPackets(
                accessUnit: annexB, timestampMs: timestampMs, isKeyFrame: isKeyFrame, seq: &seq
            )
            self.seqState = seq
            self.packetsThisBurst = packets.count
            for (i, pkt) in packets.enumerated() {
                self.send(pkt, to: conn)
                if packets.count > 12, (i + 1) % 8 == 0 {
                    usleep(750)
                }
            }
        }
    }

    private var seqState: UInt16 = 0

    // MARK: - private

    private func makeConnection(port: UInt16, localPort: UInt16) throws -> NWConnection {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(config.host), port: NWEndpoint.Port(rawValue: port)!)
        let local = NWEndpoint.hostPort(host: "0.0.0.0", port: NWEndpoint.Port(rawValue: localPort)!)
        let params = NWParameters.udp
        params.requiredLocalEndpoint = local
        params.allowLocalEndpointReuse = true
        let conn = NWConnection(to: endpoint, using: params)
        conn.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.onLinkStatus?(false)
            }
        }
        conn.start(queue: queue)
        return conn
    }

    private func send(_ data: Data, to conn: NWConnection?) {
        guard let conn else { return }
        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            if let error = error as NSError?, error.domain == NSPOSIXErrorDomain, error.code == 48 {
                // EADDRINUSE：本地 5012/5013 被官方 App 等占用
                self?.onLinkStatus?(false)
            }
        })
    }

    /// 控制口持续收心跳回复
    private func startReplyLoop() {
        guard let conn = controlConn else { return }
        conn.receiveMessage { [weak self] content, _, _, error in
            guard let self else { return }
            if let content, NinebotWire.isHeartbeatReply(content) {
                self.lastReplyAt = Date().timeIntervalSince1970
                DispatchQueue.main.async { self.onLinkStatus?(true) }
            }
            if error == nil { self.startReplyLoop() }
        }
    }

    private func startHeartbeat() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0)
        timer.setEventHandler { [weak self] in
            guard let self, let conn = self.controlConn else { return }
            self.heartbeatCounter &+= 1
            self.send(NinebotWire.heartbeat(counter: self.heartbeatCounter), to: conn)
            if Date().timeIntervalSince1970 - self.lastReplyAt > self.config.replyTimeout {
                DispatchQueue.main.async { self.onLinkStatus?(false) }
            }
        }
        timer.resume()
        heartbeatTimer = timer
    }
}
