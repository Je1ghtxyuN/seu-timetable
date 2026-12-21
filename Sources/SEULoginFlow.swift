import Foundation
import WebKit

let seuPortalStartURL = URL(string: "https://i.seu.edu.cn/login")!
let seuSupportObserverMessageName = "mplanScheduleStructureChanged"

private func isSEUHost(_ host: String?) -> Bool {
    guard let host = host?.lowercased() else { return false }
    return host == "seu.edu.cn" || host.hasSuffix(".seu.edu.cn")
}

func secureCanonicalSEUURL(_ url: URL?) -> URL? {
    guard
        let url,
        url.user == nil,
        url.password == nil,
        isSEUHost(url.host),
        let scheme = url.scheme?.lowercased(),
        ["http", "https"].contains(scheme)
    else { return nil }
    guard scheme == "http" else { return url }
    guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
        return nil
    }
    components.scheme = "https"
    if components.port == 80 { components.port = nil }
    return components.url
}

func isTrustedSEUURL(_ url: URL?) -> Bool {
    url?.scheme?.lowercased() == "https" && secureCanonicalSEUURL(url) != nil
}

struct LoginPageStatus: Equatable {
    let message: String
    let isError: Bool

    var result: [String: Any] {
        ["message": message, "is_error": isError]
    }
}

func loginLoadingStatus(isReload: Bool = false) -> LoginPageStatus {
    LoginPageStatus(
        message: isReload ? "正在重新加载学校页面…" : "正在加载学校页面…",
        isError: false
    )
}

func loginLoadedStatus() -> LoginPageStatus {
    LoginPageStatus(message: "已识别个人课表，可以读取。", isError: false)
}

func loginUnsupportedPageStatus() -> LoginPageStatus {
    LoginPageStatus(
        message: "请先进入“本研课表”并打开“个人课表”页面；识别成功后才能读取。",
        isError: false
    )
}

func loginCheckingStatus() -> LoginPageStatus {
    LoginPageStatus(message: "正在确认当前个人课表页面…", isError: false)
}

func loginSecureUpgradeStatus() -> LoginPageStatus {
    LoginPageStatus(message: "正在安全升级学校链接…", isError: false)
}

func loginSecureUpgradeFailureStatus() -> LoginPageStatus {
    LoginPageStatus(
        message: "学校链接安全升级次数过多，已停止加载。请点击“重新加载”。",
        isError: true
    )
}

func loginBlockedNavigationStatus(for url: URL?) -> LoginPageStatus {
    let reason: String
    if url?.scheme?.lowercased() == "http" {
        reason = "不安全的 HTTP 导航"
    } else {
        reason = "非学校域名的 HTTPS 导航"
    }
    return LoginPageStatus(
        message: "学校页面发起了\(reason)，已阻止加载。请点击“重新加载”。",
        isError: true
    )
}

func loginFailureStatus(errorCode: Int) -> LoginPageStatus {
    let message: String
    if errorCode == NSURLErrorAppTransportSecurityRequiresSecureConnection {
        message = "学校页面被系统网络安全策略阻止。请点击“重新加载”；若仍失败，请稍后重试。"
    } else if errorCode == NSURLErrorNotConnectedToInternet {
        message = "网络不可用。请检查网络或 VPN 后点击“重新加载”。"
    } else {
        message = "学校页面加载失败（错误 \(errorCode)）。请检查网络或 VPN 后点击“重新加载”。"
    }
    return LoginPageStatus(message: message, isError: true)
}

enum LoginNewWindowDecision: String {
    case load
    case upgrade
    case duplicate
    case reject
}

enum LoginNavigationDecision: String {
    case allow
    case cancel
    case upgrade
}

final class LoginFlowCoordinator {
    private(set) var generation = 0
    private(set) var scheduleSupported = false
    private(set) var status = loginLoadingStatus()
    private(set) var finished = false
    private var newWindowRequestInFlight: String?
    private var navigationBlocked = false

