import AppKit
import EventKit
import JavaScriptCore
import UniformTypeIdentifiers

struct ImportError: Error { let message: String }
struct Lesson: Decodable {
    let uid, title, location, notes: String
    let start, end: Double
    var from: Date { Date(timeIntervalSince1970: start / 1000) }
    var to: Date { Date(timeIntervalSince1970: end / 1000) }
}
struct Schedule: Decodable {
    let term, ics, label, warning: String
    let events: [Lesson]
}

func convert(_ data: Data, now: Date = Date()) throws -> Schedule {
    let js = JSContext()!
    js.evaluateScript(resource("calendar"))
    let input = try JSONSerialization.jsonObject(with: data)
    let value = js.objectForKeyedSubscript("currentSchedule")?.call(withArguments: [input, now.timeIntervalSince1970 * 1000])
    if let exception = js.exception { throw ImportError(message: exception.toString()) }
    guard let dict = value?.toDictionary() else { throw ImportError(message: "无法解析课表") }
    return try JSONDecoder().decode(Schedule.self, from: JSONSerialization.data(withJSONObject: dict))
}

@discardableResult
func prompt(_ title: String, _ detail: String, _ buttons: [String]) -> NSApplication.ModalResponse {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = detail
    for label in buttons { alert.addButton(withTitle: label) }
    return alert.runModal()
}

func showError(_ text: String) { prompt("课表导入", text, ["好"]) }

func saveFile(_ schedule: Schedule, _ done: @escaping () -> Void) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "SEU-\(schedule.term).ics"
    panel.allowedContentTypes = [UTType(filenameExtension: "ics")!]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
        try schedule.ics.write(to: url, atomically: true, encoding: .utf8)
        if prompt("课表已保存", "可传到手机导入，或在 Mac 的日历中选择目标日历。", ["显示文件","打开日历"]) == .alertSecondButtonReturn,
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, _ in
                DispatchQueue.main.async { done() }
            }
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        done()
    } catch { showError("无法保存文件，请检查目标文件夹权限。") }
}

func insert(_ schedule: Schedule, into store: EKEventStore) throws -> Int {
    let name = "东南大学课表"
    guard let source = store.defaultCalendarForNewEvents?.source else {
        throw ImportError(message: "未找到默认日历账户。")
    }
    let calendar: EKCalendar
    if let existing = store.calendars(for: .event).first(where: {
        $0.title == name && $0.source.sourceIdentifier == source.sourceIdentifier && $0.allowsContentModifications
    }) {
        calendar = existing
    } else {
        calendar = EKCalendar(for: .event, eventStore: store)
        calendar.source = source
        calendar.title = name
        try store.saveCalendar(calendar, commit: true)
    }
    let query = store.predicateForEvents(withStart: schedule.events.first!.from,
        end: schedule.events.map(\.to).max()!, calendars: [calendar])
    let existing = store.events(matching: query)
    var added = 0
    for lesson in schedule.events {
        let marker = "SEU-ID: " + lesson.uid
        if existing.contains(where: {
            $0.notes?.hasSuffix(marker) == true ||
            ($0.title == lesson.title && $0.startDate == lesson.from && $0.endDate == lesson.to)
        }) { continue }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = lesson.title
        event.startDate = lesson.from
        event.endDate = lesson.to
        event.location = lesson.location
        event.timeZone = TimeZone(identifier: "Asia/Shanghai")
        event.notes = lesson.notes + "\n" + marker
        try store.save(event, span: .thisEvent, commit: false)
        added += 1
    }
    if added > 0 { try store.commit() }
    return added
}

func presentImport(_ schedule: Schedule, done: @escaping () -> Void) throws {
    let fmt = DateFormatter()
    fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
    fmt.dateFormat = "yyyy-MM-dd HH:mm"
    let list = schedule.events
    let sample = list.prefix(3).map { fmt.string(from: $0.from) + "  " + $0.title }.joined(separator: "\n")
    let choice = prompt("\(schedule.label) · 共 \(list.count) 次课",
        "\(sample)\n\(schedule.warning)\n直接添加会申请完整日历访问权限，在默认账户的“东南大学课表”中跳过已有课程。保存文件无需授权。",
        ["直接添加到日历", "保存 .ics", "返回"])
    if choice == .alertSecondButtonReturn { saveFile(schedule, done); return }
    guard choice == .alertFirstButtonReturn else { return }
    let store = EKEventStore()
    let window = NSApp.mainWindow
    window?.ignoresMouseEvents = true
    store.requestFullAccessToEvents { granted, _ in
        DispatchQueue.main.async {
            window?.ignoresMouseEvents = false
            do {
                guard granted else { throw ImportError(message: "未获得完整日历访问权限。") }
                let added = try insert(schedule, into: store)
                prompt("已添加 \(added) 次课，跳过 \(list.count - added) 次",
                       "请在日历中查看“东南大学课表”。", ["完成"])
                done()
            } catch {
                store.reset()
                let reason = (error as? ImportError)?.message ?? error.localizedDescription
                if prompt("无法直接添加", reason + " 可以改为导出文件。", ["保存 .ics","返回"]) == .alertFirstButtonReturn {
                    saveFile(schedule, done)
                }
            }
        }
    }
}
