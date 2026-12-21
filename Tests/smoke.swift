import Foundation

@main
struct Smoke {
    static func main() throws {
        let input = """
        {"term":"2026-2027-autumn","page_time_slots":{},"courses":[
          {"course_name":"示例课","location":"教学楼","teacher":"老师",
           "weekday":2,"weeks":[3],"start_section":1,"end_section":2,"course_code":null}
        ]}
        """
        let output = try convert(Data(input.utf8), now: Date(timeIntervalSince1970: 1795000000))
        precondition(output.events.count == 1)
        precondition(output.ics.contains("DTSTART:20260920T000000Z"))
        print("JavaScriptCore → Swift OK")
    }
}
