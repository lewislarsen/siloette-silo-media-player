import Cocoa

// Force macOS overlay scrollbars so scrollbars stay hidden until scrolling starts
UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
