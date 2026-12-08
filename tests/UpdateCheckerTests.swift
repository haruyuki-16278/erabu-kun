import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
enum UpdateCheckerTests {
    static func main() {
        let url = URL(string: "https://api.github.com/repos/haruyuki-16278/erabu-kun/releases/latest")!
        let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let error = HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: nil)!

        func check(_ tag: String, _ current: String, _ expected: String?) {
            let data = try! JSONSerialization.data(withJSONObject: ["tag_name": tag])
            let actual = UpdateChecker.newerVersion(data: data, response: ok, currentVersion: current)
            precondition(actual == expected, "\(tag) vs \(current): expected \(String(describing: expected)), got \(String(describing: actual))")
        }

        check("v2026.12.08-42", "2026.12.07", "2026.12.08")
        check("v2027.01.01", "2026.12.31", "2027.01.01")
        check("v2026.12.08-42", "2026.12.08", nil)
        check("v2026.12.08-42", "2026.12.09", nil)
        check("v2026.12.08-42", "1.0.2", "2026.12.08")
        check("v2026.02.29-1", "2026.02.01", nil)
        check("v2026.12.08-0", "2026.12.07", nil)
        check("v2026.12.08-01", "2026.12.07", nil)
        check("v2026.12.08-beta", "2026.12.07", nil)
        check("v2026.12.08-1", "invalid", nil)

        let valid = Data(#"{"tag_name":"v2026.12.08-42"}"#.utf8)
        precondition(UpdateChecker.newerVersion(data: valid, response: error, currentVersion: "2026.12.07") == nil)
        precondition(UpdateChecker.newerVersion(data: Data("invalid".utf8), response: ok, currentVersion: "2026.12.07") == nil)
        precondition(UpdateChecker.newerVersion(data: Data(#"{}"#.utf8), response: ok, currentVersion: "2026.12.07") == nil)
        print("UpdateChecker tests passed")
    }
}
