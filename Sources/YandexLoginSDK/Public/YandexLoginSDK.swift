
import AuthenticationServices
import Foundation
import SafariServices

public final class YandexLoginSDK: NSObject {
    
    public enum AuthorizationStrategy {
        
        case `default`, webOnly, primaryOnly
        
    }
    
    /// Selects the browser used when authorization reaches the web flow.
    public enum WebAuthorizationMethod {
        /// ASWebAuthenticationSession for system web authorization.
        case system
        /// An embedded WKWebView with CertificateTransparency verification.
        case webView
    }

    public static let shared = YandexLoginSDK()
    public static let version: String = "3.4.0"
    
    private var clientID: String?
    private let observersController = ObserversController()
    private var httpClient = HTTPClient()
    private var attemptsByState: [String: AuthorizationAttempt] = [:]
    private var latestState: String?
    private var latestClientID: String?

    private final class AuthorizationAttempt {
        let id: UUID
        let clientID: String
        let state: String
        let codeVerifier: String
        let completion: ((Result<LoginResult, any Error>) -> Void)?

        var acceptsCallback = true
        var canSaveResult = true
        var presentationController: UIViewController?
        var safariViewController: SFSafariViewController?
        var webViewController: WebAuthorizationViewController?
        var webAuthenticationSession: ASWebAuthenticationSession?

        init(
            id: UUID,
            clientID: String,
            state: String,
            codeVerifier: String,
            completion: ((Result<LoginResult, any Error>) -> Void)?
        ) {
            self.id = id
            self.clientID = clientID
            self.state = state
            self.codeVerifier = codeVerifier
            self.completion = completion
        }
    }

    static var isInTestEnvironment: Bool {
        Bundle.main.infoDictionary?["YandexLoginSDKUseTestEnvironment"] as? Bool ?? false
    }
    
    private var isActivated: Bool { self.clientID != nil }
    
    private func loginResultForClientID(_ clientID: String) -> LoginResult? {
        guard let loginResultAsDictionary = try? SpecializedStorages.loginResultStorage(clientID: clientID).loadObject() else {
            return nil
        }

        return LoginResult(dictionary: loginResultAsDictionary)
    }

    private override init() { super.init() }
    
    public func activate(with clientID: String, authorizationStrategy: AuthorizationStrategy = .default) throws {
        try self.onMainThread {
            try ActivationValidator.validateActivation(with: clientID)
            self.clientID = clientID
        }
    }
    
    public func tryHandleUserActivity(_ userActivity: NSUserActivity) -> Bool {
        do {
            try self.handleUserActivity(userActivity)
        } catch {
            return false
        }
        
        return true
    }
    
    public func handleUserActivity(_ userActivity: NSUserActivity) throws {
        try self.onMainThread {
            guard self.isActivated else {
                throw CoreLoginSDKError.loginSDKIsNotActivated
            }

            guard userActivity.activityType == NSUserActivityTypeBrowsingWeb else {
                throw CoreLoginSDKError.invalidActivityType(
                    activityType: userActivity.activityType,
                    expectedActivityType: NSUserActivityTypeBrowsingWeb
                )
            }

            guard let url = userActivity.webpageURL else {
                throw CoreLoginSDKError.absentWebPageURLInUserActivity
            }

            try self.handleCallback(url, component: .fragment)
        }
    }
    
    public func tryHandleOpenURL(_ url: URL) -> Bool {
        do {
            try self.handleOpenURL(url)
        } catch {
            return false
        }
        
        return true
    }
    
    public func handleOpenURL(_ url: URL) throws {
        try self.onMainThread {
            guard self.isActivated else {
                throw CoreLoginSDKError.loginSDKIsNotActivated
            }

            guard self.isURLRelatedToSDK(url: url) else {
                throw CoreLoginSDKError.urlIsNotRelatedToLoginSDK(url: url)
            }

            try self.handleCallback(url, component: .query, forwardsToWebView: true)
        }
    }

