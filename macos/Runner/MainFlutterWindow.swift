import UserNotifications
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var scopedFolder: URL?
  private let reminders = TaskNotifications()

  deinit {
    scopedFolder?.stopAccessingSecurityScopedResource()
  }

  override func awakeFromNib() {
    if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
       let bundle = Bundle.main.bundleIdentifier,
       let path = try? String(contentsOf: support.appendingPathComponent(bundle + "/vault_path.txt"), encoding: .utf8),
       let data = UserDefaults.standard.data(forKey: "vault." + path) {
      var stale = false
      if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
         url.startAccessingSecurityScopedResource() {
        scopedFolder = url
      }
    }
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    minSize = NSSize(width: 400, height: 380)
    if let screen = NSScreen.main?.visibleFrame {
      setContentSize(NSSize(width: min(1250, screen.width * 0.90), height: min(850, screen.height * 0.86)))
      center()
    } else {
      setFrame(windowFrame, display: true)
    }
    setFrameAutosaveName("MementoWorkspace")

    RegisterGeneratedPlugins(registry: flutterViewController)
    WorkspaceTools.install(flutterViewController)
    reminders.install(on: flutterViewController.engine.binaryMessenger)

    let channel = FlutterMethodChannel(name: "memento/vault", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let window = self else { result(nil); return }
      if call.method == "choose" {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Выбрать хранилище"
        panel.beginSheetModal(for: window) { response in
          guard response == .OK, let url = panel.url else { result(nil); return }
          do {
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: "vault." + url.path)
            result(url.path)
          } catch {
            result(FlutterError(code: "bookmark", message: error.localizedDescription, details: nil))
          }
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    super.awakeFromNib()
  }
}

final class TaskNotifications: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()

  static func request(id: String, title: String, note: String, date: Date) -> UNNotificationRequest {
    let fields = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = note
    content.sound = .default
    let trigger = UNCalendarNotificationTrigger(dateMatching: fields, repeats: false)
    return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
  }

  func install(on messenger: FlutterBinaryMessenger) {
    center.delegate = self
    let channel = FlutterMethodChannel(name: "memento/reminders", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "replace",
            let rows = call.arguments as? [[String: Any]] else {
        result(FlutterMethodNotImplemented)
        return
      }
      Task { @MainActor in
        do {
          let pending = await self.center.pendingNotificationRequests()
          let existing = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0) })
          let ids = Set(rows.compactMap { $0["id"] as? String })
          let obsolete = pending.map(\.identifier).filter { $0.hasPrefix("memento.") && !ids.contains($0) }
          if !obsolete.isEmpty {
            self.center.removePendingNotificationRequests(withIdentifiers: obsolete)
          }
          if rows.isEmpty { result(nil); return }
          guard try await self.center.requestAuthorization(options: [.alert, .sound]) else {
            self.center.removePendingNotificationRequests(withIdentifiers: Array(ids))
            result(FlutterError(code: "denied", message: "Notifications disabled", details: nil))
            return
          }
          for row in rows {
            guard let id = row["id"] as? String, let title = row["title"] as? String,
                  let note = row["note"] as? String, let time = row["time"] as? NSNumber else { continue }
            let date = Date(timeIntervalSince1970: time.doubleValue / 1000)
            guard date > Date() else { continue }
            if let old = existing[id],
               old.content.title == title, old.content.body == note,
               let previous = old.trigger as? UNCalendarNotificationTrigger,
               previous.nextTriggerDate() == date {
              continue
            }
            try await self.center.add(Self.request(id: id, title: title, note: note, date: date))
          }
          result(nil)
        } catch {
          result(FlutterError(code: "schedule", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
                              willPresent notification: UNNotification,
                              withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    #if DEBUG
    NotificationCenter.default.post(name: Notification.Name("MementoWillPresent"),
                                    object: notification.request.identifier)
    #endif
    completion([.banner, .sound])
  }
}
