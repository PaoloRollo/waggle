import AppKit
import Foundation

/// The pure parts of the Share sheet (WAG-387): who can see the case, the email list, and the words.
enum ShareSheetLogic {
    /// Emails typed with commas, spaces or lines between them: trimmed, lowercase, no repeats.
    static func parseEmails(_ text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func isEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !text.contains(where: \.isWhitespace) else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }

    /// One plain line when invite mails did not go out, else nil. The people can still sign in with the link.
    static func inviteLine(_ invites: InviteCounts) -> String? {
        let n = invites.failed + invites.limited
        if n <= 0 { return nil }
        return "\(n) \(n == 1 ? "invite" : "invites") did not go out. They can still sign in with the link."
    }

    /// The relay takes this many emails at most.
    static let maxEmails = 50

    /// A plain line when the list is over the limit, else nil.
    static func tooManyEmails(_ text: String) -> String? {
        parseEmails(text).count > maxEmails ? "\(maxEmails) emails at most." : nil
    }

    /// Whether the Share button of the sheet can be pressed.
    static func canShare(mode: SharingMode, emailText: String, busy: Bool) -> Bool {
        if busy { return false }
        if mode == .link { return true }
        let emails = parseEmails(emailText)
        return !emails.isEmpty && emails.count <= maxEmails && emails.allSatisfy(isEmail)
    }

    /// The line for a link that this Mac cannot stop (the key is gone).
    static let keyMissingLine = "This Mac no longer has the key for this link."

    /// One plain line that says who can see a shared case.
    static func audience(_ share: CaseShare) -> String {
        switch share.mode {
        case .link: "Anyone with the link can read it and comment."
        case .emails:
            share.emails.count == 1 ? "Only \(share.emails[0]) can read it and comment." : "Only the \(share.emails.count) emails you listed can read it and comment."
        }
    }

    /// WAG-399, row 1 of the shared sheet: "Anyone with the link" or "Only listed emails \u{00B7} 3 people".
    static func audienceSubtitle(_ share: CaseShare) -> String {
        switch share.mode {
        case .link: "Anyone with the link"
        case .emails: "Only listed emails \u{00B7} \(share.emails.count) \(share.emails.count == 1 ? "person" : "people")"
        }
    }

    /// WAG-399, row 2: what the Comments toggle says now.
    static func commentsSubtitle(closed: Bool) -> String {
        closed ? "Closed. Nobody can add a comment." : "Open. People with the link can comment."
    }

    /// WAG-399, row 3 title. The count is the team's comments, as in the Decision tab line.
    static func commentCountTitle(_ comments: [SharedComment]) -> String {
        let n = comments.filter(MergedComments.isTeam).count
        return n == 0 ? "No comments yet" : "\(n) \(n == 1 ? "comment" : "comments")"
    }

    /// WAG-399, row 3 subtitle: "Last one 2h ago", or nil when the team wrote nothing.
    static func lastCommentLine(_ comments: [SharedComment], now: Date = Date()) -> String? {
        let dates = comments.filter(MergedComments.isTeam).compactMap { KnockDateFormat.date(from: $0.createdAt) }
        guard let last = dates.max() else { return nil }
        return "Last one \(CaseTimes.agoLabel(since: last, now: now))"
    }

    /// WAG-399: "View" closes the sheet and opens the case on this tab.
    static let viewTab: ReviewColumnTab = .comments

    /// What "Change" starts from: the emails of a share as one typed line.
    static func emailLine(_ share: CaseShare) -> String { share.emails.joined(separator: ", ") }

    /// Save in the Change view needs a valid new audience that differs from the saved one.
    static func canSaveChange(share: CaseShare, mode: SharingMode, emailText: String, busy: Bool) -> Bool {
        guard canShare(mode: mode, emailText: emailText, busy: busy) else { return false }
        if mode != share.mode { return true }
        return mode == .emails && Set(parseEmails(emailText)) != Set(share.emails)
    }

    /// The first typed email that is not a full address, for the line under the field. Nil when all pass.
    static func firstBadEmail(_ text: String) -> String? {
        parseEmails(text).first { !isEmail($0) }
    }

    /// The names for personal links: split on commas and new lines, trimmed, no empty ones, no repeats, at most 20.
    static func parsePeople(_ text: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for part in text.split(whereSeparator: { $0 == "," || $0 == "\n" }) {
            let name = part.trimmingCharacters(in: .whitespaces)
            if name.isEmpty || name.count > 80 || !seen.insert(name.lowercased()).inserted { continue }
            out.append(name)
        }
        return Array(out.prefix(20))
    }

