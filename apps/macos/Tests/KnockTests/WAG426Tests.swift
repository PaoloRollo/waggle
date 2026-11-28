import Foundation
import Testing

@testable import Knock

@Suite("WAG-426 reviewers and the rule")
@MainActor
struct WAG426Tests {
    @Test func ruleLinesSayTheRuleInWords() {
        #expect(ShareSheetLogic.ruleLine(reviewers: [], rule: .all) == "No one marked \u{201C}Must review\u{201D}: the first pick from anyone decides.")
        #expect(ShareSheetLogic.ruleLine(reviewers: ["ashiv@x.co"], rule: .all) == "Claude waits for Ashiv.")
        #expect(ShareSheetLogic.ruleLine(reviewers: ["ashiv@x.co", "marcel@x.co"], rule: .all) == "Claude waits until Ashiv and Marcel both pick.")
        #expect(ShareSheetLogic.ruleLine(reviewers: ["Ashiv", "Marcel", "Andrea"], rule: .all) == "Claude waits until Ashiv, Marcel and Andrea all pick.")
        #expect(ShareSheetLogic.ruleLine(reviewers: ["ashiv@x.co", "marcel@x.co"], rule: .any) == "The first pick from Ashiv or Marcel decides.")
    }

    @Test func noEmDashInTheCopy() {
        let lines = [
            ShareSheetLogic.ruleLine(reviewers: [], rule: .all), ShareSheetLogic.ruleLine(reviewers: ["a@x.co", "b@x.co"], rule: .any),
            ShareSheetLogic.disagreeLine, ShareSheetLogic.ruleTitle(.all, reviewerCount: 2), ShareSheetLogic.statusLine(role: .review, pick: nil).text,
        ]
        #expect(lines.allSatisfy { !$0.contains("\u{2014}") })
    }

    @Test func ruleTitleNamesTwoAsBoth() {
        #expect(ShareSheetLogic.ruleTitle(.all, reviewerCount: 2) == "Both reviewers")
        #expect(ShareSheetLogic.ruleTitle(.all, reviewerCount: 3) == "All reviewers")
        #expect(ShareSheetLogic.ruleTitle(.any, reviewerCount: 3) == "Any one reviewer")
    }

    @Test func statusShowsThePickAndTheTimeOrWaiting() {
        let pick = ShareReview.Pick(name: "ashiv", option: "Waggle", body: nil, pickedAt: "2026-11-28T09:41:00.000Z")
        let now = KnockDateFormat.date(from: "2026-11-28T12:00:00.000Z")!
        let line = ShareSheetLogic.statusLine(role: .review, pick: pick, now: now)
        #expect(line.picked)
        #expect(line.text.hasPrefix("Picked \u{201C}Waggle\u{201D} \u{00B7} "))
        #expect(ShareSheetLogic.statusLine(role: .review, pick: nil).text == "Waiting for a pick")
        #expect(ShareSheetLogic.statusLine(role: .answer, pick: nil).text == "Can answer")
    }

    @Test func olderDaemonHasNoReviewer() throws {
        let share = try JSONDecoder().decode(CaseShare.self, from: Data(#"{"url":"u","mode":"emails","emails":["a@b.co"]}"#.utf8))
        #expect(share.reviewers.isEmpty)
        let params = SharingStartParams(caseId: "c", mode: .emails, emails: ["a@b.co"], answerMode: nil, people: nil, reviewers: ["a@b.co"], decisionRule: .any)
        let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any]
        #expect(obj?["reviewers"] as? [String] == ["a@b.co"])
        #expect(obj?["decision_rule"] as? String == "any")
    }

    private func model(state: SharingState = SharingState(enabled: true, sharedCount: 0, share: nil, comments: [], error: nil)) -> SharingModel {
        SharingModel(caseId: "c1", fetch: { state })
    }

    @Test func theRuleRowShowsOnlyWithTwoReviewers() async {
        let m = model()
        m.setAccess(.signedIn)
        m.newPerson = "ashiv@example.com, marcel@example.com"
        m.newRole = .review
        await m.invite()
        #expect(m.draftPeople.map(\.key) == ["ashiv@example.com", "marcel@example.com"])
        #expect(m.showsRule)
        await m.setRole("marcel@example.com", .answer)
        #expect(!m.showsRule)
        #expect(m.ruleLine == "Claude waits for Ashiv.")
        await m.setRole("ashiv@example.com", .answer)
        #expect(m.ruleLine.hasPrefix("No one marked"))
    }

    @Test func inviteRefusesAnEmailThatIsNotOne() async {
        let m = model()
        m.setAccess(.signedIn)
        m.newPerson = "ashiv"
        await m.invite()
        #expect(m.draftPeople.isEmpty)
        #expect(m.inviteProblem == "Check ashiv. It is not a full email.")
    }

    @Test func personalLinksTakeNamesAndSwitchingStartsANewList() async {
        let m = model()
        m.setAccess(.signedIn)
        m.newPerson = "a@b.co"
        await m.invite()
        m.setAccess(.personalLink)
        #expect(m.draftPeople.isEmpty)
        m.newPerson = "Ashiv, Marcel"
        await m.invite()
        #expect(m.draftPeople.map(\.key) == ["Ashiv", "Marcel"])
        #expect(m.mode == .link)
    }

    @Test func aSharedCaseEditsGoThroughUpdateWithReviewersAndRule() async {
        let share = CaseShare(url: "u", mode: .emails, emails: ["ashiv@example.com", "marcel@example.com"], reviewers: ["ashiv@example.com"], decisionRule: .all)
        let state = SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil)
        var seen: (SharingMode, [String]?, [String]?, [String]?, DecisionRule?)?
        let m = SharingModel(caseId: "c1", fetch: { state }, updateWho: { mode, emails, people, reviewers, rule in
            seen = (mode, emails, people, reviewers, rule)
            return state
        })
        await m.load()
        #expect(m.people.map(\.role) == [.review, .answer])
        await m.setRole("marcel@example.com", .review)
        #expect(seen?.0 == .emails)
        #expect(seen?.1 == ["ashiv@example.com", "marcel@example.com"])
        #expect(seen?.3 == ["ashiv@example.com", "marcel@example.com"])
        #expect(seen?.4 == .all)
    }

