import SwiftUI

/// The reply card on top of the Decision tab (docs/decisions/2026-12-01-reply-on-top-variant.md, task 1): your last
/// reply and the agent's answer, 2 lines each. "Read all" opens both in place.
struct ReplyOnTopCard: View {
    let reply: ReplyOnTop
    var runtime = "Agent"
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            block(
                label: Self.stamp("You", reply.youAt), labelColor: Theme.Colors.ink3,
                text: reply.you, color: Theme.Colors.ink2)
            Rectangle().fill(Theme.Colors.line).frame(height: 1)
            block(
                label: Self.stamp("\(runtime) · answered you", reply.agentAt), labelColor: Theme.Colors.link,
                text: reply.agent, color: Theme.Colors.ink)
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { isOpen.toggle() }
            } label: {
                Text(Self.toggleTitle(isOpen: isOpen, changes: reply.changes))
                    .knockTextStyle(Theme.Typography.recommendLine12w400)
                    .foregroundColor(Theme.Colors.link)
                    .underline()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).pointerCursor()
            .accessibilityValue(isOpen ? "open" : "folded")
            .accessibilityIdentifier("reply-on-top-toggle")
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.Colors.latestFill))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reply-on-top")
    }

    @ViewBuilder
    private func block(label: String, labelColor: Color, text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .knockTextStyle(Theme.AskDoc.Typography.monoLabel10_5)
                .foregroundColor(labelColor)
                .lineLimit(1)
            if isOpen {
                AgentMarkdownText(text: text, style: Theme.Typography.body13w400, color: color)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(AgentMarkdown.singleLine(text))
                    .knockTextStyle(Theme.Typography.body13w400)
                    .foregroundColor(color)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "Read all · 3 changes", "Read all · 1 change", "Read all"; "Show less" when open.
    static func toggleTitle(isOpen: Bool, changes: Int) -> String {
        if isOpen { return "Show less" }
        switch changes {
        case 0: return "Read all"
        case 1: return "Read all · 1 change"
        default: return "Read all · \(changes) changes"
        }
    }

    static func stamp(_ who: String, _ at: Date?) -> String {
        at.map { "\(who) · \(KnockDateFormat.shortTime(from: $0))" } ?? who
    }
}

/// The note for a round where nothing changed (task 3, variant 4 of the record): "Same choice as before", your
/// question, the agent's answer, and "Pick an option" and "Keep talking".
struct SameChoiceBanner: View {
    let note: MessageOnlyUpdate
    /// Your last comment. `nil` when you only picked.
    var asked: String? = nil
    /// Opens the folded options. `nil` when the round is settled and its options are read only.
    var onPick: (() -> Void)? = nil
    let onKeepTalking: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Same choice as before")
                    .knockTextStyle(Theme.Typography.value13_5w600)
                    .foregroundColor(Theme.Colors.ink)
                Text(Self.subtitle(at: note.at))
                    .knockTextStyle(Theme.Typography.recommendLine12w400)
                    .foregroundColor(Theme.Colors.ink3)
            }
            if let asked, !asked.isEmpty {
                Text("You asked: \u{201C}\(AgentMarkdown.singleLine(asked))\u{201D}")
                    .knockTextStyle(Theme.Typography.recommendLine12w400)
                    .foregroundColor(Theme.Colors.ink2)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !note.message.isEmpty {
                AgentMarkdownText(text: note.message, style: Theme.Typography.body13w400, showsSources: true)
            }
            HStack(spacing: 8) {
                if let onPick {
                    action("Pick an option", isPrimary: true, action: onPick)
                        .accessibilityIdentifier("same-choice-pick")
                }
                action("Keep talking", isPrimary: onPick == nil, action: onKeepTalking)
                    .accessibilityIdentifier("same-choice-talk")
            }
            .padding(.top, 2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.Colors.honeySoft))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("same-choice")
    }

    private func action(_ title: String, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .knockTextStyle(Theme.Typography.recommendLine12w400)
                .foregroundColor(isPrimary ? Theme.Colors.win : Theme.Colors.ink)
                .padding(EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10))
                .background(RoundedRectangle(cornerRadius: 7).fill(isPrimary ? Theme.Colors.ink : Theme.Colors.win))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.Colors.line, lineWidth: isPrimary ? 0 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointerCursor()
    }

    static func subtitle(at: Date) -> String {
        "The agent answered at \(KnockDateFormat.shortTime(from: at)). The options did not change."
    }

    /// The one line of the folded options: "2 options, not changed · Approve is the agent's pick".
    static func foldTitle(_ item: Case) -> String {
        let count = item.options.count
        let head = count == 1 ? "1 option, not changed" : "\(count) options, not changed"
        guard let pick = item.options.first(where: { $0.id == item.recommendation }) else { return head }
        return "\(head) · \(AgentMarkdown.singleLine(pick.displayTitle)) is the agent's pick"
    }
}

private struct OptionChangesKey: EnvironmentKey {
    static let defaultValue: [String: OptionChange]? = nil
}

extension EnvironmentValues {
    /// Each option's change against the last round (task 2). `nil` shows no tag.
    var optionChanges: [String: OptionChange]? {
        get { self[OptionChangesKey.self] }
        set { self[OptionChangesKey.self] = newValue }
    }
}
