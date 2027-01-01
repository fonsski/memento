import Cocoa
import FlutterMacOS
import WebKit
import UniformTypeIdentifiers

private final class WidgetData {
  let access: Set<String>
  let notes: [String: String]?
  let tasks: [[String: Any]]?
  let calendar: [String: [String: Any]]?
  private var matches: [String] = []
  private var scratch: UnsafeMutablePointer<CChar>?
  private var searches = 0

  init(_ data: [String: Any]) {
    access = Set(data["access"] as? [String] ?? [])
    notes = data["notes"] as? [String: String]
    tasks = data["items"] as? [[String: Any]]
    calendar = data["calendar"] as? [String: [String: Any]]
  }

  deinit { free(scratch) }

  // C copies each result into the bounded Lua heap before the next lookup.
  func lookup(_ field: String, _ index: Int, _ key: String) -> UnsafePointer<CChar>? {
    guard let value = get(field, index, key), !value.utf8.contains(0) else { return nil }
    free(scratch)
    scratch = strdup(value)
    return UnsafePointer(scratch)
  }

  private func get(_ field: String, _ index: Int, _ key: String) -> String? {
    switch field {
    case "notes.write", "tasks.write": return access.contains(field) ? "1" : nil
    case "notes.read": return notes == nil ? nil : "1"
    case "calendar.read": return calendar == nil ? nil : "1"
    case "tasks.read": return tasks == nil ? nil : "1"
    case "read": return notes?[key]
    case "search":
      if index == 0 {
        searches += 1
        guard searches <= 8, let notes else { return nil }
        matches = Array(notes.keys.sorted().lazy.filter {
          key.isEmpty || $0.localizedCaseInsensitiveContains(key) ||
            notes[$0]?.localizedCaseInsensitiveContains(key) == true
        }.prefix(100))
      }
      return matches.indices.contains(index) ? matches[index] : nil
    case "count": return (calendar?[key]?["count"] as? Int).map(String.init)
    case "daily": return calendar?[key]?["daily"] as? Bool == true ? "1" : nil
    default:
      guard let tasks, tasks.indices.contains(index) else { return nil }
      if field == "done" { return tasks[index][field] as? Bool == true ? "1" : "0" }
      return tasks[index][field] as? String
    }
  }
}

enum WorkspaceTools {
  static func readExtension(_ url: URL) throws -> [String: String] {
    guard url.pathExtension.lowercased()=="lua",
          try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else { throw CocoaError(.fileReadUnsupportedScheme) }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let data = try file.read(upToCount: 64001) ?? Data()
    guard data.count <= 64000, !data.contains(0),
          let source = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
    return ["name": url.deletingPathExtension().lastPathComponent, "source": source]
  }

  static func install(_ controller: FlutterViewController) {
    let registrar = controller.registrar(forPlugin: "WorkspaceTools")
    registrar.register(EmbedFactory(), withId: "memento/embed")
    let channel = FlutterMethodChannel(name: "memento/widgets", binaryMessenger: controller.engine.binaryMessenger)
    let queue = DispatchQueue(label: "memento.lua", qos: .userInitiated)
    channel.setMethodCallHandler { call, result in
      if call.method == "pickExtension" {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.allowedContentTypes = [UTType(filenameExtension: "lua") ?? .plainText]
        picker.begin { response in
          guard response == .OK, let url = picker.url else { result(nil); return }
          do { result(try readExtension(url)) }
          catch { result(FlutterError(code: "file", message: "Invalid Lua file", details: nil)) }
        }
        return
      }
      if call.method == "validate", let source = call.arguments as? String {
        queue.async {
          let valid = !source.utf8.contains(0) && validate_widget(source) == 1
          DispatchQueue.main.async { result(valid) }
        }
        return
      }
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
        let value = render(source, date: date, done: done, total: total,
                           event: args["event"] as? String ?? "",
                           state: args["state"] as? [String: Double] ?? [:], data: args)
        DispatchQueue.main.async {
          if let value { result(value) }
          else { result(FlutterError(code: "lua", message: "Invalid widget or quota exceeded", details: nil)) }
        }
      }
    }
  }

  static func render(_ source: String, date: String, done: Int32, total: Int32,
                     event: String = "", state: [String: Double] = [:], data: [String: Any] = [:]) -> [String: Any]? {
    func string<T>(_ bytes: T) -> String? {
      withUnsafeBytes(of: bytes) { buffer in
        String(bytes: buffer.prefix { $0 != 0 }, encoding: .utf8)
      }
    }
    guard state.count <= MAX_FIELDS else { return nil }
    var fields = Array(repeating: WidgetField(), count: Int(MAX_FIELDS))
    var controls = Array(repeating: WidgetControl(), count: Int(MAX_CONTROLS))
    for (index, pair) in state.enumerated() {
      let key = pair.key.utf8CString
      guard key.count <= 41, key.count > 1, !pair.key.utf8.contains(0), pair.value.isFinite else { return nil }
      withUnsafeMutableBytes(of: &fields[index].key) { $0.copyBytes(from: key.map { UInt8(bitPattern: $0) }) }
      fields[index].number = pair.value
    }
    guard !source.utf8.contains(0) else { return nil }
    var title = [CChar](repeating: 0, count: 512)
    var detail = [CChar](repeating: 0, count: 2048)
    var value = -1.0
    var action = WidgetAction()
    let ok = withExtendedLifetime(WidgetData(data)) { input in
      render_widget(source, date, done, total, &title, &detail, &value, event, &fields, &controls,
                    Unmanaged.passUnretained(input).toOpaque(), { context, field, index, key in
        guard let context, let field, let key, let text = String(validatingUTF8: key) else { return nil }
        return Unmanaged<WidgetData>.fromOpaque(context).takeUnretainedValue()
          .lookup(String(cString: field), Int(index), text)
      }, &action)
    }
    guard ok == 1,
          let name = String(validatingUTF8: title), let text = String(validatingUTF8: detail)
    else { return nil }
    var output: [String: Double] = [:]
    for field in fields {
      guard let key = string(field.key), !key.isEmpty else { break }
      output[key] = field.number
    }
    var items: [[String: Any]] = []
    for control in controls {
      guard let id = string(control.id), !id.isEmpty else { break }
      guard let label = string(control.label) else { return nil }
      items.append(["kind": control.toggle == 1 ? "toggle" : "button", "id": id,
                    "label": label, "active": control.active == 1])
    }
    var response: [String: Any] = ["controls": items, "state": output, "kind": value < 0 ? "text" : "progress", "title": name, "detail": text, "value": value]
    guard let kind = string(action.kind), let target = string(action.target),
          let body = withUnsafePointer(to: &action, { String(validatingUTF8: widget_action_text($0)) }) else { return nil }
    if !kind.isEmpty {
      response["action"] = ["kind": kind, "target": target, "text": body]
    }
    return response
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
