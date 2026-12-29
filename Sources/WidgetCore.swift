import Cocoa

let widgetCornerRadius: CGFloat = 16

enum WidgetKind: String, Codable { case browser, folder }

struct WidgetConfig: Codable {
    var id = UUID()
    var kind: WidgetKind
    var url: String? = nil
    var folderPath: String? = nil
    var refreshInterval: TimeInterval? = nil  // browser auto-reload; nil = never
}

enum WidgetStore {
    private static let key = "widgetConfigs"

    static func load() -> [WidgetConfig] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let configs = try? JSONDecoder().decode([WidgetConfig].self, from: data) else { return [] }
        return configs
    }

    static func save(_ configs: [WidgetConfig]) {
        if let data = try? JSONEncoder().encode(configs) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// Borderless windows refuse key status by default; content needs it for typing.
final class WidgetWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // Accessory apps have no menu bar, so standard edit shortcuts must be routed manually.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let key = event.charactersIgnoringModifiers {
            let action: Selector?
            switch key {
            case "c": action = #selector(NSText.copy(_:))
            case "v": action = #selector(NSText.paste(_:))
            case "x": action = #selector(NSText.cut(_:))
            case "a": action = #selector(NSText.selectAll(_:))
            case "z": action = Selector(("undo:"))
            case "q": NSApp.terminate(nil); return true
            default: action = nil
            }
            if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        } else if flags == [.command, .shift], event.charactersIgnoringModifiers == "z" {
            if NSApp.sendAction(Selector(("redo:")), to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

// A label that never intercepts clicks; content beneath it stays interactive.
final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// One widget: a floating panel that stays hidden until the edge pill shows it.
// Subclasses install their content and contribute their menu items.
class Widget: NSObject {
    var config: WidgetConfig { didSet { onConfigChange?() } }
    var onConfigChange: (() -> Void)?
    let window: WidgetWindow
    let container = NSVisualEffectView()
    let titleLabel = PassThroughLabel(labelWithString: "")

    private static let barHeight: CGFloat = 24

    var displayName: String { "Widget" }
    var menuSymbol: String { "square" }
    private var frameName: String { "Widget-\(config.id.uuidString)" }

    init(config: WidgetConfig) {
        self.config = config
        window = WidgetWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 560),
            styleMask: [.borderless, .resizable],
            backing: .buffered, defer: false)
        super.init()

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.minSize = NSSize(width: 240, height: 180)
        window.isReleasedWhenClosed = false

        // Widget-style container: vibrancy material, continuous rounded corners, hairline border.
        container.material = .popover
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = widgetCornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor(white: 0.5, alpha: 0.28).cgColor
        window.contentView = container

        titleLabel.font = .systemFont(ofSize: 11)
        titleLabel.textColor = .tertiaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingTail

        // Only the size matters; the position is recomputed on every show.
        window.setFrameAutosaveName(frameName)
    }

    // Shows the panel left of the pill strip, vertically centred on it, shrunk
    // if needed so it stays on-screen. Doesn't activate the app; a click does.
    func show(leftOf strip: NSRect, on screen: NSScreen) {
        let area = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        var frame = window.frame
        frame.size.width = min(frame.width, strip.minX - 8 - area.minX)
        frame.size.height = min(frame.height, area.height)
        frame.origin.x = strip.minX - 8 - frame.width
        frame.origin.y = min(max(strip.midY - frame.height / 2, area.minY), area.maxY - frame.height)
        // Fade in while sliding the last few points out from the strip.
        window.alphaValue = 0
        window.setFrame(frame.offsetBy(dx: 14, dy: 0), display: true)
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
            window.animator().setFrame(frame, display: true)
        }
    }

    func hide() {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            window.animator().alphaValue = 0
        }, completionHandler: { [window] in
            // Skip if it was shown again while fading.
            if window.alphaValue == 0 { window.orderOut(nil) }
        })
    }

    // Pins content to fill the container, with the title layered on top.
    // belowTitleBar insets the content so the title keeps the glass background to itself.
    func installContent(_ content: NSView, belowTitleBar: Bool = false) {
        content.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        container.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: belowTitleBar ? Self.barHeight : 0),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: container.topAnchor, constant: Self.barHeight / 2),
            titleLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -14),
        ])
        titleLabel.stringValue = displayName
    }

    func addMenuItems(to menu: NSMenu) {}

    func tearDown() {
        window.orderOut(nil)
        NSWindow.removeFrame(usingName: frameName)
    }
}

// MARK: - Small modal helpers (accessory app: activate first so dialogs come forward)

func runTextPrompt(title: String, placeholder: String, initial: String) -> String? {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = title
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
    field.stringValue = initial
    field.placeholderString = placeholder
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    return field.stringValue.trimmingCharacters(in: .whitespaces)
}

func runFolderPicker() -> URL? {
    NSApp.activate(ignoringOtherApps: true)
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Choose"
    return panel.runModal() == .OK ? panel.url : nil
}

func runSizePrompt(current: NSSize) -> NSSize? {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Widget Size"
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    let box = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
    let widthLabel = NSTextField(labelWithString: "W:")
    widthLabel.frame = NSRect(x: 20, y: 3, width: 26, height: 18)
    let widthField = NSTextField(frame: NSRect(x: 48, y: 0, width: 70, height: 24))
    widthField.stringValue = String(Int(current.width))
    let heightLabel = NSTextField(labelWithString: "H:")
    heightLabel.frame = NSRect(x: 138, y: 3, width: 26, height: 18)
    let heightField = NSTextField(frame: NSRect(x: 166, y: 0, width: 70, height: 24))
    heightField.stringValue = String(Int(current.height))
    [widthLabel, widthField, heightLabel, heightField].forEach(box.addSubview)
    alert.accessoryView = box
    alert.window.initialFirstResponder = widthField
    guard alert.runModal() == .alertFirstButtonReturn,
          let w = Double(widthField.stringValue), let h = Double(heightField.stringValue) else { return nil }
    return NSSize(width: max(w, 240), height: max(h, 180))
}

// Accepts "example.com" or a full URL; returns nil if it can't become a valid http(s) URL.
func normalizedWidgetURL(from text: String) -> URL? {
    var text = text.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return nil }
    if !text.contains("://") { text = "https://" + text }
    guard let url = URL(string: text), url.host != nil else { return nil }
    return url
}
