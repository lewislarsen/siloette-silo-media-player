import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.appearance = NSAppearance(named: .darkAqua)
        setupMenuBar()

        let (targetURL, startFullScreen) = parseLaunchOptions()
        let controller = MainWindowController(homeURL: targetURL, startFullScreen: startFullScreen)
        self.mainWindowController = controller
        controller.showKioskWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWindowController?.showKioskWindow()
        }
        return true
    }

    private func parseLaunchOptions() -> (URL?, Bool) {
        let args = CommandLine.arguments
        let startFullScreen = args.contains("--fullscreen")

        if let urlFlagIndex = args.firstIndex(of: "--url"),
           args.indices.contains(urlFlagIndex + 1),
           let cliURL = ServerConfig.normalizeURL(from: args[urlFlagIndex + 1]) {
            ServerConfig.saveURL(cliURL)
            return (cliURL, startFullScreen)
        }

        if let envURLString = ProcessInfo.processInfo.environment["SILO_URL"],
           let envURL = ServerConfig.normalizeURL(from: envURLString) {
            ServerConfig.saveURL(envURL)
            return (envURL, startFullScreen)
        }

        return (ServerConfig.savedURL, startFullScreen)
    }

    private func setupMenuBar() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        let aboutItem = NSMenuItem(title: "About Siloette", action: #selector(showAboutPanel), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        let reloadItem = NSMenuItem(title: "Reload", action: #selector(reloadAction), keyEquivalent: "r")
        reloadItem.target = self
        appMenu.addItem(reloadItem)

        let homeItem = NSMenuItem(title: "Return to Home", action: #selector(homeAction), keyEquivalent: "H")
        homeItem.keyEquivalentModifierMask = [.command, .shift]
        homeItem.target = self
        appMenu.addItem(homeItem)

        let changeServerItem = NSMenuItem(title: "Change Server…", action: #selector(changeServerAction), keyEquivalent: ",")
        changeServerItem.target = self
        appMenu.addItem(changeServerItem)

        appMenu.addItem(.separator())

        let fullScreenItem = NSMenuItem(title: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreenItem.keyEquivalentModifierMask = [.command, .control]
        appMenu.addItem(fullScreenItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Siloette", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        NSApp.mainMenu = mainMenu
    }

    @objc private func reloadAction() {
        mainWindowController?.reloadCurrentPage()
    }

    @objc private func homeAction() {
        mainWindowController?.loadHome()
    }

    @objc private func changeServerAction() {
        mainWindowController?.promptToChangeServer()
    }

    @objc private func showAboutPanel() {
        let credits = NSMutableAttributedString(
            string: "An unofficial, lightweight macOS client for Silo.\n\n",
            attributes: [
                .foregroundColor: NSColor.labelColor,
                .font: NSFont.systemFont(ofSize: 11)
            ]
        )

        let disclaimer = NSAttributedString(
            string: "Siloette is an independent third-party project and is not affiliated with, sponsored by, or endorsed by Silo Media L.L.C. Silo and the Silo logo are trademarks of Silo Media L.L.C.",
            attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 10)
            ]
        )
        credits.append(disclaimer)

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Siloette",
            .applicationVersion: "1.0.1",
            .version: "2",
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}
