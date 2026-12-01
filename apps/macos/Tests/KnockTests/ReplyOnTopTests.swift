import Testing
import Foundation
@testable import Knock

/// docs/decisions/2026-12-01-reply-on-top-variant.md: the reply card, the inline option diff and the
/// "Same choice as before" note.
@MainActor
struct ReplyOnTopTests {
    private static let prior = [
        Option(id: "a", label: "Approve the plan as it is", title: "Approve"),
        Option(id: "b", label: "Comment on the lines in the plan", title: "Request changes"),
        Option(id: "c", label: "Drop the essay post", title: "Cut the essay"),
    ]

    private static func at(_ hhmm: String) -> String { "2026-12-01T\(hhmm):00.000Z" }

    /// Answered at 09:49 with `comment`; the agent updated at 09:58 with `options` (nil: a message-only update).
    private static func round(
        options: [Option]?, comment: String? = "should be short 30s video, and 2 posts a week",
        choice: String? = nil, status: CaseStatus = .needsYou, revisionAt: String? = nil
    ) -> Case {
        Case(
            id: "c1", taskId: "t1", kind: .question, title: "Approve the December plan?", need: "Pick", why: "Why",
            recommendation: "a", recommendationWhy: "Because",
            options: options ?? prior, status: status, hasArtifact: revisionAt != nil,
            latestReplyId: "r1", latestReplyAt: at("09:49"), latestReplyChoice: choice, latestReplyMessage: comment,
            updateCount: 2, latestUpdateAt: at("09:58"), latestUpdateMessage: "Cadence is now 2 posts a week.",
            revisionCount: revisionAt == nil ? nil : 2, latestRevisionAt: revisionAt,
            createdAt: at("09:00"), updatedAt: at("09:58"),
            firstOptions: prior, firstRecommendation: "a", priorOptions: options == nil ? [] : prior,
            optionsUpdatedAt: options == nil ? nil : at("09:58"), optionsSeq: options == nil ? 0 : 1)
    }

    private static let answer = [
        Message(id: "m1", caseId: "c1", role: .agent, text: "Old ask text.", createdAt: at("09:00")),
        Message(id: "m2", caseId: "c1", role: .agent, text: "Cadence: 2 posts a week, Tue and Fri.\nLaunch: now 30 s.", createdAt: at("09:58")),
    ]

    // MARK: Inline option diff (task 2)

    @Test func changesMatchByIdThenByTitle() {
        let current = [
            Option(id: "a", label: "Approve the plan as it is", title: "Approve"),          // same
            Option(id: "b2", label: "Comment on the lines in the plan", title: "Request changes"), // new id, same title
            Option(id: "c", label: "Drop the essay post", title: "Keep the essay"),         // title changed
            Option(id: "d", label: "Post 3 times a week", title: "Three a week"),           // new
        ]
        let changes = RoundChanges.compute(prior: Self.prior, current: current)
        #expect(changes.byOption["a"] == .same)
        #expect(changes.byOption["b2"] == .same)
        #expect(changes.byOption["c"] == .changed(oldTitle: "Cut the essay"))
        #expect(changes.byOption["d"] == .new)
        #expect(changes.removed.isEmpty)
        #expect(changes.count == 2)
    }

    @Test func aTextOnlyChangeHasNoOldTitleAndAGoneOptionCounts() {
        let current = [Option(id: "a", label: "Approve, with 30 s videos", title: "Approve")]
        let changes = RoundChanges.compute(prior: Self.prior, current: current)
        #expect(changes.byOption["a"] == .changed(oldTitle: nil))
        #expect(changes.removed == ["Request changes", "Cut the essay"])
        #expect(changes.count == 3)
        #expect(!changes.isUnchanged)
    }

    @Test func roundChangesOnlyWhileTheUpdateIsTheNews() {
        let current = [Option(id: "a", label: "Approve, with 30 s videos", title: "Approve")]
        #expect(Self.round(options: current).roundChanges != nil)
        #expect(Self.round(options: current, status: .waitingOnAgent).roundChanges == nil)
        #expect(Self.round(options: nil).roundChanges == nil)
    }

    // MARK: Reply card (task 1)

    @Test func replyCardShowsYourCommentAndTheFullAnswer() throws {
        let current = [Option(id: "a", label: "Approve, with 30 s videos", title: "Approve")] + Self.prior.dropFirst()
        let card = try #require(Self.round(options: Array(current)).replyOnTop(messages: Self.answer))
        #expect(card.you == "should be short 30s video, and 2 posts a week")
        #expect(card.agent == "Cadence: 2 posts a week, Tue and Fri.\nLaunch: now 30 s.")
        #expect(card.changes == 1)
    }

    @Test func replyCardSaysWhatYouChoseWhenYouOnlyPicked() throws {
        let current = [Option(id: "d", label: "Post 3 times a week", title: "Three a week")] + Self.prior
        let card = try #require(Self.round(options: current, comment: nil, choice: "b").replyOnTop(messages: Self.answer))
        #expect(card.you == "You chose Request changes")
    }

    @Test func aRevisionWithTheSameOptionsStillGetsTheReplyCard() {
        let item = Self.round(options: Self.prior, revisionAt: Self.at("09:57"))
        #expect(item.sameChoiceNote(messages: Self.answer) == nil)
        #expect(item.replyOnTop(messages: Self.answer)?.changes == 0)
    }

    @Test func toggleTitleCountsTheChanges() {
        #expect(ReplyOnTopCard.toggleTitle(isOpen: false, changes: 0) == "Read all")
        #expect(ReplyOnTopCard.toggleTitle(isOpen: false, changes: 1) == "Read all · 1 change")
        #expect(ReplyOnTopCard.toggleTitle(isOpen: false, changes: 3) == "Read all · 3 changes")
        #expect(ReplyOnTopCard.toggleTitle(isOpen: true, changes: 3) == "Show less")
    }

    // MARK: Same choice as before (task 3)

    @Test func theSameOptionsAgainGetTheBannerNotTheCard() throws {
        let item = Self.round(options: Self.prior)
        let note = try #require(item.sameChoiceNote(messages: Self.answer))
        #expect(note.staysLive)
        #expect(note.message.hasPrefix("Cadence: 2 posts a week"))
        #expect(item.replyOnTop(messages: Self.answer) == nil)
    }

    @Test func aMessageOnlyUpdateGetsTheBanner() throws {
        let item = Self.round(options: nil)
        #expect(item.sameChoiceNote(messages: Self.answer) != nil)
        #expect(item.replyOnTop(messages: Self.answer) == nil)
    }

    @Test func foldTitleNamesTheAgentsPick() {
        #expect(SameChoiceBanner.foldTitle(Self.round(options: Self.prior)) == "3 options, not changed · Approve is the agent's pick")
    }

    @Test func copyHasNoEmDash() {
        let copy = [
            SameChoiceBanner.subtitle(at: Date()), SameChoiceBanner.foldTitle(Self.round(options: Self.prior)),
            ReplyOnTopCard.toggleTitle(isOpen: false, changes: 2), OptionChange.new.tag, OptionChange.same.tag,
            OptionChange.changed(oldTitle: nil).tag,
        ]
        #expect(copy.allSatisfy { !$0.contains("\u{2014}") })
    }
}
