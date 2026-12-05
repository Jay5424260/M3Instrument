import AVFoundation
import Foundation
import MediaPlayer
import UIKit

/// 车把按键手势（九号路径：车把音量键经 AVRCP 改 iPhone 音量，从音量变化反推）。
/// 协议事实：双击窗 0.28s、音量边界步长 0.125；无长按编码。
enum HandlebarGesture: String, CaseIterable {
    case up, down, doubleUp, doubleDown
}

/// 监听系统音量变化并归一化为车把手势。
/// 单击延迟一个双击窗再发出（先挂起 up/down，窗内同向再来一次则升级为 double*）。
final class HandlebarInput {
    var onGesture: ((HandlebarGesture) -> Void)?
    /// 音量还原锚点（手势消费后把系统音量拉回，避免越顶/见底后按键失效）
    private(set) var anchor: Float = 0.5

    private let session = AVAudioSession.sharedInstance()
    private var observer: NSKeyValueObservation?
    private var lastVolume: Float = 0.5
    private var pending: (gesture: HandlebarGesture, work: DispatchWorkItem)?
    private let doubleWindow: TimeInterval = 0.28
    private let queue = DispatchQueue(label: "m3.handlebar.input")

    func start() {
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        lastVolume = session.outputVolume
        anchor = lastVolume
        observer = session.observe(\.outputVolume, options: [.new, .old]) { [weak self] s, change in
            guard let self else { return }
            let newV = change.newValue ?? s.outputVolume
            self.queue.async { self.handleVolumeChange(newV) }
        }
    }

    func stop() {
        observer?.invalidate()
        observer = nil
        pending?.work.cancel()
        pending = nil
    }

    private func handleVolumeChange(_ newV: Float) {
        let delta = newV - lastVolume
        lastVolume = newV
        guard abs(delta) >= 0.01 else { return }
        let directionUp = delta > 0

        // 窗内同向 → 升级为双击
        if let p = pending, (p.gesture == .up) == directionUp {
            p.work.cancel()
            pending = nil
            emit(directionUp ? .doubleUp : .doubleDown)
            return
        }
        // 否则挂起单击，窗到期再发
        pending?.work.cancel()
        let single: HandlebarGesture = directionUp ? .up : .down
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.emit(single)
        }
        pending = (single, work)
        queue.asyncAfter(deadline: .now() + doubleWindow, execute: work)
    }

    private func emit(_ g: HandlebarGesture) {
        DispatchQueue.main.async { self.onGesture?(g) }
    }

    /// 音量到 0/1 边界后按键不再产生变化：轻微反向拨动让下一次按键可识别。
    /// （对应 CarWithin 的 boundaryStep=0.125 行为；写系统音量走 MPVolumeView 滑杆，见 VolumeRestorer）
    func rearmBoundary() {
        let v = session.outputVolume
        if v <= 0.001 || v >= 0.999 {
            VolumeRestorer.shared.set(anchor)
            queue.async { self.lastVolume = self.anchor }
        }
    }
}

/// 系统音量写回（iOS 无公开 API，沿用 MPVolumeView 滑杆写值的通行做法）。
final class VolumeRestorer {
    static let shared = VolumeRestorer()
    private init() {}

    func set(_ value: Float) {
        DispatchQueue.main.async {
            guard let slider = Self.findVolumeSlider() else { return }
            slider.value = value
            slider.sendActions(for: .touchUpInside) // 触发 UISlider 连续事件写值
        }
    }

    private static func findVolumeSlider() -> UISlider? {
        // 在临时挂载的 MPVolumeView 视图树里找系统音量滑杆
        let holder = MPVolumeView(frame: .zero)
        holder.isHidden = true
        UIApplication.shared.windows.first?.addSubview(holder)
        defer { holder.removeFromSuperview() }
        return holder.subviews.compactMap { $0 as? UISlider }.first
    }
}
