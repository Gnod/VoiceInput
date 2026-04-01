import Cocoa

class OverlayController {
    private var panel: NSPanel?
    private var waveformView: WaveformView?
    private var label: NSTextField?
    private var contentView: NSVisualEffectView?
    private var containerStack: NSStackView?
    private var labelWidthConstraint: NSLayoutConstraint?
    private var panelWidthConstraint: NSLayoutConstraint?

    private let capsuleHeight: CGFloat = 56
    private let cornerRadius: CGFloat = 28
    private let waveformSize = NSSize(width: 44, height: 32)
    private let minLabelWidth: CGFloat = 160
    private let maxLabelWidth: CGFloat = 560
    private let horizontalPadding: CGFloat = 20
    private let spacing: CGFloat = 12

    func show() {
        Log.shared.info("VoiceInput: OverlayController.show() called")
        if panel != nil {
            Log.shared.info("VoiceInput: panel already exists, ordering front")
            panel?.orderFront(nil)
            return
        }

        // Create waveform view
        let waveform = WaveformView(frame: NSRect(origin: .zero, size: waveformSize))
        waveform.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            waveform.widthAnchor.constraint(equalToConstant: waveformSize.width),
            waveform.heightAnchor.constraint(equalToConstant: waveformSize.height),
        ])
        self.waveformView = waveform

        // Create label
        let textLabel = NSTextField(labelWithString: "Listening…")
        textLabel.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        textLabel.textColor = .white
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.maximumNumberOfLines = 1
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        let lwc = textLabel.widthAnchor.constraint(equalToConstant: minLabelWidth)
        lwc.isActive = true
        self.labelWidthConstraint = lwc
        self.label = textLabel

        // Stack: waveform + label
        let stack = NSStackView(views: [waveform, textLabel])
        stack.orientation = .horizontal
        stack.spacing = spacing
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.containerStack = stack

        // Visual effect view (HUD material)
        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        effectView.layer?.masksToBounds = true
        effectView.translatesAutoresizingMaskIntoConstraints = false
        self.contentView = effectView

        effectView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: horizontalPadding),
            stack.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -horizontalPadding),
            stack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
        ])

        // Calculate initial panel width
        let initialWidth = horizontalPadding + waveformSize.width + spacing + minLabelWidth + horizontalPadding

        // Create panel (nonactivating)
        let panelRect = NSRect(x: 0, y: 0, width: initialWidth, height: capsuleHeight)
        let p = NSPanel(
            contentRect: panelRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = false
        p.contentView = effectView

        // Position at bottom center of screen
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let x = screenFrame.midX - initialWidth / 2
            let y = screenFrame.origin.y + 60
            p.setFrameOrigin(NSPoint(x: x, y: y))
        }

        self.panel = p

        // Entrance animation: spring scale
        p.alphaValue = 0
        let targetFrame = p.frame
        Log.shared.info("VoiceInput: panel created at frame=\(targetFrame), ordering front")
        let smallFrame = NSRect(
            x: targetFrame.midX - targetFrame.width * 0.4,
            y: targetFrame.midY - targetFrame.height * 0.4,
            width: targetFrame.width * 0.8,
            height: targetFrame.height * 0.8
        )
        p.setFrame(smallFrame, display: false)
        p.orderFront(nil)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1.0)
            p.animator().setFrame(targetFrame, display: true)
            p.animator().alphaValue = 1
        })
    }

    func update(text: String, rmsLevel: Float) {
        guard let label = label, let panel = panel else { return }

        let displayText = text.isEmpty ? "Listening…" : text
        label.stringValue = displayText

        // Calculate desired label width
        let attrs: [NSAttributedString.Key: Any] = [.font: label.font!]
        let textSize = (displayText as NSString).size(withAttributes: attrs)
        let desiredWidth = min(max(textSize.width + 20, minLabelWidth), maxLabelWidth)

        // Smooth width transition
        let newPanelWidth = horizontalPadding + waveformSize.width + spacing + desiredWidth + horizontalPadding

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.labelWidthConstraint?.animator().constant = desiredWidth

            if let screen = NSScreen.main {
                let screenFrame = screen.visibleFrame
                let x = screenFrame.midX - newPanelWidth / 2
                let newFrame = NSRect(x: x, y: panel.frame.origin.y, width: newPanelWidth, height: self.capsuleHeight)
                panel.animator().setFrame(newFrame, display: true)
            }
        })

        waveformView?.updateLevel(rmsLevel)
    }

    func updateRMS(_ rms: Float) {
        waveformView?.updateLevel(rms)
    }

    func dismiss() {
        guard let p = panel else { return }

        // Exit animation: scale down + fade
        let currentFrame = p.frame
        let smallFrame = NSRect(
            x: currentFrame.midX - currentFrame.width * 0.4,
            y: currentFrame.midY - currentFrame.height * 0.4,
            width: currentFrame.width * 0.8,
            height: currentFrame.height * 0.8
        )

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().setFrame(smallFrame, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            p.orderOut(nil)
            self?.panel = nil
            self?.waveformView = nil
            self?.label = nil
            self?.contentView = nil
            self?.containerStack = nil
            self?.labelWidthConstraint = nil
        })
    }
}
