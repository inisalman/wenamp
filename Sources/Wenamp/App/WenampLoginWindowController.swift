import AppKit
import WebKit

/// Pure AppKit Google Sign-In window for YouTube Music authentication.
@MainActor
final class WenampLoginWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate {
    private let authService: AuthService
    private let accountService: AccountService
    private let webKitManager: WebKitManager
    private let onLoginComplete: @MainActor () -> Void

    private var webView: WKWebView?
    private var pollTask: Task<Void, Never>?
    private var didCompleteLogin = false
    private var loginAttemptID: LoginAttemptID?

    private static let loginURLString =
        "https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26hl%3Den%26next%3Dhttps%253A%252F%252Fmusic.youtube.com%252F"

    init(
        authService: AuthService,
        accountService: AccountService,
        webKitManager: WebKitManager,
        onLoginComplete: @escaping @MainActor () -> Void
    ) {
        self.authService = authService
        self.accountService = accountService
        self.webKitManager = webKitManager
        self.onLoginComplete = onLoginComplete

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 660),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sign in to YouTube Music — Wenamp"
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        self.didCompleteLogin = false
        self.authService.startLogin()
        self.loginAttemptID = self.authService.activeLoginAttemptID

        let configuration = self.webKitManager.createSessionSwitchWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.customUserAgent = WebKitManager.userAgent
        #if DEBUG
            webView.isInspectable = true
        #endif
        self.webView = webView
        self.window?.contentView = webView

        if let url = URL(string: Self.loginURLString) {
            webView.load(URLRequest(url: url))
        }

        self.showWindow(nil)
        self.window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        self.startLoginPolling()
    }

    private func startLoginPolling() {
        self.pollTask?.cancel()
        self.pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !self.didCompleteLogin else { return }
                await self.checkForSuccessfulLogin()
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
        Task { @MainActor [weak self] in
            guard let self, !self.didCompleteLogin else { return }
            if let host = webView.url?.host, host.contains("music.youtube.com") {
                await self.checkForSuccessfulLogin()
            }
        }
    }

    private func checkForSuccessfulLogin() async {
        guard !self.didCompleteLogin,
              let sapisid = await self.webKitManager.getSAPISID(),
              !sapisid.isEmpty
        else { return }

        self.didCompleteLogin = true
        self.pollTask?.cancel()
        self.pollTask = nil

        if let attemptID = self.loginAttemptID {
            _ = await self.authService.completeLoginAfterDraining(
                expectedAttemptID: attemptID,
                persistBeforeCommit: { [weak self] in
                    guard let self else { return nil }
                    _ = await self.webKitManager.forceBackupCookies()
                    return await self.webKitManager.getSAPISID()
                },
                persistFinalSession: { [weak self] in
                    guard let self else { return nil }
                    _ = await self.webKitManager.forceBackupCookies()
                    return await self.webKitManager.getSAPISID()
                },
                willPublishLogin: {}
            )
        } else {
            _ = await self.webKitManager.forceBackupCookies()
            await self.authService.checkLoginStatus()
        }

        self.accountService.authenticationIdentityDidChange()
        await self.accountService.fetchAccounts()
        self.window?.close()
        self.onLoginComplete()
    }

    func windowWillClose(_: Notification) {
        self.pollTask?.cancel()
        self.pollTask = nil
        if !self.didCompleteLogin {
            self.authService.cancelLoginIfNeeded(expectedAttemptID: self.loginAttemptID)
        }
    }
}
