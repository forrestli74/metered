import AppKit
import SwiftUI

enum RenderSnapshot {
    @MainActor
    static func write(
        to path: String,
        range: RangeMode = .today,
        focus: String? = nil,
        bucket: Int? = nil,
        showSettings: Bool = false,
        cycleStartDay: Int? = nil,
        meteredOnly: Bool? = nil,
        menuBar: Bool = false
    ) {
        let state = PanelState()
        state.range = range
        state.focus = focus
        state.bucket = bucket
        state.showSettings = showSettings
        let panel = PanelView(
            recorder: UsageRecorder(live: false, cycleStartDay: cycleStartDay, meteredOnly: meteredOnly),
            state: state
        )
        // Optional mock menu bar strip above the panel so screenshots show the menu bar icon.
        let stage = VStack(alignment: .trailing, spacing: 6) {
            if menuBar {
                Image(nsImage: menuBarIcon())
                    .renderingMode(.template)
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.16)))
            }
            panel
        }
        .padding(20)
        .background(Color(hex: 0x0A0C12))

        let host = NSHostingView(rootView: stage)
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()

        guard
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
        else {
            FileHandle.standardError.write(Data("render failed: no bitmap\n".utf8))
            return
        }

        host.cacheDisplay(in: host.bounds, to: rep)

        guard let png = rep.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("render failed: no png\n".utf8))
            return
        }

        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) \(Int(size.width))x\(Int(size.height))")
    }
}
