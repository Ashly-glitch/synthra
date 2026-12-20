// Synthra's built-in browser: tabs, an address bar, and "Ask Synthra" about the page you're on.
// Websites opened here are kept apart from the Synthra chat: they can't reach it, and Synthra
// only sees a page when you press "Ask Synthra".
import Cocoa
import WebKit

struct SharedPage { let title: String, url: String, text: String }

final class BrowserPane: NSView, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, NSTextFieldDelegate {
    final class Tab {
        let web: WKWebView
        var watchers: [NSKeyValueObservation] = []
        init(web: WKWebView) { self.web = web }
        var title: String {
            if let t = web.title, !t.isEmpty { return t }
            return web.url?.host ?? "New Tab"
        }
    }

    var onAsk: ((SharedPage) -> Void)?
    var onClose: (() -> Void)?
    private(set) var tabs: [Tab] = []
    private(set) var current = 0
    var tab: Tab? { tabs.indices.contains(current) ? tabs[current] : nil }

    private let tabBar = NSStackView(), tools = NSStackView(), page = NSView()
    private let message = NSTextField(wrappingLabelWithString: "")
    let address = NSTextField()
    private let progress = NSProgressIndicator()
    private var back: NSButton!, forward: NSButton!, reload: NSButton!, ask: NSButton!

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(red: 0.035, green: 0.035, blue: 0.075, alpha: 1).cgColor
        back = button("chevron.left", "Back", #selector(goBack(_:)))
        forward = button("chevron.right", "Forward", #selector(goForward(_:)))
        reload = button("arrow.clockwise", "Reload", #selector(reloadPage(_:)))
        ask = NSButton(title: "Ask Synthra", target: self, action: #selector(askAboutPage(_:)))
        ask.bezelStyle = .rounded
        ask.toolTip = "Share this page with Synthra and ask about it"
        address.placeholderString = "Search or enter a website"
        address.delegate = self
        address.target = self; address.action = #selector(addressEntered(_:))
        address.bezelStyle = .roundedBezel
        address.cell?.isScrollable = true; address.cell?.wraps = false
        address.cell?.sendsActionOnEndEditing = false
        address.setAccessibilityLabel("Address")
        address.setContentHuggingPriority(.defaultLow, for: .horizontal)
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        [back, forward, reload].forEach { tools.addArrangedSubview($0) }
        tools.addArrangedSubview(address); tools.addArrangedSubview(ask)
        tools.addArrangedSubview(button("xmark", "Close browser", #selector(closePane(_:))))
        tools.spacing = 6
        tabBar.spacing = 4; tabBar.distribution = .fillProportionally
        progress.isIndeterminate = false; progress.minValue = 0; progress.maxValue = 1
        progress.style = .bar; progress.controlSize = .small; progress.isHidden = true
        message.alignment = .center; message.textColor = .secondaryLabelColor
        for v in [tabBar, tools, page, progress, message] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v)
        }
        let safe = safeAreaLayoutGuide     // stays clear of the window's title bar
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            tabBar.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            tabBar.heightAnchor.constraint(equalToConstant: 28),
            tools.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: 4),
            tools.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            tools.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            tools.heightAnchor.constraint(equalToConstant: 32),
            progress.topAnchor.constraint(equalTo: tools.bottomAnchor),
            progress.leadingAnchor.constraint(equalTo: leadingAnchor), progress.trailingAnchor.constraint(equalTo: trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 6),
            page.topAnchor.constraint(equalTo: progress.bottomAnchor),
            page.leadingAnchor.constraint(equalTo: leadingAnchor), page.trailingAnchor.constraint(equalTo: trailingAnchor),
            page.bottomAnchor.constraint(equalTo: bottomAnchor),
            message.centerYAnchor.constraint(equalTo: page.centerYAnchor),
            message.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30), message.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -30),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func button(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage(), target: self, action: action)
        b.isBordered = false; b.toolTip = label; b.setAccessibilityLabel(label)
        b.widthAnchor.constraint(equalToConstant: 26).isActive = true
        b.setContentHuggingPriority(.required, for: .horizontal)
        return b
    }

