import SwiftUI

/// S 形弯道速度表（DESIGN_SPEC §2）：0-25-50-75 刻度、红色护栏线、速度圆点沿路移动。
struct RoadGaugeView: View {
    /// 0...80 km/h
    var speed: Double
    var accent: Color

    var body: some View {
        Canvas { context, size in
            let pts = RoadGeometry.points(in: size)
            guard pts.count > 2 else { return }

            // 路面
            var road = Path()
            road.move(to: pts[0])
            for p in pts.dropFirst() { road.addLine(to: p) }
            context.stroke(road, with: .color(Color(red: 0.22, green: 0.27, blue: 0.36)),
                           style: StrokeStyle(lineWidth: size.height * 0.085, lineCap: .round, lineJoin: .round))

            // 中线虚线
            context.stroke(road, with: .color(Color(red: 0.36, green: 0.43, blue: 0.55)),
                           style: StrokeStyle(lineWidth: 1.2, dash: [2, 7]))

            // 红色护栏线（上弯段外缘）
            var guardRail = Path()
            let upper = RoadGeometry.points(in: size).map { CGPoint(x: $0.x, y: $0.y - size.height * 0.045) }
            let startIdx = Int(Double(upper.count - 1) * 0.38)
            guardRail.move(to: upper[startIdx])
            for p in upper[(startIdx + 1)...] { guardRail.addLine(to: p) }
            context.stroke(guardRail, with: .color(Color(red: 0.85, green: 0.28, blue: 0.24)),
                           style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

            // 刻度 0/25/50/75
            let ticks: [(Double, String)] = [(0, "0"), (25, "25"), (50, "50"), (75, "75")]
            for (v, label) in ticks {
                let p = RoadGeometry.point(at: v / 80.0, in: size)
                var tick = Path()
                tick.move(to: CGPoint(x: p.x, y: p.y - size.height * 0.08))
                tick.addLine(to: CGPoint(x: p.x, y: p.y + size.height * 0.06))
                context.stroke(tick, with: .color(Color(red: 0.79, green: 0.84, blue: 0.91)),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round))
                let text = Text(label).font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(red: 0.87, green: 0.91, blue: 0.96))
                context.draw(context.resolve(text), at: CGPoint(x: p.x - 4, y: p.y - size.height * 0.11))
            }

            // 速度圆点
            let m = RoadGeometry.point(at: min(speed / 80.0, 1), in: size)
            context.fill(Path(ellipseIn: CGRect(x: m.x - 9, y: m.y - 9, width: 18, height: 18)),
                         with: .color(.white.opacity(0.92)))
            context.fill(Path(ellipseIn: CGRect(x: m.x - 4.5, y: m.y - 4.5, width: 9, height: 9)),
                         with: .color(accent))
        }
    }
}

/// 弯道路径几何：与 DESIGN_SPEC 的 S 形一致，按归一化弧长取点。
enum RoadGeometry {
    /// 三次贝塞尔控制点（归一化到 0...1 画布）
    private static let segments: [[CGPoint]] = [
        [CGPoint(x: 0.038, y: 0.872), CGPoint(x: 0.20, y: 0.862), CGPoint(x: 0.30, y: 0.856), CGPoint(x: 0.404, y: 0.856)],
        [CGPoint(x: 0.404, y: 0.856), CGPoint(x: 0.502, y: 0.832), CGPoint(x: 0.557, y: 0.704), CGPoint(x: 0.596, y: 0.544)],
        [CGPoint(x: 0.596, y: 0.544), CGPoint(x: 0.629, y: 0.400), CGPoint(x: 0.681, y: 0.288), CGPoint(x: 0.766, y: 0.248)],
        [CGPoint(x: 0.766, y: 0.248), CGPoint(x: 0.860, y: 0.236), CGPoint(x: 0.910, y: 0.232), CGPoint(x: 0.962, y: 0.232)],
    ]

    private static func sample(steps: Int = 220) -> [CGPoint] {
        var pts: [CGPoint] = []
        for seg in segments {
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                pts.append(cubic(seg[0], seg[1], seg[2], seg[3], t))
            }
        }
        return pts
    }

    private static func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        let x = u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x
        let y = u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y
        return CGPoint(x: x, y: y)
    }

    static func points(in size: CGSize) -> [CGPoint] {
        sample().map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }

    /// f: 0...1 弧长比例 → 画布点
    static func point(at f: Double, in size: CGSize) -> CGPoint {
        let pts = points(in: size)
        var total: Double = 0
        var lens: [Double] = [0]
        for i in 1..<pts.count {
            total += hypot(Double(pts[i].x - pts[i-1].x), Double(pts[i].y - pts[i-1].y))
            lens.append(total)
        }
        let target = max(0, min(1, f)) * total
        for i in 1..<lens.count where lens[i] >= target {
            let span = lens[i] - lens[i-1]
            let t = span > 0 ? (target - lens[i-1]) / span : 0
            return CGPoint(x: pts[i-1].x + (pts[i].x - pts[i-1].x) * t,
                           y: pts[i-1].y + (pts[i].y - pts[i-1].y) * t)
        }
        return pts.last ?? .zero
    }
}
