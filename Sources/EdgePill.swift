import Cocoa

// Reports clicks without needing the app to be active first.
private final class ClickView: NSView {
    var onClick: ((NSPoint) -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?(convert(event.locationInWindow, from: nil)) }
}

// The always-visible handle: a small capsule on the right screen edge. Pointer
// on it → it morphs into a column of round buttons, one per widget; pointer on
// a button → that widget's panel opens beside the column; pointer away → all
// folds back. Clicking a button pins its widget open (the button inverts) until
// it is clicked again. It sits just above the vertical centre and grows upward,
// leaving the centre of the edge to other apps' bars.
//
// Everything is driven by polling the pointer location rather than tracking
// areas, so it also works mid-drag (dropping a Finder file into a folder
// widget). The timer runs in the default run-loop mode only, which pauses it
// while a menu, modal dialog, or live resize is up — nothing folds under those.
final class EdgePill: NSObject {
    private static let idleSize = NSSize(width: 8, height: 40)
    private static let iconSize: CGFloat = 30
    private static let liftAboveCenter: CGFloat = 40
    private static let iconSpacing: CGFloat = 4
    private static let edgeGap: CGFloat = 6
    private static let closeDelay: TimeInterval = 0.35

    private let widgets: () -> [Widget]
    private let panel: NSPanel
    private let capsule = NSView()
    private var buttons: [NSView] = [] // one per shown widget, same order
    private var screen = NSScreen.screens[0]
    private var shown: [Widget] = [] // widgets in the strip, top to bottom; empty = idle
    private var stripFrame = NSRect.zero
    private var openWidget: Widget?
    private var hoverCandidate: Widget?
    private var pinned = false // openWidget stays up regardless of the pointer
    private var lastInside = Date()
    private var folding = false // fold animation still running

    init(widgets: @escaping () -> [Widget]) {
        self.widgets = widgets
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true // idle: purely visual; clicks only matter on the buttons

        panel.setFrame(idleFrame, display: true)
        let background = ClickView()
        background.onClick = { [weak self] point in self?.clicked(at: point) }
        panel.contentView = background
        background.wantsLayer = true

        // The idle capsule stays glued to the bottom-right corner when the
        // window grows; the buttons morph out of that spot and back into it.
        capsule.frame = background.bounds
        capsule.autoresizingMask = [.minXMargin, .maxYMargin]
        capsule.wantsLayer = true
        Self.style(capsule, Self.capsuleLook, animated: false)
        background.addSubview(capsule)

        panel.orderFrontRegardless()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.02 // it never stops, so let the system coalesce wakeups
    }

    private struct Look { let radius: CGFloat, fill: CGFloat, border: CGFloat; var alpha: CGFloat = 0.92, borderWhite: CGFloat = 1, borderWidth: CGFloat = 1 }
    private static let capsuleLook = Look(radius: idleSize.width / 2, fill: 0, border: 0.5, alpha: 0.45)
    private static let buttonLook = Look(radius: iconSize / 2, fill: 0, border: 0.2)
    private static let hoverLook = Look(radius: iconSize / 2, fill: 0.2, border: 0.4)
    // Dark rim, so the white disc keeps its outline on a light background.
    private static let pinnedLook = Look(radius: iconSize / 2, fill: 1, border: 0.75, borderWhite: 0, borderWidth: 1.5)
    private static let morphDuration: TimeInterval = 0.26
    // Fast start, slight overshoot, soft landing.
    private static let morphTiming = CAMediaTimingFunction(controlPoints: 0.25, 1.25, 0.45, 1)

