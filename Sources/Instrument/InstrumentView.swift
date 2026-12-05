import SwiftUI

/// 仪表遥测（只读呈现）
struct Telemetry: Equatable {
    var speedKmh: Double = 0
    var powerKW: Double = 0
    var batteryPercent: Double = 86
    var rangeKm: Double = 215
    var tripKm: Double = 0
    var tripSeconds: Int = 0
    var averageKmh: Double = 0
    var odoKm: Int = 24071
    var frontTireBar: Double = 1.7
    var frontTireC: Int = 10
    var rearTireBar: Double = 1.1
    var rearTireC: Int = 12
    var rearTireWarning: Bool = true
    var ambientC: Int = 6
    var gearParked: Bool = true
}

/// 骑行主界面（DESIGN_SPEC §2）
struct InstrumentView: View {
    var telemetry: Telemetry
    var mode: RideMode
    @State private var sweep = false

    var body: some View {
        ZStack {
            mode.background.ignoresSafeArea()

            VStack(spacing: 0) {
                StatusBarView(telemetry: telemetry)
                    .frame(height: 30)
                HStack(alignment: .top, spacing: 0) {
                    MenuColumnView()
                        .frame(width: 168)
                    DiagonalStripe(color: mode.accent)
                        .frame(width: 14)
                    centerAndGauge
                    RightStatsView(telemetry: telemetry)
                        .frame(width: 150)
                        .padding(.top, 56)
                }
                .padding(.horizontal, 10)
                BottomBarView(telemetry: telemetry)
                    .frame(height: 24)
            }
        }
        .overlay(modeSwitchSweep)
        .preferredColorScheme(.dark)
        .onChange(of: mode) { _ in
            sweep = true
        }
    }

    private var centerAndGauge: some View {
        ZStack(alignment: .topLeading) {
            RoadGaugeView(speed: telemetry.speedKmh, accent: mode.accent)
                .frame(width: 470, height: 250)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, 8)

            HStack(alignment: .top, spacing: 26) {
                CenterStatsView(telemetry: telemetry, accent: mode.accent)
                    .frame(width: 172)
                ModeNameView(mode: mode)
                    .padding(.top, 28)
                Spacer()
            }
            .padding(.top, 14)

            HeroView(telemetry: telemetry, accent: mode.accent)
                .padding(.top, 128)
        }
        .frame(maxWidth: .infinity)
    }

    private var modeSwitchSweep: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, mode.accent, .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.6)
                .offset(x: sweep ? geo.size.width * 0.7 : -geo.size.width * 0.7)
                .opacity(sweep ? 0 : 0.45)
                .onAppear { sweep = false }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 组件

struct StatusBarView: View {
    var telemetry: Telemetry
    var body: some View {
        HStack(spacing: 8) {
            Text("23:19").font(.system(size: 14, weight: .bold))
            Image(systemName: "cellularbars").font(.system(size: 11))
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 11))
            Spacer()
            HStack(spacing: 8) {
                Image(systemName: "arrow.left")
                Text("READY").font(.system(size: 13, weight: .bold)).tracking(1)
                Image(systemName: "arrow.right")
            }
            Spacer()
            Text("TCS\nON").font(.system(size: 8, weight: .heavy)).foregroundColor(Color(red: 0.24, green: 1, blue: 0.42))
            Text("ABS").font(.system(size: 10, weight: .heavy))
                .foregroundColor(Color(red: 1, green: 0.81, blue: 0.24))
            Text("\(telemetry.ambientC)°C").font(.system(size: 13, weight: .bold))
        }
        .foregroundColor(Color(red: 0.93, green: 0.95, blue: 0.97))
        .padding(.horizontal, 12)
    }
}

struct MenuColumnView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("消息").opacity(0.85)
            Text("导航").opacity(0.85)
            VStack(alignment: .leading, spacing: 3) {
                Text("行程")
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("单次时间").font(.system(size: 9)).foregroundColor(.gray)
                        Text("0h 0min").font(.system(size: 13, weight: .bold))
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 1) {
                        Text("单次里程").font(.system(size: 9)).foregroundColor(.gray)
                        Text("0.0 km").font(.system(size: 13, weight: .bold))
                    }
                }
                Text("按下进入 >").font(.system(size: 10)).foregroundColor(.gray)
            }
            .padding(8)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            Text("音乐").opacity(0.85)
            Text("设置").opacity(0.85)
        }
        .font(.system(size: 12))
        .tracking(2)
        .foregroundColor(Color(red: 0.78, green: 0.82, blue: 0.89))
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DiagonalStripe: View {
    var color: Color
    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [color, .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 3)
            .rotationEffect(.degrees(8))
            .shadow(color: color.opacity(0.7), radius: 6)
            .padding(.vertical, 18)
    }
}

