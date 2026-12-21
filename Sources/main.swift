import AppKit
import Darwin
import EventKit
import Foundation
import WebKit

final class LoginWindowController: NSWindowController,
    WKNavigationDelegate,
    WKUIDelegate,
    WKScriptMessageHandler,
    NSWindowDelegate
{
    private let initialURL = seuPortalStartURL
    private let webView: WKWebView
    private let backButton = NSButton(title: "后退", target: nil, action: nil)
    private let reloadButton = NSButton(title: "重新加载", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
    private let readButton = NSButton(title: "读取课表", target: nil, action: nil)
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let instructions = NSTextField(
        wrappingLabelWithString:
            "请在学校页面完成登录，然后进入“本研课表”并打开“个人课表”。切换到当前学期后，点击“读取课表”。\n"
            + "核对学期后，可直接添加到日历或保存 .ics 文件。关闭窗口后清除登录会话。"
    )
    private var completed = false
    private let coordinator = LoginFlowCoordinator()
    private lazy var navigationAdapter = LoginNavigationAdapter(
        coordinator: coordinator,
        loader: { [weak self] request in self?.webView.load(request) }
    )

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        installScheduleSupportObserver(in: configuration)
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "东南大学课表 → Apple 日历"
        window.minSize = NSSize(width: 760, height: 540)
        super.init(window: window)
        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        configuration.userContentController.add(
            self,
            name: seuSupportObserverMessageName
        )
        configureControls()
        configureLayout(in: window)
        applyStatus(loginLoadingStatus())
        updateControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func start() {
        showWindow(nil)
        window?.center()
        NSApplication.shared.activate(ignoringOtherApps: true)
        coordinator.navigationRequested()
        applyCoordinatorState()
        webView.load(URLRequest(url: initialURL))
    }

    private func configureControls() {
        backButton.target = self
        backButton.action = #selector(goBack(_:))
        reloadButton.target = self
        reloadButton.action = #selector(reload(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelLogin(_:))
        readButton.target = self
        readButton.action = #selector(readSchedule(_:))
    }

    private func configureLayout(in window: NSWindow) {
        let controls = NSStackView(
            views: [backButton, reloadButton, cancelButton, readButton]
        )
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 8

        let header = NSStackView(views: [instructions, statusLabel, controls])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 10

        guard let contentView = window.contentView else { return }
        header.translatesAutoresizingMaskIntoConstraints = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(header)
        contentView.addSubview(webView)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            header.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            webView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            webView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            webView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    private func updateControls() {
        backButton.isEnabled = webView.canGoBack
        readButton.isEnabled = isTrustedSEUURL(webView.url) && coordinator.readEnabled
    }

    private func applyStatus(_ status: LoginPageStatus) {
        statusLabel.stringValue = status.message
        statusLabel.textColor = status.isError ? .systemRed : .secondaryLabelColor
    }

    private func applyCoordinatorState() {
        applyStatus(coordinator.status)
        updateControls()
    }

    @objc private func goBack(_ sender: Any?) {
        if webView.canGoBack {
            coordinator.navigationRequested()
            applyCoordinatorState()
            webView.goBack()
        }
    }

    @objc private func reload(_ sender: Any?) {
        coordinator.navigationRequested(status: loginLoadingStatus(isReload: true))
        applyCoordinatorState()
        if isTrustedSEUURL(webView.url) {
            webView.reload()
        } else {
            webView.load(URLRequest(url: initialURL))
        }
    }

    @objc private func cancelLogin(_ sender: Any?) {
        finish()
    }

    @objc private func readSchedule(_ sender: Any?) {
        guard isTrustedSEUURL(webView.url) && coordinator.readEnabled else {
            coordinator.markUnsupported()
            applyCoordinatorState()
            return
        }
        let readGeneration = coordinator.generation
        validateAndParseSchedule(in: webView, coordinator: coordinator) { [weak self] outcome in
            guard let self else { return }
            guard readGeneration == self.coordinator.generation else { return }
            switch outcome {
            case let .success(response):
                self.review(response)
            case .unsupported:
                self.applyCoordinatorState()
            case .stale:
                break
            case .parserFailure:
                showError("读取失败，请刷新个人课表后重试。")
                self.refreshSupport(contentChanged: false)
            }
        }
        applyCoordinatorState()
    }

    private func review(_ response: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: response["result"] ?? [:])
            let schedule = try convert(data)
            try presentImport(schedule) { [weak self] in self?.finish() }
        } catch {
            showError((error as? ImportError)?.message ?? "无法识别课程，请重新加载个人课表。")
        }
        if !completed { refreshSupport(contentChanged: false) }
    }

    private func finish() {
        guard !completed else { return }
        completed = true
        coordinator.markFinished()
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: seuSupportObserverMessageName
        )
        window?.orderOut(nil)
        NSApplication.shared.terminate(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        cancelLogin(nil)
        return false
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.targetFrame == nil {
            _ = navigationAdapter.handleNewWindow(navigationAction.request) {
                decisionHandler(.cancel)
            }
            applyCoordinatorState()
            return
        }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame == true
        var completedByAdapter = false
        let decision = navigationAdapter.handleAction(
            navigationAction.request,
            targetIsMainFrame: isMainFrame,
            beforeUpgrade: {
                completedByAdapter = true
                decisionHandler(.cancel)
            }
        )
        if isMainFrame { applyCoordinatorState() }
        switch decision {
        case .allow: decisionHandler(.allow)
        case .cancel:
            if !completedByAdapter { decisionHandler(.cancel) }
        case .upgrade: break
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        _ = navigationAdapter.handleNewWindow(navigationAction.request) {}
        applyCoordinatorState()
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        navigationAdapter.navigationStarted()
        applyCoordinatorState()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        applyCoordinatorState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationAdapter.navigationFinished()
        guard isTrustedSEUURL(webView.url) else {
            coordinator.markUnsupported()
            applyCoordinatorState()
            return
        }
        refreshSupport(contentChanged: false)
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard
            message.name == seuSupportObserverMessageName,
            message.frameInfo.isMainFrame
        else { return }
        refreshSupport(contentChanged: true)
    }

    private func refreshSupport(contentChanged: Bool) {
        refreshScheduleSupport(
            in: webView,
            coordinator: coordinator,
            contentChanged: contentChanged
        ) { [weak self] committed, _ in
            guard let self, committed else { return }
            self.applyCoordinatorState()

        }
        applyCoordinatorState()
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        let isMainFrame = navigationResponse.isForMainFrame
        var completedByAdapter = false
        let decision = navigationAdapter.handleResponse(
            navigationResponse.response.url,
            isForMainFrame: isMainFrame,
            beforeUpgrade: {
                completedByAdapter = true
                decisionHandler(.cancel)
            },
            stopMainFrameLoad: { webView.stopLoading() }
        )
        switch decision {
        case .allow:
            decisionHandler(.allow)
        case .cancel:
            if isMainFrame { applyCoordinatorState() }
            if !completedByAdapter { decisionHandler(.cancel) }
        case .upgrade:
            applyCoordinatorState()
        }
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        navigationAdapter.navigationFailed(errorCode: (error as NSError).code)
        applyCoordinatorState()
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        navigationAdapter.navigationFailed(errorCode: (error as NSError).code)
        applyCoordinatorState()
    }
}


let application = NSApplication.shared
application.setActivationPolicy(.regular)
let menu = NSMenu()
let appMenu = NSMenu()
appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
let appItem = NSMenuItem()
menu.addItem(appItem)
appItem.submenu = appMenu
let edit = NSMenu(title: "编辑")
edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
let editItem = NSMenuItem()
menu.addItem(editItem)
editItem.submenu = edit
application.mainMenu = menu
let controller = LoginWindowController()
controller.start()
application.run()