    var readEnabled: Bool { scheduleSupported && !finished }

    @discardableResult
    func navigationRequested(status: LoginPageStatus = loginLoadingStatus()) -> Int {
        generation += 1
        scheduleSupported = false
        self.status = status
        navigationBlocked = false
        newWindowRequestInFlight = nil
        return generation
    }

    @discardableResult
    func navigationStarted(status: LoginPageStatus = loginLoadingStatus()) -> Int {
        generation += 1
        scheduleSupported = false
        self.status = status
        navigationBlocked = false
        return generation
    }

    @discardableResult
    func contentChanged() -> Int {
        generation += 1
        scheduleSupported = false
        status = loginCheckingStatus()
        return generation
    }

    func navigationFinished() {
        newWindowRequestInFlight = nil
    }

    func allowsNavigationAction(_ url: URL?, isForMainFrame: Bool) -> Bool {
        guard isForMainFrame else { return isTrustedSEUURL(url) }
        return allowsMainFrameURL(url)
    }

    func allowsNavigationResponse(_ url: URL?, isForMainFrame: Bool = true) -> Bool {
        guard isForMainFrame else { return isTrustedSEUURL(url) }
        return allowsMainFrameURL(url)
    }

    private func allowsMainFrameURL(_ url: URL?) -> Bool {
        guard ["http", "https"].contains(url?.scheme?.lowercased() ?? "") else {
            navigationBlocked = true
            newWindowRequestInFlight = nil
            return false
        }
        guard isTrustedSEUURL(url) else {
            generation += 1
            scheduleSupported = false
            status = loginBlockedNavigationStatus(for: url)
            navigationBlocked = true
            newWindowRequestInFlight = nil
            return false
        }
        return true
    }

    func decideNewWindowRequest(_ url: URL?) -> LoginNewWindowDecision {
        guard isTrustedSEUURL(url), let key = url?.absoluteString else {
            return .reject
        }
        guard newWindowRequestInFlight != key else { return .duplicate }
        _ = navigationRequested()
        newWindowRequestInFlight = key
        return .load
    }

    func beginSupportProbe() -> Int {
        scheduleSupported = false
        return generation
    }

    @discardableResult
    func commitSupportResult(_ supported: Bool, generation token: Int) -> Bool {
        guard token == generation, !finished else { return false }
        scheduleSupported = supported
        status = supported ? loginLoadedStatus() : loginUnsupportedPageStatus()
        return true
    }

    func beginReadCheck() -> Int {
        scheduleSupported = false
        status = loginCheckingStatus()
        return generation
    }

    func markUnsupported() {
        scheduleSupported = false
        status = loginUnsupportedPageStatus()
    }

    func markSecureUpgradeFailure() {
        generation += 1
        scheduleSupported = false
        status = loginSecureUpgradeFailureStatus()
        navigationBlocked = true
        newWindowRequestInFlight = nil
    }

    func markFailure(errorCode: Int) {
        newWindowRequestInFlight = nil
        if errorCode == NSURLErrorCancelled && navigationBlocked { return }
        generation += 1
        scheduleSupported = false
        status = loginFailureStatus(errorCode: errorCode)
        navigationBlocked = false
    }

    func markFinished() {
        finished = true
        scheduleSupported = false
        newWindowRequestInFlight = nil
    }
}

final class LoginNavigationAdapter {
    private static let maximumUpgradeTargets = 8
    private let coordinator: LoginFlowCoordinator
    private let loader: (URLRequest) -> Void
    private var upgradeAttempts: Set<String> = []
    private var newWindowUpgradeInFlight: String?
    private var expectedResponseCancellationCount = 0

    var upgradeAttemptCount: Int { upgradeAttempts.count }

    init(
        coordinator: LoginFlowCoordinator,
        loader: @escaping (URLRequest) -> Void
    ) {
        self.coordinator = coordinator
        self.loader = loader
    }

