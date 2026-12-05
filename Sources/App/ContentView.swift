import SwiftUI

@main
struct M3InstrumentApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

/// 调试台共用状态：投屏闭包需要实时读取，放引用类型里
final class RigModel: ObservableObject {
    @Published var telemetry = Telemetry()
    @Published var mode: RideMode = .eco
    @Published var throttle: Double = 0.0
    @Published var gestureLog = "按键控制待命（车把音量键=手势）"
    let provider = MockVehicleDataProvider()
    let control = ControlCenter()
}

struct ContentView: View {
    @StateObject private var rig = RigModel()
    @State private var casting = false
    @State private var linkOK: Bool?
    @State private var output: ClusterStreamOutput?

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                InstrumentView(telemetry: rig.telemetry, mode: rig.mode)
                LEDStripView(mode: rig.mode, throttle: rig.throttle)
                    .padding(.horizontal, 2)
                    .allowsHitTesting(false)
            }
            .frame(height: 320)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            HStack(spacing: 10) {
                ForEach(RideMode.allCases) { m in
                    Button {
                        rig.mode = m
                    } label: {
                        Text(m.rawValue)
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(rig.mode == m ? m.accent : Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 9))
                            .foregroundColor(rig.mode == m ? .black : .white)
                    }
                }
                Slider(value: $rig.throttle, in: 0...1) { Text("油门") }
                    .frame(width: 150)
                    .tint(rig.mode.accent)

                Button {
                    toggleCasting()
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(linkOK == true ? Color.green : (linkOK == false ? Color.red : Color.gray))
                            .frame(width: 8, height: 8)
                        Text(casting ? "停止投屏" : "投屏到仪表")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(casting ? Color.red.opacity(0.8) : Color.white.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 9))
                    .foregroundColor(.white)
                }
            }

            Text(rig.gestureLog)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.green)

            Text("调试台：真机上车时移除本控制条。投屏前置：连车辆蓝牙+热点，首次先开「九号出行」投屏导航出画，再与本 App 切换（5012 端口互斥）")
                .font(.system(size: 10))
                .foregroundColor(.gray)
                .multilineTextAlignment(.center)
        }
        .padding()
        .background(Color(red: 0.04, green: 0.05, blue: 0.07))
        .onAppear {
            rig.provider.onUpdate = { [rig] t in
                DispatchQueue.main.async { rig.telemetry = t }
            }
            rig.provider.setThrottle(rig.throttle)
            rig.provider.start()
            rig.control.onAction = { [rig] action in
                DispatchQueue.main.async {
                    switch action {
                    case .modeNext, .modePrev:
                        let all = RideMode.allCases
                        var i = all.firstIndex(of: rig.mode) ?? 0
                        i = action == .modeNext ? (i + 1) % all.count : (i + all.count - 1) % all.count
                        rig.mode = all[i]
                    default:
                        break
                    }
                }
            }
            rig.control.onGestureLog = { [rig] msg in
                DispatchQueue.main.async { rig.gestureLog = msg }
            }
            rig.control.start()
        }
        .onDisappear {
            rig.provider.stop()
            rig.control.stop()
            output?.stop()
        }
        .onChange(of: rig.throttle) { v in rig.provider.setThrottle(v) }
    }

    private func toggleCasting() {
        if casting {
            output?.stop()
            output = nil
            casting = false
            linkOK = nil
            return
        }
        let out = ClusterStreamOutput(config: .init(
            telemetryProvider: { [rig] in (rig.telemetry, rig.mode) },
            onLinkStatus: { ok in
                DispatchQueue.main.async { linkOK = ok }
            }
        ))
        do {
            try out.start(sourceView: UIView())
            output = out
            casting = true
        } catch {
            linkOK = false
            casting = false
        }
    }
}