    /// The title of the sheet's main button: it says "Try again" after a failure.
    static func primaryTitle(busy: Bool, problem: String?) -> String {
        busy ? "Sharing..." : (problem != nil ? "Try again" : "Share")
    }

    /// The Share button shows when Sharing is on, or when the case is already shared (so the person can reach the link).
    static func showsButton(enabled: Bool, isShared: Bool) -> Bool { enabled || isShared }

    static let whatIsShared = "Shares the question, the options and each round's page. Your conversation with the agent stays on this Mac."

    static let offLine = "Sharing is off. Turn it on in Settings, on the Sharing page."

    // MARK: WAG-426: people, roles and the rule

    /// The name shown for a person: the given name, or the start of an email with a capital letter.
    static func displayName(_ key: String) -> String {
        let base = key.contains("@") ? String(key.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)[0]) : key
        guard let first = base.first else { return key }
        return base == base.lowercased() ? first.uppercased() + base.dropFirst() : base
    }

    /// The name the relay gives a person in a verdict: the start of an email, or the name of a personal link.
    static func relayName(_ key: String) -> String {
        key.contains("@") ? String(key.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)[0]).lowercased() : key.lowercased()
    }

    /// "Ashiv", "Ashiv and Marcel", "Ashiv, Marcel and Andrea". `last` is "and" or "or".
    static func nameList(_ names: [String], last: String = "and") -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        default: names.dropLast().joined(separator: ", ") + " \(last) " + names[names.count - 1]
        }
    }

    /// The one line under the list that says the rule in words.
    static func ruleLine(reviewers: [String], rule: DecisionRule) -> String {
        let names = reviewers.map(displayName)
        switch names.count {
        case 0: return "No one marked \u{201C}Must review\u{201D}: the first pick from anyone decides."
        case 1: return "Claude waits for \(names[0])."
        default:
            return rule == .all
                ? "Claude waits until \(nameList(names)) \(names.count == 2 ? "both" : "all") pick."
                : "The first pick from \(nameList(names, last: "or")) decides."
        }
    }

    /// The label of the "Decision needs" menu for a rule and a number of reviewers (two or more).
    static func ruleTitle(_ rule: DecisionRule, reviewerCount: Int) -> String {
        rule == .all ? (reviewerCount == 2 ? "Both reviewers" : "All reviewers") : "Any one reviewer"
    }

    /// A pick time for a row: "9:41" today, else "12 Nov, 9:41".
    static func pickTime(_ iso: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let iso, let date = KnockDateFormat.date(from: iso) else { return nil }
        let time = DateFormatter()
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.dateFormat = "H:mm"
        if calendar.isDate(date, inSameDayAs: now) { return time.string(from: date) }
        time.dateFormat = "d MMM, H:mm"
        return time.string(from: date)
    }

    /// The text of one person's status once the case is shared. Nil for a person who is not a reviewer and has no pick.
    static func statusLine(role: PersonRole, pick: ShareReview.Pick?, now: Date = Date()) -> (text: String, picked: Bool) {
        if let pick, pick.pickedAt != nil {
            let what = pick.option.map { "Picked \u{201C}\($0)\u{201D}" } ?? "Replied"
            let when = pickTime(pick.pickedAt, now: now).map { " \u{00B7} \($0)" } ?? ""
            return (what + when, true)
        }
        return role == .review ? ("Waiting for a pick", false) : ("Can answer", false)
    }

    /// The line when the reviewers picked different things.
    static let disagreeTitle = "Reviewers disagree"
    static let disagreeLine = "Reviewers disagree. Their picks are above. Decide in the case."

    // MARK: WAG-427: Anyone with the link

    static let openLinkTitle = "Anyone with the link"
    /// WAG-428: the owner may remove the last person. The share stays live and nobody can answer.
    static let nobodyLine = "Nobody can answer until you add a person."

    /// WAG-428: what a switch does, in one line before it happens.
    static func switchLine(from: SheetAccess, to: SheetAccess) -> String {
        switch (from, to) {
        case (.personal, .invited): return "Old personal links stop working. People sign in with their email. Reviewer roles reset."
        case (.personal, .openLink): return "Old personal links stop working. Anyone who signs in can answer. Reviewer roles reset."
        case (.invited, .personal): return "Each name gets a new personal link. Reviewer roles reset."
        case (.openLink, .personal): return "Each name gets a new personal link. Reviewer roles reset."
        case (.invited, .openLink): return "The list of people is dropped. Anyone who signs in can answer. Reviewer roles reset."
        case (.openLink, .invited): return "Only the emails you add can answer. Reviewer roles reset."
        default: return ""
        }
    }

    static let openLinkNote = "Anyone who opens the link can sign in and answer."
    /// No list of people in this mode, so nobody is marked "Must review". Answers still need sign-in (relay mayAnswer).
    static let openLinkRuleLine = "Anyone who signs in can pick. The first pick decides."
}

