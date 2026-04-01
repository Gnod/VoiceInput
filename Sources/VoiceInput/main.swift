import Cocoa

// Entry point — LSUIElement app with no main window
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
