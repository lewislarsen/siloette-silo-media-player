import Cocoa
import WebKit

private final class KioskWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        // Prevent Cmd+W ("close tab") from accidentally closing the kiosk player
        if flags == .command && chars == "w" {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    private static let frameAutosaveName = "SiloMainWindow"
    private static let fullScreenDefaultsKey = "SiloWasFullScreen"

    private(set) var homeURL: URL?
    private let webView: KioskWebView
    private let mediaBridge = MediaPlaybackBridge()
    private var activePopups: [AuthPopupController] = []
    private var hasCompletedInitialLoad = false
    private let startFullScreen: Bool

    private var activityMonitor: Any?
    private var cursorHideTimer: Timer?

    private let overlayView = NSView()
    private let iconView = NSImageView()
    private let statusTitleLabel = NSTextField(labelWithString: "Silo Media Player")
    private let statusDetailLabel = NSTextField(labelWithString: "Connecting to media server…")
    private let spinner = NSProgressIndicator()
    private let buttonRow = NSStackView()
    private let retryButton = NSButton(title: "Retry", target: nil, action: nil)
    private let changeServerButton = NSButton(title: "Change Server…", target: nil, action: nil)

    init(homeURL: URL?, startFullScreen: Bool = false) {
        self.homeURL = homeURL
        self.startFullScreen = startFullScreen

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let window = KioskWindow(
            contentRect: screenFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Silo Media Player"
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(red: 0.043, green: 0.043, blue: 0.051, alpha: 1.0)
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 800, height: 500)

        if !window.setFrameUsingName(Self.frameAutosaveName) {
            window.setFrame(screenFrame, display: false)
        }
        window.setFrameAutosaveName(Self.frameAutosaveName)

        let config = KioskWebView.makeConfiguration()
        self.webView = KioskWebView(frame: .zero, configuration: config)

        super.init(window: window)

        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        mediaBridge.attach(to: webView)

        setupLayout()
        installActivityMonitor()
        if homeURL != nil {
            loadHome()
        } else {
            showWaitingForServerOverlay()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayout() {
        guard let contentView = window?.contentView else { return }

        webView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(webView)

        overlayView.translatesAutoresizingMaskIntoConstraints = false
        overlayView.wantsLayer = true
        overlayView.layer?.backgroundColor = NSColor(red: 0.043, green: 0.043, blue: 0.051, alpha: 1.0).cgColor
        contentView.addSubview(overlayView)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown

        statusTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        statusTitleLabel.font = NSFont.systemFont(ofSize: 22, weight: .semibold)
        statusTitleLabel.textColor = .white
        statusTitleLabel.alignment = .center

        statusDetailLabel.translatesAutoresizingMaskIntoConstraints = false
        statusDetailLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        statusDetailLabel.textColor = NSColor.white.withAlphaComponent(0.65)
        statusDetailLabel.alignment = .center
        statusDetailLabel.maximumNumberOfLines = 3
        statusDetailLabel.preferredMaxLayoutWidth = 420

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false
        spinner.startAnimation(nil)

        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.target = self
        retryButton.action = #selector(retryTapped)
        retryButton.bezelStyle = .rounded
        retryButton.controlSize = .large

        changeServerButton.translatesAutoresizingMaskIntoConstraints = false
        changeServerButton.target = self
        changeServerButton.action = #selector(changeServerTapped)
        changeServerButton.bezelStyle = .rounded
        changeServerButton.controlSize = .large

        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 10
        buttonRow.addArrangedSubview(retryButton)
        buttonRow.addArrangedSubview(changeServerButton)
        buttonRow.isHidden = true

        let stack = NSStackView(views: [iconView, statusTitleLabel, statusDetailLabel, spinner, buttonRow])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(18, after: iconView)
        stack.setCustomSpacing(16, after: statusDetailLabel)
        overlayView.addSubview(stack)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            overlayView.topAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.topAnchor),
            overlayView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            overlayView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            overlayView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            iconView.widthAnchor.constraint(equalToConstant: 84),
            iconView.heightAnchor.constraint(equalToConstant: 84),

            stack.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
        ])
    }

    func showKioskWindow() {
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(webView)

        let shouldEnterFullScreen = startFullScreen || UserDefaults.standard.bool(forKey: Self.fullScreenDefaultsKey)
        if shouldEnterFullScreen && !window.styleMask.contains(.fullScreen) {
            DispatchQueue.main.async {
                window.toggleFullScreen(nil)
            }
        }

        if homeURL == nil {
            DispatchQueue.main.async { [weak self] in
                self?.promptToChangeServer(isInitialSetup: true)
            }
        }
    }

    func loadHome() {
        guard let homeURL else {
            promptToChangeServer(isInitialSetup: true)
            return
        }
        showLoadingOverlay(detail: "Connecting to \(homeURL.host ?? homeURL.absoluteString)…")
        let request = URLRequest(url: homeURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)
        webView.load(request)
    }

    func reloadCurrentPage() {
        if webView.url == nil {
            loadHome()
        } else {
            webView.reload()
        }
    }

    func promptToChangeServer(isInitialSetup: Bool = false) {
        guard let window else { return }
        ServerConfig.promptForServerAddress(
            window: window,
            currentURL: homeURL,
            isInitialSetup: isInitialSetup
        ) { [weak self] selectedURL in
            guard let self else { return }
            if let selectedURL {
                self.homeURL = selectedURL
                self.hasCompletedInitialLoad = false
                self.loadHome()
            } else if isInitialSetup && self.homeURL == nil {
                NSApp.terminate(nil)
            }
        }
    }

    @objc private func retryTapped() {
        loadHome()
    }

    @objc private func changeServerTapped() {
        promptToChangeServer(isInitialSetup: false)
    }

    private func showWaitingForServerOverlay() {
        statusTitleLabel.stringValue = "Silo Media Player"
        statusDetailLabel.stringValue = "Enter your Silo server address to get started."
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        retryButton.isHidden = true
        changeServerButton.isHidden = false
        buttonRow.isHidden = false
        overlayView.alphaValue = 1.0
        overlayView.isHidden = false
    }

    private func showLoadingOverlay(detail: String) {
        statusTitleLabel.stringValue = "Silo Media Player"
        statusDetailLabel.stringValue = detail
        buttonRow.isHidden = true
        spinner.isHidden = false
        spinner.startAnimation(nil)
        overlayView.alphaValue = 1.0
        overlayView.isHidden = false
    }

    private func showErrorOverlay(message: String) {
        statusTitleLabel.stringValue = "Unable to Reach Silo Media Player"
        statusDetailLabel.stringValue = message
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        retryButton.isHidden = false
        changeServerButton.isHidden = false
        buttonRow.isHidden = false
        overlayView.alphaValue = 1.0
        overlayView.isHidden = false
    }

    private func hideOverlay() {
        guard !overlayView.isHidden else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            overlayView.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.overlayView.isHidden = true
            }
        })
    }

    // MARK: - Fullscreen Cursor Auto-Hide

    private func installActivityMonitor() {
        activityMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]
        ) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.scheduleCursorHideIfFullScreen()
            }
            return event
        }
    }

    private func scheduleCursorHideIfFullScreen() {
        cursorHideTimer?.invalidate()
        cursorHideTimer = nil

        guard let window,
              window.styleMask.contains(.fullScreen),
              window.attachedSheet == nil,
              NSApp.isActive else {
            return
        }

        cursorHideTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hideCursorIfFullScreen()
            }
        }
    }

    private func hideCursorIfFullScreen() {
        guard let window,
              window.styleMask.contains(.fullScreen),
              window.attachedSheet == nil,
              NSApp.isActive else {
            return
        }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    private func resetCursorVisibility() {
        cursorHideTimer?.invalidate()
        cursorHideTimer = nil
        NSCursor.setHiddenUntilMouseMoves(false)
    }

    // MARK: - NSWindowDelegate

    func windowDidEnterFullScreen(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: Self.fullScreenDefaultsKey)
        window?.makeFirstResponder(webView)
        scheduleCursorHideIfFullScreen()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: Self.fullScreenDefaultsKey)
        resetCursorVisibility()
        window?.makeFirstResponder(webView)
    }

    func windowWillClose(_ notification: Notification) {
        resetCursorVisibility()
        if let activityMonitor {
            NSEvent.removeMonitor(activityMonitor)
            self.activityMonitor = nil
        }
        mediaBridge.detach()
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if ["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.allow)
        } else {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasCompletedInitialLoad = true
        hideOverlay()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        // Ignore cancellation errors that naturally happen during SSO/2FA redirects
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        // WebKit frame load interrupted by policy change (e.g., external scheme or download)
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }

        if !hasCompletedInitialLoad || webView.url == nil || webView.url?.host == homeURL?.host {
            let targetText = homeURL?.absoluteString ?? "No server configured"
            showErrorOverlay(message: "\(error.localizedDescription)\n(\(targetText))")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showLoadingOverlay(detail: "Reconnecting to media server…")
        webView.reload()
    }

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        WebAuthChallengeHelper.handle(challenge: challenge, window: window, completionHandler: completionHandler)
    }

    // MARK: - WKUIDelegate (2FA Popups, Dialogs, File Picker)

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let hostWindow = window else { return nil }

        let popup = AuthPopupController(
            configuration: configuration,
            hostWindow: hostWindow,
            onDismiss: { [weak self] dismissed in
                self?.activePopups.removeAll { $0 === dismissed }
            }
        )
        activePopups.append(popup)
        popup.present()
        return popup.webView
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        WebDialogHelper.presentAlert(message: message, window: window, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        WebDialogHelper.presentConfirm(message: message, window: window, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        WebDialogHelper.presentPrompt(prompt: prompt, defaultText: defaultText, window: window, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
    ) {
        WebDialogHelper.presentOpenPanel(parameters: parameters, window: window, completionHandler: completionHandler)
    }
}
