import Foundation

/// 九号云只读数据源：经 `ninecli serve` 本地 REST 代理取数（默认 127.0.0.1:18009，
/// 真机可配为电脑局域网 IP）。不复刻九号业务族的加密信封，不调用任何车控端点
/// （engine_start/stop、bell、open_buck 一律禁止）。
///
/// 能力边界（公开资料已核实）：
/// - 可用：电量 dump_energy、续航 precise_estimate_mileage、功率 pwr（单位未证实）、
///   充电状态、行程里程/能耗、电池温度/电压/循环。
/// - 不可用：实时车速、总里程 ODO、胎压 F/R、挡位/骑行模式 —— 云端无此字段，
///   且轮询 ≥30s 无法支撑骑行仪表。实时数据需走 BLE（公开协议资料缺失，待实车抓包），
///   在 `LiveRideProvider` 落地前，骑行 HUD 由 Mock/本地推算驱动。
final class NinebotCloudProvider: VehicleDataProvider {
    struct Config {
        /// ninecli serve 代理地址
        var baseURL = URL(string: "http://127.0.0.1:18009")!
        /// 车辆 SN（/vehicles 列表里的 sn 字段）
        var vehicleSN: String = ""
        /// 云端最短 30s，默认 120s（与社区集成一致）
        var pollInterval: TimeInterval = 120
    }

    var onUpdate: ((Telemetry) -> Void)?
    private var config: Config
    private var timer: Timer?
    private var telemetry = Telemetry()

    init(config: Config) {
        self.config = config
    }

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: config.pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let sn = config.vehicleSN
        guard !sn.isEmpty else { return }
        fetch(path: "vehicles/\(sn)/status") { [weak self] json in
            guard let self, let json else { return }
            if let v = json["dump_energy"] as? Double { self.telemetry.batteryPercent = v }
            if let v = json["precise_estimate_mileage"] as? Double { self.telemetry.rangeKm = v }
            if let v = json["pwr"] as? Double {
                // 单位未证实：按 kW 解读待实车校准
                self.telemetry.powerKW = v
            }
            self.onUpdate?(self.telemetry)
        }
        fetch(path: "vehicles/\(sn)/travel") { [weak self] json in
            guard let self, let json else { return }
            if let list = json["list"] as? [[String: Any]],
               let first = list.first,
               let km = first["mileages"] as? Double {
                self.telemetry.tripKm = km
            }
            self.onUpdate?(self.telemetry)
        }
    }

    private func fetch(path: String, completion: @escaping ([String: Any]?) -> Void) {
        let url = config.baseURL.appendingPathComponent(path)
        URLSession.shared.dataTask(with: url) { data, _, _ in
            var json: [String: Any]?
            if let data {
                json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            }
            DispatchQueue.main.async { completion(json) }
        }.resume()
    }
}

/// 实时骑行数据（车速/胎压/挡位/模式）的 BLE 接口占位。
/// 公开资料无九号电动摩托 GATT 协议（kick scooter 刷机协议不通用），需实车抓包后实现。
protocol LiveRideProvider {
    var onTelemetry: ((Telemetry) -> Void)? { get set }
    func start() throws
    func stop()
}
