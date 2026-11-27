import SafariServices
import SwiftUI
import UIKit
import WebKit

/// UIKit tactile haptic helpers exposed to SwiftUI views.
enum HapticBridge {
    @MainActor
    static func lightImpact() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// UIKit Share Sheet bridge (`UIActivityViewController`).
struct ShareSheetBridge: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// UIKit `SFSafariViewController` bridge to launch the Web Admin Panel inside the app.
struct SafariViewBridge: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let vc = SFSafariViewController(url: url)
        vc.preferredControlTintColor = UIColor(red: 0.48, green: 0.24, blue: 0.11, alpha: 1.0)
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

/// Integrated WKWebView Payment Gateway Checkout bridge.
struct PaymentWebViewBridge: UIViewControllerRepresentable {
    let url: URL
    let onCallback: (_ status: String, _ method: String, _ txnID: String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCallback: onCallback)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let webVC = PaymentWebViewController(url: url, delegate: context.coordinator)
        let nav = UINavigationController(rootViewController: webVC)
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onCallback: (_ status: String, _ method: String, _ txnID: String) -> Void

        init(onCallback: @escaping (_ status: String, _ method: String, _ txnID: String) -> Void) {
            self.onCallback = onCallback
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url, url.scheme == "cafeai", url.host == "payment-callback" {
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let status = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? "cancelled"
                let method = components?.queryItems?.first(where: { $0.name == "method" })?.value ?? ""
                let txn = components?.queryItems?.first(where: { $0.name == "txn" })?.value ?? ""
                decisionHandler(.cancel)
                DispatchQueue.main.async {
                    self.onCallback(status, method, txn)
                }
                return
            }
            decisionHandler(.allow)
        }
    }

    private final class PaymentWebViewController: UIViewController {
        private let url: URL
        private weak var navDelegate: WKNavigationDelegate?
        private var webView: WKWebView!

        init(url: URL, delegate: WKNavigationDelegate) {
            self.url = url
            self.navDelegate = delegate
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "Secure Payment"
            view.backgroundColor = .systemBackground
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                barButtonSystemItem: .cancel,
                target: self,
                action: #selector(cancelTapped)
            )
            webView = WKWebView(frame: view.bounds)
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            webView.navigationDelegate = navDelegate
            view.addSubview(webView)
            webView.load(URLRequest(url: url))
        }

        @objc private func cancelTapped() {
            if let coord = navDelegate as? Coordinator {
                coord.webView(webView, decidePolicyFor: DummyCancelAction()) { _ in }
            }
            dismiss(animated: true)
        }
    }
}

private final class DummyCancelAction: WKNavigationAction {
    override var request: URLRequest {
        URLRequest(url: URL(string: "cafeai://payment-callback?status=cancelled")!)
    }
}
