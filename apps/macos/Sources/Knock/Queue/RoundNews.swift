import Foundation

/// What happened to one option between the last round and this one
/// (docs/decisions/2026-12-01-reply-on-top-variant.md, task 2).
enum OptionChange: Equatable, Sendable {
    /// The last round had no such option.
    case new
    /// The same title and the same text.
    case same
    /// The title or the text is different. `oldTitle` is set when the title is different.
    case changed(oldTitle: String?)

    /// The tag on the option row.
    var tag: String {
        switch self {
        case .new: return "New"
        case .same: return "Same"
        case .changed: return "Changed"
        }
    }
}

/// The options of this round against the set right before it (`Case.priorOptions`).
struct RoundChanges: Equatable, Sendable {
    /// Each current option's change, by option id.
    let byOption: [String: OptionChange]
    /// The titles of the last round's options that are gone.
    let removed: [String]

    /// New, changed and removed options.
    var count: Int { byOption.values.filter { $0 != .same }.count + removed.count }
    /// Every option is the same and none is gone.
    var isUnchanged: Bool { count == 0 }

    /// Matches by id first, then by title, so an agent that gives an option a new id still gets Same.
    static func compute(prior: [Option], current: [Option]) -> RoundChanges {
        var unmatched = prior
        var byOption: [String: OptionChange] = [:]
        for option in current {
            let index = unmatched.firstIndex { $0.id == option.id }
                ?? unmatched.firstIndex { Self.norm($0.displayTitle) == Self.norm(option.displayTitle) }
            guard let index else {
                byOption[option.id] = .new
                continue
            }
            let old = unmatched.remove(at: index)
            let titleChanged = Self.norm(old.displayTitle) != Self.norm(option.displayTitle)
            let textChanged = Self.norm(old.label) != Self.norm(option.label)
            if titleChanged {
                byOption[option.id] = .changed(oldTitle: old.displayTitle)
            } else if textChanged {
                byOption[option.id] = .changed(oldTitle: nil)
            } else {
                byOption[option.id] = .same
            }
        }
        return RoundChanges(byOption: byOption, removed: unmatched.map(\.displayTitle))
    }

    private static func norm(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// The reply card on top of the Decision tab (task 1): your last reply and the agent's answer to it.
struct ReplyOnTop: Equatable, Sendable {
    /// Your comment, or "You chose B" when you only picked.
    let you: String
    let youAt: Date?
    /// The agent's full answer.
    let agent: String
    let agentAt: Date
    /// New, changed and removed options. 0 when only the text or the artifact changed.
    let changes: Int
}

extension NoteText {
    /// The newest agent message after `replyAt`, trimmed. `nil` when there is none.
    static func newestAgentText(_ messages: [Message], after replyAt: Date?) -> String? {
        let newest = messages
            .filter { $0.role == .agent }
            .compactMap { m in KnockDateFormat.date(from: m.createdAt).map { (m, $0) } }
            .filter { replyAt == nil || $0.1 > replyAt! }
            .max { $0.1 < $1.1 }
        let text = newest?.0.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}

extension Case {
    /// This round's options against the last round. Non-nil only while an update with new options is the news.
    var roundChanges: RoundChanges? {
        guard status == .needsYou, !isDone, !priorOptions.isEmpty, kind == .question,
              let optionsAt = optionsUpdatedAt.flatMap(KnockDateFormat.date(from:)),
              let replyAt = latestReplyAtDate, optionsAt > replyAt else { return nil }
        return RoundChanges.compute(prior: priorOptions, current: options)
    }

    /// A revision of the artifact arrived after your latest reply.
    private var hasRevisionAfterReply: Bool {
        guard let replyAt = latestReplyAtDate, (revisionCount ?? 0) >= 2,
              let rev = latestRevisionAt.flatMap(KnockDateFormat.date(from:)) else { return false }
        return rev > replyAt
    }

    /// The "Same choice as before" note (task 3): a message-only update, or an update whose options equal the last
    /// round's and that brought no revision. A same-options round stays live.
    func sameChoiceNote(messages: [Message]) -> MessageOnlyUpdate? {
        if let note = messageOnlyUpdate { return note.fullText(from: messages, after: latestReplyAtDate) }
        guard workingNoteText == nil, let update = pendingUpdate, roundChanges?.isUnchanged == true,
              !hasRevisionAfterReply else { return nil }
        let text = NoteText.newestAgentText(messages, after: latestReplyAtDate)
            ?? (latestUpdateMessage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return MessageOnlyUpdate(at: update.at, message: text, waitsForAnswer: NoteText.asksSomething(text), staysLive: true)
    }

    /// The reply card (task 1): shown after an update that changed something. Never with a progress note, a done
    /// note or the "Same choice as before" note.
    func replyOnTop(messages: [Message]) -> ReplyOnTop? {
        guard let update = pendingUpdate, !isDone, workingNoteText == nil,
              sameChoiceNote(messages: messages) == nil else { return nil }
        let typed = (latestReplyMessage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let you = typed.isEmpty ? PreviousAnswer.label(self) : typed else { return nil }
        let agent = NoteText.newestAgentText(messages, after: latestReplyAtDate)
            ?? (latestUpdateMessage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !agent.isEmpty else { return nil }
        return ReplyOnTop(you: you, youAt: latestReplyAtDate, agent: agent, agentAt: update.at, changes: roundChanges?.count ?? 0)
    }
}
