//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI
import WebKit

/// Serial, offline-only WebKit rasterizer. One web view serves the whole timeline.
final class NitroKaTeXEngine: NSObject, WKNavigationDelegate {
    private(set) var webView: WKWebView?
    private var ready = false
    private var completion: ((NitroMathRenderer.Rendered?) -> Void)?
    private var draw: (() -> Void)?
    private var deadline: DispatchWorkItem?
    private var requestID = UUID()
    
    func render(_ expression: NitroMathExpression, fontSize: CGFloat, dark: Bool, scale: CGFloat) async -> NitroMathRenderer.Rendered? {
        await withCheckedContinuation { (continuation: CheckedContinuation<NitroMathRenderer.Rendered?, Never>) in
            let id = UUID()
            requestID = id
            completion = { continuation.resume(returning: $0) }
            let timeout = DispatchWorkItem { [weak self] in
                guard let self, self.requestID == id else { return }
                self.webView?.stopLoading()
                self.webView?.removeFromSuperview()
                self.webView = nil
                self.ready = false
                self.finish(nil, id: id)
            }
            deadline = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
            if webView == nil {
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .nonPersistent()
                let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 4096, height: 1024), configuration: configuration)
                view.isOpaque = false
                view.backgroundColor = .clear
                view.scrollView.backgroundColor = .clear
                view.navigationDelegate = self
                view.isUserInteractionEnabled = false
                view.accessibilityElementsHidden = true
                webView = view
            }
            guard let view = webView else { finish(nil, id: id); return }
            // WebKit suspends animation frames off-window. Render behind the native root, never above the timeline.
            guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow) else { finish(nil, id: id); return }
            window.insertSubview(view, at: 0)
            draw = { [weak self, weak view] in
                guard let self, let view, self.requestID == id else { return }
                view.callAsyncJavaScript("return await window.renderMath(latex, display, fontSize, color);",
                                         arguments: ["latex": expression.latex, "display": expression.isBlock,
                                                     "fontSize": fontSize, "color": dark ? "#ffffff" : "#1b1d22"],
                                         in: nil, in: .page) { [weak self] result in
                    guard let self, self.requestID == id else { return }
                    guard case let .success(value) = result,
                          let metrics = value as? [String: Double],
                          let width = metrics["width"], let height = metrics["height"],
                          width.isFinite, height.isFinite, width > 0, height > 0,
                          width <= 4096, height <= 1024, width * height * scale * scale <= 4_000_000 else {
                        self.finish(nil, id: id)
                        return
                    }
                    self.capture(view, size: CGSize(width: width, height: height), descent: metrics["descent"] ?? 0, scale: scale, id: id)
                }
            }
            if ready {
                draw?()
            } else if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "NitroKaTeX") {
                view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                finish(nil, id: id)
            }
        }
    }
    
    private func capture(_ view: WKWebView, size: CGSize, descent: CGFloat, scale: CGFloat, id: UUID) {
        let configuration = WKPDFConfiguration()
        configuration.rect = CGRect(origin: .zero, size: size)
        // PDF captures WebKit layout without relying on asynchronous GPU compositing.
        view.createPDF(configuration: configuration) { [weak self] result in
            guard let self, self.requestID == id else { return }
            guard case let .success(data) = result,
                  let provider = CGDataProvider(data: data as CFData),
                  let document = CGPDFDocument(provider),
                  let page = document.page(at: 1) else { self.finish(nil, id: id); return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = false
            let bitmap = UIGraphicsImageRenderer(size: size, format: format).image { context in
                context.cgContext.translateBy(x: 0, y: size.height)
                context.cgContext.scaleBy(x: 1, y: -1)
                context.cgContext.drawPDFPage(page)
            }
            self.finish(.init(image: bitmap, descent: descent), id: id)
        }
    }
    
    private func finish(_ result: NitroMathRenderer.Rendered?, id: UUID) {
        guard requestID == id else { return }
        deadline?.cancel()
        deadline = nil
        draw = nil
        webView?.removeFromSuperview()
        let callback = completion
        completion = nil
        callback?(result)
    }
    
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        ready = true
        draw?()
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        ready = false
        finish(nil, id: requestID)
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFail: navigation, withError: error)
    }
    
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        ready = false
        webView.removeFromSuperview()
        self.webView = nil
        finish(nil, id: requestID)
    }
    
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url?.isFileURL == true ? .allow : .cancel)
    }
}
