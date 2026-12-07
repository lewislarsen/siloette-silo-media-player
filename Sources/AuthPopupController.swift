import Cocoa
import WebKit

@MainActor
final class AuthPopupController: NSObject, WKNavigationDelegate, WKUIDelegate {
    let webView: KioskWebView
    private let sheetWindow: NSWindow
    private weak var hostWindow: NSWindow?
    private let titleLabel: NSTextField
    private let progressIndicator: NSProgressIndicator
    private var titleObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?
    private var onDismiss: ((AuthPopupController) -> Void)?

    init(
        configuration: WKWebViewConfiguration,
        hostWindow: NSWindow,
        onDismiss: @escaping (AuthPopupController) -> Void
    ) {
        self.hostWindow = hostWindow
        self.onDismiss = onDismiss

        let contentRect = NSRect(x: 0, y: 0, width: 520, height: 680)
        self.sheetWindow = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.sheetWindow.titleVisibility = .hidden
        self.sheetWindow.titlebarAppearsTransparent = true
        self.sheetWindow.isMovable = false
        self.sheetWindow.backgroundColor = NSColor(red: 0.07, green: 0.07, blue: 0.085, alpha: 1.0)

        self.webView = KioskWebView(frame: .zero, configuration: configuration)
        self.titleLabel = NSTextField(labelWithString: "Authentication")
        self.progressIndicator = NSProgressIndicator()

        super.init()

        self.webView.navigationDelegate = self
        self.webView.uiDelegate = self
        setupUI()
        setupObservers()
    }

    private func setupUI() {
        guard let container = sheetWindow.contentView else { return }

        let headerView = NSView()
        headerView.translatesAutoresizingMaskIntoConstraints = false
        headerView.wantsLayer = true
        headerView.layer?.backgroundColor = NSColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1.0).cgColor

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.92)
        titleLabel.lineBreakMode = .byTruncatingTail

        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isDisplayedWhenStopped = false

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelTapped))
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small

        webView.translatesAutoresizingMaskIntoConstraints = false

        headerView.addSubview(titleLabel)
        headerView.addSubview(progressIndicator)
        headerView.addSubview(cancelButton)

        container.addSubview(headerView)
        container.addSubview(divider)
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: container.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 44),

            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: progressIndicator.leadingAnchor, constant: -8),

            progressIndicator.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            progressIndicator.trailingAnchor.constraint(equalTo: cancelButton.leadingAnchor, constant: -10),

            cancelButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            cancelButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -12),

            divider.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),

            webView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    private func setupObservers() {
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
            Task { @MainActor in
                guard let self else { return }
                let pageTitle = webView.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self.titleLabel.stringValue = pageTitle.isEmpty ? "Authentication" : pageTitle
            }
        }

        loadingObservation = webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
            Task { @MainActor in
                guard let self else { return }
                if webView.isLoading {
                    self.progressIndicator.startAnimation(nil)
                } else {
                    self.progressIndicator.stopAnimation(nil)
                }
            }
        }
    }

    func present() {
        guard let hostWindow else { return }
        hostWindow.beginSheet(sheetWindow) { [weak self] _ in
            self?.cleanup()
        }
    }

    @objc private func cancelTapped() {
        dismiss()
    }

    func dismiss() {
        if let hostWindow, sheetWindow.sheetParent == hostWindow {
            hostWindow.endSheet(sheetWindow)
        } else {
            sheetWindow.close()
            cleanup()
        }
    }

    private func cleanup() {
        titleObservation?.invalidate()
        titleObservation = nil
        loadingObservation?.invalidate()
        loadingObservation = nil
        webView.stopLoading()
        let callback = onDismiss
        onDismiss = nil
        callback?(self)
    }

    // MARK: - WKUIDelegate

    func webViewDidClose(_ webView: WKWebView) {
        dismiss()
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        WebDialogHelper.presentAlert(message: message, window: sheetWindow, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        WebDialogHelper.presentConfirm(message: message, window: sheetWindow, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        WebDialogHelper.presentPrompt(prompt: prompt, defaultText: defaultText, window: sheetWindow, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
    ) {
        WebDialogHelper.presentOpenPanel(parameters: parameters, window: sheetWindow, completionHandler: completionHandler)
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

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        WebAuthChallengeHelper.handle(challenge: challenge, window: sheetWindow, completionHandler: completionHandler)
    }
}
