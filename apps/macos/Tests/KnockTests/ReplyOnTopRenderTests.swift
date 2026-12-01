import AppKit
import SwiftUI
import Testing
@testable import Knock

/// Evidence only (docs/decisions/2026-12-01-reply-on-top-variant.md, task 4): `KNOCK_RENDER_DIR=<folder> swift test
/// --filter ReplyOnTopRenderTests` draws the case pane of each state, light and dark, into PNGs. Without the variable
/// each test does nothing.
@MainActor
@Suite(.serialized)
struct ReplyOnTopRenderTests {
    private var folder: URL? {
        ProcessInfo.processInfo.environment["KNOCK_RENDER_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private static func at(_ hhmm: String) -> String { "2026-12-01T\(hhmm):00.000Z" }

    private static let prior = [
        Option(id: "a", label: "Approve the plan: 9 single posts, one every 3 or 4 days.", title: "Approve",
               pros: ["The plan is ready"], cons: ["Videos are long"]),
        Option(id: "b", label: "Comment on the lines in the plan.", title: "Request changes"),
        Option(id: "c", label: "Keep the essay post on 12 Dec.", title: "Keep the essay"),
    ]
    private static let current = [
        Option(id: "a", label: "Approve the plan: 9 single posts, Tue and Fri, each video 30 s or less.", title: "Approve",
               pros: ["The plan is ready", "Short videos"], cons: ["Less room to explain"]),
        Option(id: "b", label: "Comment on the lines in the plan.", title: "Request changes"),
        Option(id: "c", label: "Drop the essay post. The \"any agent\" post does more.", title: "Drop the essay"),
    ]

    private static func detail(options: [Option], prior: [Option], comment: String, answer: String) -> CaseDetail {
        let item = Case(
            id: "c1", taskId: "t1", kind: .question,
            title: "Do you approve the December plan: 9 single posts, each with a video of 30 s or less?",
            need: "Approve the plan, or say what to change.", why: "The first post goes out on 2 Dec.",
            recommendation: "a", recommendationWhy: "It has your changes in it.",
            options: options, status: .needsYou, hasArtifact: false,
            latestReplyId: "r1", latestReplyAt: at("09:49"), latestReplyMessage: comment,
            updateCount: 2, latestUpdateAt: at("09:58"), latestUpdateMessage: answer,
            createdAt: at("09:00"), updatedAt: at("09:58"),
            firstOptions: prior, firstRecommendation: "a", priorOptions: prior,
            optionsUpdatedAt: at("09:58"), optionsSeq: 1)
        let messages = [
            Message(id: "m1", caseId: "c1", role: .agent, text: "Here is the December plan.", createdAt: at("09:00")),
            Message(id: "m2", caseId: "c1", role: .human, text: comment, createdAt: at("09:49")),
            Message(id: "m3", caseId: "c1", role: .agent, text: answer, createdAt: at("09:58")),
        ]
        return CaseDetail(
            case: item, task: KnockTask(id: "t1", name: "Waggle post plan", project: "waggle"),
            messages: messages, revisions: [], comments: [], replies: [], planRounds: nil)
    }

    private static let changed = detail(
        options: current, prior: prior,
        comment: "should be short 30s video, and we should plan 2 posts a week for december",
        answer: "- **Cadence:** 2 posts a week, Tue and Fri, 2 to 30 Dec.\n- **Launch:** now 30 s. The prompt, your face for 3 s, then the artifacts.\n- **Removed:** the essay post. The \"any agent\" post does more.")

    private static let same = detail(
        options: prior, prior: prior,
        comment: "why tuesday and friday and not monday?",
        answer: "Monday is full of weekly recaps. Tuesday and Friday keep 3 days between posts, so each video gets its own space.")

    private func render(_ name: String, _ detail: CaseDetail, dark: Bool) throws {
        guard let folder else { return }
        FontRegistration.registerBundledFonts()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel(
            client: KnockClient(socketPath: "/tmp/knock-nonexistent-\(UUID().uuidString).sock"), environment: isolatedKnockEnvironment(),
            bundleIdentifier: TestCopyEnvironment.releaseBundleIdentifier)
        model.setConnectionStateForTests(.connected)
        let (width, height): (CGFloat, CGFloat) = (420, 1300)
        let view = CasePaneDetailView(model: model, detail: detail)
            .frame(width: width, height: height)
            .background(Theme.Colors.win)
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: folder.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
        window.orderOut(nil)
    }

    @Test func replyCardWithChangedOptions() throws {
        for dark in [false, true] { try render("01-reply-card-changes", Self.changed, dark: dark) }
    }

    @Test func sameChoiceBanner() throws {
        for dark in [false, true] { try render("02-same-choice", Self.same, dark: dark) }
    }
}
