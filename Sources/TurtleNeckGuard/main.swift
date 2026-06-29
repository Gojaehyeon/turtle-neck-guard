import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = PostureMonitor()
    private var overlays: [OverlayWindow] = []
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        makeOverlays()

        monitor.onState = { [weak self] active, severity in
            // Binary: turtle goes full-center when active, fully hidden otherwise.
            self?.overlays.forEach { $0.update(coverage: active ? 1.0 : 0.0) }
            self?.updateStatusGlyph(active: active, severity: severity)
        }
        monitor.onCalibrated = { [weak self] in
            self?.setStatus("✅ 기준 자세 저장 완료 — 감시 시작")
        }

        monitor.requestAccessAndStart { [weak self] granted in
            guard let self else { return }
            if granted {
                self.setStatus("카메라 연결됨 · 메뉴에서 ‘바른 자세로 기준 잡기’를 누르세요")
                // Auto-calibrate after a short delay so the first frames settle.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.monitor.calibrate() }
            } else {
                self.setStatus("⚠️ 카메라 권한 거부됨 — 시스템 설정 > 개인정보 보호에서 허용")
            }
        }
    }

    private func makeOverlays() {
        overlays = NSScreen.screens.map { screen in
            let w = OverlayWindow(screen: screen)
            w.orderFrontRegardless()
            return w
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐢"

        let menu = NSMenu()
        let status = NSMenuItem(title: "초기화 중…", action: nil, keyEquivalent: "")
        status.tag = 100
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "바른 자세로 기준 잡기 (재캘리브레이션)",
                                action: #selector(recalibrate), keyEquivalent: "c"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "종료", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc private func recalibrate() {
        setStatus("2초간 바른 자세 유지하세요…")
        monitor.calibrate()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func setStatus(_ text: String) {
        (statusItem.menu?.item(withTag: 100))?.title = text
    }

    private func updateStatusGlyph(active: Bool, severity: Double) {
        let glyph: String
        if active {
            glyph = "🚨🐢"               // extreme posture held ≥2s — turtle is out
        } else if severity > 0.5 {
            glyph = "😮🐢"               // leaning in, not yet extreme/sustained
        } else {
            glyph = "🐢"                 // good posture
        }
        statusItem.button?.title = glyph
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // menu-bar app, no dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
