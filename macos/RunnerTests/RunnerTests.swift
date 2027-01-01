import Cocoa
import FlutterMacOS
import XCTest
import UserNotifications
@testable import Memento

class RunnerTests: XCTestCase {
  @MainActor
  func testWorkspaceWindow() throws {
    let window = try XCTUnwrap(NSApp.windows.first { $0.contentViewController is FlutterViewController })
    XCTAssertTrue(window.styleMask.contains(.resizable))
    XCTAssertGreaterThanOrEqual(window.minSize.width, 400)
  }

  func testCalendarTrigger() throws {
    let time = Date(timeIntervalSince1970: 3800012400)
    let request = TaskNotifications.request(id: "example", title: "Подзадача", note: "Проект", date: time)
    let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
    XCTAssertEqual(trigger.nextTriggerDate(), time)
    XCTAssertFalse(trigger.repeats)
    XCTAssertEqual(request.content.title, "Подзадача")
  }

  @MainActor
  func testLiveReminder() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["MEMENTO_LIVE_REMINDER"] == "1")
    let center = UNUserNotificationCenter.current()
    let allowed = try await center.requestAuthorization(options: [.alert, .sound])
    guard allowed else { return XCTFail("Memento notifications denied by macOS") }
    NSApp.activate(ignoringOtherApps: true)
    let id = "test-" + UUID().uuidString
    defer {
      center.removePendingNotificationRequests(withIdentifiers: [id])
      center.removeDeliveredNotifications(withIdentifiers: [id])
    }
    let presented = expectation(forNotification: Notification.Name("MementoWillPresent"), object: nil) {
      ($0.object as? String) == id
    }
    let request = TaskNotifications.request(id: id, title: "Проверка напоминаний",
                                            note: "Тест Memento", date: Date().addingTimeInterval(6))
    try await center.add(request)
    let pending = await center.pendingNotificationRequests()
    XCTAssertTrue(pending.contains { $0.identifier == id })
    await fulfillment(of: [presented], timeout: 15)
  }

  func testReminderAcrossLaunches() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let token = env["MEMENTO_PROBE"], UUID(uuidString: token) != nil else {
      throw XCTSkip("Run tool/test_closed_reminder.sh")
    }
    let id = "test-" + token
    let center = UNUserNotificationCenter.current()
    if env["MEMENTO_PHASE"] == "schedule" {
      let allowed = try await center.requestAuthorization(options: [.alert, .sound])
      guard allowed else { return XCTFail("Notifications disabled") }
      let date = Date().addingTimeInterval(25)
      let request = TaskNotifications.request(id: id, title: "Проверка напоминания",
                                              note: "Memento закрыт", date: date)
      try await center.add(request)
      let pending = await center.pendingNotificationRequests()
      XCTAssertTrue(pending.contains { $0.identifier == id })
      print("Memento scheduled at \(date)")
      return
    }
    let start = try XCTUnwrap(Double(env["MEMENTO_CLOSED"] ?? ""))
    let end = try XCTUnwrap(Double(env["MEMENTO_REOPEN"] ?? ""))
    defer {
      center.removePendingNotificationRequests(withIdentifiers: [id])
      center.removeDeliveredNotifications(withIdentifiers: [id])
    }
    let delivered = await center.deliveredNotifications()
    let notification = try XCTUnwrap(delivered.first { $0.request.identifier == id })
    print("Memento delivered at \(notification.date)")
    XCTAssertGreaterThan(notification.date.timeIntervalSince1970, start)
    XCTAssertLessThan(notification.date.timeIntervalSince1970, end)
  }
}
