import UIKit

/// 投屏输出抽象：把本机渲染的仪表画面上送到实车仪表「5 寸投屏模式」。
/// 当前实现：`ClusterStreamOutput`（848×480 H.264 → UDP 5012/5013）。
///
/// 通道说明（见 CARPLAY_AND_DEPLOY.md）：
/// - 官方通道 = 蓝牙 + 车辆热点 + 仪表投屏入口（百度投屏导航即走此路）。
/// - 5 寸路径无触控回传、无伴音；本地 5012/5013 与官方 App/CarWithin 互斥占用。
/// - 本工程不实现、不克隆 Apple CarPlay 协议；CarPlay 交互由 CarWithin
///   （开源）在同一通道承载，与本输出切换使用。
@MainActor
protocol ProjectionOutput {
    var isActive: Bool { get }
    func start(sourceView: UIView) throws
    func stop()
}
