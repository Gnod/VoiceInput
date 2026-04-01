import Cocoa

/// Real-time audio waveform visualizer driven by RMS levels.
/// 5 vertical bars with natural height distribution and smooth envelope.
class WaveformView: NSView {
    private let barCount = 5
    private let barWeights: [CGFloat] = [0.5, 0.8, 1.0, 0.75, 0.55]
    private let barSpacing: CGFloat = 3
    private let barCornerRadius: CGFloat = 2
    private let minBarHeight: CGFloat = 4
    private let maxBarHeight: CGFloat = 30

    // Envelope smoothing
    private let attackRate: CGFloat = 0.40
    private let releaseRate: CGFloat = 0.15

    // Per-bar state
    private var smoothedLevels: [CGFloat]
    private var displayLink: CVDisplayLink?
    private var targetLevel: CGFloat = 0

    override init(frame: NSRect) {
        smoothedLevels = Array(repeating: 0, count: 5)
        super.init(frame: frame)
        wantsLayer = true
        startDisplayLink()
    }

    required init?(coder: NSCoder) {
        smoothedLevels = Array(repeating: 0, count: 5)
        super.init(coder: coder)
        wantsLayer = true
        startDisplayLink()
    }

    deinit {
        stopDisplayLink()
    }

    func updateLevel(_ rms: Float) {
        targetLevel = CGFloat(rms)
    }

    // MARK: - Display Link

    private func startDisplayLink() {
        var dl: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&dl)
        guard let displayLink = dl else { return }

        let opaquePtr = Unmanaged.passUnretained(self).toOpaque()
        CVDisplayLinkSetOutputCallback(displayLink, { (_, _, _, _, _, userInfo) -> CVReturn in
            guard let ptr = userInfo else { return kCVReturnError }
            let view = Unmanaged<WaveformView>.fromOpaque(ptr).takeUnretainedValue()
            DispatchQueue.main.async {
                view.tick()
            }
            return kCVReturnSuccess
        }, opaquePtr)

        CVDisplayLinkStart(displayLink)
        self.displayLink = displayLink
    }

    private func stopDisplayLink() {
        if let dl = displayLink {
            CVDisplayLinkStop(dl)
        }
        displayLink = nil
    }

    private func tick() {
        let target = targetLevel
        for i in 0..<barCount {
            let weight = barWeights[i]
            let barTarget = target * weight

            // Add organic jitter ±4%
            let jitter = CGFloat.random(in: -0.04...0.04)
            let jitteredTarget = max(0, min(1, barTarget + jitter))

            // Smooth envelope
            let current = smoothedLevels[i]
            if jitteredTarget > current {
                smoothedLevels[i] = current + (jitteredTarget - current) * attackRate
            } else {
                smoothedLevels[i] = current + (jitteredTarget - current) * releaseRate
            }
        }
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let totalSpacing = barSpacing * CGFloat(barCount - 1)
        let barWidth = (bounds.width - totalSpacing) / CGFloat(barCount)

        for i in 0..<barCount {
            let level = smoothedLevels[i]
            let barHeight = minBarHeight + (maxBarHeight - minBarHeight) * level
            let x = CGFloat(i) * (barWidth + barSpacing)
            let y = (bounds.height - barHeight) / 2

            let rect = NSRect(x: x, y: y, width: barWidth, height: barHeight)
            let path = NSBezierPath(roundedRect: rect, xRadius: barCornerRadius, yRadius: barCornerRadius)

            // Gradient color: brighter when louder
            let alpha = 0.6 + 0.4 * level
            ctx.setFillColor(NSColor.white.withAlphaComponent(alpha).cgColor)
            path.fill()
        }
    }
}
