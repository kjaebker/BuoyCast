import SwiftUI
import WebKit

/// The Pi's dashboard, full screen, with a native screen when it can't load.
struct DashboardView: View {
    let url: URL
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var prefs: Preferences
    @State private var loadError: String?
    @State private var reloadToken = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            DashboardWebView(url: url, reloadToken: reloadToken, loadError: $loadError) {
                model.showingSettings = true
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .opacity(loadError == nil ? 1 : 0)

            if let loadError, !model.showNativeWorkout {
                UnreachableView(url: url, detail: loadError) {
                    self.loadError = nil
                    reloadToken += 1
                }
            }

            // The web view stays loaded underneath, so switching is instant.
            if model.showNativeWorkout {
                WorkoutScreen()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else if prefs.nativeWorkoutScreen && model.workoutState.isRunning {
                BackToWorkoutButton {
                    withAnimation(.snappy) { model.showWebDuringWorkout = false }
                }
            }
        }
        .animation(.snappy, value: model.showNativeWorkout)
    }
}

/// Shown over the web dashboard mid-workout, after "Show dashboard".
private struct BackToWorkoutButton: View {
    let action: () -> Void

    var body: some View {
        VStack {
            Button(action: action) {
                Label("Workout view", systemImage: "figure.rower")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 48)
                    .background(Capsule().fill(Theme.primary))
                    .foregroundStyle(Theme.background)
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            }
            .padding(.top, 64)
            Spacer()
        }
    }
}

private struct UnreachableView: View {
    let url: URL
    let detail: String
    let retry: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Can't reach BuoyCast").font(.title2.bold())
            Text("\(url.host() ?? url.absoluteString) didn't answer. Check that the Pi is on and on the same Wi-Fi.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text(detail).font(.footnote).foregroundStyle(.tertiary)
            Button(action: retry) {
                Text("Try again").font(.headline).frame(maxWidth: 280, minHeight: 64)
            }
            .buttonStyle(.borderedProminent)
            Button("Choose another rower") { model.forgetPi() }
                .frame(minHeight: 48)
        }
        .padding(32)
    }
}

/// `WKWebView` showing the dashboard. Pages on other hosts (Strava's login,
/// release notes) open in Safari. The dashboard can open the app's settings
/// with `window.webkit.messageHandlers.buoycast.postMessage({action: "openSettings"})`.
struct DashboardWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    @Binding var loadError: String?
    let openSettings: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.userContentController.add(WeakScriptHandler(context.coordinator), name: "buoycast")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.allowsBackForwardNavigationGestures = false
        #if DEBUG
        web.isInspectable = true
        #endif
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pulledToRefresh(_:)), for: .valueChanged)
        web.scrollView.refreshControl = refresh
        context.coordinator.lastReloadToken = reloadToken
        context.coordinator.webView = web
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            web.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: DashboardWebView
        var lastReloadToken = 0
        weak var webView: WKWebView?

        init(_ parent: DashboardWebView) { self.parent = parent }

        @objc func pulledToRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
            sender.endRefreshing()
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = action.request.url,
                  action.targetFrame?.isMainFrame ?? true,
                  let host = target.host(), host != parent.url.host(),
                  ["http", "https"].contains(target.scheme ?? "") else {
                decisionHandler(.allow)
                return
            }
            UIApplication.shared.open(target)
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.loadError = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            parent.loadError = error.localizedDescription
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any], body["action"] as? String == "openSettings" {
                parent.openSettings()
            }
        }
    }
}

/// Keeps `WKUserContentController` from retaining the coordinator.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