/// WAG-427: the three choices of the access row.
enum SheetAccess: Sendable {
    case invited
    case personal
    case openLink
}

/// WAG-428: one change of a live share that the daemon takes: the access, or the removal of a person.
struct AccessChange: Equatable, Sendable {
    var mode: SharingMode
    var emails: [String]?
    var answerMode: SharingAnswerMode?
    var people: [String]?
    var reviewers: [String]?
    var removePeople: [String]?
}

/// WAG-426: what a person in the sheet may do. "Must review" makes their pick needed to decide.
enum PersonRole: String, Sendable {
    case answer
    case review

    var title: String { self == .review ? "Must review" : "Can answer" }
}

/// One person in the sheet. `key` is the lower-case email (people invited) or the name (personal links).
struct SheetPerson: Equatable, Identifiable, Sendable {
    let key: String
    var role: PersonRole
    var id: String { key }
}

/// One shared case as the app sees it: the saved state, the sheet and the comment list read it. One
/// model per case id, so the header button and the comments in the case stay in step.
@MainActor
final class SharingModel: ObservableObject {
    @Published private(set) var state: SharingState = .off
    @Published private(set) var isBusy = false
    /// A plain line for the sheet when the relay is down or says no. The case still works.
    @Published var problem: String?
    @Published var mode: SharingMode = .link
    @Published var emailText = ""
    /// Who may answer on the page (WAG-420). Set at share time.
    @Published var answerMode: SharingAnswerMode = .signedIn
    /// The names for personal links, comma or line separated.
    @Published var peopleText = ""
    /// WAG-426: the people of the sheet before sharing, the field to add one, and the rule.
    @Published var draftPeople: [SheetPerson] = [] {
        // The share call reads the typed lines: keep them in step with the list.
        didSet {
            let line = draftPeople.map(\.key).joined(separator: ", ")
            emailText = line
            peopleText = line
        }
    }
    @Published var newPerson = ""
    @Published var newRole: PersonRole = .answer
    @Published var draftRule: DecisionRule = .all
    /// WAG-427: before sharing, true when the access row says "Anyone with the link".
    @Published private(set) var draftOpenLink = false
    /// A plain line under the invite field when what was typed cannot be added.
    @Published private(set) var inviteProblem: String?
    /// True for a short while after "Copy link", so the button can say "Copied".
    @Published private(set) var copied = false
    /// True once the daemon answered at least once. Until then `state` is the placeholder, not the truth.
    @Published private(set) var loaded = false

    let caseId: String
    private let client: KnockClient?
    private let fetch: () async throws -> SharingState
    private let refreshCall: () async throws -> SharingState
    private let updateCall: (SharingMode, [String]?) async throws -> SharingState
    private var updateWhoCall: (SharingMode, [String]?, [String]?, [String]?, DecisionRule?) async throws -> SharingState = { _, _, _, _, _ in .off }
    /// WAG-428: a change of access on a live share, and the removal of a person.
    private var updateAccessCall: (AccessChange) async throws -> SharingState = { _ in .off }
    private let openPageCall: () async throws -> String
    private let replyCall: (String, String) async throws -> SharingState
    private let resolveCall: (String, Bool) async throws -> SharingState
    private let commentCall: (String) async throws -> SharingState
    private let closeCommentsCall: (Bool) async throws -> SharingState
    private let markLateGivenCall: () async throws -> SharingState
    private let openURL: (URL) -> Void
    /// The browser sign-in for the first share.
    let connect: AccountConnectModel
    /// True while the audience line is open for editing in the shared state.
    @Published private(set) var isChangingAudience = false
    private var copyReset: Task<Void, Never>?

