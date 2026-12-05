import SwiftUI

/// 骑行模式主题（DESIGN_SPEC §3）
enum RideMode: String, CaseIterable, Identifiable {
    case eco = "ECO"
    case coast = "COAST"
    case auto = "A"
    case x1 = "X1"

    var id: String { rawValue }

    /// 等级条点亮段（0...4）
    var levelIndex: Int {
        switch self {
        case .eco: return 0
        case .coast: return 1
        case .x1: return 2
        case .auto: return 4
        }
    }

    /// 演示用极速 km/h（真实值由车辆数据覆盖）
    var demoSpeedLimit: Double {
        switch self {
        case .eco: return 25
        case .coast: return 45
        case .auto: return 60
        case .x1: return 75
        }
    }

    var demoMaxPowerKW: Double {
        switch self {
        case .eco: return 1.2
        case .coast: return 2.2
        case .auto: return 3.2
        case .x1: return 5.2
        }
    }

    var accent: Color {
        switch self {
        case .eco: Color(red: 0.24, green: 0.91, blue: 0.43)
        case .coast: Color(red: 0.22, green: 0.78, blue: 1.0)
        case .auto: Color(red: 0.50, green: 0.91, blue: 1.0)
        case .x1: Color(red: 1.0, green: 0.48, blue: 0.24)
        }
    }

    var glow: Color { accent.opacity(0.55) }

    /// 屏幕辉光：中心亮色 → 边缘暗底
    var background: LinearGradient {
        let mid: Color
        switch self {
        case .eco: mid = Color(red: 0.05, green: 0.24, blue: 0.13)
        case .coast: mid = Color(red: 0.07, green: 0.25, blue: 0.43)
        case .auto: mid = Color(red: 0.08, green: 0.35, blue: 0.44)
        case .x1: mid = Color(red: 0.43, green: 0.10, blue: 0.06)
        }
        return LinearGradient(
            colors: [mid, Color(red: 0.02, green: 0.03, blue: 0.05)],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
        )
    }

    /// 灯带颜色
    var ledColor: Color { accent }
}
