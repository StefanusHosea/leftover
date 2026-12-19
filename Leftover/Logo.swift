import SwiftUI

// MARK: - Logo morph
// Paths come from the supplied apple.svg / padlock.svg (viewBox 379.33 × 534.46).
// The apple body is identical to the padlock body, so only the leaf morphs into the shackle.
// Each array is: start point, then 16 cubic segments of (control1, control2, end).

private let leafPoints: [Double] = [
    258.18, 142.83,
    265.43, 134.23, 271.61, 123.97, 275.98, 112.88,
    278.17, 107.33, 279.9, 101.57, 281.09, 95.72,
    282.28, 89.86, 282.92, 83.89, 282.92, 77.93,
    282.92, 74.62, 282.64, 71.26, 282.04, 68.56,
    276.14, 68.78, 269.97, 69.88, 263.76, 71.7,
    257.55, 73.52, 251.31, 76.06, 245.27, 79.2,
    239.23, 82.33, 233.4, 86.05, 228.03, 90.21,
    222.65, 94.37, 217.73, 98.97, 213.5, 103.88,
    206.86, 111.43, 200.44, 121.17, 195.68, 132.04,
    193.3, 137.48, 191.34, 143.2, 189.97, 149.07,
    188.59, 154.94, 187.82, 160.96, 187.82, 167.01,
    187.82, 170.65, 188.43, 174.28, 188.71, 175.45,
    190.2, 175.73, 192.62, 176.05, 195.05, 176.05,
    205.62, 176.05, 217.56, 172.51, 228.78, 166.59,
    234.39, 163.63, 239.81, 160.07, 244.8, 156.06,
    249.79, 152.05, 254.34, 147.59, 258.18, 142.83,
]

private let shacklePoints: [Double] = [
    242.4, 92.72,
    242.4, 117.08, 242.4, 141.43, 242.4, 165.79,
    252.33, 163.09, 263.15, 161.18, 274.82, 161.18,
    276.59, 161.18, 278.35, 161.22, 280.1, 161.28,
    280.1, 138.43, 280.1, 115.57, 280.1, 92.72,
    280.1, 67.11, 269.72, 43.93, 252.94, 27.16,
    236.16, 10.38, 212.97, -0.0, 187.37, -0.0,
    161.76, -0.0, 138.58, 10.38, 121.81, 27.16,
    105.03, 43.93, 94.65, 67.11, 94.65, 92.72,
    94.65, 116.61, 94.65, 140.51, 94.65, 164.4,
    101.96, 163.08, 109.39, 162.39, 116.86, 162.39,
    122.21, 162.39, 127.37, 162.87, 132.35, 163.67,
    132.35, 140.02, 132.35, 116.37, 132.35, 92.72,
    132.35, 77.52, 138.51, 63.77, 148.46, 53.81,
    158.42, 43.85, 172.18, 37.69, 187.37, 37.69,
    202.56, 37.69, 216.32, 43.85, 226.28, 53.81,
    236.24, 63.77, 242.4, 77.52, 242.4, 92.72,
]

private let bodyPoints: [Double] = [
    316.8, 316.16,
    316.8, 256.38, 364.51, 229.5, 367.21, 227.4,
    335.81, 182.39, 288.09, 181.18, 274.82, 181.18,
    239.78, 181.18, 211.07, 202.61, 192.67, 202.61,
    173.33, 202.61, 147.66, 182.39, 116.86, 182.39,
    58.9, 182.39, 0.0, 230.43, 0.0, 321.01,
    0.0, 377.48, 21.76, 436.98, 48.69, 475.28,
    71.94, 507.9, 92.16, 534.46, 121.15, 534.46,
    150.14, 534.46, 162.8, 515.45, 198.45, 515.45,
    234.1, 515.45, 243.18, 533.85, 274.86, 533.85,
    306.54, 533.85, 327.37, 505.2, 347.32, 476.49,
    369.68, 443.88, 379.05, 411.87, 379.33, 410.38,
    377.51, 409.77, 316.8, 385.31, 316.8, 316.16,
]

private func logoPath(_ v: [Double], in rect: CGRect) -> Path {
    let s = min(rect.width / 379.33, rect.height / 534.46)
    let ox = rect.minX + (rect.width - 379.33 * s) / 2
    let oy = rect.minY + (rect.height - 534.46 * s) / 2
    func pt(_ i: Int) -> CGPoint { CGPoint(x: ox + v[i] * s, y: oy + v[i + 1] * s) }
    var p = Path()
    p.move(to: pt(0))
    var i = 2
    while i + 5 < v.count {
        p.addCurve(to: pt(i + 4), control1: pt(i), control2: pt(i + 2))
        i += 6
    }
    p.closeSubpath()
    return p
}

private struct LogoBody: Shape {
    func path(in rect: CGRect) -> Path { logoPath(bodyPoints, in: rect) }
}

/// progress 0 = leaf, 1 = shackle. Clamped so a bouncy spring can't distort the shape.
private struct LeafShackle: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let t = min(max(progress, 0), 1)
        let pts = zip(leafPoints, shacklePoints).map { $0 + ($1 - $0) * t }
        return logoPath(pts, in: rect)
    }
}

struct LogoMark: View {
    var locked: Bool
    var body: some View {
        ZStack {
            LogoBody().fill()
            LeafShackle(progress: locked ? 1 : 0).fill()
        }
        .aspectRatio(379.33 / 534.46, contentMode: .fit)
    }
}
