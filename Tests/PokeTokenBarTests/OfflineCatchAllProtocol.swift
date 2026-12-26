import Foundation

/// Fails every http(s) request no other stub claimed, the way an offline machine would. A test that opens
/// `AppEnv.allowLiveFetchForTesting` registers this BEFORE its own stub (URLProtocol consults the latest
/// registration first), so a request the stub does not claim can never reach the real network.
final class OfflineCatchAllProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        ["http", "https"].contains(request.url?.scheme ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}