    init(caseId: String, client: KnockClient) {
        self.caseId = caseId
        self.client = client
        fetch = { try await client.sharingGet(caseId: caseId) }
        refreshCall = { try await client.sharingRefresh(caseId: caseId) }
        updateCall = { mode, emails in try await client.sharingUpdate(caseId: caseId, mode: mode, emails: emails) }
        updateWhoCall = { mode, emails, people, reviewers, rule in
            try await client.sharingUpdate(caseId: caseId, mode: mode, emails: emails, people: people, reviewers: reviewers, decisionRule: rule)
        }
        updateAccessCall = { c in
            try await client.sharingUpdate(
                caseId: caseId, mode: c.mode, emails: c.emails, answerMode: c.answerMode, people: c.people, reviewers: c.reviewers, removePeople: c.removePeople)
        }
        openPageCall = { try await client.sharingOpenPage(caseId: caseId) }
        replyCall = { parent, body in try await client.sharingReply(caseId: caseId, parentId: parent, body: body) }
        resolveCall = { id, resolved in try await client.sharingResolve(caseId: caseId, commentId: id, resolved: resolved) }
        commentCall = { body in try await client.sharingComment(caseId: caseId, body: body) }
        closeCommentsCall = { closed in try await client.sharingCloseComments(caseId: caseId, closed: closed) }
        markLateGivenCall = { try await client.sharingMarkLateGiven(caseId: caseId) }
        openURL = { NSWorkspace.shared.open($0) }
        connect = AccountConnectModel(client: client)
        connect.onSignedIn = { [weak self] in await self?.load() }
    }

    /// For tests: the two daemon reads come from closures.
    init(
        caseId: String, fetch: @escaping () async throws -> SharingState, refresh: @escaping () async throws -> SharingState = { .off },
        update: @escaping (SharingMode, [String]?) async throws -> SharingState = { _, _ in .off },
        openPage: @escaping () async throws -> String = { "" },
        openURL: @escaping (URL) -> Void = { _ in },
        connect: AccountConnectModel? = nil,
        reply: @escaping (String, String) async throws -> SharingState = { _, _ in .off },
        resolve: @escaping (String, Bool) async throws -> SharingState = { _, _ in .off },
        closeComments: @escaping (Bool) async throws -> SharingState = { _ in .off },
        comment: @escaping (String) async throws -> SharingState = { _ in .off },
        markLateGiven: @escaping () async throws -> SharingState = { .off },
        updateWho: @escaping (SharingMode, [String]?, [String]?, [String]?, DecisionRule?) async throws -> SharingState = { _, _, _, _, _ in .off },
        updateAccess: @escaping (AccessChange) async throws -> SharingState = { _ in .off }
    ) {
        updateWhoCall = updateWho
        updateAccessCall = updateAccess
        markLateGivenCall = markLateGiven
        commentCall = comment
        replyCall = reply
        resolveCall = resolve
        closeCommentsCall = closeComments
        self.caseId = caseId
        self.client = nil
        self.fetch = fetch
        refreshCall = refresh
        updateCall = update
        openPageCall = openPage
        self.openURL = openURL
        self.connect = connect ?? AccountConnectModel(get: { .signedOut }, start: { .signedOut }, cancel: { .signedOut })
        self.connect.onSignedIn = { [weak self] in await self?.load() }
    }

    var isShared: Bool { state.share != nil }
    var comments: [SharedComment] { state.comments }
    var threads: [CommentThread] { CommentThreads.build(state.comments) }
    var commentsClosed: Bool { state.commentsClosed }
    /// The words under the audience choice when a case that was shared before is shared again.
    var newLinkNote: String? { TeamCommentCopy.newLinkNote(shared: isShared, sharedBefore: state.sharedBefore) }
    var canShare: Bool {
        state.enabled && ShareSheetLogic.canShare(mode: mode, emailText: emailText, busy: isBusy)
            && (answerMode == .signedIn || !ShareSheetLogic.parsePeople(peopleText).isEmpty)
    }

    // MARK: WAG-426: the people, their roles and the rule

    /// The people the sheet lists: the draft before sharing, the saved list after.
    var people: [SheetPerson] {
        guard let share = state.share else { return draftPeople }
        let keys = share.answerMode == .personalLink ? share.links.map(\.name) : share.emails
        return keys.map { SheetPerson(key: $0, role: share.reviewers.contains($0.lowercased()) ? .review : .answer) }
    }
    var reviewerKeys: [String] { people.filter { $0.role == .review }.map(\.key) }
    /// The rule is chosen only with two or more reviewers.
    var showsRule: Bool { reviewerKeys.count >= 2 }
    var rule: DecisionRule { state.share?.decisionRule ?? draftRule }
    var ruleLine: String { isOpenLink ? ShareSheetLogic.openLinkRuleLine : ShareSheetLogic.ruleLine(reviewers: reviewerKeys, rule: rule) }
    var ruleTitle: String { ShareSheetLogic.ruleTitle(rule, reviewerCount: reviewerKeys.count) }
    var isPersonal: Bool { state.share.map { $0.answerMode == .personalLink } ?? (answerMode == .personalLink) }
    /// WAG-427: an open-link share (relay mode link, signed-in answers, no list), or the draft choice before sharing.
    var isOpenLink: Bool { state.share.map { $0.mode == .link && $0.answerMode != .personalLink } ?? draftOpenLink }
    var access: SheetAccess { isOpenLink ? .openLink : (isPersonal ? .personal : .invited) }
    /// "Reviewers disagree": the case waits for the owner.
    var reviewersDisagree: Bool { isShared && state.review.state == .disagree }

