import Cocoa
import WebKit

@MainActor
final class KioskWebView: WKWebView {
    static func makeConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.applicationNameForUserAgent = "Version/18.3 Safari/605.1.15"

        let prefs = config.preferences
        prefs.isElementFullscreenEnabled = true
        prefs.javaScriptCanOpenWindowsAutomatically = true
        prefs.setValue(false, forKey: "developerExtrasEnabled")

        let controller = config.userContentController
        controller.addUserScript(makeKioskUserScript())

        return config
    }

    private static func makeKioskUserScript() -> WKUserScript {
        let js = """
        (function() {
            'use strict';

            // Disable browser context menu everywhere (including iframes such as 2FA widgets)
            window.addEventListener('contextmenu', function(e) {
                e.preventDefault();
                e.stopPropagation();
                return false;
            }, true);

            // Prevent dragging links or images out like a browser
            window.addEventListener('dragstart', function(e) {
                var target = e.target;
                if (target && (target.tagName === 'IMG' || target.tagName === 'A')) {
                    e.preventDefault();
                    return false;
                }
            }, true);

            // Disable browser print dialog
            window.print = function() {};

            // Disable WebAuthn / Passkeys cleanly so login & 2FA fall back to standard methods
            if (typeof window.PublicKeyCredential !== 'undefined') {
                try {
                    window.PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable = function() {
                        return Promise.resolve(false);
                    };
                    window.PublicKeyCredential.isConditionalMediationAvailable = function() {
                        return Promise.resolve(false);
                    };
                } catch (e) {}
                try {
                    Object.defineProperty(window, 'PublicKeyCredential', {
                        value: undefined,
                        configurable: true
                    });
                } catch (e) {}
            }
            if (navigator.credentials) {
                try {
                    Object.defineProperty(navigator, 'credentials', {
                        value: undefined,
                        configurable: true
                    });
                } catch (e) {
                    try {
                        navigator.credentials.get = function() {
                            return Promise.reject(new DOMException('Passkeys are disabled', 'NotSupportedError'));
                        };
                        navigator.credentials.create = function() {
                            return Promise.reject(new DOMException('Passkeys are disabled', 'NotSupportedError'));
                        };
                    } catch (e2) {}
                }
            }

            // Block browser-specific keyboard shortcuts while keeping typing, copy/paste, and media controls intact
            window.addEventListener('keydown', function(e) {
                var key = (e.key || '').toLowerCase();
                var meta = e.metaKey || e.ctrlKey;

                if (e.key === 'F12') {
                    e.preventDefault();
                    e.stopPropagation();
                    return false;
                }

                if (meta && e.altKey && (key === 'i' || key === 'j' || key === 'c' || key === 'u')) {
                    e.preventDefault();
                    e.stopPropagation();
                    return false;
                }

                if (meta && e.shiftKey && (key === 'i' || key === 'j' || key === 'c' || key === 'n')) {
                    e.preventDefault();
                    e.stopPropagation();
                    return false;
                }

                if (meta && !e.altKey && !e.shiftKey && (key === 'l' || key === 't' || key === 'n' || key === 'u' || key === 's' || key === 'p' || key === 'd' || key === 'y')) {
                    e.preventDefault();
                    e.stopPropagation();
                    return false;
                }
            }, true);

            // Apply app-like non-selectable UI chrome without interfering with 2FA / login inputs
            var applyAppStyle = function() {
                if (document.getElementById('silo-kiosk-style')) return;
                var style = document.createElement('style');
                style.id = 'silo-kiosk-style';
                style.textContent = [
                    'html, body { -webkit-touch-callout: none; -webkit-user-select: none; user-select: none; }',
                    'img, a { -webkit-user-drag: none; }',
                    'input, textarea, select, [contenteditable="true"], [contenteditable=""] { -webkit-user-select: text !important; user-select: text !important; }'
                ].join('\\n');
                (document.head || document.documentElement).appendChild(style);
            };

            // If the web app defines custom ::-webkit-scrollbar styles, hide them until scrolling
            var setupCustomScrollbarAutoHide = function() {
                var hasCustomScrollbar = false;
                for (var i = 0; i < document.styleSheets.length && !hasCustomScrollbar; i++) {
                    try {
                        var rules = document.styleSheets[i].cssRules;
                        if (!rules) continue;
                        for (var j = 0; j < rules.length; j++) {
                            var text = rules[j].selectorText || '';
                            if (text.indexOf('::-webkit-scrollbar') !== -1) {
                                hasCustomScrollbar = true;
                                break;
                            }
                        }
                    } catch (err) {}
                }

                if (!hasCustomScrollbar || document.getElementById('silo-scrollbar-style')) return;

                var sbStyle = document.createElement('style');
                sbStyle.id = 'silo-scrollbar-style';
                sbStyle.textContent = [
                    '::-webkit-scrollbar, ::-webkit-scrollbar-track, ::-webkit-scrollbar-corner { background: transparent !important; }',
                    'html:not(.silo-scrolling) ::-webkit-scrollbar-thumb, html:not(.silo-scrolling)::-webkit-scrollbar-thumb { background: transparent !important; border-color: transparent !important; }'
                ].join('\\n');
                (document.head || document.documentElement).appendChild(sbStyle);

                var scrollTimer = null;
                var markScrolling = function() {
                    document.documentElement.classList.add('silo-scrolling');
                    if (scrollTimer) clearTimeout(scrollTimer);
                    scrollTimer = setTimeout(function() {
                        document.documentElement.classList.remove('silo-scrolling');
                    }, 900);
                };
                window.addEventListener('scroll', markScrolling, { capture: true, passive: true });
                window.addEventListener('wheel', markScrolling, { capture: true, passive: true });
            };

            if (document.documentElement) {
                applyAppStyle();
            } else {
                document.addEventListener('DOMContentLoaded', applyAppStyle, { once: true });
            }

            if (document.readyState === 'complete') {
                setupCustomScrollbarAutoHide();
            } else {
                window.addEventListener('load', setupCustomScrollbarAutoHide, { once: true });
            }

            // Bridge HTML5 media state & macOS media keys with MediaPlaybackBridge
            if (window === window.top) {
                var lastMediaElement = null;
                var lastTimeReport = 0;

                var pickMediaElement = function() {
                    var media = Array.prototype.slice.call(document.querySelectorAll('video, audio'));
                    if (media.length === 0) return null;
                    for (var i = 0; i < media.length; i++) {
                        if (!media[i].paused && !media[i].ended) {
                            lastMediaElement = media[i];
                            return media[i];
                        }
                    }
                    if (lastMediaElement && document.contains(lastMediaElement)) {
                        return lastMediaElement;
                    }
                    for (var j = 0; j < media.length; j++) {
                        if (media[j].tagName === 'VIDEO' && media[j].readyState > 0) return media[j];
                    }
                    return media[0];
                };

                var postMediaState = function(el) {
                    var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.siloMedia;
                    if (!handler) return;
                    var target = el || pickMediaElement();
                    var title = (navigator.mediaSession && navigator.mediaSession.metadata && navigator.mediaSession.metadata.title) || document.title || 'Silo Media Player';
                    if (!target) {
                        handler.postMessage({ playing: false, title: title, duration: 0, currentTime: 0, playbackRate: 1 });
                        return;
                    }
                    var playing = !target.paused && !target.ended;
                    handler.postMessage({
                        playing: playing,
                        title: title,
                        duration: Number.isFinite(target.duration) ? target.duration : 0,
                        currentTime: Number.isFinite(target.currentTime) ? target.currentTime : 0,
                        playbackRate: Number.isFinite(target.playbackRate) ? target.playbackRate : 1
                    });
                };

                ['play', 'playing', 'pause', 'ended', 'seeked', 'ratechange', 'emptied'].forEach(function(evt) {
                    document.addEventListener(evt, function(e) {
                        if (e.target && (e.target.tagName === 'VIDEO' || e.target.tagName === 'AUDIO')) {
                            lastMediaElement = e.target;
                            postMediaState(e.target);
                        }
                    }, true);
                });

                document.addEventListener('timeupdate', function(e) {
                    if (e.target && (e.target.tagName === 'VIDEO' || e.target.tagName === 'AUDIO')) {
                        var now = Date.now();
                        if (now - lastTimeReport >= 4000) {
                            lastTimeReport = now;
                            postMediaState(e.target);
                        }
                    }
                }, true);

                window.__siloMediaCommand = function(cmd) {
                    var el = pickMediaElement();
                    if (cmd === 'play' && el) {
                        el.play().catch(function() {});
                    } else if (cmd === 'pause' && el) {
                        el.pause();
                    } else if (cmd === 'toggle' && el) {
                        if (el.paused || el.ended) el.play().catch(function() {});
                        else el.pause();
                    } else if (cmd === 'next') {
                        var nextBtn = document.querySelector('[aria-label*="next" i], [title*="next" i], [data-testid*="next" i], .btnNext');
                        if (nextBtn) nextBtn.click();
                        else if (el && Number.isFinite(el.currentTime)) el.currentTime = Math.min(el.duration || el.currentTime + 30, el.currentTime + 30);
                    } else if (cmd === 'previous') {
                        var prevBtn = document.querySelector('[aria-label*="prev" i], [title*="prev" i], [data-testid*="prev" i], .btnPrevious');
                        if (prevBtn) prevBtn.click();
                        else if (el && Number.isFinite(el.currentTime)) el.currentTime = Math.max(0, el.currentTime - 15);
                    }
                };

                window.__siloMediaSeekOffset = function(delta) {
                    var el = pickMediaElement();
                    if (!el || !Number.isFinite(el.currentTime)) return;
                    var maxTime = Number.isFinite(el.duration) ? el.duration : el.currentTime + Math.max(0, delta);
                    el.currentTime = Math.max(0, Math.min(maxTime, el.currentTime + delta));
                    postMediaState(el);
                };

                window.__siloMediaSeekTo = function(time) {
                    var el = pickMediaElement();
                    if (!el || !Number.isFinite(time)) return;
                    el.currentTime = Math.max(0, time);
                    postMediaState(el);
                };
            }
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    override init(frame: NSRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        configureKioskProperties()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureKioskProperties()
    }

    private func configureKioskProperties() {
        allowsBackForwardNavigationGestures = false
        allowsLinkPreview = false
        allowsMagnification = false
        setValue(false, forKey: "drawsBackground")
    }

    // MARK: - Suppress Right-Click & Context Menus

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.removeAllItems()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        return nil
    }

    override func rightMouseDown(with event: NSEvent) {
        // Swallow right-click so no context menu or browser behavior triggers
    }

    override func rightMouseUp(with event: NSEvent) {
        // Swallow right-click release
    }

    override func otherMouseDown(with event: NSEvent) {
        // Swallow middle-click ("open link in new tab")
    }

    override func otherMouseUp(with event: NSEvent) {
        // Swallow middle-click release
    }

    // MARK: - Suppress Browser Shortcuts

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Block F12 DevTools
        if event.keyCode == 111 {
            return true
        }

        // Block Cmd+Option+I/J/C/U (Inspector / Console / Source)
        if flags.contains(.command) && flags.contains(.option) && ["i", "j", "c", "u"].contains(chars) {
            return true
        }

        // Block Cmd+Shift+I/J/C/N (Inspector / Private Window)
        if flags.contains(.command) && flags.contains(.shift) && ["i", "j", "c", "n"].contains(chars) {
            return true
        }

        // Support standard editing shortcuts in 2FA/login inputs without an Edit menu in the menu bar
        if let responderView = window?.firstResponder as? NSView, responderView.isDescendant(of: self) {
            if flags == .command {
                switch chars {
                case "v":
                    return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
                case "c":
                    return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
                case "x":
                    return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
                case "a":
                    return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
                case "z":
                    return NSApp.sendAction(Selector(("undo:")), to: nil, from: self)
                default:
                    break
                }
            } else if flags == [.command, .shift] && chars == "z" {
                return NSApp.sendAction(Selector(("redo:")), to: nil, from: self)
            }
        }

        // Block Cmd+L/T/N/U/S/P/D/Y/[/] and Cmd+Left/Right (browser navigation & chrome shortcuts)
        if flags == .command {
            if ["l", "t", "n", "u", "s", "p", "d", "y", "[", "]"].contains(chars) {
                return true
            }
            // Left arrow (123) / Right arrow (124) browser back/forward
            if event.keyCode == 123 || event.keyCode == 124 {
                return true
            }
        }

        return super.performKeyEquivalent(with: event)
    }
}