    @Test func aPickMatchesTheNameTheRelayGives() async {
        let review = ShareReview(
            state: .pending, rule: .all,
            reviewers: [.init(name: "ashiv", option: "Waggle", body: nil, pickedAt: "2026-11-28T09:41:00.000Z"), .init(name: "marcel", option: nil, body: nil, pickedAt: nil)])
        let share = CaseShare(url: "u", mode: .emails, emails: ["ashiv@example.com", "marcel@example.com"], reviewers: ["ashiv@example.com", "marcel@example.com"])
        let state = SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil, review: review)
        let m = SharingModel(caseId: "c1", fetch: { state })
        await m.load()
        let people = m.people
        #expect(m.pick(for: people[0])?.option == "Waggle")
        #expect(m.pick(for: people[1]) == nil)
        #expect(!m.reviewersDisagree)
    }

    @Test func twoEmailsWithTheSameStartKeepTheirOwnPick() async {
        let review = ShareReview(
            state: .pending, rule: .all,
            reviewers: [
                .init(name: "ana", option: "Waggle", body: nil, pickedAt: "2026-11-28T09:41:00.000Z", key: "ana@a.com"),
                .init(name: "ana", option: nil, body: nil, pickedAt: nil, key: "ana@b.com"),
            ])
        let share = CaseShare(url: "u", mode: .emails, emails: ["ana@a.com", "ana@b.com"], reviewers: ["ana@a.com", "ana@b.com"])
        let state = SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil, review: review)
        let m = SharingModel(caseId: "c1", fetch: { state })
        await m.load()
        let people = m.people
        #expect(m.pick(for: people[0])?.option == "Waggle")
        #expect(m.pick(for: people[1]) == nil)
    }

    @Test func disagreeingReviewersShowEachPickInTheCase() async {
        let review = ShareReview(
            state: .disagree, rule: .all,
            reviewers: [
                .init(name: "ana", option: "Waggle", body: nil, pickedAt: "2026-11-28T09:41:00.000Z", key: "ana@a.com"),
                .init(name: "bo", option: "Knock", body: nil, pickedAt: "2026-11-28T09:50:00.000Z", key: "bo@b.com"),
            ])
        let share = CaseShare(url: "u", mode: .emails, emails: ["ana@a.com", "bo@b.com"], reviewers: ["ana@a.com", "bo@b.com"])
        let state = SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil, review: review)
        let m = SharingModel(caseId: "c1", fetch: { state })
        await m.load()
        let now = KnockDateFormat.date(from: "2026-11-28T12:00:00.000Z")!
        let rows = m.disagreeRows(now: now)
        #expect(ShareSheetLogic.disagreeTitle == "Reviewers disagree")
        #expect(rows.map(\.name) == ["Ana", "Bo"])
        #expect(rows[0].text.hasPrefix("Picked \u{201C}Waggle\u{201D}"))
        #expect(rows[1].text.hasPrefix("Picked \u{201C}Knock\u{201D}"))
        // When they agree or wait, the case shows nothing.
        let waiting = SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil, review: ShareReview(state: .pending, rule: .all, reviewers: review.reviewers))
        let w = SharingModel(caseId: "c1", fetch: { waiting })
        await w.load()
        #expect(w.disagreeRows().isEmpty)
    }
}