    public func isURLRelatedToSDK(url: URL) -> Bool {
        self.onMainThread {
            if let clientID = latestClientID, URLUtilities.isURLSchemeDefinedBySDK(url: url, clientID: clientID) {
                return true
            }
            return attemptsByState.values.contains {
                URLUtilities.isURLSchemeDefinedBySDK(url: url, clientID: $0.clientID)
            }
        }
    }

    public func add(observer: any YandexLoginSDKObserver) {
        self.observersController.add(observer)
    }
    
    public func remove(observer: any YandexLoginSDKObserver) {
        self.observersController.remove(observer)
    }

    /// Device values apply only to this request and are sent as URL query parameters.
    /// A nil device name preserves the system device name in web authorization.
    /// Account selection is requested only when authorizing through a supporting app.
    public func authorize(
        with parentViewController: UIViewController,
        customValues: [String: String]? = nil,
        deviceID: String? = nil,
        deviceName: String? = nil,
        useAccountSelection: Bool = false,
        authorizationStrategy: AuthorizationStrategy = .default,
        webAuthorizationMethod: WebAuthorizationMethod = .system
    ) throws {
        try authorize(
            with: self.onMainThread { self.clientID },
            parentViewController: parentViewController,
            customValues: customValues,
            deviceID: deviceID,
            deviceName: deviceName,
            useAccountSelection: useAccountSelection,
            authorizationStrategy: authorizationStrategy,
            webAuthorizationMethod: webAuthorizationMethod)
    }

    /// Device values apply only to this request and are sent as URL query parameters.
    /// A nil device name preserves the system device name in web authorization.
    /// Account selection is requested only when authorizing through a supporting app.
    public func authorize(
        with clientID: String?,
        parentViewController: UIViewController,
        customValues: [String: String]? = nil,
        deviceID: String? = nil,
        deviceName: String? = nil,
        useAccountSelection: Bool = false,
        authorizationStrategy: AuthorizationStrategy = .default,
        webAuthorizationMethod: WebAuthorizationMethod = .system
    ) throws {
        try authorize(
            with: clientID,
            parentViewController: parentViewController,
            customValues: customValues,
            deviceID: deviceID,
            deviceName: deviceName,
            useAccountSelection: useAccountSelection,
            authorizationStrategy: authorizationStrategy,
            webAuthorizationMethod: webAuthorizationMethod,
            onStateGenerated: { _ in }
        )
    }

    /// Reports the state of this request synchronously before starting external authorization.
    /// Cached login results do not generate a state or call `onStateGenerated`.
    /// Device values apply only to this request and are sent as URL query parameters.
    /// A nil device name preserves the system device name in web authorization.
    /// Account selection is requested only when authorizing through a supporting app.
    public func authorize(
        with clientID: String?,
        parentViewController: UIViewController,
        customValues: [String: String]? = nil,
        deviceID: String? = nil,
        deviceName: String? = nil,
        useAccountSelection: Bool = false,
        authorizationStrategy: AuthorizationStrategy = .default,
        webAuthorizationMethod: WebAuthorizationMethod = .system,
        onStateGenerated: (String) -> Void
    ) throws {
        _ = try startAuthorization(
            with: clientID,
            parentViewController: parentViewController,
            customValues: customValues,
            deviceID: deviceID,
            deviceName: deviceName,
            useAccountSelection: useAccountSelection,
            authorizationStrategy: authorizationStrategy,
            webAuthorizationMethod: webAuthorizationMethod,
            onStateGenerated: onStateGenerated,
            completion: nil
        )
    }

