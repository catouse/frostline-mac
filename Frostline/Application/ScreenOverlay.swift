import AppKit
import MetalKit
import QuartzCore

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class ScreenOverlay: NSObject, MTKViewDelegate {
    let panel: NSPanel
    let view: MTKView
    let display: SnowDisplay
    var onFrame: ((ScreenOverlay) -> Void)?
    private var link: CADisplayLink?
    private let screen: NSScreen
    private var period = 0.0
    private var nextPresentation = 0.0
    private var presentedEmptyFrame = false

    init(screen: NSScreen, display: SnowDisplay, device: MTLDevice, renderer: SnowRenderer) {
        self.screen = screen
        self.display = display
        panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        view = MTKView(frame: CGRect(origin: .zero, size: screen.frame.size), device: device)
        super.init()
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        renderer.configure(view)
        view.isPaused = true // The NSScreen display link drives simulation and drawing together.
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.delegate = self
        panel.contentView = view
        panel.setFrame(screen.frame, display: false)
        let link = screen.displayLink(target: self, selector: #selector(tick))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func setQuality(_ quality: SnowQuality) {
        let maximum = max(1, screen.maximumFramesPerSecond)
        let fps = quality == .high ? maximum : min(maximum, quality == .balanced ? 60 : 30)
        // A 144 Hz display can round a 60 Hz display link up to 72 Hz.
        // Keep the requested average rate using presentation time on that display.
        period = quality == .high ? 0 : 1 / Double(fps)
        nextPresentation = 0
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(fps), maximum: Float(fps), preferred: Float(fps))
        view.drawableSize = DesktopCoordinates.drawableSize(points: screen.frame.size,
                                                             scale: screen.backingScaleFactor, quality: quality)
    }

    func run(_ enabled: Bool) {
        nextPresentation = 0
        presentedEmptyFrame = false
        if enabled {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
        link?.isPaused = !enabled
    }

    func present(_ frame: SnowFrame, using renderer: SnowRenderer) -> Bool {
        // Clear the last snow on each screen once, including when only window masks remain.
        let empty = frame.sprites.isEmpty && frame.drifts.isEmpty && frame.frost == 0
        if empty && presentedEmptyFrame { return false }
        guard renderer.draw(frame: frame, viewport: display.rect, in: view) else { return false }
        presentedEmptyFrame = empty
        return true
    }

    func close() {
        link?.invalidate()
        link = nil
        panel.close()
    }

    @objc private func tick() {
        if period > 0, let time = link?.targetTimestamp {
            if time + 0.0005 < nextPresentation { return }
            if nextPresentation == 0 || time - nextPresentation >= period {
                nextPresentation = time + period
            } else {
                nextPresentation += period
            }
        }
        view.draw()
    }

    func draw(in view: MTKView) { onFrame?(self) }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { presentedEmptyFrame = false }
}