    /// One line for each reviewer when they disagree: the name, and what they picked with the time. Empty otherwise.
    func disagreeRows(now: Date = Date()) -> [(name: String, text: String)] {
        guard reviewersDisagree else { return [] }
        return state.review.reviewers.map { r in
            (ShareSheetLogic.displayName(r.key ?? r.name), ShareSheetLogic.statusLine(role: .review, pick: r, now: now).text)
        }
    }

    /// The pick of a person, matched on the full key (the email or the link name). Two emails with the same start stay apart.
    /// An older daemon sends no key: then the name the relay uses decides.
    func pick(for person: SheetPerson) -> ShareReview.Pick? {
        let key = person.key.lowercased()
        let name = ShareSheetLogic.relayName(person.key)
        return state.review.reviewers.first { r in
            r.pickedAt != nil && (r.key.map { $0.lowercased() == key } ?? (r.name.lowercased() == name))
        }
    }

    /// Adds what was typed in the invite field with the chosen role. Emails for people invited, names for personal links.
    func invite() async {
        inviteProblem = nil
        let typed = newPerson.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        let keys: [String]
        if isPersonal {
            keys = ShareSheetLogic.parsePeople(typed)
        } else {
            keys = ShareSheetLogic.parseEmails(typed)
            if let bad = keys.first(where: { !ShareSheetLogic.isEmail($0) }) {
                inviteProblem = "Check \(bad). It is not a full email."
                return
            }
        }
        let known = Set(people.map { $0.key.lowercased() })
        let fresh = keys.filter { !known.contains($0.lowercased()) }
        guard people.count + fresh.count <= (isPersonal ? 20 : ShareSheetLogic.maxEmails) else {
            inviteProblem = isPersonal ? "20 people at most." : "\(ShareSheetLogic.maxEmails) emails at most."
            return
        }
        newPerson = ""
        if fresh.isEmpty { return }
        if isShared {
            let added = fresh.map { SheetPerson(key: $0, role: newRole) }
            await applyWho(people: people + added, newNames: isPersonal ? fresh : nil)
        } else {
            draftPeople += fresh.map { SheetPerson(key: $0, role: newRole) }
        }
    }

    func setRole(_ key: String, _ role: PersonRole) async {
        if isShared {
            await applyWho(people: people.map { $0.key == key ? SheetPerson(key: $0.key, role: role) : $0 })
        } else if let i = draftPeople.firstIndex(where: { $0.key == key }) {
            draftPeople[i].role = role
        }
    }

    func removePerson(_ key: String) async {
        if isShared {
            guard let share = state.share else { return }
            if share.answerMode == .personalLink {
                // The relay cancels this one link. The case keeps its page link, the other links and the picks made.
                let rest = reviewerKeys.filter { $0.lowercased() != key.lowercased() }.map { $0.lowercased() }
                await run { [self] in
                    try await updateAccessCall(AccessChange(mode: .link, emails: [], answerMode: nil, people: nil, reviewers: rest, removePeople: [key]))
                }
            } else {
                await applyWho(people: people.filter { $0.key != key })
            }
        } else {
            draftPeople.removeAll { $0.key == key }
        }
    }

    /// WAG-428: the one line of an emptied share. Nil for an open link, which has no list, and for a draft.
    var nobodyLine: String? {
        guard state.share != nil, !isOpenLink, people.isEmpty else { return nil }
        return ShareSheetLogic.nobodyLine
    }

    /// WAG-428: every person row keeps "Remove", in every access mode.
    var canRemovePeople: Bool { true }

    func setRule(_ rule: DecisionRule) async {
        if isShared {
            await applyWho(people: people, rule: rule)
        } else {
            draftRule = rule
        }
    }