    /// Delivers the outcome only to this authorization's completion, on the main thread.
    /// Cached results can complete synchronously and do not call `onStateGenerated`.
    /// Use the returned identifier with `cancelAuthorization(_:)` to cancel in-flight authorization.
    /// Account selection is requested only when authorizing through a supporting app.
    @discardableResult
    public func authorize(
        with clientID: String?,
        parentViewController: UIViewController,
        customValues: [String: String]? = nil,
        deviceID: String? = nil,
        deviceName: String? = nil,
        useAccountSelection: Bool = false,
        authorizationStrategy: AuthorizationStrategy = .default,
        webAuthorizationMethod: WebAuthorizationMethod = .system,
        onStateGenerated: (String) -> Void,
        completion: @escaping (Result<LoginResult, any Error>) -> Void
    ) throws -> UUID {
        try startAuthorization(
            with: clientID,
            parentViewController: parentViewController,
            customValues: customValues,
            deviceID: deviceID,
            deviceName: deviceName,
            useAccountSelection: useAccountSelection,
            authorizationStrategy: authorizationStrategy,
            webAuthorizationMethod: webAuthorizationMethod,
            onStateGenerated: onStateGenerated,
            completion: completion
        )
    }

    /// Cancels an active authorization on the main thread. Completed attempts are unaffected.
    public func cancelAuthorization(_ attemptID: UUID) {
        self.onMainThread {
            guard let attempt = attemptsByState.values.first(where: { $0.id == attemptID }) else { return }
            self.finish(attempt, with: .failure(URLError(.cancelled)))
        }
    }

    private func startAuthorization(
        with clientID: String?,
        parentViewController: UIViewController,
        customValues: [String: String]?,
        deviceID: String?,
        deviceName: String?,
        useAccountSelection: Bool,
        authorizationStrategy: AuthorizationStrategy,
        webAuthorizationMethod: WebAuthorizationMethod,
        onStateGenerated: (String) -> Void,
        completion: ((Result<LoginResult, any Error>) -> Void)?
    ) throws -> UUID {
        try self.onMainThread {
            guard let clientID else {
                throw CoreLoginSDKError.loginSDKIsNotActivated
            }

            try ActivationValidator.validateActivation(with: clientID)

            let id = UUID()
            latestClientID = clientID
            if let loginResult = self.loginResultForClientID(clientID) {
                self.deliver(.success(loginResult), to: completion)
                return id
            }

            let pkce = try PKCE()
            var customValuesAsString: String?
            if let customValues {
                let data = try JSONEncoder().encode(customValues)
                if let jsonAsString = String(data: data, encoding: .utf8) {
                    customValuesAsString = try QueryUtilities.percentEncoded(jsonAsString)
                }
            }
            let state = try StatesManager.generateNewState(clientID: clientID)
            let authorizationParameters = AuthorizationParameters(
                clientID: clientID,
                state: state,
                codeChallenge: pkce.codeChallenge,
                customValues: customValuesAsString,
                deviceID: deviceID,
                deviceName: deviceName,
                useAccountSelection: useAccountSelection
            )
            let webURL: URL
            do {
                webURL = try URLUtilities.urlForWebAuthorization(with: authorizationParameters)
                try SpecializedStorages.codeVerifierStorage(clientID: clientID).save(object: pkce.codeVerifierAsDictionary)
            } catch {
                try? StatesManager.remove(state: state, clientID: clientID)
                throw error
            }

            let attempt = AuthorizationAttempt(
                id: id, clientID: clientID, state: state, codeVerifier: pkce.codeVerifier, completion: completion
            )
            let previousAttempts = attemptsByState.values.filter { $0.clientID == clientID }
            for previous in previousAttempts {
                previous.canSaveResult = false
            }
            attemptsByState[state] = attempt
            latestState = state
            onStateGenerated(state)
            let previousCallbacks = previousAttempts.filter(\.acceptsCallback)
            if previousCallbacks.count >= StatesManager.storageCapacity {
                for previous in previousCallbacks where
                    (try? StatesManager.checkStateValidity(previous.state, clientID: clientID)) == false {
                    self.finish(previous, with: .failure(URLError(.cancelled)), notifiesLegacyObservers: false)
                }
            }
            guard self.canHandleCallback(for: attempt) else { return id }

            if authorizationStrategy == .webOnly {
                self.performWebAuthorization(with: webURL, parentViewController: parentViewController,
                                             method: webAuthorizationMethod, attempt: attempt)
            } else {
                self.performAppAuthorization(
                    with: ApplicationPrimacy.primacies(for: authorizationStrategy) ?? [],
                    parentViewController: parentViewController,
                    authorizationParameters: authorizationParameters,
                    fallbackWebURL: webURL,
                    webAuthorizationMethod: webAuthorizationMethod,
                    attempt: attempt
                )
            }
            return id
        }
    }

