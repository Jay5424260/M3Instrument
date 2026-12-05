import Foundation

/// 车辆数据只读接口：不向整车写入任何信号（安全约束见 README）。
protocol VehicleDataProvider {
    var onUpdate: ((Telemetry) -> Void)? { get set }
    func start()
    func stop()
}

/// 预览/演示用：模拟骑行动效
final class MockVehicleDataProvider: VehicleDataProvider {
    var onUpdate: ((Telemetry) -> Void)?
    private var timer: Timer?
    private var telemetry = Telemetry()
    private var throttle = 0.0

    func setThrottle(_ v: Double) { throttle = min(max(v, 0), 1) }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let limit = 75.0
            if self.throttle > 0 {
                self.telemetry.speedKmh = min(limit, self.telemetry.speedKmh + self.throttle * 1.4)
                self.telemetry.powerKW = self.throttle * 5.2 * (0.45 + 0.55 * self.telemetry.speedKmh / limit)
                self.telemetry.batteryPercent = max(0, self.telemetry.batteryPercent - 0.002)
            } else {
                self.telemetry.speedKmh = max(0, self.telemetry.speedKmh - 0.6)
                self.telemetry.powerKW = 0
            }
            self.telemetry.gearParked = self.telemetry.speedKmh < 0.5
            self.telemetry.tripKm += self.telemetry.speedKmh * 0.1 / 3600
            self.telemetry.tripSeconds += 1
            self.telemetry.averageKmh = self.telemetry.tripSeconds > 2
                ? self.telemetry.tripKm / (Double(self.telemetry.tripSeconds) / 3600) : 0
            self.onUpdate?(self.telemetry)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

/// 九号云/蓝牙适配器占位：接入点为只读查询（速度/电量/胎压/ODO/模式）。
/// 真实协议参考社区集成 hasscc/ninebot（Home Assistant 云 API）；
/// 蓝牙侧需实车抓包/官方资料后补齐——当前仅定义接口与错误面，不猜测协议。
final class NinebotReadOnlyProvider: VehicleDataProvider {
    enum ProviderError: Error {
        case notConfigured
        case offline
    }

    var onUpdate: ((Telemetry) -> Void)?
    /// 由用户配置（App 内登录九号出行账号后的令牌等），绝不写入。
    var credential: String?

    func start() {
        // TODO(B3): 接九号云 API / BLE GATT 只读特征。
        // 未配置时保持静默，UI 使用 Mock 数据。
    }

    func stop() {}
}
