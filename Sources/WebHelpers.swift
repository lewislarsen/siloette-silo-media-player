import Cocoa
import WebKit

@MainActor
enum WebDialogHelper {
    static func presentAlert(
        message: String,
        window: NSWindow?,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Silo Media Player"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window) { _ in completionHandler() }
        } else {
            alert.runModal()
            completionHandler()
        }
    }

    static func presentConfirm(
        message: String,
        window: NSWindow?,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Silo Media Player"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        if let window {
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn)
            }
        } else {
            let response = alert.runModal()
            completionHandler(response == .alertFirstButtonReturn)
        }
    }

    static func presentPrompt(
        prompt: String,
        defaultText: String?,
        window: NSWindow?,
        completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Silo Media Player"
        alert.informativeText = prompt
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        input.stringValue = defaultText ?? ""
        alert.accessoryView = input

        if let window {
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn ? input.stringValue : nil)
            }
        } else {
            let response = alert.runModal()
            completionHandler(response == .alertFirstButtonReturn ? input.stringValue : nil)
        }
    }

    static func presentOpenPanel(
        parameters: WKOpenPanelParameters,
        window: NSWindow?,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true

        if let window {
            panel.beginSheetModal(for: window) { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        } else {
            let response = panel.runModal()
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }
}

@MainActor
enum WebAuthChallengeHelper {
    private static var trustedLocalHosts: Set<String> = []

    static func handle(
        challenge: URLAuthenticationChallenge,
        window: NSWindow?,
        completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let method = challenge.protectionSpace.authenticationMethod

        if method == NSURLAuthenticationMethodHTTPBasic || method == NSURLAuthenticationMethodHTTPDigest {
            presentCredentialPrompt(challenge: challenge, window: window, completionHandler: completionHandler)
            return
        }

        if method == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            let host = challenge.protectionSpace.host
            if trustedLocalHosts.contains(host) {
                completionHandler(.useCredential, URLCredential(trust: trust))
                return
            }

            var error: CFError?
            if SecTrustEvaluateWithError(trust, &error) {
                completionHandler(.performDefaultHandling, nil)
                return
            }

            if isPrivateOrLocalHost(host) {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Unverified Local Certificate"
                alert.informativeText = "The local service \"\(host)\" presented an unverified TLS certificate. Trust it for this session?"
                alert.addButton(withTitle: "Trust & Continue")
                alert.addButton(withTitle: "Cancel")

                let respond: (NSApplication.ModalResponse) -> Void = { response in
                    if response == .alertFirstButtonReturn {
                        trustedLocalHosts.insert(host)
                        completionHandler(.useCredential, URLCredential(trust: trust))
                    } else {
                        completionHandler(.cancelAuthenticationChallenge, nil)
                    }
                }

                if let window {
                    alert.beginSheetModal(for: window, completionHandler: respond)
                } else {
                    respond(alert.runModal())
                }
                return
            }
        }

        completionHandler(.performDefaultHandling, nil)
    }

    private static func presentCredentialPrompt(
        challenge: URLAuthenticationChallenge,
        window: NSWindow?,
        completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Sign In Required"
        alert.informativeText = "Enter credentials for \(challenge.protectionSpace.host)."
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 280, height: 58))
        stack.orientation = .vertical
        stack.spacing = 8

        let userField = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        userField.placeholderString = "Username"

        let passField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        passField.placeholderString = "Password"

        stack.addArrangedSubview(userField)
        stack.addArrangedSubview(passField)
        alert.accessoryView = stack

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertFirstButtonReturn {
                let credential = URLCredential(
                    user: userField.stringValue,
                    password: passField.stringValue,
                    persistence: .forSession
                )
                completionHandler(.useCredential, credential)
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }

        if let window {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    private static func isPrivateOrLocalHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower == "127.0.0.1" || lower.hasSuffix(".local") {
            return true
        }
        let parts = lower.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        return false
    }
}