    /// The access row before sharing: people invited, or personal links. A change starts a new list: emails and names do not mix.
    func setAccess(_ mode: SharingAnswerMode) {
        setAccess(mode == .personalLink ? SheetAccess.personal : .invited)
    }

    /// WAG-427: the same row with its third choice. Before sharing it sets the draft. WAG-428: on a live share it opens
    /// the switch (one line that says what happens, then "Switch").
    func setAccess(_ access: SheetAccess) {
        if isShared {
            beginSwitch(to: access)
            return
        }
        guard self.access != access else { return }
        answerMode = access == .personal ? .personalLink : .signedIn
        mode = access == .invited ? .emails : .link
        draftOpenLink = access == .openLink
        draftPeople = []
        draftRule = .all
        newRole = .answer
        inviteProblem = nil
    }

    // MARK: WAG-428: change the access of a live share

    /// The access the owner is about to switch to, until "Switch" or "Cancel".
    @Published private(set) var pendingAccess: SheetAccess?
    /// The names (Personal links) or emails (Only people invited) the switch needs.
    @Published var switchText = ""

    func beginSwitch(to target: SheetAccess) {
        guard let share = state.share, target != access else {
            cancelSwitch()
            return
        }
        problem = nil
        pendingAccess = target
        // A new personal link needs a name: start from the people of the list.
        switchText = target == .personal && !isPersonal ? share.emails.map { ShareSheetLogic.displayName($0) }.joined(separator: ", ") : ""
    }

    func cancelSwitch() {
        pendingAccess = nil
        switchText = ""
        problem = nil
    }

    /// One line that says what the switch does. Nil when no switch is open.
    var switchLine: String? {
        guard let target = pendingAccess else { return nil }
        return ShareSheetLogic.switchLine(from: access, to: target)
    }

    /// The field the switch needs: names for Personal links, emails for Only people invited. Nil for the open link.
    var switchFieldPlaceholder: String? {
        switch pendingAccess {
        case .personal: return "Names, separated by commas"
        case .invited: return "Emails, separated by commas"
        default: return nil
        }
    }

    var canConfirmSwitch: Bool {
        guard let target = pendingAccess, !isBusy else { return false }
        switch target {
        case .openLink: return true
        case .personal: return !ShareSheetLogic.parsePeople(switchText).isEmpty
        case .invited:
            let emails = ShareSheetLogic.parseEmails(switchText)
            return !emails.isEmpty && ShareSheetLogic.firstBadEmail(switchText) == nil
        }
    }

    /// Makes the switch. The case keeps its one page link. The daemon makes or cancels the personal links in the Keychain.
    func confirmSwitch() async {
        guard let target = pendingAccess, canConfirmSwitch else { return }
        let change: AccessChange
        switch target {
        case .personal:
            change = AccessChange(mode: .link, emails: [], answerMode: .personalLink, people: ShareSheetLogic.parsePeople(switchText), reviewers: [], removePeople: nil)
        case .invited:
            change = AccessChange(mode: .emails, emails: ShareSheetLogic.parseEmails(switchText), answerMode: .signedIn, people: nil, reviewers: [], removePeople: nil)
        case .openLink:
            change = AccessChange(mode: .link, emails: [], answerMode: .signedIn, people: nil, reviewers: [], removePeople: nil)
        }
        await run { [self] in try await updateAccessCall(change) }
        if problem == nil { cancelSwitch() }
    }

    /// One edit of a shared case: the list, the roles, the rule. The daemon sends it to the relay.
    private func applyWho(people list: [SheetPerson], newNames: [String]? = nil, rule: DecisionRule? = nil) async {
        guard let share = state.share else { return }
        let reviewers = list.filter { $0.role == .review }.map { $0.key.lowercased() }
        let personal = share.answerMode == .personalLink
        await run { [self] in
            try await updateWhoCall(
                share.mode, personal ? [] : list.map(\.key), personal ? newNames : nil, reviewers,
                reviewers.count >= 2 ? (rule ?? share.decisionRule) : rule)
        }
    }

    /// The sheet can share when the list has a person and the sheet is not busy.
    var canShareList: Bool { state.enabled && !isBusy && (isOpenLink || !draftPeople.isEmpty) && canShare }
    /// The line under the sheet: what the model knows went wrong, else the relay's last problem.
    var errorLine: String? {
        if let problem { return problem }
        guard let share = state.share else { return nil }
        return share.stoppable ? state.error : ShareSheetLogic.keyMissingLine
    }
    /// Stop sharing needs the key. Without it the button stays off and the sheet says why.
    var canStop: Bool { state.share?.stoppable ?? false }
    /// Rounds that were left out of the share, each with its reason.
    var skippedRounds: [SkippedRound] { state.skipped }
    /// Says so when invite mails did not go out after the last share or change.
    var inviteLine: String? { ShareSheetLogic.inviteLine(state.invites) }

