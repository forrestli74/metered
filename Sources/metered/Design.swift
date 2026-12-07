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
