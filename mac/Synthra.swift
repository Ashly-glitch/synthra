// Synthra for Mac: a native window around the Synthra website.
// If Info.plist has a SynthraURL (your website, once it's online), the app opens that.
// Otherwise it opens the copy of the website that's built into the app.
import Cocoa
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var home: URL!
    var siteOrigin: String?

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        if offerMoveToApplications() { return }        // the copy in Applications takes over

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // keeps you logged in between launches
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
        window.contentView = web
        window.delegate = self
        window.setFrameAutosaveName("SynthraMain")
        if !window.setFrameUsingName("SynthraMain") { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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

    // Links to other websites open in your normal browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let inside = url.isFileURL || url.scheme == "about" || (siteOrigin != nil && url.host == siteOrigin)
        // Pages from Synthra itself (and embedded frames) load in the app.
        if inside || action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
        } else {
            if url.scheme == "https" || url.scheme == "http" || url.scheme == "mailto" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }
    // target="_blank" links also go to the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { NSWorkspace.shared.open(url) }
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

    @objc func reloadHome(_ sender: Any?) { if web != nil { loadHome() } }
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
        add("File", [item("New Chat", #selector(newChat(_:)), "n"), item("Close Window", #selector(NSWindow.performClose(_:)), "w")])
        add("Edit", [
            item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        add("View", [item("Reload", #selector(reloadHome(_:)), "r"), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        add("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:)), "")])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
