import XCTest
@testable import AntigravityRemote

final class AntigravityRemoteTests: XCTestCase {
    func testNormalizeBaseURL() {
        XCTAssertEqual(BridgeClient.normalizeBaseURL("192.168.1.5:8765/"), "http://192.168.1.5:8765")
        XCTAssertEqual(BridgeClient.normalizeBaseURL("https://agy.example.com///"), "https://agy.example.com")
        XCTAssertEqual(BridgeClient.normalizeBaseURL("  http://100.64.0.2:8765  "), "http://100.64.0.2:8765")
    }

    func testMakeRequestAttachesAuthHeaderAndJSONBody() throws {
        let client = BridgeClient(baseURLString: "192.168.1.9:8765", token: "secret-abc")
        let req = try client.makeRequest(path: "/api/remote-control", method: "POST", body: ["action": "start"])
        XCTAssertEqual(req.url?.absoluteString, "http://192.168.1.9:8765/api/remote-control")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-AGY-Token"), "secret-abc")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertNotNil(req.httpBody)
    }

    func testCLILaunchConfigSerializesAllOfficialFlags() {
        var cfg = CLILaunchConfig()
        cfg.prompt = "/plan audit auth"
        cfg.cwd = "/Users/zeuik/stoat-keyboard"
        cfg.model = "pro"
        cfg.effort = "high"
        cfg.mode = "plan"
        cfg.agent = "reviewer"
        cfg.resumeLast = true
        cfg.sandbox = true
        cfg.remoteControl = true
        cfg.outputFormat = "stream-json"
        cfg.addDirsText = "/tmp/a, /tmp/b"

        let payload = cfg.toPayload()
        XCTAssertEqual(payload["prompt"] as? String, "/plan audit auth")
        XCTAssertEqual(payload["model"] as? String, "pro")
        XCTAssertEqual(payload["effort"] as? String, "high")
        XCTAssertEqual(payload["mode"] as? String, "plan")
        XCTAssertEqual(payload["agent"] as? String, "reviewer")
        XCTAssertEqual(payload["resumeLast"] as? Bool, true)
        XCTAssertEqual(payload["sandbox"] as? Bool, true)
        XCTAssertEqual(payload["remoteControl"] as? Bool, true)
        XCTAssertEqual(payload["outputFormat"] as? String, "stream-json")
        XCTAssertEqual(payload["addDirs"] as? [String], ["/tmp/a", "/tmp/b"])
        XCTAssertTrue(cfg.previewCommand.contains("--remote-control"))
        XCTAssertTrue(cfg.previewCommand.contains("--sandbox"))
    }

    func testConversationDisplayTitleFallback() {
        let withTitle = AGYConversation(
            id: "abc",
            annotations: .init(title: "Custom Title", pinned: true, starred: false, archived: false, tags: []),
            state: .init(summary: "Auto Summary", runState: "RUN_STATE_RUNNING", updateTime: nil),
            source: nil
        )
        XCTAssertEqual(withTitle.displayTitle, "Custom Title")
        XCTAssertTrue(withTitle.isRunning)

        let withSummary = AGYConversation(
            id: "def",
            annotations: .init(title: "", pinned: false, starred: false, archived: false, tags: []),
            state: .init(summary: "Auto Summary", runState: "RUN_STATE_IDLE", updateTime: nil),
            source: nil
        )
        XCTAssertEqual(withSummary.displayTitle, "Auto Summary")
        XCTAssertFalse(withSummary.isRunning)
    }

    func testMarkdownParserHandlesCodeBlocksListsAndFileLinks() {
        let md = """
        ### 測試標題
        - 項目一 `inline`
        ```swift
        let x = 42
        ```
        見 [AppStore.swift](file:///Users/zeuik/AppStore.swift)
        """
        let blocks = MarkdownParser.parse(md)
        XCTAssertEqual(blocks.count, 4)
        if case .heading(let lvl, let t) = blocks[0] {
            XCTAssertEqual(lvl, 3)
            XCTAssertEqual(t, "測試標題")
        } else {
            XCTFail("Expected heading")
        }
        if case .codeBlock(let lang, let code) = blocks[2] {
            XCTAssertEqual(lang, "swift")
            XCTAssertEqual(code, "let x = 42")
        } else {
            XCTFail("Expected codeBlock")
        }
        XCTAssertEqual(AGYTimestampFormatter.relative("just now"), "just now")
    }

    @MainActor
    func testFailoverCandidatesOrderAndDeduplication() {
        let list = AppStore.failoverCandidates(
            primary: "http://your-mac.tailnet.ts.net:8765/",
            tsDNS: "your-mac.tailnet.ts.net",
            tsIP: "100.64.0.10",
            lanIP: "192.168.1.20"
        )
        XCTAssertEqual(list, [
            "http://your-mac.tailnet.ts.net:8765",
            "http://100.64.0.10:8765",
            "http://192.168.1.20:8765",
        ])
    }

    @MainActor
    func testFleetHostPersistenceAndMultiCLIEnginePayload() {
        let hosts = [
            FleetHost(id: "m1", label: "MacBook Pro", baseURL: "http://mbp.ts.net:8765", token: "tok1", defaultCwd: "/Users/zeuik"),
            FleetHost(id: "m2", label: "Mac mini", baseURL: "http://mini.ts.net:8765", token: "tok2", defaultCwd: "/srv/code"),
        ]
        let encoded = AppStore.encodeFleetHosts(hosts)
        let decoded = AppStore.decodeFleetHosts(encoded)
        XCTAssertEqual(decoded, hosts)

        var cfg = CLILaunchConfig()
        cfg.prompt = "check tests"
        cfg.engine = "claude"
        let payload = cfg.toPayload()
        XCTAssertEqual(payload["engine"] as? String, "claude")
    }
}