    private static func style(_ view: NSView, _ look: Look, animated: Bool) {
        guard let layer = view.layer else { return }
        let values: [(String, Any)] = [
            ("cornerRadius", look.radius),
            ("backgroundColor", NSColor(white: look.fill, alpha: look.alpha).cgColor),
            ("borderColor", NSColor(white: look.borderWhite, alpha: look.border).cgColor),
        ]
        layer.borderWidth = look.borderWidth
        for (key, value) in values {
            if animated {
                let animation = CABasicAnimation(keyPath: key)
                animation.fromValue = (layer.presentation() ?? layer).value(forKey: key)
                animation.toValue = value
                animation.duration = morphDuration
                animation.timingFunction = morphTiming
                layer.add(animation, forKey: key)
            }
            layer.setValue(value, forKey: key)
        }
    }

    // How far an image view draws a symbol's glyph from the centre of its box
    // (view coordinates, snapped to half points) — up to half a point, which
    // shows inside a small round button. Measured once per symbol by rendering
    // an image view offscreen and scanning the result.
    private static var glyphDrifts: [String: NSPoint] = [:]

    private static func glyphDrift(of image: NSImage, symbol: String) -> NSPoint {
        if let known = glyphDrifts[symbol] { return known }
        let scale = 4
        let view = NSImageView(frame: NSRect(origin: .zero, size: image.size))
        view.image = image
        let width = Int(image.size.width) * scale, height = Int(image.size.height) * scale
        guard width > 0, height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return .zero }
        rep.size = image.size
        view.cacheDisplay(in: view.bounds, to: rep)

        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return .zero }
        let snap = { (value: CGFloat) in (value * 2).rounded() / 2 }
        let centerX = CGFloat(minX + maxX + 1) / 2 / CGFloat(scale)
        let centerFromTop = CGFloat(minY + maxY + 1) / 2 / CGFloat(scale) // bitmap rows run top-down
        let drift = NSPoint(x: snap(centerX - image.size.width / 2), y: snap(image.size.height / 2 - centerFromTop))
        glyphDrifts[symbol] = drift
        return drift
    }

    private func morph(_ changes: () -> Void, completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.morphDuration
            context.timingFunction = Self.morphTiming
            changes()
        }, completionHandler: completion)
    }

    // MARK: - Geometry

    private func edgeFrame(_ size: NSSize) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(x: visible.maxX - Self.edgeGap - size.width, y: visible.midY + Self.liftAboveCenter,
                      width: size.width, height: size.height)
    }

    private var idleFrame: NSRect { edgeFrame(Self.idleSize) }

    // The pill plus everything between it and the physical screen edge, so
    // pushing the pointer against the edge counts as being on it.
    private func hotZone(_ frame: NSRect) -> NSRect {
        NSRect(x: frame.minX - 4, y: frame.minY, width: screen.frame.maxX - frame.minX + 4, height: frame.height)
    }

    // The button on this row of the strip window. Only y matters (the hot zone
    // is wider than the buttons); each row takes half of the gap on either side.
    private func buttonIndex(atY y: CGFloat) -> Int? {
        buttons.firstIndex { abs(y - $0.frame.midY) <= (Self.iconSize + Self.iconSpacing) / 2 }
    }

    // MARK: - Pointer poll

    private func tick() {
        let pointer = NSEvent.mouseLocation
        if folding { return }
        if shown.isEmpty {
            // Idle: sit on whichever display the pointer is on.
            if let current = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) { screen = current }
            let idle = idleFrame
            if panel.frame != idle { panel.setFrame(idle, display: true) }
            if hotZone(idle).contains(pointer), !widgets().isEmpty { expand() }
            return
        }

        let strip = hotZone(stripFrame)
        var hovered: Widget?
        if strip.contains(pointer), let index = buttonIndex(atY: pointer.y - stripFrame.minY) {
            hovered = shown[index]
        }
        // Open after two consecutive polls on the same icon, so sweeping across
        // the strip on the way to an open panel doesn't switch widgets.
        if let hovered, hovered === hoverCandidate, hovered !== openWidget, !pinned { open(hovered) }
        if hovered !== hoverCandidate {
            hoverCandidate = hovered
            highlightButtons()
        }

        var zone = strip
        if let openWidget { zone = zone.union(openWidget.window.frame) }
        // A held button means a drag or resize in progress; never fold under it.
        if pinned || zone.insetBy(dx: -8, dy: -8).contains(pointer) || NSEvent.pressedMouseButtons != 0 {
            lastInside = Date()
        } else if Date().timeIntervalSince(lastInside) > Self.closeDelay {
            collapse()
        }
    }

    // MARK: - States

    private func expand() {
        shown = widgets()
        let step = Self.iconSize + Self.iconSpacing
        let columnHeight = CGFloat(shown.count) * step - Self.iconSpacing
        // Never shorter than the idle capsule, which the buttons start from.
        let height = max(columnHeight, Self.idleSize.height)
        stripFrame = edgeFrame(NSSize(width: Self.iconSize, height: height))
        panel.setFrame(stripFrame, display: true)
        panel.ignoresMouseEvents = false

        // Every button starts as an exact copy of the capsule, then grows into
        // its own round slot while its icon fades in.
        capsule.isHidden = true
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        for (index, widget) in shown.enumerated() {
            let button = NSView(frame: capsule.frame)
            button.wantsLayer = true
            Self.style(button, Self.capsuleLook, animated: false)
            // The icon already sits where the finished button will be centred;
            // the button grows around it.
            let icon = NSImageView()
            if let image = NSImage(systemSymbolName: widget.menuSymbol, accessibilityDescription: widget.displayName)?
                .withSymbolConfiguration(symbolConfig) {
                let drift = Self.glyphDrift(of: image, symbol: widget.menuSymbol)
                icon.image = image
                icon.frame = NSRect(x: (Self.iconSize - image.size.width) / 2 - drift.x,
                                    y: (Self.iconSize - image.size.height) / 2 - drift.y,
                                    width: image.size.width, height: image.size.height)
            }
            icon.alphaValue = 0
            button.addSubview(icon)
            panel.contentView?.addSubview(button)
            buttons.append(button)

            let slot = NSRect(x: 0, y: (height + columnHeight) / 2 - Self.iconSize - CGFloat(index) * step,
                              width: Self.iconSize, height: Self.iconSize)
            morph {
                button.animator().frame = slot
                icon.animator().alphaValue = 1
            }
        }
        highlightButtons()
        lastInside = Date()
    }

    private func open(_ widget: Widget) {
        openWidget?.hide()
        openWidget = widget
        widget.show(leftOf: stripFrame, on: screen)
    }

    // Click on a button: pin its widget open; click the pinned one to release it.
    private func clicked(at point: NSPoint) {
        guard let index = buttonIndex(atY: point.y) else { return }
        let widget = shown[index]
        if pinned, widget === openWidget {
            pinned = false
        } else {
            if widget !== openWidget { open(widget) }
            pinned = true
        }
        highlightButtons()
    }

    private func collapse() {
        panel.ignoresMouseEvents = true
        openWidget?.hide()
        openWidget = nil
        hoverCandidate = nil
        shown = []
        folding = true
        morph({
            for button in buttons {
                button.animator().frame = capsule.frame
                button.subviews.first?.animator().alphaValue = 0
                Self.style(button, Self.capsuleLook, animated: true)
            }
        }, completion: { [self] in
            buttons.forEach { $0.removeFromSuperview() }
            buttons = []
            capsule.isHidden = false
            panel.setFrame(idleFrame, display: true)
            folding = false
        })
    }

    // Grey follows the pointer; inverted marks the pinned widget.
    private func highlightButtons() {
        for (widget, button) in zip(shown, buttons) {
            let isPinned = pinned && widget === openWidget
            let isHovered = widget === hoverCandidate
            (button.subviews.first as? NSImageView)?.contentTintColor =
                isPinned ? .black : NSColor(white: 1, alpha: isHovered ? 1 : 0.85)
            Self.style(button, isPinned ? Self.pinnedLook : isHovered ? Self.hoverLook : Self.buttonLook, animated: true)
        }
    }
}
