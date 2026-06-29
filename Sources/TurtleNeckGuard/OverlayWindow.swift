import AppKit
import AVFoundation

/// A borderless, click-through, full-screen overlay. When posture goes bad the
/// chroma-keyed turtle video (ProRes 4444 with alpha — macOS composites the
/// transparency natively) swims IN FROM THE RIGHT to the center of the screen and
/// scales up to engulf it. The looping clip is the turtle's own swimming motion.
final class OverlayWindow: NSWindow {

    private let dim = CALayer()
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?      // strong ref required to keep looping
    private var screenSize: CGSize = .zero
    private let aspect: CGFloat = 456.0 / 518.0   // source video w/h

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true            // clicks pass through to your apps
        level = .screenSaver                 // float above normal windows
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        alphaValue = 0

        let content = NSView(frame: screen.frame)
        content.wantsLayer = true
        content.layer?.isOpaque = false
        contentView = content
        screenSize = screen.frame.size

        dim.backgroundColor = NSColor.black.cgColor
        dim.frame = content.bounds
        dim.opacity = 0
        content.layer?.addSublayer(dim)

        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.clear.cgColor
        playerLayer.isOpaque = false
        setupPlayer()
        content.layer?.addSublayer(playerLayer)

        update(coverage: 0)
    }

    private func setupPlayer() {
        guard let url = Bundle.main.url(forResource: "turtle_alpha", withExtension: "mov") else {
            NSLog("turtle_alpha.mov not found in bundle Resources")
            return
        }
        let asset = AVURLAsset(url: url)
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.actionAtItemEnd = .none
        playerLayer.player = queue
        player = queue

        // Loop only the 1s → end portion (skip the first second of the clip).
        let start = CMTime(seconds: 1.0, preferredTimescale: 600)
        Task { @MainActor in
            let duration = (try? await asset.load(.duration))
                ?? CMTime(seconds: 4.0, preferredTimescale: 600)
            let range = CMTimeRange(start: start, end: duration)
            self.looper = AVPlayerLooper(player: queue,
                                         templateItem: AVPlayerItem(asset: asset),
                                         timeRange: range)
        }
    }

    /// coverage 0...1 — 0 = perfect posture (no turtle), 1 = turtle has eaten the screen.
    func update(coverage: Double) {
        let c = CGFloat(min(1, max(0, coverage)))
        let w = screenSize.width, h = screenSize.height

        // Only burn CPU on video while it's actually visible.
        if coverage > 0.03 {
            if player?.timeControlStatus != .playing { player?.play() }
        } else {
            player?.pause()
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)   // smooth the ~6fps score updates

        dim.frame = CGRect(x: 0, y: 0, width: w, height: h)
        dim.opacity = Float(c * 0.55)

        // Turtle grows from ~42% to ~100% of screen height as posture worsens.
        let th = h * (0.42 + 0.58 * c)
        let tw = th * aspect

        // Slide in from off the right edge → screen center, fully centered by c≈0.5.
        let progress = min(1.0, c / 0.5)
        let startCX = w + tw / 2          // fully off-screen to the right
        let targetCX = w / 2
        let cx = startCX + (targetCX - startCX) * progress
        let cy = h / 2

        playerLayer.frame = CGRect(x: cx - tw / 2, y: cy - th / 2, width: tw, height: th)
        CATransaction.commit()

        // Fade the whole overlay in/out so brief blips don't strobe.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            animator().alphaValue = coverage < 0.03 ? 0 : 1
        }
    }
}
