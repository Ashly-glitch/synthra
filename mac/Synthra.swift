// Synthra for Mac: a native window around the Synthra website.
// If Info.plist has a SynthraURL (your website, once it's online), the app opens that.
// Otherwise it opens the copy of the website that's built into the app.
import Cocoa
import WebKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate, NSSplitViewDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var home: URL!
    var siteOrigin: String?
    let split = NSSplitView()
    var browser: BrowserPane!

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        if offerMoveToApplications() { return }        // the copy in Applications takes over

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // keeps you logged in between launches
        config.userContentController.add(self, name: "synthraBrowser")   // the chat's Browser button
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.evaluateJavaScript("navigator.userAgent") { [weak self] ua, _ in
            guard let self else { return }
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            self.web.customUserAgent = "\(ua as? String ?? "Mozilla/5.0") SynthraDesktop/\(version)"
            self.loadHome()
        }
        web.setValue(false, forKey: "drawsBackground")  // no white flash while loading

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false            // closing the window keeps it, so it can be reopened
        window.title = "Synthra"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.016, green: 0.016, blue: 0.04, alpha: 1)
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 420, height: 520)
        browser = BrowserPane(frame: .zero)
        browser.onClose = { [weak self] in self?.showBrowser(false) }
        browser.onAsk = { [weak self] in self?.ask(about: $0) }
        split.isVertical = true; split.dividerStyle = .thin; split.delegate = self
        split.frame = NSRect(x: 0, y: 0, width: 1180, height: 800)
        split.addArrangedSubview(web)
        window.contentView = split
        window.delegate = self
        window.setFrameAutosaveName("SynthraMain")
        if !window.setFrameUsingName("SynthraMain") { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Browser beside the chat
    var browserOpen: Bool { browser?.superview != nil }
    func showBrowser(_ on: Bool) {
        guard browser != nil, on != browserOpen else { return }
        if on {
            let room = window.screen?.visibleFrame.width ?? 1400
            if window.frame.width < 1000 && !window.styleMask.contains(.fullScreen) {   // make space for both
                var f = window.frame; f.size.width = min(1180, room)
                if let s = window.screen?.visibleFrame { f.origin.x = max(s.minX, min(f.origin.x, s.maxX - f.width)) }
                window.setFrame(f, display: true)
            }
            split.addArrangedSubview(browser)
            split.setPosition(split.bounds.width * 0.42, ofDividerAt: 0)
            window.minSize = NSSize(width: 760, height: 520)
            if browser.tabs.isEmpty { browser.newTab() }
        } else {
            browser.removeFromSuperview()
            window.minSize = NSSize(width: 420, height: 520)
            window.makeFirstResponder(web)
        }
        split.adjustSubviews()
    }
    func openInBrowser(_ url: URL) { showBrowser(true); browser.openLink(url) }
    func splitView(_ s: NSSplitView, constrainMinCoordinate c: CGFloat, ofSubviewAt i: Int) -> CGFloat { 340 }
    func splitView(_ s: NSSplitView, constrainMaxCoordinate c: CGFloat, ofSubviewAt i: Int) -> CGFloat { s.bounds.width - 380 }

    // Only Synthra's own page may use the Browser button, not code previews or other frames.
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.name == "synthraBrowser", m.frameInfo.isMainFrame, isHome(m.frameInfo.request.url), m.body as? String == "toggle" else { return }
        showBrowser(!browserOpen)
    }
    func isHome(_ url: URL?) -> Bool {
        guard let url else { return false }
        if let siteOrigin { return url.scheme == "https" && url.host == siteOrigin }
        return url.isFileURL
    }
    func ask(about p: SharedPage) {
        guard isHome(web.url) else { return }
        web.callAsyncJavaScript("return window.synthraAttachPage ? window.synthraAttachPage({title, url, text}) : 'old'",
                                arguments: ["title": p.title, "url": p.url, "text": p.text], in: nil, in: .page) { [weak self] r in
            guard let self else { return }
            switch (try? r.get()) as? String {
            case "ok": self.window.makeFirstResponder(self.web)
            case "login": self.browser.alert("Log in to Synthra first", "Then press Ask Synthra again.")
            case "limit": self.browser.alert("You've reached a Synthra limit", "Start a new chat if you have one left, or try again tomorrow.")
            default: self.browser.alert("Synthra isn't ready yet", "Press ⌘R in the chat, then try again.")
            }
        }
    }
    @objc func toggleBrowser(_ s: Any?) { showBrowser(!browserOpen) }
    @objc func newBrowserTab(_ s: Any?) { if browserOpen { browser.newTab() } else { showBrowser(true); browser?.focusAddress() } }
    @objc func openLocation(_ s: Any?) { showBrowser(true); browser?.focusAddress() }
    @objc func askPage(_ s: Any?) { if browserOpen { browser.askAboutPage(s) } }
    // True when you're working in the browser side, so ⌘W and ⌘R act on it.
    var inBrowser: Bool {
        guard browserOpen, window.isKeyWindow, let v = window.firstResponder as? NSView else { return false }
        return v.isDescendant(of: browser)
    }
    @objc func closeTabOrWindow(_ s: Any?) {
        if inBrowser { browser.closeTab(browser.current) } else { NSApp.keyWindow?.performClose(s) }
    }

    // Opened from the installer window or Downloads? Offer to install into Applications in one click.
    var applicationsFolder = URL(fileURLWithPath: "/Applications", isDirectory: true)
    func offerMoveToApplications() -> Bool {
        let fm = FileManager.default
        let me = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let mine = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let parent = me.deletingLastPathComponent().path
        if parent == applicationsFolder.path || parent == mine.path || parent.hasPrefix(applicationsFolder.path + "/") { return false }

        // People without admin rights can't write to /Applications; use the one in their home folder.
        let folder = fm.isWritableFile(atPath: applicationsFolder.path) ? applicationsFolder : mine
        let target = folder.appendingPathComponent("Synthra.app")
        let replacing = fm.fileExists(atPath: target.path)

        let ask = NSAlert()
        ask.messageText = replacing ? "Replace the Synthra in your Applications folder?" : "Put Synthra in your Applications folder?"
        ask.informativeText = replacing ? "The copy that's there now goes to the Trash." : "Then you can open it any time, like your other apps."
        ask.addButton(withTitle: replacing ? "Replace" : "Move to Applications")
        ask.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        guard ask.runModal() == .alertFirstButtonReturn else { return false }

        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            // Copy fully first, so a failed copy never removes the Synthra you already have.
            let fresh = folder.appendingPathComponent(".Synthra-\(UUID().uuidString).app")
            do {
                try fm.copyItem(at: me, to: fresh)
                if replacing { try fm.trashItem(at: target, resultingItemURL: nil) }
                try fm.moveItem(at: fresh, to: target)
            } catch { try? fm.removeItem(at: fresh); throw error }
        } catch {
            let oops = NSAlert()
            oops.messageText = "Synthra couldn't be moved"
            oops.informativeText = "You can drag it into Applications yourself. (\(error.localizedDescription))"
            oops.runModal()
            return false
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: target, configuration: cfg) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return true
    }

    func loadHome() {
        if let s = Bundle.main.object(forInfoDictionaryKey: "SynthraURL") as? String,
           s.hasPrefix("https://"), let url = URL(string: s) {
            home = url
            siteOrigin = url.host
            web.load(URLRequest(url: url))
        } else {
            let site = Bundle.main.resourceURL!.appendingPathComponent("site")
            home = site.appendingPathComponent("index.html")   // the page opens the chat by itself inside the app
            web.loadFileURL(home, allowingReadAccessTo: site)
        }
    }

    // Links to other websites open in Synthra's browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let inside = url.isFileURL || url.scheme == "about" || (siteOrigin != nil && url.host == siteOrigin)
        // Pages from Synthra itself (and embedded frames) load in the app.
        if inside || action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
        } else {
            route(url)
            decisionHandler(.cancel)
        }
    }
    func route(_ url: URL) {
        if url.scheme == "https" || url.scheme == "http" { openInBrowser(url) }
        else if url.scheme == "mailto" { NSWorkspace.shared.open(url) }
    }
    // target="_blank" links also go to the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { route(url) }
        return nil
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = message; a.runModal(); completionHandler()
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }
    // The chat's "Add photos" button.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        guard frame.isMainFrame, isHome(frame.request.url) else { return completionHandler(nil) }   // only Synthra's own page
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.canChooseDirectories = false
        p.allowedContentTypes = [.image]
        p.prompt = "Add"; p.message = "Choose photos to show Synthra"
        p.beginSheetModal(for: window) { completionHandler($0 == .OK ? p.urls : nil) }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { showOffline(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { showOffline(error) }
    func showOffline(_ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        let html = """
        <body style="background:#04040a;color:#e9e6ff;font:16px -apple-system;display:grid;place-items:center;height:100vh;margin:0;text-align:center">
        <div><h2 style="font-weight:600">Synthra can't connect</h2><p style="color:#9a96b8">Check your internet connection, then press ⌘R to try again.</p></div></body>
        """
        web.loadHTMLString(html, baseURL: nil)
    }

    @objc func reloadHome(_ sender: Any?) { if inBrowser { browser.reloadPage(sender) } else if web != nil { loadHome() } }
    @objc func newChat(_ sender: Any?) { web?.evaluateJavaScript("document.getElementById('new-chat') && document.getElementById('new-chat').click()") }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(); let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }; top.submenu = m; main.addItem(top)
        }
        func item(_ t: String, _ a: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
        }
        add("Synthra", [
            item("About Synthra", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("Hide Synthra", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            item("Quit Synthra", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("File", [item("New Chat", #selector(newChat(_:)), "n"), item("New Browser Tab", #selector(newBrowserTab(_:)), "t"), item("Close", #selector(closeTabOrWindow(_:)), "w")])
        add("Edit", [
            item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        add("View", [item("Reload", #selector(reloadHome(_:)), "r"), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        add("Browser", [
            item("Show or Hide Browser", #selector(toggleBrowser(_:)), "b", [.command, .shift]),
            item("Go to Address…", #selector(openLocation(_:)), "l"),
            item("Ask Synthra About This Page", #selector(askPage(_:)), "a", [.command, .shift]),
        ])
        add("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:)), "")])
        NSApp.mainMenu = main
    }
}

@main
struct Main {
    static let delegate = AppDelegate()
    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
