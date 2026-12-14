import AppKit
import SwiftUI
import Combine

/// 无边框但仍可成为 key window（文本框才能输入）
final class BorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var settingsWC: NSWindowController?
    private let appState = AppState()
    private let collector = SSHCollector()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "C --%"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            button.target = self
            button.action = #selector(togglePopover)
        }

        let root = MonitorView()
            .environmentObject(collector)
            .environmentObject(appState)
        popover = NSPopover()
        popover.contentSize = NSSize(width: 344, height: 380)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: root)

        appState.$activeTarget
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.collector.host = self.appState.activeHost()
            }
            .store(in: &cancellables)

        appState.$configHosts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.collector.host = self.appState.activeHost()
            }
            .store(in: &cancellables)

        appState.$menuBarMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateStatusBar()
            }
            .store(in: &cancellables)

        ThemeStore.shared.$selection
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateStatusBar()
            }
            .store(in: &cancellables)

        appState.$manualHosts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.collector.host = self.appState.activeHost()
            }
            .store(in: &cancellables)

        collector.$sample
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBar() }
            .store(in: &cancellables)
        collector.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBar() }
            .store(in: &cancellables)
        collector.$gpuHistory
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBar() }
            .store(in: &cancellables)
        collector.$hostName
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBar() }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self, selector: #selector(showSettings), name: .openSettings, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(closeSettings), name: .closeSettings, object: nil
        )
    }

    private func updateStatusBar() {
        let s = collector.sample
        let cpu = Int((s?.cpu ?? 0).rounded())
        let gpu = Int((s?.gpus.map { $0.utilization }.max() ?? 0).rounded())
        let hasSample = s != nil
        let hasGPU = !(s?.gpus.isEmpty ?? true)

        let button = statusItem.button
        switch appState.menuBarMode {
        case .text:
            button?.image = nil
            button?.title = statusText(cpu: cpu, gpu: gpu, hasSample: hasSample, hasGPU: hasGPU)
        case .graphic:
            button?.title = ""
            button?.image = gpuPanelImage()
        }
    }

    private func statusText(cpu: Int, gpu: Int, hasSample: Bool, hasGPU: Bool) -> String {
        guard hasSample else { return "C --%" }
        if hasGPU { return "C \(cpu)% G \(gpu)%" }
        return "C \(cpu)%"
    }

    /// 参考样式：浅灰圆角边框面板 + 每格底部主题色面积图
    /// 单卡时叠加 CPU（黑色）；多卡时左侧加一条 CPU 竖柱；2 卡上下两格；4 卡田字格 2×2
    private func gpuPanelImage() -> NSImage {
        let histories = collector.gpuHistory
            .sorted { $0.key < $1.key }
            .map { $0.value }
        let gpuCount = histories.count
        let count = max(1, gpuCount)
        let cols = count <= 2 ? 1 : 2
        let rows = (count + cols - 1) / cols
        let h: CGFloat = 20
        let w: CGFloat = 40                     // 面板总宽恒定，与单卡一致
        let barW: CGFloat = count > 1 ? 6 : 0   // 多卡专属的左侧 CPU 柱
        let gridX = barW
        let gridW = w - barW                    // GPU 网格让出柱子的宽度
        let cellW = gridW / CGFloat(cols)
        let cellH = h / CGFloat(rows)

        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()

        // 面板底色 + 边框
        let outer = NSRect(x: 0.5, y: 0.5, width: w - 1, height: h - 1)
        NSColor.windowBackgroundColor.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: outer, xRadius: 2.5, yRadius: 2.5).fill()
        NSColor.tertiaryLabelColor.setStroke()
        let border = NSBezierPath(roundedRect: outer, xRadius: 2.5, yRadius: 2.5)
        border.lineWidth = 1
        border.stroke()

        let accent = ThemeStore.shared.nsAccent
        let insetX: CGFloat = 2
        let insetY: CGFloat = 1.5
        let innerW = cellW - insetX * 2
        let innerH = cellH - insetY * 2

        func drawArea(_ series: [Double], x0: CGFloat, y0: CGFloat,
                      fill: NSColor, stroke: NSColor? = nil) {
            guard series.count > 1, innerW > 0, innerH > 0 else { return }
            func pt(_ i: Int, _ v: Double) -> NSPoint {
                NSPoint(x: x0 + CGFloat(i) / CGFloat(series.count - 1) * innerW,
                        y: y0 + CGFloat(min(max(v, 0), 100)) / 100 * innerH)
            }
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x0, y: y0))
            for (i, v) in series.enumerated() { path.line(to: pt(i, v)) }
            path.line(to: NSPoint(x: x0 + innerW, y: y0))
            path.close()
            fill.setFill()
            path.fill()
            if let stroke {
                let line = NSBezierPath()
                line.move(to: pt(0, series[0]))
                for (i, v) in series.enumerated() { line.line(to: pt(i, v)) }
                stroke.setStroke()
                line.lineWidth = 1.2
                line.stroke()
            }
        }

        // 每张显卡占一格，格内画面积图（行从上到下）
        for (idx, series) in histories.enumerated() {
            let r = idx / cols
            let c = idx % cols
            let x0 = gridX + cellW * CGFloat(c) + insetX
            let y0 = h - cellH * CGFloat(r + 1) + insetY
            drawArea(series, x0: x0, y0: y0, fill: accent)
        }

        // 只有一张显卡时，把 CPU 利用率用黑色叠加在同一格里
        if gpuCount == 1 {
            drawArea(collector.cpuHistory, x0: gridX + insetX, y0: insetY,
                     fill: NSColor.black.withAlphaComponent(0.45),
                     stroke: NSColor.black.withAlphaComponent(0.9))
        }

        // 多卡时：左侧独立 CPU 竖柱，填充高度 = 当前 CPU 占用率（黑色，与单卡叠加一致）
        if count > 1 {
            let cpu = min(max(collector.sample?.cpu ?? 0, 0), 100)
            let barRect = NSRect(x: 1.5, y: 1.5, width: barW - 3, height: h - 3)
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: 1, yRadius: 1).fill()
            let fillH = barRect.height * CGFloat(cpu / 100)
            let fillRect = NSRect(x: barRect.minX, y: barRect.minY,
                                  width: barRect.width, height: fillH)
            NSColor.black.withAlphaComponent(0.82).setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: 1, yRadius: 1).fill()
        }

        // 分隔线（画在面积图之上，深浅色模式都能看清）
        if count > 1 {
            NSColor.labelColor.withAlphaComponent(0.3).setStroke()
            for r in 1..<rows {
                let y = h - cellH * CGFloat(r)
                let sep = NSBezierPath()
                // 只画在 GPU 网格区域，不穿过左侧 CPU 柱
                sep.move(to: NSPoint(x: gridX, y: y))
                sep.line(to: NSPoint(x: w - 0.5, y: y))
                sep.lineWidth = 1
                sep.stroke()
            }
            for c in 1..<cols {
                let x = gridX + cellW * CGFloat(c)
                let sep = NSBezierPath()
                sep.move(to: NSPoint(x: x, y: 0.5))
                sep.line(to: NSPoint(x: x, y: h - 0.5))
                sep.lineWidth = 1
                sep.stroke()
            }
            // CPU 柱与 GPU 网格之间的竖分隔线
            if barW > 0 {
                let sep = NSBezierPath()
                sep.move(to: NSPoint(x: barW, y: 0.5))
                sep.line(to: NSPoint(x: barW, y: h - 0.5))
                sep.lineWidth = 1
                sep.stroke()
            }
        }

        img.unlockFocus()
        img.isTemplate = false
        return img
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.close()
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func showSettings() {
        popover.close()
        NSApp.activate(ignoringOtherApps: true)
        if let wc = settingsWC, wc.window?.isVisible == true {
            wc.showWindow(nil)
            return
        }
        let view = SettingsView()
            .environmentObject(appState)
            .environmentObject(collector)
        let hosting = NSHostingController(rootView: view)
        let fitting = hosting.view.fittingSize
        let window = BorderlessWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: fitting.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.contentViewController = hosting
        window.contentView?.layer?.cornerRadius = 12
        window.contentView?.layer?.masksToBounds = true
        window.center()
        let wc = NSWindowController(window: window)
        wc.showWindow(nil)
        settingsWC = wc
    }

    @objc private func closeSettings() {
        settingsWC?.window?.close()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
