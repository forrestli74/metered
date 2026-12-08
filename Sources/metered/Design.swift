import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum Palette {
    static let bg = Color(hex: 0x15161B)
    static let text = Color(hex: 0xF3F4F6)
    static let muted = Color(hex: 0x9AA1AD)
    static let faint = Color(hex: 0x676E7A)
    static let accentTop = Color(hex: 0x9DB4FF)
    static let accentBottom = Color(hex: 0x6D8BFF)
    static let tipBG = Color(hex: 0x1E2027)
    static let green = Color(hex: 0x6EE7A8)
}

private let mb = 1024.0 * 1024.0
private let gb = 1024.0 * mb

func fmtBytes(_ v: Double) -> String {
    if v >= gb * 0.9995 {
        let g = v / gb
        return String(format: g >= 10 ? "%.1f GB" : "%.2f GB", g)
    }
    if v >= mb * 0.9995 { return "\(Int((v / mb).rounded())) MB" }
    if v >= 1024 { return "\(Int((v / 1024).rounded())) KB" }
    return "\(Int(v.rounded())) B"
}

func fmtRate(_ v: Double) -> String {
    String(format: "%.1f", v)
}

/// Returns a clean round upper bound (in bytes) for a chart Y-axis.
func niceByteCeiling(_ maxBytes: Double) -> Double {
    guard maxBytes > 0 else { return 0 }
    let units: [Double] = [1, 1024, mb, gb, 1024 * gb]
    let steps: [Double] = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 40, 50, 60, 80, 100, 120, 150, 200, 250, 300, 400, 500, 600, 800, 1000]

    for (idx, unit) in units.enumerated() {
        let scaled = maxBytes / unit
        if scaled <= 1000 || idx == units.count - 1 {
            for s in steps where s >= scaled {
                return s * unit
            }
            if idx + 1 < units.count {
                return units[idx + 1]
            }
            return ceil(scaled / 100) * 100 * unit
        }
    }
    return maxBytes
}

/// Compact formatter for Y-axis tick labels (e.g. "0", "500 MB", "1.5 GB", "60 GB").
func fmtAxisBytes(_ v: Double) -> String {
    if v <= 0 { return "0" }
    let tb = 1024.0 * gb
    if v >= tb * 0.9995 {
        let t = v / tb
        return t.truncatingRemainder(dividingBy: 1) < 0.05 ? "\(Int(t.rounded())) TB" : String(format: "%.1f TB", t)
    }
    if v >= gb * 0.9995 {
        let g = v / gb
        return g.truncatingRemainder(dividingBy: 1) < 0.05 ? "\(Int(g.rounded())) GB" : String(format: "%.1f GB", g)
    }
    if v >= mb * 0.9995 {
        let m = v / mb
        return m.truncatingRemainder(dividingBy: 1) < 0.05 ? "\(Int(m.rounded())) MB" : String(format: "%.1f MB", m)
    }
    if v >= 1024 * 0.9995 {
        let k = v / 1024
        return k.truncatingRemainder(dividingBy: 1) < 0.05 ? "\(Int(k.rounded())) KB" : String(format: "%.1f KB", k)
    }
    return "\(Int(v.rounded())) B"
}
