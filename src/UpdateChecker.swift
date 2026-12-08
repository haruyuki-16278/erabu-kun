import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum UpdateChecker {
    static let releasesURL = URL(string: "https://github.com/haruyuki-16278/erabu-kun/releases/latest")!
    private static let apiURL = URL(string: "https://api.github.com/repos/haruyuki-16278/erabu-kun/releases/latest")!

    static func check(currentVersion: String, session: URLSession = .shared, completion: @escaping (String?) -> Void) {
        var request = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, error in
            guard error == nil, let data = data else {
                completion(nil)
                return
            }
            completion(newerVersion(data: data, response: response, currentVersion: currentVersion))
        }.resume()
    }

    static func newerVersion(data: Data, response: URLResponse?, currentVersion: String) -> String? {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data),
              release.tagName.range(of: #"^v[0-9]{4}\.[0-9]{2}\.[0-9]{2}(-[1-9][0-9]*)?$"#, options: .regularExpression) != nil,
              let current = components(currentVersion) else { return nil }

        let version = String(release.tagName.dropFirst().prefix(10))
        guard let latest = components(version), validDate(latest),
              latest.lexicographicallyPrecedes(current) == false, latest != current else { return nil }
        return version
    }

    private struct Release: Decodable {
        let tagName: String

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
        }
    }

    private static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }) else {
            return nil
        }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }

    private static func validDate(_ parts: [Int]) -> Bool {
        guard parts[0] > 0 else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dateParts = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = calendar.date(from: dateParts) else { return false }
        let actual = calendar.dateComponents([.year, .month, .day], from: date)
        return actual.year == parts[0] && actual.month == parts[1] && actual.day == parts[2]
    }
}
