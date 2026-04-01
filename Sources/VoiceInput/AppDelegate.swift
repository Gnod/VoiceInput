import Cocoa
import Carbon
import os.log
import AVFoundation

private let logger = Logger(subsystem: "ai.openclaw.voiceinput", category: "app")

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let speechEngine = SpeechEngine()
    private let overlayController = OverlayController()
    private let textInjector = TextInjector()
    private let llmService = LLMService()
    private var isRecording = false

    // Fn key monitoring
    private var hidManager: IOHIDManager?
    private var fnMonitor: Any?
    private var fnKeyPressed = false
    private var lastFnChangeTime: TimeInterval = 0
    private let fnDebounceInterval: TimeInterval = 0.15  // 150ms debounce

    // Language options
    private let languages: [(name: String, code: String)] = [
        ("简体中文", "zh-CN"),
        ("English", "en-US"),
        ("繁體中文", "zh-TW"),
        ("日本語", "ja-JP"),
        ("한국어", "ko-KR"),
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupFnKeyMonitor()
        speechEngine.warmup()
        
        speechEngine.onPartialResult = { [weak self] text, rms in
            DispatchQueue.main.async {
                self?.overlayController.update(text: text, rmsLevel: rms)
            }
        }
        speechEngine.onRMSChange = { [weak self] rms in
            DispatchQueue.main.async {
                self?.overlayController.updateRMS(rms)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeFnKeyMonitor()
    }

    // MARK: - Status Bar Menu

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Voice Input")
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        // Language submenu
        let langMenu = NSMenu()
        let currentLang = UserDefaults.standard.string(forKey: "selectedLanguage") ?? "zh-CN"
        for lang in languages {
            let item = NSMenuItem(title: lang.name, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.representedObject = lang.code
            item.target = self
            item.state = (lang.code == currentLang) ? .on : .off
            langMenu.addItem(item)
        }
        let langItem = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
        langItem.submenu = langMenu
        menu.addItem(langItem)

        menu.addItem(NSMenuItem.separator())

        // LLM Refinement submenu
        let llmMenu = NSMenu()
        let llmEnabled = UserDefaults.standard.bool(forKey: "llmEnabled")
        let toggleItem = NSMenuItem(title: llmEnabled ? "✓ Enabled" : "Disabled", action: #selector(toggleLLM(_:)), keyEquivalent: "")
        toggleItem.target = self
        llmMenu.addItem(toggleItem)
        llmMenu.addItem(NSMenuItem.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openLLMSettings(_:)), keyEquivalent: "")
        settingsItem.target = self
        llmMenu.addItem(settingsItem)
        let llmItem = NSMenuItem(title: "LLM Refinement", action: nil, keyEquivalent: "")
        llmItem.submenu = llmMenu
        menu.addItem(llmItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit Voice Input", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        UserDefaults.standard.set(code, forKey: "selectedLanguage")
        rebuildMenu()
    }

    @objc private func toggleLLM(_ sender: NSMenuItem) {
        let current = UserDefaults.standard.bool(forKey: "llmEnabled")
        UserDefaults.standard.set(!current, forKey: "llmEnabled")
        rebuildMenu()
    }

    @objc private func openLLMSettings(_ sender: NSMenuItem) {
        LLMSettingsWindow.shared.showWindow()
    }

    // MARK: - Fn Key Monitoring via IOHIDManager

    private func setupFnKeyMonitor() {
        // Method 1: IOHIDManager for direct hardware Fn key
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        
        // Match keyboard devices
        let matchingDict: [String: Any] = [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
        ]
        IOHIDManagerSetDeviceMatching(manager, matchingDict as CFDictionary)
        
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, sender, value in
            guard let context = context else { return }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue()
            
            let element = IOHIDValueGetElement(value)
            let usagePage = IOHIDElementGetUsagePage(element)
            let usage = IOHIDElementGetUsage(element)
            let intValue = IOHIDValueGetIntegerValue(value)
            
            // Fn key: Usage Page 0xFF (Apple vendor) or keyboard page with usage 0x03
            // On Apple keyboards, Fn is typically on usage page 0xFF00, usage 0x03
            // Also check for standard keyboard Fn (usage page 7, usage 0xE0+)
            
            // Apple Fn key: usagePage 0xFF, usage 0x03
            // OR usagePage 0x01 (Generic Desktop), usage 0x06 (Keyboard)
            // The Fn key on Apple keyboards sends usagePage=0xFF00, usage=0x0003
            if usagePage == 0xFF00 && usage == 0x0003 {
                DispatchQueue.main.async {
                    if intValue != 0 {
                        delegate.fnDown()
                    } else {
                        delegate.fnUp()
                    }
                }
            }
        }, context)
        
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        
        if result == kIOReturnSuccess {
            self.hidManager = manager
            Log.shared.info("✅ VoiceInput: IOHIDManager opened successfully")
        } else {
            Log.shared.info("⚠️ VoiceInput: IOHIDManager failed to open: \(result)")
        }
        
        // Method 2: Also set up NSEvent global monitor as fallback
        // This catches Fn when it arrives as flagsChanged
        fnMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self = self else { return }
            let fnPressed = event.modifierFlags.contains(.function)
            if fnPressed && !self.fnKeyPressed {
                self.fnKeyPressed = true
                self.fnDown()
            } else if !fnPressed && self.fnKeyPressed {
                self.fnKeyPressed = false
                self.fnUp()
            }
        }
        Log.shared.info("✅ VoiceInput: NSEvent global monitor installed")
    }

    private func removeFnKeyMonitor() {
        if let manager = hidManager {
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
        if let monitor = fnMonitor {
            NSEvent.removeMonitor(monitor)
            fnMonitor = nil
        }
    }

    private func fnDown() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFnChangeTime > fnDebounceInterval else { return }
        lastFnChangeTime = now
        guard !isRecording else { return }
        isRecording = true
        Log.shared.info("VoiceInput: Fn pressed — starting recording")
        startRecording()
    }

    private func fnUp() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFnChangeTime > fnDebounceInterval else { return }
        lastFnChangeTime = now
        guard isRecording else { return }
        isRecording = false
        Log.shared.info("VoiceInput: Fn released — stopping recording")
        stopRecording()
    }

    // MARK: - Recording

    private func startRecording() {
        let lang = UserDefaults.standard.string(forKey: "selectedLanguage") ?? "zh-CN"
        Log.shared.info("VoiceInput: showing overlay...")
        overlayController.show()
        Log.shared.info("VoiceInput: overlay shown, starting recognition with lang=\(lang)")
        speechEngine.startRecognition(language: lang)
        Log.shared.info("VoiceInput: recognition started")
    }

    private func stopRecording() {
        speechEngine.stopRecognition { [weak self] finalText in
            guard let self = self else { return }
            guard let text = finalText, !text.isEmpty else {
                DispatchQueue.main.async {
                    self.overlayController.dismiss()
                }
                return
            }

            let llmEnabled = UserDefaults.standard.bool(forKey: "llmEnabled")
            let hasConfig = self.llmService.isConfigured

            if llmEnabled && hasConfig {
                DispatchQueue.main.async {
                    self.overlayController.update(text: "Refining…", rmsLevel: 0)
                }
                self.llmService.refine(text: text) { [weak self] refined in
                    let result = refined ?? text
                    DispatchQueue.main.async {
                        self?.overlayController.update(text: result, rmsLevel: 0)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            self?.overlayController.dismiss()
                            self?.textInjector.inject(text: result)
                        }
                    }
                }
            } else {
                DispatchQueue.main.async {
                    self.overlayController.dismiss()
                    self.textInjector.inject(text: text)
                }
            }
        }
    }
}