    public func logout() throws {
        try self.onMainThread {
            guard let clientID = self.clientID else { return }
            try logout(with: clientID)
        }
    }

    public func logout(with clientID: String) throws {
        self.onMainThread {
            SpecializedStorages.loginResultStorage(clientID: clientID).removeObject()
            SpecializedStorages.codeVerifierStorage(clientID: clientID).removeObject()
            let attempts = attemptsByState.values.filter { $0.clientID == clientID }
            attempts.forEach { self.attemptsByState[$0.state] = nil }
            try? StatesManager.removeAll(clientID: clientID)
            for attempt in attempts {
                self.dismissBrowser(for: attempt)
                self.deliver(.failure(URLError(.cancelled)), to: attempt.completion)
            }
        }
    }

    private func canHandleCallback(for attempt: AuthorizationAttempt) -> Bool {
        attemptsByState[attempt.state] === attempt && attempt.acceptsCallback
    }

    private func handleCallback(
        _ url: URL,
        component: URLUtilities.URLComponent,
        expectedAttempt: AuthorizationAttempt? = nil,
        forwardsToWebView: Bool = false
    ) throws {
        let state = try URLUtilities.urlComponentParameterValue(url: url, component: component, pararmeter: .state)
        guard let attempt = attemptsByState[state], canHandleCallback(for: attempt),
              expectedAttempt == nil || expectedAttempt === attempt else {
            throw CoreLoginSDKError.couldntFindStateInStatesManager(state: state)
        }
        guard URLUtilities.isCallbackURL(url, component: component, clientID: attempt.clientID) else {
            throw CoreLoginSDKError.urlIsNotRelatedToLoginSDK(url: url)
        }
        if forwardsToWebView, attempt.webViewController?.handleCallbackURL(url) == true { return }

        do {
            guard try StatesManager.checkStateValidity(state, clientID: attempt.clientID) else {
                throw CoreLoginSDKError.couldntFindStateInStatesManager(state: state)
            }
            if let error = try? URLUtilities.urlComponentParameterValue(url: url, component: component, pararmeter: .error) {
                throw CoreLoginSDKError.errorParameterInResponseURL(error: error)
            }
            let code = try URLUtilities.urlComponentParameterValue(url: url, component: component, pararmeter: .code)
            try StatesManager.remove(state: state, clientID: attempt.clientID)
            attempt.acceptsCallback = false
            self.dismissBrowser(for: attempt)
            switch component {
            case .fragment:
                try self.requestJWT(with: code, attempt: attempt)
            case .query:
                try self.requestToken(with: code, attempt: attempt)
            }
        } catch {
            self.finish(attempt, with: .failure(error))
            if attempt.completion == nil, expectedAttempt == nil { throw error }
        }
    }

    private func performAppAuthorization(
        with primaciesStack: [ApplicationPrimacy],
        parentViewController: UIViewController,
        authorizationParameters: AuthorizationParameters,
        fallbackWebURL webURL: URL,
        webAuthorizationMethod: WebAuthorizationMethod,
        attempt: AuthorizationAttempt
    ) {
        guard self.canHandleCallback(for: attempt) else { return }
        guard let primacy = primaciesStack.last else {
            self.performWebAuthorization(with: webURL, parentViewController: parentViewController,
                                         method: webAuthorizationMethod, attempt: attempt)
            return
        }

        let failureHandler = { [weak self, weak attempt] in
            guard let self, let attempt else { return }
            self.performAppAuthorization(
                with: Array(primaciesStack.dropLast()),
                parentViewController: parentViewController,
                authorizationParameters: authorizationParameters,
                fallbackWebURL: webURL,
                webAuthorizationMethod: webAuthorizationMethod,
                attempt: attempt
            )
        }

        do {
            let universalLinkURL = try URLUtilities.universalLinkForAppAuthorization(
                with: authorizationParameters,
                primacy: primacy
            )
            
            UIApplication.shared.open(universalLinkURL, options: [.universalLinksOnly: true]) { success in
                if !success { failureHandler() }
            }
        } catch {
            self.finish(attempt, with: .failure(error))
        }
    }