    func allowsAction(_ request: URLRequest, targetIsMainFrame: Bool) -> Bool {
        coordinator.allowsNavigationAction(
            request.url,
            isForMainFrame: targetIsMainFrame
        )
    }

    @discardableResult
    func handleAction(
        _ request: URLRequest,
        targetIsMainFrame: Bool,
        beforeUpgrade: () -> Void
    ) -> LoginNavigationDecision {
        guard targetIsMainFrame else {
            return isTrustedSEUURL(request.url) ? .allow : .cancel
        }
        if isTrustedSEUURL(request.url) { return .allow }
        if request.url?.scheme?.lowercased() == "http",
           secureCanonicalSEUURL(request.url) != nil {
            return performUpgrade(request, beforeLoad: beforeUpgrade)
        }
        return coordinator.allowsNavigationAction(
            request.url,
            isForMainFrame: true
        ) ? .allow : .cancel
    }

    func allowsResponse(
        _ url: URL?,
        isForMainFrame: Bool,
        stopMainFrameLoad: () -> Void
    ) -> Bool {
        let allowed = coordinator.allowsNavigationResponse(
            url,
            isForMainFrame: isForMainFrame
        )
        if !allowed && isForMainFrame { stopMainFrameLoad() }
        return allowed
    }

    @discardableResult
    func handleResponse(
        _ url: URL?,
        isForMainFrame: Bool,
        beforeUpgrade: () -> Void,
        stopMainFrameLoad: () -> Void
    ) -> LoginNavigationDecision {
        guard isForMainFrame else {
            return isTrustedSEUURL(url) ? .allow : .cancel
        }
        if isTrustedSEUURL(url) { return .allow }
        if url?.scheme?.lowercased() == "http", secureCanonicalSEUURL(url) != nil {
            return performUpgrade(URLRequest(url: url!)) {
                expectedResponseCancellationCount += 1
                beforeUpgrade()
            }
        }
        let allowed = coordinator.allowsNavigationResponse(url, isForMainFrame: true)
        if !allowed { stopMainFrameLoad() }
        return allowed ? .allow : .cancel
    }

    @discardableResult
    func handleNewWindow(
        _ request: URLRequest,
        beforeLoad: () -> Void
    ) -> LoginNewWindowDecision {
        if request.url?.scheme?.lowercased() == "http",
           let canonicalURL = secureCanonicalSEUURL(request.url) {
            if newWindowUpgradeInFlight == canonicalURL.absoluteString {
                beforeLoad()
                return .duplicate
            }
            let decision = performUpgrade(request, beforeLoad: beforeLoad)
            if decision == .upgrade {
                newWindowUpgradeInFlight = canonicalURL.absoluteString
            }
            return decision == .upgrade ? .upgrade : .reject
        }
        let decision = coordinator.decideNewWindowRequest(request.url)
        beforeLoad()
        if decision == .load { loader(request) }
        return decision
    }

    func navigationStarted() {
        _ = coordinator.navigationStarted(
            status: upgradeAttempts.isEmpty
                ? loginLoadingStatus()
                : loginSecureUpgradeStatus()
        )
    }

    func navigationFinished() {
        upgradeAttempts.removeAll()
        newWindowUpgradeInFlight = nil
        expectedResponseCancellationCount = 0
        coordinator.navigationFinished()
    }

    func navigationFailed(errorCode: Int) {
        if errorCode == NSURLErrorCancelled,
           expectedResponseCancellationCount > 0 {
            expectedResponseCancellationCount -= 1
            return
        }
        upgradeAttempts.removeAll()
        newWindowUpgradeInFlight = nil
        expectedResponseCancellationCount = 0
        coordinator.markFailure(errorCode: errorCode)
    }