    /// The saved state, no network call.
    @discardableResult
    func load() async -> Bool {
        guard let s = try? await fetch() else { return false }
        state = s
        connect.apply(s.account)
        loaded = true
        return true
    }

    /// The sheet shows the sign-in step before the share step.
    var needsSignIn: Bool { AccountLogic.needsSignIn(state) }

    /// The daemon may not be up when the app opens (it starts on demand): ask again until it answers.
    func loadUntilReady(tries: Int = 8, delay: Duration = .seconds(1)) async {
        for attempt in 0..<tries {
            if await load() || Task.isCancelled { return }
            if attempt < tries - 1 { try? await Task.sleep(for: delay) }
        }
    }

    var showsButton: Bool { ShareSheetLogic.showsButton(enabled: state.enabled, isShared: isShared) }

    /// Opening a shared case: upload what is missing, fetch new comments. Quiet when it fails.
    func refresh() async {
        await load()
        guard state.enabled, isShared else { return }
        if let s = try? await refreshCall() { state = s }
    }

    func share() async {
        guard canShare else { return }
        guard let client else { return }
        let personal = answerMode == .personalLink
        let reviewers = reviewerKeys.map { $0.lowercased() }
        // With a list of people (the sheet), people invited means mode "emails". Without one, the old choice stands.
        let shareMode: SharingMode = draftPeople.isEmpty ? mode : (personal ? .link : .emails)
        await run { [self] in
            try await client.sharingStart(
                caseId: caseId, mode: personal ? .link : shareMode, emails: personal ? [] : ShareSheetLogic.parseEmails(emailText),
                answerMode: personal ? .personalLink : nil, people: personal ? ShareSheetLogic.parsePeople(peopleText) : nil,
                reviewers: reviewers.isEmpty ? nil : reviewers, decisionRule: reviewers.count >= 2 ? draftRule : nil)
        }
    }

    func stopSharing() async {
        guard let client else { return }
        await run { [self] in try await client.sharingStop(caseId: caseId) }
    }

    /// Opens the audience choice in place, filled with what is shared now.
    func beginChangeAudience() {
        guard let share = state.share else { return }
        mode = share.mode
        emailText = ShareSheetLogic.emailLine(share)
        problem = nil
        isChangingAudience = true
    }

    func cancelChangeAudience() {
        isChangingAudience = false
        problem = nil
    }

    var canSaveChange: Bool {
        guard let share = state.share else { return false }
        return ShareSheetLogic.canSaveChange(share: share, mode: mode, emailText: emailText, busy: isBusy)
    }

    func saveChangeAudience() async {
        guard canSaveChange else { return }
        let emails: [String]? = mode == .emails ? ShareSheetLogic.parseEmails(emailText) : nil
        await run { [self] in try await updateCall(mode, emails) }
        if problem == nil { isChangingAudience = false }
    }

