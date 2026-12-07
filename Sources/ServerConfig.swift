import Cocoa

@MainActor
enum ServerConfig {
    static let exampleHost = "silo.example.com"
    private static let defaultsKey = "SiloServerURL"

    static var savedURL: URL? {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey) else { return nil }
        return normalizeURL(from: raw)
    }

    static func saveURL(_ url: URL) {
        UserDefaults.standard.set(url.absoluteString, forKey: defaultsKey)
    }

    static func normalizeURL(from rawInput: String) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }

        if components.path.isEmpty {
            components.path = "/"
        }
        return components.url
    }

    static func promptForServerAddress(
        window: NSWindow,
        currentURL: URL?,
        isInitialSetup: Bool,
        completion: @escaping @MainActor (URL?) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = isInitialSetup ? "Connect to Silo Server" : "Change Silo Server"
        alert.informativeText = "Enter your Silo server's IP address or hostname (for example, \(exampleHost) or 10.10.0.2:8090)."
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: isInitialSetup ? "Quit" : "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.placeholderString = exampleHost
        input.stringValue = currentURL?.absoluteString ?? ""
        alert.accessoryView = input

        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else {
                completion(nil)
                return
            }

            if let parsed = normalizeURL(from: input.stringValue) {
                saveURL(parsed)
                completion(parsed)
            } else {
                let errorAlert = NSAlert()
                errorAlert.alertStyle = .warning
                errorAlert.messageText = "Invalid Server Address"
                errorAlert.informativeText = "Please enter a valid IP address, hostname, or HTTP/HTTPS URL."
                errorAlert.addButton(withTitle: "OK")
                errorAlert.beginSheetModal(for: window) { _ in
                    promptForServerAddress(
                        window: window,
                        currentURL: currentURL,
                        isInitialSetup: isInitialSetup,
                        completion: completion
                    )
                }
            }
        }

        DispatchQueue.main.async {
            alert.window.makeFirstResponder(input)
            input.selectText(nil)
        }
    }
}
