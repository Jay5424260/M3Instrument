import Foundation

/// 按键控制总装：手势 → 映射 → 分发（HMI 动作 / CarPlay 透传）。
/// 每次手势消费后把系统音量拉回锚点，保证下次按键可识别。
final class ControlCenter {
    /// 本 App HMI 动作回调（主线程）
    var onAction: ((ControlAction) -> Void)?
    /// 最近一次手势（调试台显示）
    var onGestureLog: ((String) -> Void)?

    private let input = HandlebarInput()
    private var mapping: ControlMapping = .ride
    private var sink: CarPlayEventSink = NoopCarPlaySink()

    func start() {
        input.onGesture = { [weak self] g in self?.dispatch(g) }
        input.start()
    }

    func stop() { input.stop() }

    func update(mapping: ControlMapping) { self.mapping = mapping }
    func update(sink: CarPlayEventSink) { self.sink = sink }

    private func dispatch(_ g: HandlebarGesture) {
        let action = mapping.action(for: g)
        onGestureLog?("\(g.rawValue) → \(action.rawValue)")

        switch action {
        case .knobNext, .knobPrev, .siri, .home:
            if sink.isAvailable {
                sink.send(action)
            } else {
                onGestureLog?("CarPlay 未连接，按键未发送：\(action.rawValue)")
            }
        case .modeNext, .modePrev, .select, .back:
            onAction?(action)
        }
        // 音量回锚点 + 边界重置
        VolumeRestorer.shared.set(input.anchor)
        input.rearmBoundary()
    }
}
