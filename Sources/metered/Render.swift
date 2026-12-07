import AppKit
import SwiftUI

enum RenderSnapshot {
    @MainActor
    static func write(to path: String, range: RangeMode = .today, focus: String? = nil, bucket: Int? = nil) {
        let stage = PanelView(recorder: UsageRecorder(live: false), range: range, focus: focus, bucket: bucket)
            .padding(20)
            .background(Color(hex: 0x0A0C12))
            .fixedSize()

        let renderer = ImageRenderer(content: stage)
        renderer.scale = 2

        guard
            let image = renderer.nsImage,
            let tiff = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiff),
            let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("render failed\n".utf8))
            return
        }

        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}
