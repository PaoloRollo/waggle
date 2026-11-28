import Foundation
import Testing

@testable import Knock

@Suite("WAG-427 Anyone with the link")
@MainActor
struct WAG427Tests {
    private func model(state: SharingState = SharingState(enabled: true, sharedCount: 0, share: nil, comments: [], error: nil)) -> SharingModel {
        SharingModel(caseId: "c1", fetch: { state })
    }

    @Test func theAccessRowHasThreeChoicesAndStartsOnPeopleInvited() {
        let m = model()
        #expect(m.access == .invited)
        m.setAccess(SheetAccess.personal)
        #expect(m.access == .personal)
        #expect(m.isPersonal && !m.isOpenLink)
        m.setAccess(SheetAccess.openLink)
        #expect(m.access == .openLink)
        #expect(m.isOpenLink && !m.isPersonal)
        m.setAccess(SheetAccess.invited)
        #expect(m.access == .invited)
    }

    @Test func theOpenLinkRuleLineSaysTheFirstPickDecides() {
        let m = model()
        m.setAccess(SheetAccess.openLink)
        #expect(m.ruleLine == "Anyone who signs in can pick. The first pick decides.")
        #expect(!m.showsRule)
        #expect(!ShareSheetLogic.openLinkRuleLine.contains("\u{2014}"))
        #expect(!ShareSheetLogic.openLinkNote.contains("\u{2014}"))
        m.setAccess(SheetAccess.invited)
        #expect(m.ruleLine != ShareSheetLogic.openLinkRuleLine)
    }

    @Test func openLinkCanShareWithNoPeopleAndSwitchingDropsTheList() async {
        let m = model()
        await m.load()
        #expect(!m.canShareList)
        m.setAccess(SheetAccess.openLink)
        #expect(m.canShareList)
        #expect(m.draftPeople.isEmpty)
        m.setAccess(SheetAccess.invited)
        #expect(!m.canShareList)
    }

    @Test func existingOpenLinkSharesStayOpenUntilTheOwnerSwitches() async {
        let share = CaseShare(url: "u", mode: .link, emails: [])
        let m = model(state: SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil))
        await m.load()
        #expect(m.isOpenLink)
        #expect(m.ruleLine == ShareSheetLogic.openLinkRuleLine)
        // WAG-428: a switch on a live share waits for "Switch". The access stays until then.
        m.setAccess(SheetAccess.personal)
        #expect(m.access == .openLink)
        #expect(m.pendingAccess == .personal)
    }

    @Test func aPersonalLinkShareIsNotOpen() async throws {
        let share = try JSONDecoder().decode(CaseShare.self, from: Data(#"{"url":"u","mode":"link","emails":[],"answer_mode":"personal_link"}"#.utf8))
        let m = model(state: SharingState(enabled: true, sharedCount: 1, share: share, comments: [], error: nil))
        await m.load()
        #expect(m.access == .personal)
    }
}
