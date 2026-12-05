import Foundation

/// 车把手势可触发的动作（M3Instrument 自有动作 + CarPlay 透传）。
enum ControlAction: String, CaseIterable {
    // 本 App HMI
    case modeNext, modePrev      // 切换骑行模式 ECO→COAST→A→X1
    case select                  // 确认/进入
    case back                    // 返回
    // CarPlay 透传（经事件通道，由共存层处理；本工程不克隆 CarPlay 协议）
    case knobNext, knobPrev
    case siri, home
}

/// 手势 → 动作 映射（与 CarWithin 三套预设对齐，外加 M3 自定义档）。
struct ControlMapping {
    var up, down, doubleUp, doubleDown: ControlAction

    /// 与 CarWithin `navigation` 预设一致
    static let navigation = ControlMapping(
        up: .knobPrev, down: .knobNext, doubleUp: .select, doubleDown: .back)
    /// 与 CarWithin `siriHome` 预设一致
    static let siriHome = ControlMapping(
        up: .siri, down: .home, doubleUp: .select, doubleDown: .back)
    /// 与 CarWithin `confirmBack` 预设一致
    static let confirmBack = ControlMapping(
        up: .select, down: .back, doubleUp: .modePrev, doubleDown: .modeNext)
    /// M3 骑行档：上下切模式、双击确认/返回
    static let ride = ControlMapping(
        up: .modeNext, down: .modePrev, doubleUp: .select, doubleDown: .back)

    static let presets: [(name: String, mapping: ControlMapping)] = [
        ("M3 骑行", .ride),
        ("导航旋钮", .navigation),
        ("Siri/主屏", .siriHome),
        ("确认/返回", .confirmBack),
    ]

    func action(for gesture: HandlebarGesture) -> ControlAction {
        switch gesture {
        case .up: return up
        case .down: return down
        case .doubleUp: return doubleUp
        case .doubleDown: return doubleDown
        }
    }
}

/// CarPlay 事件出口（共存层接入 CarWithin 的事件通道时实现；未连接时只记录）。
/// 本工程不实现、不克隆 CarPlay 协议。
protocol CarPlayEventSink {
    var isAvailable: Bool { get }
    func send(_ action: ControlAction)
}

struct NoopCarPlaySink: CarPlayEventSink {
    let isAvailable = false
    func send(_ action: ControlAction) {}
}
