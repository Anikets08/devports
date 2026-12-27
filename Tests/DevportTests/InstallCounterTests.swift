import Foundation
import Testing
@testable import Devports

@Suite("Install count")
struct InstallCounterTests {
    private actor Server {
        var status: Int
        private(set) var requests: [URLRequest] = []
        init(status: Int) { self.status = status }
        func set(status: Int) { self.status = status }
        func reply(_ request: URLRequest) -> URLResponse {
            requests.append(request)
            return HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        }
    }

    private func withCounter(status: Int, _ body: (InstallCounter, Server, UserDefaults) async -> Void) async {
        let suite = "InstallCounterTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let server = Server(status: status)
        await body(InstallCounter(defaults: defaults, send: { await server.reply($0) }), server, defaults)
        defaults.removePersistentDomain(forName: suite)
    }

    @Test("Counts a Mac once and sends nothing about it")
    func once() async {
        await withCounter(status: 204) { counter, server, _ in
            await counter.countOnce()
            await counter.countOnce()
            let requests = await server.requests
            #expect(requests.count == 1)
            #expect(requests.first?.httpMethod == "POST")
            #expect(requests.first?.httpBody == nil)
            #expect(requests.first?.allHTTPHeaderFields == ["User-Agent": "Devports"])
        }
    }

    @Test("Tries again at the next launch after a failure")
    func retry() async {
        await withCounter(status: 503) { counter, server, _ in
            await counter.countOnce()
            await server.set(status: 204)
            await counter.countOnce()
            await counter.countOnce()
            #expect(await server.requests.count == 2)
        }
    }

    @Test("Sends nothing when turned off")
    func skipped() async {
        await withCounter(status: 204) { counter, server, defaults in
            defaults.set(true, forKey: InstallCounter.skipKey)
            await counter.countOnce()
            #expect(await server.requests.isEmpty)
        }
    }
}
