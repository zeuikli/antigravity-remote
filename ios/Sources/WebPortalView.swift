import SwiftUI
import WebKit

/// Embedded Antigravity Web Portal (antigravity.google.com) powered by WKWebView
/// with persistent cookies, pure OLED black chrome, Desktop/Mobile UA toggle,
/// and quick presets.
struct WebPortalView: View {
    @EnvironmentObject private var store: AppStore
    @AppStorage("agy.webPortalURL") private var savedURL: String = "https://antigravity.google.com"
    @AppStorage("agy.webDesktopUA") private var useDesktopUA: Bool = false

    @State private var urlInput: String = ""
    @State private var activeURL: URL?
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var isLoading = false
    @State private var pageTitle = "antigravity.google.com"
    @State private var reloadTrigger = UUID()
    @State private var navAction: WebNavAction?

    enum WebNavAction: Equatable {
        case back, forward, reload
    }

    var body: some View {
        VStack(spacing: 0) {
            // Ultra-minimal pure-black web toolbar
            HStack(spacing: 8) {
                Button { navAction = .back } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 28, height: 28)
                }
                .disabled(!canGoBack)
                .foregroundStyle(canGoBack ? .white : AGYTheme.textMuted)

                Button { navAction = .forward } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 28, height: 28)
                }
                .disabled(!canGoForward)
                .foregroundStyle(canGoForward ? .white : AGYTheme.textMuted)

                HStack(spacing: 6) {
                    Image(systemName: isLoading ? "arrow.triangle.2.circlepath" : "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(AGYTheme.textSecondary)
                    TextField("antigravity.google.com", text: $urlInput)
                        .font(.caption.monospaced())
                        .foregroundStyle(.white)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.go)
                        .onSubmit { navigateTo(urlInput) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))

                Button { navAction = .reload } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 28, height: 28)
                        .foregroundStyle(.white)
                }

                Menu {
                    Button("官方 Antigravity 網頁版 (antigravity.google.com)") {
                        navigateTo("https://antigravity.google.com")
                    }
                    Button("官方文件 (antigravity.google/docs)") {
                        navigateTo("https://antigravity.google/docs/getting-started")
                    }
                    Button("Mac Bridge 狀態頁 (/health)") {
                        navigateTo(BridgeClient.normalizeBaseURL(store.baseURL) + "/health")
                    }
                    Divider()
                    Toggle("桌面版瀏覽器模式 (Desktop UA)", isOn: $useDesktopUA)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 28, height: 28)
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(AGYTheme.bg)

            if isLoading {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(AGYTheme.accentBlue)
            }

            AntigravityWKWebView(
                url: activeURL ?? URL(string: "https://antigravity.google.com")!,
                useDesktopUA: useDesktopUA,
                reloadTrigger: reloadTrigger,
                navAction: $navAction,
                canGoBack: $canGoBack,
                canGoForward: $canGoForward,
                isLoading: $isLoading,
                pageTitle: $pageTitle,
                currentURLText: $urlInput
            )
            .ignoresSafeArea(edges: .bottom)
        }
        .background(AGYTheme.bg.ignoresSafeArea())
        .onAppear {
            if savedURL == "https://antigravity.google" {
                savedURL = "https://antigravity.google.com"
            }
            if urlInput.isEmpty { urlInput = savedURL }
            if activeURL == nil { activeURL = URL(string: savedURL) }
        }
    }

    private func navigateTo(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "https://" + s
        }
        if let u = URL(string: s) {
            savedURL = s
            urlInput = s
            activeURL = u
            reloadTrigger = UUID()
        }
    }
}

private struct AntigravityWKWebView: UIViewRepresentable {
    let url: URL
    let useDesktopUA: Bool
    let reloadTrigger: UUID
    @Binding var navAction: WebPortalView.WebNavAction?
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    @Binding var isLoading: Bool
    @Binding var pageTitle: String
    @Binding var currentURLText: String

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        applyUA(wv)
        wv.load(URLRequest(url: url))
        context.coordinator.lastLoadedURL = url
        context.coordinator.lastTrigger = reloadTrigger
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        applyUA(wv)
        if context.coordinator.lastTrigger != reloadTrigger || context.coordinator.lastLoadedURL != url {
            context.coordinator.lastTrigger = reloadTrigger
            context.coordinator.lastLoadedURL = url
            wv.load(URLRequest(url: url))
        }
        if let action = navAction {
            DispatchQueue.main.async { navAction = nil }
            switch action {
            case .back: if wv.canGoBack { wv.goBack() }
            case .forward: if wv.canGoForward { wv.goForward() }
            case .reload: wv.reload()
            }
        }
    }

    private func applyUA(_ wv: WKWebView) {
        wv.customUserAgent = useDesktopUA
            ? "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
            : nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: AntigravityWKWebView
        var lastLoadedURL: URL?
        var lastTrigger: UUID?

        init(parent: AntigravityWKWebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
            sync(webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            sync(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            sync(webView)
        }

        private func sync(_ wv: WKWebView) {
            parent.canGoBack = wv.canGoBack
            parent.canGoForward = wv.canGoForward
            parent.pageTitle = wv.title ?? "antigravity.google.com"
            if let abs = wv.url?.absoluteString {
                parent.currentURLText = abs
            }
        }
    }
}
