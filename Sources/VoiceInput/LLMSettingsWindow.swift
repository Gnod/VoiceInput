import Cocoa

/// Settings window for LLM API configuration.
class LLMSettingsWindow {
    static let shared = LLMSettingsWindow()

    private var window: NSWindow?
    private var baseURLField: NSTextField?
    private var apiKeyField: NSTextField?
    private var modelField: NSTextField?
    private var statusLabel: NSTextField?

    func showWindow() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "LLM Settings"
        w.center()
        w.isReleasedWhenClosed = false

        let contentView = NSView(frame: w.contentView!.bounds)
        contentView.autoresizingMask = [.width, .height]

        let margin: CGFloat = 20
        let labelWidth: CGFloat = 100
        let fieldHeight: CGFloat = 24
        var y: CGFloat = 250

        // API Base URL
        let urlLabel = makeLabel("API Base URL:", frame: NSRect(x: margin, y: y, width: labelWidth, height: fieldHeight))
        contentView.addSubview(urlLabel)

        let urlField = NSTextField(frame: NSRect(x: margin + labelWidth + 8, y: y, width: 320, height: fieldHeight))
        urlField.placeholderString = "https://api.openai.com/v1"
        urlField.stringValue = UserDefaults.standard.string(forKey: "llmBaseURL") ?? ""
        contentView.addSubview(urlField)
        self.baseURLField = urlField

        y -= 40

        // API Key
        let keyLabel = makeLabel("API Key:", frame: NSRect(x: margin, y: y, width: labelWidth, height: fieldHeight))
        contentView.addSubview(keyLabel)

        let keyField = NSTextField(frame: NSRect(x: margin + labelWidth + 8, y: y, width: 320, height: fieldHeight))
        keyField.placeholderString = "sk-..."
        keyField.stringValue = UserDefaults.standard.string(forKey: "llmAPIKey") ?? ""
        contentView.addSubview(keyField)
        self.apiKeyField = keyField

        y -= 40

        // Model
        let modelLabel = makeLabel("Model:", frame: NSRect(x: margin, y: y, width: labelWidth, height: fieldHeight))
        contentView.addSubview(modelLabel)

        let modelField = NSTextField(frame: NSRect(x: margin + labelWidth + 8, y: y, width: 320, height: fieldHeight))
        modelField.placeholderString = "gpt-4o-mini"
        modelField.stringValue = UserDefaults.standard.string(forKey: "llmModel") ?? "gpt-4o-mini"
        contentView.addSubview(modelField)
        self.modelField = modelField

        y -= 50

        // Status label
        let status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: margin, y: y, width: 440, height: 20)
        status.font = NSFont.systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        contentView.addSubview(status)
        self.statusLabel = status

        y -= 40

        // Buttons
        let testButton = NSButton(title: "Test", target: self, action: #selector(testConnection))
        testButton.frame = NSRect(x: margin, y: y, width: 80, height: 32)
        testButton.bezelStyle = .rounded
        contentView.addSubview(testButton)

        let saveButton = NSButton(title: "Save", target: self, action: #selector(saveSettings))
        saveButton.frame = NSRect(x: 380, y: y, width: 80, height: 32)
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        contentView.addSubview(saveButton)

        w.contentView = contentView
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = w
    }

    @objc private func testConnection() {
        let baseURL = baseURLField?.stringValue ?? ""
        let apiKey = apiKeyField?.stringValue ?? ""
        let model = modelField?.stringValue ?? "gpt-4o-mini"

        guard !baseURL.isEmpty, !apiKey.isEmpty else {
            statusLabel?.stringValue = "Please fill in API Base URL and API Key"
            statusLabel?.textColor = .systemRed
            return
        }

        statusLabel?.stringValue = "Testing…"
        statusLabel?.textColor = .secondaryLabelColor

        LLMService().testConnection(baseURL: baseURL, apiKey: apiKey, model: model) { [weak self] success, message in
            DispatchQueue.main.async {
                self?.statusLabel?.stringValue = message
                self?.statusLabel?.textColor = success ? .systemGreen : .systemRed
            }
        }
    }

    @objc private func saveSettings() {
        UserDefaults.standard.set(baseURLField?.stringValue ?? "", forKey: "llmBaseURL")
        UserDefaults.standard.set(apiKeyField?.stringValue ?? "", forKey: "llmAPIKey")
        UserDefaults.standard.set(modelField?.stringValue ?? "gpt-4o-mini", forKey: "llmModel")

        statusLabel?.stringValue = "Settings saved ✓"
        statusLabel?.textColor = .systemGreen

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.window?.close()
        }
    }

    private func makeLabel(_ text: String, frame: NSRect) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        label.alignment = .right
        label.font = NSFont.systemFont(ofSize: 13)
        return label
    }
}