    private func performWebAuthorization(
        with url: URL,
        parentViewController parent: UIViewController,
        method: WebAuthorizationMethod,
        attempt: AuthorizationAttempt
    ) {
        if method == .webView {
            self.performWebAuthorizationUsingWebView(with: url, parentViewController: parent, attempt: attempt)
            return
        }

        if #available(iOS 13.0, *) {
            self.performWebAuthorizationUsingAuthenticationServices(with: url, parentViewController: parent, attempt: attempt)
        } else {
            self.performWebAuthorizationUsingSafariServices(with: url, parentViewController: parent, attempt: attempt)
        }
    }

    private func performWebAuthorizationUsingWebView(
        with url: URL, parentViewController parent: UIViewController, attempt: AuthorizationAttempt
    ) {
        guard self.canPresentBrowser(from: parent, attempt: attempt) else { return }
        let controller = WebAuthorizationViewController(url: url, clientID: attempt.clientID) { [weak self, weak attempt] result in
            guard let self, let attempt, self.canHandleCallback(for: attempt) else { return }
            attempt.webViewController = nil
            self.handleBrowserResult(result, attempt: attempt)
        }
        attempt.webViewController = controller
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .fullScreen
        parent.present(navigationController, animated: true)
    }

    @available(iOS 13.0, *)
    private func performWebAuthorizationUsingAuthenticationServices(
        with url: URL, parentViewController parent: UIViewController, attempt: AuthorizationAttempt
    ) {
        attempt.presentationController = parent
        let authenticationSession = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: URLUtilities.urlSchemeDefinedBySDK(forAppWith: attempt.clientID)
        ) { [weak self, weak attempt] url, error in
            guard let self, let attempt, self.canHandleCallback(for: attempt) else { return }
            attempt.presentationController = nil
            attempt.webAuthenticationSession = nil
            if let url {
                self.handleBrowserResult(.success(url), attempt: attempt)
            } else {
                self.finish(attempt, with: .failure(error ?? CoreLoginSDKError.userClosedWebViewController))
            }
        }
        authenticationSession.presentationContextProvider = self
        attempt.webAuthenticationSession = authenticationSession
        if !authenticationSession.start() {
            self.finish(attempt, with: .failure(CoreLoginSDKError.couldntStartWebAuthenticationSession))
        }
    }

    private func performWebAuthorizationUsingSafariServices(
        with url: URL, parentViewController parent: UIViewController, attempt: AuthorizationAttempt
    ) {
        guard self.canPresentBrowser(from: parent, attempt: attempt) else { return }
        let safariViewController = SFSafariViewController(url: url)
        safariViewController.delegate = self
        safariViewController.modalPresentationStyle = .overFullScreen
        attempt.safariViewController = safariViewController
        parent.present(safariViewController, animated: true)
    }

    private func canPresentBrowser(from parent: UIViewController, attempt: AuthorizationAttempt) -> Bool {
        guard parent.viewIfLoaded?.window != nil, parent.presentedViewController == nil, !parent.isBeingDismissed else {
            self.finish(attempt, with: .failure(CoreLoginSDKError.couldntPresentWebAuthorization))
            return false
        }
        return true
    }

    private func handleBrowserResult(_ result: Result<URL, any Error>, attempt: AuthorizationAttempt) {
        do {
            try self.handleCallback(result.get(), component: .query, expectedAttempt: attempt)
        } catch {
            self.finish(attempt, with: .failure(error))
        }
    }

    private func requestToken(with code: String, attempt: AuthorizationAttempt) throws {
        let requestComponents = TokenRequestComponents(code: code, codeVerifier: attempt.codeVerifier, clientID: attempt.clientID)
        try self.httpClient.executeRequest(
            with: requestComponents,
            onSuccess: { [weak self, weak attempt] token in
                guard let self, let attempt, self.attemptsByState[attempt.state] === attempt else { return }
                do {
                    try self.requestJWT(with: token, attempt: attempt)
                } catch {
                    self.finish(attempt, with: .failure(error))
                }
            },
            onFailure: { [weak self, weak attempt] error in
                guard let self, let attempt else { return }
                self.finish(attempt, with: .failure(error))
            }
        )
    }

    private func requestJWT(with token: String, attempt: AuthorizationAttempt) throws {
        let requestComponents = JWTRequestComponents(token: token)
        try self.httpClient.executeRequest(
            with: requestComponents,
            onSuccess: { [weak self, weak attempt] jwt in
                guard let self, let attempt, self.attemptsByState[attempt.state] === attempt else { return }
                let result = LoginResult(token: token, jwt: jwt)
                if attempt.canSaveResult {
                    do {
                        try SpecializedStorages.loginResultStorage(clientID: attempt.clientID).save(object: result.asDictionary)
                    } catch {
                        self.finish(attempt, with: .failure(error))
                        return
                    }
                }
                self.finish(attempt, with: .success(result))
            },
            onFailure: { [weak self, weak attempt] error in
                guard let self, let attempt else { return }
                self.finish(attempt, with: .failure(error))
            }
        )
    }

    private func finish(
        _ attempt: AuthorizationAttempt,
        with result: Result<LoginResult, any Error>,
        notifiesLegacyObservers: Bool = true
    ) {
        guard attemptsByState[attempt.state] === attempt else { return }
        attemptsByState[attempt.state] = nil
        if attempt.acceptsCallback {
            try? StatesManager.remove(state: attempt.state, clientID: attempt.clientID)
        }
        self.dismissBrowser(for: attempt)
        if attempt.completion != nil || notifiesLegacyObservers {
            self.deliver(result, to: attempt.completion)
        }
    }

    private func dismissBrowser(for attempt: AuthorizationAttempt) {
        let webViewController = attempt.webViewController
        attempt.webViewController = nil
        webViewController?.cancelAuthorization()
        let safariViewController = attempt.safariViewController
        attempt.safariViewController = nil
        safariViewController?.dismiss(animated: true)
        let webAuthenticationSession = attempt.webAuthenticationSession
        attempt.webAuthenticationSession = nil
        attempt.presentationController = nil
        webAuthenticationSession?.cancel()
    }

    private func deliver(
        _ result: Result<LoginResult, any Error>,
        to completion: ((Result<LoginResult, any Error>) -> Void)?
    ) {
        if let completion {
            completion(result)
        } else {
            self.observersController.notifyLoginDidFinish(with: result)
        }
    }

    public func getLatestState() -> String? {
        self.onMainThread { self.latestState }
    }

    private func onMainThread<T>(_ action: () throws -> T) rethrows -> T {
        if Thread.isMainThread { return try action() }
        return try DispatchQueue.main.sync(execute: action)
    }
}

// MARK: Safari view controller delegate

extension YandexLoginSDK: SFSafariViewControllerDelegate {
    
    public func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
        guard let attempt = attemptsByState.values.first(where: { $0.safariViewController === controller }) else { return }
        attempt.safariViewController = nil
        self.finish(attempt, with: .failure(CoreLoginSDKError.userClosedWebViewController))
    }
    
}

// MARK: Providing web authentiation presentation context

@available(iOS 13.0, *)
extension YandexLoginSDK: ASWebAuthenticationPresentationContextProviding {
    
    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let attempt = attemptsByState.values.first { $0.webAuthenticationSession === session }
        return attempt?.presentationController?.view.window ?? ASPresentationAnchor()
    }
    
}
