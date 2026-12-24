import SwiftUI

// انیمیشن‌های سکه‌ی فرم دیدگاه (§29) - همان اعداد صفحه‌ی /rv/ سایت (Main/Review/Order.vue: coins و confetti).
// معادل ui/rewards/RewardFx.kt اپ اندروید

/// منحنی cubic-bezier(.2,.7,.3,1)
private func coinEase(_ x: Double) -> Double {
    var lo = 0.0, hi = 1.0, t = x
    for _ in 0..<18 {
        let bx = 3 * (1 - t) * (1 - t) * t * 0.2 + 3 * (1 - t) * t * t * 0.3 + t * t * t
        if bx < x { lo = t } else { hi = t }
        t = (lo + hi) / 2
    }
    return 3 * (1 - t) * (1 - t) * t * 0.7 + 3 * (1 - t) * t * t + t * t * t
}

private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

private struct CoinSeed {
    let delay: Double
    let duration: Double
    let dx: Double
    let dy: Double
    let scale: Double
    let spin: Double
}

/// وضعیت سکه‌های یک صفحه: جای برچسب‌ها + پاشش‌های در حال پخش + باران سکه
@MainActor
final class RewardFxState: ObservableObject {
    fileprivate struct Burst: Identifiable {
        let id = UUID()
        let center: CGPoint
        let amount: Int64
        let coins: [CoinSeed]
        let start = Date()
    }

    private final class WeakView { weak var view: UIView?; init(_ v: UIView) { view = v } }
    private var anchors: [String: WeakView] = [:]
    @Published fileprivate var bursts: [Burst] = []
    @Published fileprivate var rainStart: Date? = nil

    fileprivate func setAnchor(_ key: String, _ view: UIView) { anchors[key] = WeakView(view) }

    /// پاشش سکه از برچسب پاداش + «+۵٬۰۰۰ تومان»
    func burst(_ key: String, amount: Int64) {
        guard amount > 0, let v = anchors[key]?.view, v.window != nil else { return }
        let coins = (0..<12).map { i -> CoinSeed in
            let angle = -Double.pi / 2 + Double.random(in: -1.1...1.1)
            let speed = Double.random(in: 60...130)
            return CoinSeed(
                delay: Double(i) * 0.018, duration: Double.random(in: 0.9...1.3),
                dx: cos(angle) * speed, dy: sin(angle) * speed,
                scale: Double.random(in: 0.6...1.1), spin: (Bool.random() ? 1 : -1) * Double.random(in: 180...540)
            )
        }
        let b = Burst(center: v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), amount: amount, coins: coins)
        bursts.append(b)
        Task {
            try? await Task.sleep(nanoseconds: 1_650_000_000)
            bursts.removeAll { $0.id == b.id }
        }
    }

    /// باران سکه بعد از ارسال
    func rain() {
        let start = Date()
        rainStart = start
        Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            if rainStart == start { rainStart = nil }
        }
    }
}

/// جای واقعی یک نما روی پنجره (مستقل از RTL و اسکرول)؛ لمس را نمی‌گیرد
private struct WindowProbe: UIViewRepresentable {
    let onView: (UIView) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        onView(v)
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) { onView(uiView) }
}

extension View {
    /// جای برچسب پاداش هر بخش را برای پاشش سکه ثبت می‌کند
    func rewardAnchor(_ fx: RewardFxState, _ key: String) -> some View {
        background(WindowProbe { fx.setAnchor(key, $0) })
    }
}