    // MARK: Tabs
    @discardableResult
    func newTab(_ url: URL? = nil, configuration: WKWebViewConfiguration? = nil) -> WKWebView {
        let config = configuration ?? {
            let c = WKWebViewConfiguration()
            c.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"   // so websites treat it as a normal Mac browser
            return c
        }()
        let web = WKWebView(frame: page.bounds, configuration: config)
        web.navigationDelegate = self; web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true; web.allowsMagnification = true
        web.autoresizingMask = [.width, .height]
        let t = Tab(web: web)
        let changed: () -> Void = { [weak self] in DispatchQueue.main.async { self?.refresh() } }
        t.watchers = [
            web.observe(\.title) { _, _ in changed() }, web.observe(\.url) { _, _ in changed() },
            web.observe(\.estimatedProgress) { _, _ in changed() }, web.observe(\.isLoading) { _, _ in changed() },
            web.observe(\.canGoBack) { _, _ in changed() }, web.observe(\.canGoForward) { _, _ in changed() },
        ]
        tabs.append(t)
        select(tabs.count - 1)
        if let url { web.load(URLRequest(url: url)) } else if configuration == nil { focusAddress() }
        return web
    }
    // A link from the chat: reuse an empty tab, otherwise open a new one.
    func openLink(_ url: URL) {
        if let web = tab?.web, web.url == nil, !web.isLoading { say(nil); web.load(URLRequest(url: url)) } else { newTab(url) }
    }
    func select(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        current = i
        page.subviews.forEach { $0.removeFromSuperview() }
        tabs[i].web.frame = page.bounds
        page.addSubview(tabs[i].web)
        say(nil)
        address.abortEditing()
        refresh()
    }
    func closeTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        let t = tabs.remove(at: i)
        t.watchers.removeAll(); t.web.stopLoading(); t.web.loadHTMLString("", baseURL: nil)   // stops sound and video
        t.web.removeFromSuperview()
        if tabs.isEmpty { onClose?(); refresh() } else { select(i < current ? current - 1 : min(current, tabs.count - 1)) }
    }
    @objc private func tabClicked(_ b: NSButton) { select(b.tag) }
    @objc private func tabClosed(_ b: NSButton) { closeTab(b.tag) }
    @objc private func plus(_ sender: Any?) { newTab() }

    private func refresh() {
        tabBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, t) in tabs.enumerated() {
            let b = NSButton(title: t.title, target: self, action: #selector(tabClicked(_:)))
            b.tag = i; b.isBordered = false; b.lineBreakMode = .byTruncatingTail; b.toolTip = t.title
            b.contentTintColor = i == current ? .white : .secondaryLabelColor
            b.font = .systemFont(ofSize: 12, weight: i == current ? .medium : .regular)
            b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let x = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close tab") ?? NSImage(), target: self, action: #selector(tabClosed(_:)))
            x.tag = i; x.isBordered = false; x.imageScaling = .scaleProportionallyDown; x.setAccessibilityLabel("Close \(t.title)")
            x.widthAnchor.constraint(equalToConstant: 16).isActive = true
            let chip = NSStackView(views: [b, x])
            chip.spacing = 4; chip.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 6)
            chip.wantsLayer = true; chip.layer?.cornerRadius = 7
            chip.layer?.backgroundColor = NSColor.white.withAlphaComponent(i == current ? 0.12 : 0.04).cgColor
            chip.widthAnchor.constraint(lessThanOrEqualToConstant: 180).isActive = true
            tabBar.addArrangedSubview(chip)
        }
        tabBar.addArrangedSubview(button("plus", "New tab", #selector(plus(_:))))
        let web = tab?.web
        back.isEnabled = web?.canGoBack ?? false
        forward.isEnabled = web?.canGoForward ?? false
        let real = web?.url?.scheme.map { $0 == "http" || $0 == "https" } ?? false
        ask.isEnabled = real; reload.isEnabled = real
        progress.isHidden = !(web?.isLoading ?? false)
        progress.doubleValue = web?.estimatedProgress ?? 0
        if address.currentEditor() == nil { address.stringValue = real ? web!.url!.absoluteString : "" }
        if web?.url == nil && message.stringValue.isEmpty && !(web?.isLoading ?? false) { say("Type a website or a search above.") }
        else if real && message.stringValue == "Type a website or a search above." { say(nil) }
    }
    private func say(_ text: String?) { message.stringValue = text ?? ""; tab?.web.isHidden = !(text ?? "").isEmpty }

    // MARK: Address bar
    static func destination(_ typed: String) -> URL? {
        let s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        let low = s.lowercased()
        if low.hasPrefix("https://") || low.hasPrefix("http://") { if let u = URL(string: s), u.host != nil { return u } }
        else if !s.contains(" "), let u = URL(string: "https://" + s), let h = u.host {
            if h == "localhost" || h == "127.0.0.1" { return URL(string: "http://" + s) }
            if h.contains("."), let last = h.split(separator: ".").last, last.count >= 2, last.allSatisfy({ $0.isLetter }), u.user == nil { return u }
        }
        var c = URLComponents(string: "https://duckduckgo.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: s)]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
    @objc func addressEntered(_ sender: Any?) {
        guard let url = Self.destination(address.stringValue) else { return }
        say(nil)
        if let web = tab?.web { window?.makeFirstResponder(web); web.load(URLRequest(url: url)) } else { newTab(url) }
    }
    func focusAddress() { window?.makeFirstResponder(address); address.selectText(nil) }

    @objc func goBack(_ s: Any?) { say(nil); tab?.web.goBack() }
    @objc func goForward(_ s: Any?) { say(nil); tab?.web.goForward() }
    @objc func reloadPage(_ s: Any?) {
        say(nil)
        guard let web = tab?.web else { return }
        if web.url != nil { web.reload() } else { addressEntered(nil) }
    }
    @objc func closePane(_ s: Any?) { onClose?() }

    // MARK: Ask Synthra. The only moment a page's text leaves the browser.
    @objc func askAboutPage(_ s: Any?) {
        guard let web = tab?.web, let url = web.url, url.scheme == "http" || url.scheme == "https" else { return }
        let title = tab?.title ?? ""
        // The selected text if there is some, otherwise the page. Runs apart from the website's own code.
        let js = "const s = String(getSelection() || '').trim(); return (s.length > 20 ? s : (document.body ? document.body.innerText : '')).replace(/\\n{3,}/g, '\\n\\n').slice(0, 12000)"
        web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .defaultClient) { [weak self] r in
            let text = ((try? r.get()) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { self?.alert("Synthra can't read this page", "There's no text on it that can be shared."); return }
            // Drop everything after "?" and "#": it can hold private login codes.
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
            c?.query = nil; c?.fragment = nil; c?.user = nil; c?.password = nil
            self?.onAsk?(SharedPage(title: title, url: c?.string ?? "", text: text))
        }
    }
    func alert(_ title: String, _ info: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = info
        if let w = window { a.beginSheetModal(for: w) } else { a.runModal() }
    }

    // MARK: Pages
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload { return decisionHandler(.download) }
        switch action.request.url?.scheme?.lowercased() ?? "" {
        case "http", "https", "about", "blob", "data": decisionHandler(.allow)
        case "mailto" where action.navigationType == .linkActivated:
            NSWorkspace.shared.open(action.request.url!); decisionHandler(.cancel)
        default: decisionHandler(.cancel)       // websites can't open other apps or your files
        }
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let file = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        decisionHandler(file || !response.canShowMIMEType ? .download : .allow)
    }
    // Links that want a new window open in a new tab.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        newTab(configuration: configuration)
    }
    func webViewDidClose(_ webView: WKWebView) { if let i = tabs.firstIndex(where: { $0.web === webView }) { closeTab(i) } }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { if webView === tab?.web { say(nil) } }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }   // stopped, or became a download
        if webView === tab?.web { say("This page can't be opened.\n\n\(error.localizedDescription)") }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { if webView === tab?.web { say("This page stopped working. Press reload to try again.") } }

    // MARK: Website requests
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = "\(frame.securityOrigin.host) says"; a.informativeText = message; a.runModal(); completionHandler()
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = "\(frame.securityOrigin.host) says"; a.informativeText = message
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel"); completionHandler(a.runModal() == .alertFirstButtonReturn)
    }
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = parameters.allowsMultipleSelection; p.canChooseDirectories = parameters.allowsDirectories
        completionHandler(p.runModal() == .OK ? p.urls : nil)
    }
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)                  // no camera or microphone
    }

    // MARK: Downloads. You choose where each one goes.
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let p = NSSavePanel(); p.nameFieldStringValue = suggestedFilename
        p.message = "Save this download from \(response.url?.host ?? "this website")?"
        p.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard p.runModal() == .OK, let url = p.url else { return completionHandler(nil) }
        if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }  // the panel already asked about replacing
        completionHandler(url)
    }
    func downloadDidFinish(_ download: WKDownload) { NSSound(named: "Glass")?.play() }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if (error as NSError).code != NSURLErrorCancelled { alert("The download didn't finish", error.localizedDescription) }
    }
}