    private func performUpgrade(
        _ request: URLRequest,
        beforeLoad: () -> Void
    ) -> LoginNavigationDecision {
        guard
            let canonicalURL = secureCanonicalSEUURL(request.url),
            canonicalURL.scheme?.lowercased() == "https"
        else { return .cancel }
        let key = canonicalURL.absoluteString
        guard
            !upgradeAttempts.contains(key),
            upgradeAttempts.count < Self.maximumUpgradeTargets
        else {
            coordinator.markSecureUpgradeFailure()
            beforeLoad()
            return .cancel
        }
        upgradeAttempts.insert(key)
        _ = coordinator.navigationRequested(status: loginSecureUpgradeStatus())
        var canonicalRequest = request
        canonicalRequest.url = canonicalURL
        beforeLoad()
        loader(canonicalRequest)
        return .upgrade
    }
}

let scheduleSupportProbeSource = """
(() => {
  const termIDFromLabel = (label) => {
    const years = String(label || '').match(/(20\\d{2}).*(20\\d{2})/);
    if (!years) return null;
    if (String(label).includes('暑期学校')) return `${years[1]}-${years[2]}-summer`;
    const season = String(label).match(/(秋季|春季)\\s*学期/);
    if (season) {
      const kind = season[1] === '秋季' ? 'autumn' : 'spring';
      return `${years[1]}-${years[2]}-${kind}`;
    }
    const semester = String(label).match(
      /20\\d{2}.*20\\d{2}.*?(?:第)?\\s*([一二12])\\s*学期/
    );
    if (!semester) return null;
    const kind = ['一', '1'].includes(semester[1]) ? 'autumn' : 'spring';
    return `${years[1]}-${years[2]}-${kind}`;
  };
  const legacyTerm = document.querySelector(
    '#xnxq01id, select[name="xnxq01id"], input[name="xnxq01id"], [data-seu-term]'
  );
  const legacySchedule = legacyTerm && Array.from(document.querySelectorAll('td[id]')).some((cell) => {
    if (!/^([1-7])_(\\d+)$/.test(cell.id)) return false;
    return Array.from(cell.children).some((child) => {
      if (!child.classList.contains('class_div')) return false;
      const fields = Array.from(child.children)
        .filter((field) => field.tagName === 'P')
        .map((field) => (field.textContent || '').trim())
        .filter(Boolean);
      return fields.length >= 4
        && fields.some((field) => field.includes('周'))
        && fields.some((field) => field.includes('节'));
    });
  });
  if (legacySchedule) return true;

  const wiseduTerm = (document.querySelector('#dqxnxq2')?.textContent || '').trim();
  const wiseduTermID = termIDFromLabel(wiseduTerm);
  if (!wiseduTermID) return false;
  const apiState = window.__mplanScheduleApiState;
  const apiRows = apiState?.status === 'ready' && apiState.termID === wiseduTermID
    ? apiState.rows
    : null;
  const apiSchedule = Array.isArray(apiRows) && apiRows.some((row) =>
    row && row.KCM && row.ZCMC && row.SKXQ != null && row.KSJC != null && row.JSJC != null
  );
  if (apiSchedule) return true;
  if (apiState) return false;
  return Array.from(document.querySelectorAll('.wut_table .mtt_item_kcmc')).some((card) => {
    const details = (card.querySelector('.mtt_item_room')?.textContent || '').trim();
    return details.includes('周') && details.includes('星期') && details.includes('节');
  });
})()
"""

let scheduleAPICaptureSource = resource("capture")