/// لایه‌ی سکه‌ها روی کل صفحه (لمس را نمی‌گیرد)
struct RewardFxOverlay: View {
    @ObservedObject var fx: RewardFxState
    /// فقط عکس‌برداری CI: ثابت ماندن انیمیشن روی این ثانیه
    var fixedTime: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.shkIsDark) private var isDark
    @State private var coins: [RainCoin] = RainCoin.make()
    private final class Holder { weak var view: UIView? }
    @State private var root = Holder()

    var body: some View {
        ZStack {
            WindowProbe { [root] in root.view = $0 }
            if !fx.bursts.isEmpty || fx.rainStart != nil {
                TimelineView(.animation) { ctx in
                    Canvas { g, size in
                        for b in fx.bursts { drawBurst(g, size, b, fixedTime ?? ctx.date.timeIntervalSince(b.start)) }
                        if let start = fx.rainStart, !reduced {
                            drawRain(g, size, Int((fixedTime ?? ctx.date.timeIntervalSince(start)) * 60))
                        }
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawBurst(_ g: GraphicsContext, _ size: CGSize, _ b: RewardFxState.Burst, _ time: Double) {
        let origin = root.view.map { $0.convert(CGPoint.zero, to: nil) } ?? .zero
        let cx = b.center.x - origin.x, cy = b.center.y - origin.y
        if !reduced {
            for c in b.coins {
                let raw = (time - c.delay) / c.duration
                if raw <= 0 || raw >= 1 { continue }
                let p = coinEase(raw)
                let first = p < 0.45
                let q = first ? p / 0.45 : (p - 0.45) / 0.55
                let x = first ? mix(0, c.dx, q) : mix(c.dx, c.dx * 1.3, q)
                let y = first ? mix(0, c.dy, q) : mix(c.dy, c.dy + 90, q)
                let scale = first ? mix(0.3, c.scale, q) : mix(c.scale, c.scale * 0.8, q)
                let spin = first ? mix(0, c.spin, q) : mix(c.spin, c.spin * 2, q)
                drawCoin(g, at: CGPoint(x: cx + x, y: cy + y), radius: 11 * scale, flip: max(abs(cos(spin / 180 * .pi)), 0.12), alpha: first ? 1 : 1 - q, letter: true)
            }
        }
        // متن مبلغ: بالا می‌رود و محو می‌شود
        let t = time / (reduced ? 0.6 : 1.3)
        guard t >= 0, t < 1 else { return }
        let up = t < 0.3 ? mix(0.3, 1.4, t / 0.3) : mix(1.4, 2.6, (t - 0.3) / 0.7)
        var layer = g
        layer.opacity = t < 0.3 ? t / 0.3 : 1 - (t - 0.3) / 0.7
        let label = layer.resolve(Text("+\(formatTomanFa(b.amount)) تومان").font(ShkFont.yekan(15, .bold)).foregroundColor(rewardGoldText(isDark)))
        let half = min(label.measure(in: size).width / 2 + 8, size.width / 2)
        // کنار لبه‌ی صفحه بریده نشود
        layer.draw(label, at: CGPoint(x: min(max(cx, half), size.width - half), y: cy - up * 22))
    }

    /// باران سکه: ۱۴۰ سکه، ۱۳۰ گام فیزیک ۶۰ هرتز (مستقل از نرخ نمایشگر)
    private func drawRain(_ g: GraphicsContext, _ size: CGSize, _ frame: Int) {
        guard frame >= 0, frame < 130 else { return }
        let n = Double(frame)
        for p in coins {
            let x = p.x + p.vx * (1 - pow(0.99, n)) / 0.01
            let y = p.vy * n + 0.38 * n * (n + 1) / 2
            let a = p.a + p.s * n
            drawCoin(g, at: CGPoint(x: size.width / 2 + x, y: size.height * 0.75 + y), radius: p.r, flip: max(abs(cos(a)), 0.15), alpha: 1, rotation: a)
        }
    }

    /// یک سکه: لبه‌ی تیره، رویه‌ی روشن، برق یا حرف «ت»
    private func drawCoin(_ g: GraphicsContext, at: CGPoint, radius r: Double, flip: Double, alpha: Double, rotation: Double = 0, letter: Bool = false) {
        var c = g
        c.opacity = alpha
        c.translateBy(x: at.x, y: at.y)
        c.rotate(by: .radians(rotation))
        c.scaleBy(x: flip, y: 1)
        func dot(_ radius: Double, _ x: Double = 0, _ y: Double = 0) -> Path {
            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        c.fill(dot(r), with: .color(Color(argb: 0xFFF8A203)))
        c.fill(dot(r * 0.72), with: .color(Color(argb: 0xFFFFC93C)))
        if letter {
            c.draw(Text("ت").font(ShkFont.yekan(r * 1.05, .bold)).foregroundColor(Color(argb: 0xFFB87400)), at: .zero)
        } else {
            c.fill(dot(r * 0.22, -r * 0.25, -r * 0.3), with: .color(Color(argb: 0xFFFFE9A8)))
        }
    }
}

private struct RainCoin {
    let x: Double
    let vx: Double
    let vy: Double
    let r: Double
    let a: Double
    let s: Double

    static func make() -> [RainCoin] {
        (0..<140).map { _ in
            RainCoin(
                x: .random(in: -100...100), vx: .random(in: -7...7), vy: .random(in: -22 ... -8),
                r: .random(in: 7...12), a: .random(in: 0...6), s: .random(in: -0.15...0.15)
            )
        }
    }
}
