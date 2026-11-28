import Foundation
import Testing

@testable import Knock

@Suite("WAG-420 answers on the shared page")
struct WAG420Tests {
    @Test func shareDecodesAnswerModeAndLinks() throws {
        let json = #"{"url":"https://app.waggle.so/c/x","mode":"link","emails":[],"answer_mode":"personal_link","links":[{"name":"Ada","url":"https://app.waggle.so/p/x/t1"}]}"#
        let share = try JSONDecoder().decode(CaseShare.self, from: Data(json.utf8))
        #expect(share.answerMode == .personalLink)
        #expect(share.links == [PersonLink(name: "Ada", url: "https://app.waggle.so/p/x/t1")])
    }

    @Test func olderDaemonReadsAsSignedIn() throws {
        let json = #"{"url":"https://app.waggle.so/c/x","mode":"emails","emails":["a@b.co"]}"#
        let share = try JSONDecoder().decode(CaseShare.self, from: Data(json.utf8))
        #expect(share.answerMode == .signedIn)
        #expect(share.links.isEmpty)
    }

    @Test func startParamsUseWireNames() throws {
        let p = SharingStartParams(caseId: "c1", mode: .link, emails: [], answerMode: .personalLink, people: ["Ada"])
        let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any]
        #expect(obj?["answer_mode"] as? String == "personal_link")
        #expect(obj?["people"] as? [String] == ["Ada"])
    }

    @Test func parsePeopleTrimsAndDeduplicates() {
        #expect(ShareSheetLogic.parsePeople(" Ada, Bo\nada ,, Cy ") == ["Ada", "Bo", "Cy"])
        #expect(ShareSheetLogic.parsePeople("  , ").isEmpty)
    }
}
