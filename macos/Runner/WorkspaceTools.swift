import Cocoa
import FlutterMacOS
import WebKit

enum WorkspaceTools {
  static func install(_ controller: FlutterViewController) {
    let registrar = controller.registrar(forPlugin: "WorkspaceTools")
    registrar.register(EmbedFactory(), withId: "memento/embed")
    let channel = FlutterMethodChannel(name: "memento/widgets", binaryMessenger: controller.engine.binaryMessenger)
    let queue = DispatchQueue(label: "memento.lua", qos: .userInitiated)
    channel.setMethodCallHandler { call, result in
      if call.method == "open", let text = call.arguments as? String,
         let url = EmbedView.remoteURL(text) {
        result(NSWorkspace.shared.open(url))
        return
      }
      guard call.method == "render", let args = call.arguments as? [String: Any],
            let source = args["source"] as? String, let date = args["date"] as? String,
            let done = args["done"] as? Int32, let total = args["total"] as? Int32
      else { result(FlutterMethodNotImplemented); return }
      queue.async {
        let value = render(source, date: date, done: done, total: total)
        DispatchQueue.main.async {
          if let value { result(value) }
          else { result(FlutterError(code: "lua", message: "Invalid widget or quota exceeded", details: nil)) }
        }
      }
    }
  }

  static func render(_ source: String, date: String, done: Int32, total: Int32) -> [String: Any]? {
    guard !source.utf8.contains(0) else { return nil }
    var title = [CChar](repeating: 0, count: 512)
    var detail = [CChar](repeating: 0, count: 2048)
    var value = -1.0
    guard render_widget(source, date, done, total, &title, &detail, &value) == 1,
          let name = String(validatingUTF8: title), let text = String(validatingUTF8: detail)
    else { return nil }
    return ["kind": value < 0 ? "text" : "progress", "title": name, "detail": text, "value": value]
  }
}

final class EmbedFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    EmbedView(args as? [String: String] ?? [:])
  }
}

final class EmbedView: NSView, WKNavigationDelegate {
  private let web: WKWebView
  private let remote: Bool
  private let failure = NSTextField(labelWithString: "Не удалось загрузить содержимое. Откройте оригинал.")
  static func remoteURL(_ text: String) -> URL? {
    guard let url = URL(string: text), url.scheme?.lowercased() == "https",
          url.user == nil, url.password == nil, let host = url.host, !host.isEmpty else { return nil }
    return url
  }

  init(_ args: [String: String]) {
    let url = Self.remoteURL(args["url"] ?? "")
    remote = url != nil
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = remote
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    web = WKWebView(frame: .zero, configuration: config)
    super.init(frame: .zero)
    web.navigationDelegate = self
    web.autoresizingMask = [.width, .height]
    addSubview(web)
    failure.isHidden = true
    failure.maximumNumberOfLines = 3
    failure.alignment = .center
    failure.autoresizingMask = [.width, .height]
    addSubview(failure)
    if let url { web.load(URLRequest(url: url)) }
    else {
      let html = args["html"] ?? ""
      let head = """
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
        <style>:root{color-scheme:light dark}body{font:15px -apple-system;padding:8px;overflow-wrap:anywhere}img{max-width:100%}</style>
        """
      web.loadHTMLString(head + html, baseURL: nil)
    }
  }
  required init?(coder: NSCoder) { nil }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    let target = action.request.url?.absoluteString ?? ""
    let allowed = target == "about:blank" || (remote && Self.remoteURL(target) != nil)
    decisionHandler(allowed && action.targetFrame != nil ? .allow : .cancel)
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    if (error as NSError).code != NSURLErrorCancelled { failure.isHidden = false }
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    failure.isHidden = true
  }
}
