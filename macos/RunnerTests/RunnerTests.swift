import WebKit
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
    let window = try XCTUnwrap(NSApp.windows.first { $0.contentViewController is FlutterViewController })
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    for _ in 0..<20 where !NSApp.isActive {
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    XCTAssertTrue(NSApp.isActive, "Foreground delivery requires an active window")
    XCTAssertTrue(center.delegate is TaskNotifications)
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
    XCTAssertTrue(NSApp.isActive, "Application lost focus during delivery")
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

extension RunnerTests {
  func testLuaWidget() {
    func run(_ source: String) -> [String: Any]? {
      WorkspaceTools.render(source, date: "2027-01-01", done: 2, total: 4)
    }
    let result = run("return memento.widget{kind='progress',title=memento.date,value=memento.tasks.done/memento.tasks.total}")
    XCTAssertEqual(result?["value"] as? Double, 0.5)
    XCTAssertEqual(result?["title"] as? String, "2027-01-01")
    XCTAssertNotNil(run("return {kind='text', title='Запись'}"))
    for source in ["while true do end", "local x='123'; while true do x=x..x end",
                   "return {kind='progress', title='x', value=0/0}", "return 2", "return io.open('x')",
                   "return os.execute('')", "return require('io')", "return debug.getinfo(1)"] {
      XCTAssertNil(run(source))
    }
  }

  func testExtensionFile() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("agenda.lua")
    try Data("return {}".utf8).write(to: file)
    XCTAssertEqual(try WorkspaceTools.readExtension(file)["source"], "return {}")
    for data in [Data([0xff]), Data([0]), Data(repeating: 65, count: 64001)] {
      try data.write(to: file)
      XCTAssertThrowsError(try WorkspaceTools.readExtension(file))
    }
    XCTAssertThrowsError(try WorkspaceTools.readExtension(dir))
    XCTAssertEqual(validate_widget("return {"), 0)
    XCTAssertEqual(validate_widget("while true do end"), 1)
  }

  func testTodayExample() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let source = try XCTUnwrap(WorkspaceTools.readExtension(root.appendingPathComponent("examples/today.lua"))["source"])
    let data: [String: Any] = [
      "notes": ["Дневник/2027-01-02":"План"],
      "items": [["title":"Проверка", "done":false, "start":"2027-01-02"]],
      "calendar":["2027-01-02":["count":1,"daily":true]],
      "access":["notes.write","tasks.write"]
    ]
    for (event, kind) in [("calendar","calendar.open"),("daily","calendar.daily"),
                          ("add","tasks.create"),("done","tasks.complete")] {
      let result = try XCTUnwrap(WorkspaceTools.render(source, date:"2027-01-02", done:0, total:1,
                                                       event:event, data:data))
      XCTAssertEqual((result["action"] as? [String:String])?["kind"],kind)
      XCTAssertEqual((result["controls"] as? [[String:Any]])?.count,4)
    }
    let restricted = WorkspaceTools.render(source, date:"2027-01-02", done:0, total:1)
    XCTAssertEqual((restricted?["controls"] as? [[String:Any]])?.count,0)
  }

  func testExtensionApi() {
    let data: [String: Any] = [
      "notes": ["A": "Река", "B": "Озеро"],
      "items": [["title": "Позвонить", "done": false, "start": "2027-01-02"]],
      "calendar": ["2027-01-02": ["count": 1, "daily": true]]
    ]
    func run(_ source: String, _ event: String = "") -> [String: Any]? {
      WorkspaceTools.render(source, date: "2027-01-02", done: 0, total: 1, event: event, data: data)
    }
    let code = """
      local n=memento.notes
      local task=memento.tasks.list()[1]
      local day=memento.calendar.on(task.start)
      if task.done or not day.daily or day.count~=1 or memento.api~=3 then return nil end
      return {kind='text',title=n.read(n.search("рек")[1]),detail=task.title,
              action={kind='tasks.complete',target=task.id}}
      """
    XCTAssertNil(run(code))
    let result = run(code, "click")
    XCTAssertEqual(result?["title"] as? String, "Река")
    XCTAssertEqual(result?["detail"] as? String, "Позвонить")
    XCTAssertEqual((result?["action"] as? [String:String])?["target"], "1")
    XCTAssertNil(run("for i=1,65 do memento.notes.read('A') end return {kind='text',title='a'}"))
    let hidden = WorkspaceTools.render("""
      if memento.notes or memento.tasks.list or memento.calendar then return nil end
      return {kind='text',title='ok'}
      """, date: "", done: 0, total: 0)
    XCTAssertEqual(hidden?["title"] as? String, "ok")
  }

  func testInteractivePanel() {
    func run(_ source: String) -> [String: Any]? {
      WorkspaceTools.render(source, date: "2027-01-01", done: 0, total: 0,
                            event: "inc", state: ["n": 3.5])
    }
    let result = run("""
      local s=memento.state
      if memento.event=='inc' then s.n=s.n+1 end
      return memento.panel{kind='text',title='Тест',controls={
        {kind='button',id='inc',label='Ещё'},
        {kind='toggle',id='on',label='Включить',active=s.n>4}}}
      """)
    XCTAssertEqual((result?["state"] as? [String: Double])?["n"], 4.5)
    let controls = result?["controls"] as? [[String: Any]]
    XCTAssertEqual(controls?.first?["label"] as? String, "Ещё")
    XCTAssertEqual(controls?.last?["active"] as? Bool, true)
    for code in ["memento.state.n=1/0", "memento.state.n={}", "memento.state['']=0",
                 "for i=1,17 do memento.state['a'..i]=i end",
                 "local c={kind='button',label='a',id='a'} return {title='x',kind='text',controls={c,c}}"] {
      XCTAssertNil(run("do " + code + " end return {kind='text',title='x'}"))
    }
  }

  @MainActor func testEmbedAddresses() {
    XCTAssertNotNil(EmbedView.remoteURL("https://example.org/"))
    for url in ["file:///tmp", "javascript:void(0)", "http://example.org", "https://a@b", "data:text/html,test"] {
      XCTAssertNil(EmbedView.remoteURL(url))
    }
  }
}

extension RunnerTests {
  @MainActor
  func testNativeHTMLBlock() async throws {
    let factory = EmbedFactory()
    XCTAssertNotNil(factory.createArgsCodec())
    let view = factory.create(withViewIdentifier: 1, arguments: ["html":"<title>Локальная заметка</title><p>Тест</p>"])
    view.frame = NSRect(x:0,y:0,width:420,height:240)
    let web = try XCTUnwrap(view.subviews.first as? WKWebView)
    XCTAssertFalse(web.configuration.defaultWebpagePreferences.allowsContentJavaScript)
    XCTAssertFalse(web.configuration.websiteDataStore.isPersistent)
    for _ in 0..<120 {
      if web.title == "Локальная заметка" { break }
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    XCTAssertEqual(web.title, "Локальная заметка")
    XCTAssertEqual(web.frame.width, 420)
  }
}