let scheduleSupportObserverSource = """
(() => {
  if (window.__mplanScheduleObserverInstalled) return;
  window.__mplanScheduleObserverInstalled = true;
  const selector = '#xnxq01id, [name="xnxq01id"], [data-seu-term], td[id], .class_div, #dqxnxq2, #kcb_container, .wut_table, .mtt_item_kcmc, .mtt_item_room';
  let queued = false;
  const signal = () => {
    if (queued) return;
    queued = true;
    queueMicrotask(() => {
      queued = false;
      window.webkit.messageHandlers.mplanScheduleStructureChanged.postMessage(null);
    });
  };
  const relevantNode = (node) => node?.nodeType === Node.ELEMENT_NODE
    && (node.matches(selector) || node.querySelector(selector));
  new MutationObserver((mutations) => {
    if (mutations.some((mutation) =>
      relevantNode(mutation.target)
      || Array.from(mutation.addedNodes).some(relevantNode)
      || Array.from(mutation.removedNodes).some(relevantNode))) signal();
  }).observe(document.documentElement, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ['id', 'class', 'name', 'value', 'data-seu-term'],
  });
  addEventListener('hashchange', signal);
  addEventListener('popstate', signal);
  for (const name of ['pushState', 'replaceState']) {
    const original = history[name];
    history[name] = function(...args) {
      const result = original.apply(this, args);
      signal();
      return result;
    };
  }
})()
"""

func installScheduleAPICapture(in configuration: WKWebViewConfiguration) {
    configuration.userContentController.addUserScript(WKUserScript(
        source: scheduleAPICaptureSource,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: true,
        in: .page
    ))
}

func installScheduleSupportObserver(in configuration: WKWebViewConfiguration) {
    installScheduleAPICapture(in: configuration)
    configuration.userContentController.addUserScript(WKUserScript(
        source: scheduleSupportObserverSource,
        injectionTime: .atDocumentEnd,
        forMainFrameOnly: true,
        in: .page
    ))
}

func evaluateScheduleSupport(
    in webView: WKWebView,
    completion: @escaping (Bool) -> Void
) {
    webView.evaluateJavaScript(scheduleSupportProbeSource) { value, error in
        completion(error == nil && (value as? Bool) == true)
    }
}

func refreshScheduleSupport(
    in webView: WKWebView,
    coordinator: LoginFlowCoordinator,
    contentChanged: Bool,
    completion: @escaping (_ committed: Bool, _ supported: Bool) -> Void
) {
    let generation = contentChanged
        ? coordinator.contentChanged()
        : coordinator.beginSupportProbe()
    evaluateScheduleSupport(in: webView) { supported in
        completion(
            coordinator.commitSupportResult(supported, generation: generation),
            supported
        )
    }
}

enum ScheduleReadOutcome {
    case success([String: Any])
    case unsupported(parserRan: Bool)
    case stale
    case parserFailure(code: String, message: String)
}

func validateAndParseSchedule(
    in webView: WKWebView,
    coordinator: LoginFlowCoordinator,
    completion: @escaping (ScheduleReadOutcome) -> Void
) {
    let generation = coordinator.beginReadCheck()
    evaluateScheduleSupport(in: webView) { supported in
        guard coordinator.commitSupportResult(supported, generation: generation) else {
            completion(.stale)
            return
        }
        guard supported else {
            coordinator.markUnsupported()
            completion(.unsupported(parserRan: false))
            return
        }
        webView.evaluateJavaScript(parserSource()) { value, error in
            guard generation == coordinator.generation, !coordinator.finished else {
                completion(.stale)
                return
            }
            if error != nil {
                completion(.parserFailure(
                    code: "parser_failed",
                    message: "Unable to evaluate schedule parser"
                ))
                return
            }
            guard
                let response = value as? [String: Any],
                JSONSerialization.isValidJSONObject(response)
            else {
                completion(.parserFailure(
                    code: "parser_failed",
                    message: "Schedule parser returned an invalid result"
                ))
                return
            }
            if
                response["ok"] as? Bool == false,
                let error = response["error"] as? [String: Any],
                error["code"] as? String == "unsupported_schedule_page"
            {
                coordinator.markUnsupported()
                completion(.unsupported(parserRan: true))
                return
            }
            completion(.success(response))
        }
    }
}

func parserSource() -> String { resource("seu_urp_parser") }

func resource(_ name: String) -> String {
    guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
          let source = try? String(contentsOf: url, encoding: .utf8) else {
        showError("缺少课表解析文件，请重新下载应用。")
        exit(1)
    }
    return source
}
