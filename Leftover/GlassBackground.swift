import SwiftUI
import AppKit

enum GlassMood {
    case idle      // disarmed, charger connected
    case offline   // disarmed, charger disconnected
    case armed
    case alarm
}

/// Translucent window material with a particle layer that eases between moods.
struct GlassBackground: View {
    var mood: GlassMood
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var field = ParticleField()

    var body: some View {
        ZStack {
            GlassMaterial()
            TimelineView(.animation(paused: reduceMotion)) { timeline in
                Canvas { context, size in
                    field.step(to: timeline.date, target: Look.of(mood, dark: scheme == .dark), size: size)
                    field.draw(context, size: size)
                }
            }
            WindowGlass().frame(width: 0, height: 0)
        }
    }
}

/// Liquid Glass on macOS 26 and later; the blur material below that.
private struct GlassMaterial: View {
    var body: some View {
        if #available(macOS 26.0, *) {
            NativeGlass()
        } else {
            VisualEffect()
        }
    }
}

// MARK: - Particles

private struct Look {
    var speed: Double     // points per second
    var rise: Double      // upward bias
    var wander: Double    // random drift
    var alpha: Double
    var size: Double
    var pulse: Double     // alpha throb depth
    var r: Double
    var g: Double
    var b: Double

    static func of(_ mood: GlassMood, dark: Bool) -> Look {
        let base = dark ? 1.0 : 0.0
        switch mood {
        case .idle:
            return Look(speed: 9, rise: 0.4, wander: 0.7, alpha: 0.45, size: 1.0, pulse: 0, r: base, g: base, b: base)
        case .offline:
            return Look(speed: 6, rise: 0.1, wander: 0.6, alpha: 0.55, size: 1.0, pulse: 0, r: 1.0, g: 0.62, b: 0.04)
        case .armed:
            return Look(speed: 18, rise: 1.0, wander: 0.3, alpha: 0.7, size: 1.1, pulse: 0, r: 0.04, g: 0.52, b: 1.0)
        case .alarm:
            return Look(speed: 80, rise: 0, wander: 1.0, alpha: 0.85, size: 1.5, pulse: 0.6, r: 1.0, g: 0.23, b: 0.19)
        }
    }

    mutating func ease(to t: Look, by k: Double) {
        speed += (t.speed - speed) * k
        rise += (t.rise - rise) * k
        wander += (t.wander - wander) * k
        alpha += (t.alpha - alpha) * k
        size += (t.size - size) * k
        pulse += (t.pulse - pulse) * k
        r += (t.r - r) * k
        g += (t.g - g) * k
        b += (t.b - b) * k
    }
}

private final class ParticleField {
    struct P {
        var x, y: Double       // 0...1
        var bx, by: Double     // base drift direction
        var size, phase, rate: Double
    }

    private var ps: [P] = (0..<70).map { _ in
        P(x: .random(in: 0...1), y: .random(in: 0...1),
          bx: .random(in: -1...1), by: .random(in: -1...1),
          size: .random(in: 1.5...4.5), phase: .random(in: 0...6.28), rate: .random(in: 0.5...1.5))
    }
    private var look = Look.of(.idle, dark: true)
    private var last: Date?
    private var clock = 0.0

    func step(to now: Date, target: Look, size: CGSize) {
        let dt = min(now.timeIntervalSince(last ?? now), 0.1)
        last = now
        clock += dt
        look.ease(to: target, by: 1 - exp(-dt * 2.5))
        guard size.width > 0, size.height > 0 else { return }
        for i in ps.indices {
            let vx = ps[i].bx * look.wander * look.speed
            let vy = (ps[i].by * look.wander - look.rise) * look.speed
            ps[i].x += vx * dt / size.width
            ps[i].y += vy * dt / size.height
            if ps[i].x < 0 { ps[i].x += 1 } else if ps[i].x > 1 { ps[i].x -= 1 }
            if ps[i].y < 0 { ps[i].y += 1 } else if ps[i].y > 1 { ps[i].y -= 1 }
        }
    }

    func draw(_ context: GraphicsContext, size: CGSize) {
        let throb = 1 - look.pulse * (0.5 + 0.5 * sin(clock * 9))
        for p in ps {
            let twinkle = 0.65 + 0.35 * sin(clock * p.rate * 1.6 + p.phase)
            let color = Color(.sRGB, red: look.r, green: look.g, blue: look.b,
                              opacity: look.alpha * twinkle * throb)
            let r = p.size * look.size
            let cx = p.x * size.width
            let cy = p.y * size.height
            context.fill(Path(ellipseIn: CGRect(x: cx - r * 2.5, y: cy - r * 2.5, width: r * 5, height: r * 5)),
                         with: .color(color.opacity(0.18)))
            context.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                         with: .color(color))
        }
    }
}

// MARK: - AppKit bridges

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Native macOS 26 glass; it samples what is behind the window.
@available(macOS 26.0, *)
private struct NativeGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let v = NSGlassEffectView()
        v.cornerRadius = 0
        return v
    }
    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {}
}

/// Makes the hosting window non-opaque so the material shows through, and lets it reach under the title bar.
private struct WindowGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Host() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Host: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let w = self?.window else { return }
                w.standardWindowButton(.zoomButton)?.isEnabled = false
                w.isOpaque = false
                w.backgroundColor = .clear
                w.titlebarAppearsTransparent = true
                w.styleMask.insert(.fullSizeContentView)
            }
        }
    }
}
