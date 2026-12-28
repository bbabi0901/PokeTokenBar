import Foundation

/// "Report a problem" in Settings: a prefilled new-issue page in this fork. The app sends nothing itself.
enum ProblemReport {
    static let newIssueAddress = AppIdentity.repositoryURL + "/issues/new"

    static func issueURL(title: String, body: String) -> URL? {
        guard var components = URLComponents(string: newIssueAddress) else { return nil }
        components.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body)]
        // URLComponents leaves '+' as is, and GitHub reads a raw '+' as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
