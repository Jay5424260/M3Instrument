import SwiftUI
import UIKit

/// 实车投屏输出：SwiftUI 仪表 → 848×480 帧 → H.264 → UDP 5012/5013 → 仪表 5 寸投屏模式。
///
/// 出画前置条件（与官方投屏导航同一通道）：
/// 1. 手机连车辆蓝牙并加入车辆热点（仪表默认 192.168.1.1）；
/// 2. 首次需在「九号出行」开启"投屏导航"把仪表切入接收态，出画后可关闭官方 App
///    （若本地 5012 被官方 App 占用会报端口占用，需先退出官方 App）；
/// 3. 5 寸路径无触控回传、无伴音（声音仍走手机/蓝牙）。
///
/// CarPlay 交互由 CarWithin（开源）在同一投屏通道上承载，本输出与之互斥使用同一端口，
/// 切换时先停一方再启另一方。本工程不实现、不克隆 CarPlay 协议。
@MainActor
final class ClusterStreamOutput: NSObject, ProjectionOutput {
    struct Config {
        var host: String = NinebotWire.defaultClusterIP
        /// 每帧提供当前遥测与模式
        var telemetryProvider: () -> (telemetry: Telemetry, mode: RideMode)
        /// 链路状态（主线程）
        var onLinkStatus: ((Bool) -> Void)?
    }

    private let config: Config
    private let transport: NinebotUDPTransport
    private let frameSource = FrameSource()
    private var encoder: VideoEncoder?
    private var renderTimer: Timer?
    private let outputSize = CGSize(width: 848, height: 480)
    private var startTime = Date()

    private(set) var isActive = false

    init(config: Config) {
        self.config = config
        self.transport = NinebotUDPTransport()
        super.init()
        // 链路状态由传输层线程回传，统一跳回主线程再通知 UI
        let linkStatus = config.onLinkStatus
        self.transport.onLinkStatus = { ok in
            DispatchQueue.main.async { linkStatus?(ok) }
        }
    }

    func start(sourceView: UIView) throws {
        guard !isActive else { return }
        try transport.start()

        let encoder = VideoEncoder(config: VideoEncoder.Config(
            width: Int(outputSize.width),
            height: Int(outputSize.height),
            fps: 30,
            bitrate: 1_500_000,
            keyframeInterval: 15,
            onAccessUnit: { [weak self] annexB, isKey in
                guard let self else { return }
                let ts = UInt32(Date().timeIntervalSince(self.startTime) * 1000)
                self.transport.sendAccessUnit(annexB, timestampMs: ts, isKeyFrame: isKey)
            }
        ))
        try encoder.start()
        self.encoder = encoder
        startTime = Date()

        let timer = Timer(timeInterval: 1.0 / 30.0, target: self,
                          selector: #selector(frameTick(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
        isActive = true
    }

    /// 30fps 定时出帧（主 RunLoop 回调；FrameSource 与编码均在主线程串行执行）
    @objc private func frameTick(_ timer: Timer) {
        renderFrame()
    }

    func stop() {
        renderTimer?.invalidate()
        renderTimer = nil
        encoder?.stop()
        encoder = nil
        transport.stop()
        isActive = false
    }

    private func renderFrame() {
        let (telemetry, mode) = config.telemetryProvider()
        let view = InstrumentView(telemetry: telemetry, mode: mode)
        guard let buffer = frameSource.makeBuffer(from: view, size: outputSize) else { return }
        try? encoder?.encode(pixelBuffer: buffer)
    }
}
