import Foundation
import Testing

@testable import Knock

@Suite("WAG-428 Change access on a live share")
@MainActor
struct WAG428Tests {
    private func personalShare() throws -> CaseShare {
        try JSONDecoder().decode(
            CaseShare.self,
            from: Data(#"{"url":"u","mode":"link","emails":[],"answer_mode":"personal_link","links":[{"name":"Ada","url":"l1"},{"name":"Bo","url":"l2"}],"reviewers":["ada"]}"#.utf8))
    }

    private func model(share: CaseShare, calls: @escaping (AccessChange) -> Void = { _ in }, who: @escaping ([String]?) -> Void = { _ in }) -> SharingModel {
        let state = SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil)
        return SharingModel(caseId: "c1", fetch: { state }, updateWho: { _, emails, _, _, _ in
            who(emails)
            return state
        }, updateAccess: { change in
            calls(change)
            return state
        })
    }

    @Test func everyPersonKeepsRemoveInEveryMode() async throws {
        let m = model(share: try personalShare())
        await m.load()
        #expect(m.canRemovePeople)
        let emails = model(share: CaseShare(url: "u", mode: .emails, emails: ["a@example.com"]))
        await emails.load()
        #expect(emails.canRemovePeople)
    }

    @Test func removingAPersonCancelsOnlyTheirLink() async throws {
        var seen: AccessChange?
        let m = model(share: try personalShare()) { seen = $0 }
        await m.load()
        await m.removePerson("Bo")
        #expect(seen?.removePeople == ["Bo"])
        #expect(seen?.people == nil)
        #expect(seen?.reviewers == ["ada"])
        #expect(seen?.mode == .link)
    }

    @Test func theLastPersonCanBeRemovedAndTheShareStaysLive() async throws {
        var seen: AccessChange?
        let share = try JSONDecoder().decode(CaseShare.self, from: Data(#"{"url":"u","mode":"link","emails":[],"answer_mode":"personal_link","links":[{"name":"Ada","url":"l1"}]}"#.utf8))
        let m = model(share: share) { seen = $0 }
        await m.load()
        await m.removePerson("Ada")
        #expect(seen?.removePeople == ["Ada"])
        #expect(m.problem == nil)
        #expect(m.isShared)
    }

    @Test func removingTheLastEmailSendsAnEmptyList() async throws {
        var sent: [String]?
        let m = model(share: CaseShare(url: "u", mode: .emails, emails: ["a@example.com"]), who: { sent = $0 })
        await m.load()
        await m.removePerson("a@example.com")
        #expect(sent == [])
        #expect(m.problem == nil)
    }

    @Test func anEmptiedShareSaysNobodyCanAnswer() async throws {
        let m = model(share: CaseShare(url: "u", mode: .emails, emails: []))
        await m.load()
        #expect(m.nobodyLine == "Nobody can answer until you add a person.")
        #expect(!(m.nobodyLine ?? "").contains("\u{2014}"))
        let open = model(share: CaseShare(url: "u", mode: .link, emails: []))
        await open.load()
        #expect(open.nobodyLine == nil)
    }

    @Test func theAccessRowKeepsAllThreeChoicesOnALiveShare() async throws {
        let m = model(share: try personalShare())
        await m.load()
        m.setAccess(SheetAccess.invited)
        #expect(m.pendingAccess == .invited)
        m.setAccess(SheetAccess.openLink)
        #expect(m.pendingAccess == .openLink)
        m.cancelSwitch()
        #expect(m.pendingAccess == nil)
        #expect(m.access == .personal)
    }

    @Test func theSheetSaysWhatTheSwitchDoesBeforeItHappens() async throws {
        var calls = 0
        let m = model(share: try personalShare()) { _ in calls += 1 }
        await m.load()
        m.setAccess(SheetAccess.openLink)
        #expect(m.switchLine?.hasPrefix("Old personal links stop working.") == true)
        #expect(calls == 0)
        let all: [(SheetAccess, SheetAccess)] = [(.personal, .invited), (.personal, .openLink), (.invited, .personal), (.openLink, .personal), (.invited, .openLink), (.openLink, .invited)]
        for (a, b) in all {
            let line = ShareSheetLogic.switchLine(from: a, to: b)
            #expect(line.hasSuffix("Reviewer roles reset."))
            #expect(!line.contains("\u{2014}"))
        }
    }

    @Test func goingToPersonalLinksNeedsNamesAndSendsThem() async {
        var seen: AccessChange?
        let m = model(share: CaseShare(url: "u", mode: .emails, emails: ["ada@example.com", "bo@example.com"])) { seen = $0 }
        await m.load()
        m.setAccess(SheetAccess.personal)
        #expect(m.switchText == "Ada, Bo")
        #expect(m.canConfirmSwitch)
        await m.confirmSwitch()
        #expect(seen?.answerMode == .personalLink)
        #expect(seen?.people == ["Ada", "Bo"])
        #expect(seen?.mode == .link)
        #expect(seen?.reviewers == [])
        #expect(m.pendingAccess == nil)
    }

    @Test func goingToPeopleInvitedNeedsRealEmails() async throws {
        var seen: AccessChange?
        let m = model(share: try personalShare()) { seen = $0 }
        await m.load()
        m.setAccess(SheetAccess.invited)
        #expect(!m.canConfirmSwitch)
        m.switchText = "ada@"
        #expect(!m.canConfirmSwitch)
        m.switchText = "ada@example.com"
        await m.confirmSwitch()
        #expect(seen?.mode == .emails)
        #expect(seen?.emails == ["ada@example.com"])
        #expect(seen?.answerMode == .signedIn)
    }

    @Test func goingToTheOpenLinkSendsNoReviewersAndNoPeople() async throws {
        var seen: AccessChange?
        let m = model(share: try personalShare()) { seen = $0 }
        await m.load()
        m.setAccess(SheetAccess.openLink)
        await m.confirmSwitch()
        #expect(seen == AccessChange(mode: .link, emails: [], answerMode: .signedIn, people: nil, reviewers: [], removePeople: nil))
    }
}
