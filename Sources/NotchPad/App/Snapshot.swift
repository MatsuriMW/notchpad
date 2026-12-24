import AppKit
import SwiftUI

/// `--snapshot <文件夹>`：把每个 tab 与设置页各存一张 PNG，然后退出。
/// 加 `--snapshot-transparent` 可输出透明底的刘海面板本体，方便后续合成海报或宣传图。
@MainActor
enum Snapshot {
    static func run(model: AppModel, to dir: URL) {
        let transparent = CommandLine.arguments.contains("--snapshot-transparent")
        let g = NotchGeometry.current(panel: model.config.panel)
        let canvas = transparent
            ? CGSize(width: g.size.width + NotchGeometry.margin * 2, height: g.size.height + NotchGeometry.margin)
            : CGSize(width: g.size.width + 200, height: g.size.height + 70)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        model.expanded = true
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            let lang = L.zh ? "zh" : "en"

            for (i, tab) in model.visibleTabs.enumerated() {
                model.showingSettings = false
                model.tabIndex = i
                try? await Task.sleep(for: .milliseconds(300))
                let url = dir.appendingPathComponent("\(lang)-\(i + 1)-\(tab.type.rawValue).png")
                await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: url)
            }

            model.showingSettings = true
            try? await Task.sleep(for: .milliseconds(300))
            let settingsURL = dir.appendingPathComponent("\(lang)-settings.png")
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: settingsURL)

            NSApp.terminate(nil)
        }
    }

    private static func capture(
        model: AppModel,
        geometry g: NotchGeometry,
        canvas: CGSize,
        transparent: Bool,
        to url: URL
    ) async {
        let rootView: AnyView = transparent
            ? AnyView(NotchRootView(
                model: model,
                notch: g.notch,
                headerHeight: g.headerHeight,
                hasPhysicalNotch: g.hasPhysicalNotch,
                size: g.size,
                margin: NotchGeometry.margin
            )
                .frame(width: canvas.width, height: canvas.height, alignment: .top))
            : AnyView(Backdrop(model: model, geometry: g)
                .frame(width: canvas.width, height: canvas.height))

        let host = NSHostingView(rootView: rootView)
        host.frame = CGRect(origin: .zero, size: canvas)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor

        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = !transparent
        window.backgroundColor = transparent ? .clear : .black
        window.hasShadow = false
        window.contentView = host
        window.appearance = NSAppearance(named: .darkAqua)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))

        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            if transparent, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = ctx
                ctx.cgContext.clear(host.bounds)
                NSGraphicsContext.restoreGraphicsState()
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print(url.path)
        }
    }

    private struct Backdrop: View {
        @ObservedObject var model: AppModel
        let geometry: NotchGeometry

        var body: some View {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.93, green: 0.90, blue: 0.95), Color(red: 0.76, green: 0.84, blue: 0.95)],
                               startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color.white.opacity(0.45)).frame(height: geometry.notch.height)
                NotchShape(top: 6, bottom: 10).fill(Color.black)
                    .frame(width: geometry.notch.width, height: geometry.notch.height)
                NotchRootView(
                    model: model,
                    notch: geometry.notch,
                    headerHeight: geometry.headerHeight,
                    hasPhysicalNotch: geometry.hasPhysicalNotch,
                    size: geometry.size,
                    margin: NotchGeometry.margin
                )
            }
        }
    }
}