struct CenterStatsView: View {
    var telemetry: Telemetry
    var accent: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("POWER").font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundColor(.gray)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(String(format: "%.1f", telemetry.powerKW)).font(.system(size: 27, weight: .heavy))
                Text("kW").font(.system(size: 13, weight: .bold)).foregroundColor(Color(white: 0.78))
            }
            SegmentBar(value: telemetry.powerKW / 5.2, accent: accent)
            Text("电量").font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundColor(.gray)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(Int(telemetry.batteryPercent))").font(.system(size: 27, weight: .heavy))
                Text("%").font(.system(size: 13, weight: .bold))
            }
            .foregroundColor(telemetry.batteryPercent < 20 ? Color(red: 1, green: 0.36, blue: 0.32) : .white)
            SegmentBar(value: telemetry.batteryPercent / 100, accent: accent)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("续航").font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundColor(.gray)
                Text("\(Int(telemetry.rangeKm))").font(.system(size: 19, weight: .heavy))
                Text("km").font(.system(size: 11, weight: .bold))
            }
        }
        .foregroundColor(.white)
    }
}

struct SegmentBar: View {
    var value: Double
    var accent: Color
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<12, id: \.self) { i in
                let on = Double(i) < value * 12
                Rectangle()
                    .fill(on ? (i > 8 ? accent : Color(white: 0.86)) : Color.white.opacity(0.14))
                    .frame(height: 5)
            }
        }
        .padding(.vertical, 3)
    }
}

struct HeroView: View {
    var telemetry: Telemetry
    var accent: Color
    var body: some View {
        VStack(spacing: 2) {
            if telemetry.gearParked {
                Text("P").font(.system(size: 84, weight: .black)).tracking(-2)
            } else {
                Text("\(Int(telemetry.speedKmh.rounded()))")
                    .font(.system(size: 84, weight: .black)).tracking(-2)
            }
            Text("KM/H").font(.system(size: 11, weight: .bold)).tracking(3).foregroundColor(Color(white: 0.58))
        }
        .shadow(color: .white.opacity(0.35), radius: 14)
        .frame(maxWidth: .infinity)
        .background(alignment: .topLeading) {
            Rectangle()
                .fill(LinearGradient(colors: [accent, .white.opacity(0.55), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 128, height: 3)
                .rotationEffect(.degrees(-24), anchor: .leading)
                .shadow(color: accent.opacity(0.8), radius: 6)
                .offset(x: -84, y: -8)
        }
    }
}

struct ModeNameView: View {
    var mode: RideMode
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(mode.rawValue)
                .font(.system(size: 52, weight: .black)).italic()
                .shadow(color: mode.glow, radius: 12)
                .shadow(color: mode.glow.opacity(0.5), radius: 28)
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    Rectangle()
                        .fill(i == mode.levelIndex ? mode.accent : Color.white.opacity(0.18))
                        .frame(height: 6)
                        .shadow(color: i == mode.levelIndex ? mode.glow : .clear, radius: 5)
                }
            }
            .frame(width: 150)
        }
        .foregroundColor(.white)
    }
}

struct RightStatsView: View {
    var telemetry: Telemetry
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            label("单次里程"); value(String(format: "%.1f km", telemetry.tripKm))
            label("单次时间"); value(Self.formatTime(telemetry.tripSeconds))
            label("平均速度"); value("\(Int(telemetry.averageKmh)) km/h")
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 10)).tracking(1).foregroundColor(Color(white: 0.58))
    }
    private func value(_ s: String) -> some View {
        Text(s).font(.system(size: 22, weight: .heavy)).foregroundColor(.white).padding(.bottom, 8)
    }
    static func formatTime(_ sec: Int) -> String {
        "\(sec / 3600)h \((sec % 3600) / 60)min"
    }
}

struct BottomBarView: View {
    var telemetry: Telemetry
    var body: some View {
        HStack {
            HStack(spacing: 3) {
                Text("F ").font(.system(size: 11, weight: .bold))
                Text(String(format: "%.1f", telemetry.frontTireBar)).font(.system(size: 13, weight: .bold))
                Text(" bar \(telemetry.frontTireC)°C").font(.system(size: 9))
            }
            Spacer()
            HStack(spacing: 4) {
                Text("odo").font(.system(size: 10, weight: .bold)).foregroundColor(Color(white: 0.55))
                Text("\(telemetry.odoKm)").font(.system(size: 13, weight: .heavy))
            }
            Spacer()
            if telemetry.rearTireWarning {
                HStack(spacing: 3) {
                    Text("胎压报警").font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 1, green: 0.81, blue: 0.24))
                    Text(String(format: "%.1f", telemetry.rearTireBar)).font(.system(size: 13, weight: .bold))
                    Text(" bar \(telemetry.rearTireC)°C R").font(.system(size: 9))
                }
                .foregroundColor(.white)
            }
        }
        .padding(.horizontal, 12)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom))
    }
}

/// 机身左右灯带（随主题色 + 油门增亮）
struct LEDStripView: View {
    var mode: RideMode
    var throttle: Double
    var body: some View {
        HStack {
            strip; Spacer(); strip
        }
    }
    private var strip: some View {
        Capsule()
            .fill(LinearGradient(colors: [.white.opacity(0.15), mode.ledColor, .white.opacity(0.15)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 10)
            .shadow(color: mode.glow, radius: 12 + throttle * 10)
            .shadow(color: mode.glow.opacity(0.5), radius: 30 + throttle * 18)
            .opacity(0.55 + throttle * 0.45)
    }
}