    /// "Open page": the daemon asks the relay for a one-time link, the browser opens it.
    func openPage() async {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            let text = try await openPageCall()
            if let url = AccountLogic.browserURL(text) { openURL(url) } else { problem = "Waggle could not open the page. Try again." }
        } catch {
            problem = PhoneSettingsModel.words(for: error)
        }
    }

    func copyLink() {
        guard let url = state.share?.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
        markCopied()
    }

    /// Shows "Copied" for `hold`, then goes back. A second copy restarts the time.
    func markCopied(hold: Duration = .milliseconds(1500)) {
        copyReset?.cancel()
        copied = true
        copyReset = Task { [weak self] in
            try? await Task.sleep(for: hold)
            if !Task.isCancelled { self?.copied = false }
        }
    }

    /// A reply under a root comment. The reply field of the thread clears only when it worked, so the
    /// caller reads the result. A failure leaves one plain line in `replyProblems` for that thread.
    @Published private(set) var replyProblems: [String: String] = [:]
    @Published private(set) var replying: Set<String> = []

    @discardableResult
    func reply(to rootId: String, body: String) async -> Bool {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CommentThreads.canSend(text, busy: replying.contains(rootId), commentsClosed: commentsClosed) else {
            if commentsClosed { replyProblems[rootId] = TeamCommentCopy.closedLine }
            return false
        }
        replying.insert(rootId)
        replyProblems[rootId] = nil
        defer { replying.remove(rootId) }
        do {
            state = try await replyCall(rootId, text)
            return true
        } catch {
            replyProblems[rootId] = Self.replyWords(error)
            return false
        }
    }

    /// "Comments are closed." when the daemon says so, else the usual plain words.
    static func replyWords(_ error: Error) -> String {
        let text = PhoneSettingsModel.words(for: error)
        return text.lowercased().contains("closed") ? TeamCommentCopy.closedLine : text
    }

    /// WAG-397: the line under the page composer when a post failed.
    @Published private(set) var pageProblem: String?
    @Published private(set) var posting = false

    /// A new comment on the page, as the owner. The composer clears only when it worked, so the caller reads
    /// the result. A note to the agent never comes here.
    @discardableResult
    func commentOnPage(_ body: String) async -> Bool {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CommentThreads.canSend(text, busy: posting, commentsClosed: commentsClosed) else {
            if commentsClosed { pageProblem = TeamCommentCopy.closedLine }
            return false
        }
        posting = true
        pageProblem = nil
        defer { posting = false }
        do {
            state = try await commentCall(text)
            return true
        } catch {
            pageProblem = Self.replyWords(error)
            return false
        }
    }

    /// The switch "On the page" shows only while the case is shared and Sharing is on.
    var canWriteOnPage: Bool { isShared && state.enabled }

    func resolve(_ rootId: String, resolved: Bool) async {
        replyProblems[rootId] = nil
        do { state = try await resolveCall(rootId, resolved) } catch { replyProblems[rootId] = PhoneSettingsModel.words(for: error) }
    }

    /// The late comments (after the decision) of this case, WAG-401.
    var lateComments: LateComments { state.lateComments }

    /// The late comments went to the agent: the daemon marks them given, the bar says "Sent to the agent".
    func markLateGiven() async {
        if let s = try? await markLateGivenCall() { state = s }
    }

    func setCommentsClosed(_ closed: Bool) async {
        await run { [self] in try await closeCommentsCall(closed) }
    }

    /// The sheet closed: the red line goes with it.
    func clearProblem() { problem = nil }

    private func run(_ step: () async throws -> SharingState) async {
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            state = try await step()
        } catch {
            problem = PhoneSettingsModel.words(for: error)
        }
    }
}

/// One `SharingModel` per case id, so every view of the case reads the same one.
@MainActor
enum SharingModels {
    private static var models: [String: SharingModel] = [:]

    /// Read the saved state again for a case that has a model (a link was stopped from the Account page).
    static func reload(caseId: String) async {
        await models[caseId]?.load()
    }

    /// True when the case has a model and it is shared (WAG-401: only a shared page needs reopening).
    static func isShared(caseId: String) -> Bool { models[caseId]?.isShared ?? false }

    /// For tests: use a model that is already built.
    static func register(_ model: SharingModel) { models[model.caseId] = model }

    static func model(for caseId: String, client: KnockClient) -> SharingModel {
        if let found = models[caseId] { return found }
        let made = SharingModel(caseId: caseId, client: client)
        models[caseId] = made
        return made
    }
}

/// How a team comment reads in the case (WAG-387). Plain text only.
enum SharedCommentText {
    /// "Ada · round 2" for the line above the comment.
    static func name(_ c: SharedComment) -> String {
        let trimmed = c.authorName.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? (c.authorEmail ?? "Someone") : trimmed
    }

    /// The first line of a comment as plain text: the markers are stripped, the rest is cut.
    static func firstLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return AgentMarkdown.singleLine(line.trimmingCharacters(in: .whitespaces))
    }

    /// "guest" for a person who is not signed in. Owner and members show as their name.
    static func kindLabel(_ c: SharedComment) -> String? { c.authorKind == "guest" ? "guest" : nil }

    static func byline(_ c: SharedComment) -> String {
        c.revision.map { "\(name(c)) · round \($0)" } ?? name(c)
    }

    /// The quoted text, or "Area near …" for a box, or nil when the comment points at nothing.
    static func anchor(_ c: SharedComment) -> String? {
        if let quote = c.quote, !quote.isEmpty { return "\u{201C}\(clip(quote))\u{201D}" }
        if let box = c.box { return box.near.isEmpty ? "Area on the page" : "Area near \u{201C}\(clip(box.near))\u{201D}" }
        return nil
    }

    private static func clip(_ text: String, max: Int = 140) -> String {
        let one = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return one.count > max ? String(one.prefix(max)).trimmingCharacters(in: .whitespaces) + "..." : one
    }
}
