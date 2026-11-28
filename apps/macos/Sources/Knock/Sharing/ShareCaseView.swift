import SwiftUI

/// The "Share" button of the case header (WAG-387). After sharing it reads "Shared". It opens the small sheet.
/// It shows only when Sharing is on or the case is already shared (WAG-389). It never wraps and never shrinks:
/// the toolbar squeezes the other items first.
struct ShareCaseButton: View {
    @ObservedObject var model: SharingModel
    /// "View" in the sheet (WAG-399): opens the case on the Comments tab. Nil where the case has no tabs.
    var onViewComments: (() -> Void)?
    @State private var showsSheet = false

    var body: some View {
        // An HStack even when empty, so the load below runs while the button is hidden.
        HStack(spacing: 0) {
            if model.showsButton { pill }
        }
        .fixedSize()
        .layoutPriority(2)
        .task {
            await model.loadUntilReady()
            if ShareSheetEvidence.prepare(model) { showsSheet = true }
        }
    }

    private var pill: some View {
        Button { showsSheet = true } label: {
            HStack(spacing: 5) {
                Image(systemName: model.isShared ? "checkmark" : "square.and.arrow.up").font(.system(size: 11, weight: .semibold))
                Text(model.isShared ? "Shared" : "Share")
                    .knockTextStyle(Theme.Typography.buttonSm12_5w600)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(minWidth: 58)
        }
        .buttonStyle(SharePillStyle(isShared: model.isShared))
        .help(model.isShared ? "See who can read this case" : "Share this case with your team")
        .accessibilityLabel(model.isShared ? "Shared. See who can read this case" : "Share this case")
        .sheet(isPresented: $showsSheet) { ShareSheetView(model: model, onClose: { showsSheet = false }, onViewComments: onViewComments.map { open in
            { showsSheet = false; open() }
        }) }
    }
}

/// The pill's look: a clean inner border, a hover fill and a short press.
struct SharePillStyle: ButtonStyle {
    let isShared: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(isShared: isShared, configuration: configuration)
    }

    private struct StyleBody: View {
        let isShared: Bool
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            let active = isHovered || configuration.isPressed
            configuration.label
                .foregroundColor(Theme.Colors.ink)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(isShared ? Theme.Colors.honeySoft : (active ? Theme.Colors.hover : Theme.Colors.win))
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(isShared ? Theme.Colors.honey500 : Theme.Colors.line2, lineWidth: 1))
                .contentShape(Capsule())
                .pressFeel(isPressed: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
                .pointerCursor()
        }
    }
}

/// Who can see the case, "Copy link", "Stop sharing". Light look, explicit colours on every field.
struct ShareSheetView: View {
    @ObservedObject var model: SharingModel
    let onClose: () -> Void
    var onViewComments: (() -> Void)?
    @FocusState private var emailFocused: Bool
    @FocusState private var peopleFocused: Bool
    @State private var confirmsStop = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(model.needsSignIn && !model.isShared ? "Sign in to share" : "Share this case")
                        .knockTextStyle(Theme.Typography.panelTitleSm16w650)
                        .foregroundColor(Theme.Colors.ink)
                    if model.isShared {
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            Circle().fill(Theme.Colors.ok).frame(width: 7, height: 7)
                            Text("Live").knockTextStyle(Theme.Typography.body12_5w400).foregroundColor(Theme.Colors.ok)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if model.state.enabled && !model.needsSignIn || model.isShared {
                    Text("Your team answers in a browser. Their picks land in this case.")
                        .knockTextStyle(Theme.Typography.body12_5w400)
                        .foregroundColor(Theme.Colors.ink3)
                }
            }
            if model.needsSignIn && !model.isShared {
                SignInStepView(connect: model.connect)
            } else if !model.state.enabled && !model.isShared {
                Text(ShareSheetLogic.offLine)
                    .knockTextStyle(Theme.Typography.body13w400)
                    .foregroundColor(Theme.Colors.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                peopleBody
            }
            if model.needsSignIn {
                // The sign-in step shows its own plain line.
            } else if let line = model.errorLine {
                Text(line)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            footer
        }
        .padding(24)
        .frame(width: 440)
        .background(Theme.Colors.win)
        .onDisappear { model.clearProblem() }
        .confirmationDialog(AccountLogic.stopConfirmTitle, isPresented: $confirmsStop) {
            Button("Stop sharing", role: .destructive) { Task { await model.stopSharing() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(AccountLogic.stopConfirmText)
        }
    }

    // MARK: WAG-426: one sheet before and after sharing

    /// Invite field, who has access, the people with a role each, the rule, the line in words, the comments, the footer.
    private var peopleBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.isOpenLink { inviteRow }
            if let problem = model.inviteProblem {
                Text(problem)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            accessSection
            if model.showsRule { ruleRow }
            Text(model.ruleLine)
                .knockTextStyle(Theme.Typography.body12_5w400)
                .foregroundColor(Theme.Colors.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("share-rule-line")
            if model.reviewersDisagree {
                Text(ShareSheetLogic.disagreeLine)
                    .knockTextStyle(Theme.Typography.rowTitle13_5w600)
                    .foregroundColor(Theme.Colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = model.newLinkNote {
                Text(note)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let share = model.state.share { sharedExtras(share) } else {
                Text(ShareSheetLogic.whatIsShared)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.people)
    }

    private var inviteRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                TextField(model.isPersonal ? "Add people by name" : "Add people by email", text: $model.newPerson)
                    .textFieldStyle(.plain)
                    .focused($emailFocused)
                    .accessibilityLabel(model.isPersonal ? "Add people by name" : "Add people by email")
                    .knockTextStyle(Theme.Typography.body13w400)
                    .foregroundColor(Theme.Colors.ink)
                    .onSubmit { Task { await model.invite() } }
                RoleMenu(role: $model.newRole, label: "Role for new people", canRemove: false, onRemove: nil)
            }
            .padding(.vertical, 4)
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .frame(minHeight: 36)
            .background(Theme.Colors.list)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(emailFocused ? Theme.Colors.honey500 : Theme.Colors.line, lineWidth: 1))
            Button { Task { await model.invite() } } label: {
                Text("Invite")
                    .knockTextStyle(Theme.Typography.buttonSm12_5w600)
                    .foregroundColor(canInvite ? Theme.Colors.ink : Theme.Colors.ink3)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(canInvite ? Theme.Colors.honeySoft : Theme.Colors.side)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(!canInvite || model.isBusy)
            .pointerCursor()
        }
    }

    private var canInvite: Bool { !model.newPerson.trimmingCharacters(in: .whitespaces).isEmpty }

    /// "Who has access": the access row first, then Simone as Owner, then one row for each person.
    private var accessSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WHO HAS ACCESS")
                .knockTextStyle(Theme.AskDoc.Typography.monoLabel10_5)
                .foregroundColor(Theme.Colors.ink3)
                .padding(.bottom, 2)
            accessRow
            if model.pendingAccess != nil { switchBox }
            Divider().overlay(Theme.Colors.line).padding(.vertical, 2)
            PersonLine(
                initial: "S", title: "Simone", titleNote: " (you)", status: ("Shares the case", false), isWaiting: false,
                trailing: { Text("Owner").knockTextStyle(Theme.Typography.body12_5w400).foregroundColor(Theme.Colors.ink3).padding(.horizontal, 8) })
            ForEach(model.people) { person in
                personRow(person)
            }
            if let line = model.nobodyLine {
                Text(line)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("share-nobody-line")
            }
        }
    }

    private var accessRow: some View {
        let access = model.access
        let personal = access == .personal
        let open = access == .openLink
        return HStack(spacing: 10) {
            Image(systemName: open ? "globe" : (personal ? "key" : "lock"))
                .font(.system(size: 13))
                .foregroundColor(Theme.Colors.ink2)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.side)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(open ? ShareSheetLogic.openLinkTitle : (personal ? "Personal links" : "Only people invited"))
                    .knockTextStyle(Theme.Typography.rowTitle13_5w600).foregroundColor(Theme.Colors.ink)
                Text(open ? ShareSheetLogic.openLinkNote : (personal ? "No sign-in. A forwarded link answers as that person." : "They sign in with email or Google."))
                    .knockTextStyle(Theme.Typography.body12_5w400).foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            do {
                Menu {
                    Button { model.setAccess(SheetAccess.invited) } label: { menuLabel("Only people invited", on: access == .invited) }
                    Button { model.setAccess(SheetAccess.personal) } label: { menuLabel("Personal links", on: personal) }
                    Button { model.setAccess(SheetAccess.openLink) } label: { menuLabel(ShareSheetLogic.openLinkTitle, on: open) }
                } label: {
                    MenuCaption(text: "Change")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Change who has access")
            }
        }
        .frame(minHeight: 44)
    }

    /// WAG-428: the switch on a live share. One line says what it does, then "Switch" or "Cancel".
    private var switchBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let line = model.switchLine {
                Text(line)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("share-switch-line")
            }
            if let placeholder = model.switchFieldPlaceholder {
                TextField(placeholder, text: $model.switchText)
                    .textFieldStyle(.plain)
                    .knockTextStyle(Theme.Typography.body13w400)
                    .foregroundColor(Theme.Colors.ink)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 36)
                    .background(Theme.Colors.list)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.Colors.line, lineWidth: 1))
                    .onSubmit { Task { await model.confirmSwitch() } }
                    .accessibilityLabel(placeholder)
            }
            HStack(spacing: 8) {
                Button { Task { await model.confirmSwitch() } } label: {
                    Text("Switch")
                        .knockTextStyle(Theme.Typography.buttonSm12_5w600)
                        .foregroundColor(model.canConfirmSwitch ? Theme.Colors.ink : Theme.Colors.ink3)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background(model.canConfirmSwitch ? Theme.Colors.honeySoft : Theme.Colors.side)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(!model.canConfirmSwitch)
                .pointerCursor()
                QuietTextButton(title: "Cancel") { model.cancelSwitch() }
            }
        }
        .padding(.leading, 38)
        .padding(.bottom, 4)
    }

    private func menuLabel(_ title: String, on: Bool) -> some View {
        if on { return AnyView(Label(title, systemImage: "checkmark")) }
        return AnyView(Text(title))
    }

    private func personRow(_ person: SheetPerson) -> some View {
        let pick = model.isShared ? model.pick(for: person) : nil
        let status: (text: String, picked: Bool) = model.isShared
            ? ShareSheetLogic.statusLine(role: person.role, pick: pick)
            : (person.role == .review ? "Their pick is needed to decide" : (model.isPersonal ? "Personal link" : person.key), false)
        let waiting = model.isShared && person.role == .review && !status.picked
        let link = model.state.share?.links.first { $0.name.lowercased() == person.key.lowercased() }
        return PersonLine(
            initial: String(ShareSheetLogic.displayName(person.key).prefix(1)).uppercased(),
            title: ShareSheetLogic.displayName(person.key), titleNote: nil, status: status, isWaiting: waiting,
            trailing: {
                HStack(spacing: 2) {
                    if let link {
                        QuietTextButton(title: "Copy link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(link.url, forType: .string)
                        }
                        .accessibilityLabel("Copy link for \(link.name)")
                    }
                    RoleMenu(
                        role: Binding(get: { person.role }, set: { new in Task { await model.setRole(person.key, new) } }),
                        label: "Role of \(ShareSheetLogic.displayName(person.key))", canRemove: model.canRemovePeople,
                        onRemove: { Task { await model.removePerson(person.key) } })
                }
                .disabled(model.isBusy)
            })
    }

    private var ruleRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 13))
                .foregroundColor(Theme.Colors.ink2)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.side)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Decision needs").knockTextStyle(Theme.Typography.rowTitle13_5w600).foregroundColor(Theme.Colors.ink)
                Text("\(model.reviewerKeys.count) reviewers marked")
                    .knockTextStyle(Theme.Typography.body12_5w400).foregroundColor(Theme.Colors.ink3)
            }
            Spacer(minLength: 8)
            Menu {
                Button { Task { await model.setRule(.all) } } label: { menuLabel(ShareSheetLogic.ruleTitle(.all, reviewerCount: model.reviewerKeys.count), on: model.rule == .all) }
                Button { Task { await model.setRule(.any) } } label: { menuLabel("Any one reviewer", on: model.rule == .any) }
            } label: {
                MenuCaption(text: model.ruleTitle)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(model.isBusy)
            .accessibilityLabel("Decision needs")
            .accessibilityValue(model.ruleTitle)
        }
        .frame(minHeight: 44)
    }

    /// After sharing: the invite problem, skipped rounds, and the two comment rows of WAG-399.
    private func sharedExtras(_ share: CaseShare) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let line = model.inviteLine {
                Text(line)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.skippedRounds, id: \.revision) { skipped in
                Text(skipped.reason)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            commentsCard
        }
    }

    /// The comments switch and the count (WAG-399), kept from the old sheet.
    private var commentsCard: some View {
        let closed = model.commentsClosed
        return VStack(spacing: 0) {
            ShareRow(
                symbol: "bubble.left", title: "Comments", subtitle: ShareSheetLogic.commentsSubtitle(closed: closed), action: nil,
                trailing: {
                    ShareSwitch(isOn: !model.commentsClosed, label: "Comments") { open in
                        Task { await model.setCommentsClosed(!open) }
                    }
                    .disabled(model.isBusy)
                })
            Divider().overlay(Theme.Colors.line)
            ShareRow(
                symbol: "text.bubble", title: ShareSheetLogic.commentCountTitle(model.comments),
                subtitle: ShareSheetLogic.lastCommentLine(model.comments),
                action: onViewComments,
                trailing: { if onViewComments != nil { ShareRowTrailing(text: "View") } })
        }
        .background(Theme.Colors.win)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.Colors.line, lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if model.needsSignIn {
                SignInFooter(connect: model.connect, onClose: onClose)
            } else if model.isShared {
                StopSharingButton(isBusy: model.isBusy || !model.canStop) { confirmsStop = true }
                Spacer(minLength: 0)
                ShareIconButton(symbol: "arrow.up.right", help: "Open page") { Task { await model.openPage() } }
                    .disabled(model.isBusy)
                SettingsSecondaryButton(title: "Done", shortcut: .cancelAction, action: onClose)
                if model.isPersonal, !(model.state.share?.links.isEmpty ?? true) {
                    // Each person has their own link in their row. A link of the case alone would not let anyone answer.
                } else {
                    Button { model.copyLink() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.copied ? "checkmark" : "link").font(.system(size: 12))
                            Text(model.copied ? "Copied" : "Copy link").knockTextStyle(Theme.Typography.buttonSm12_5w600)
                        }
                        .foregroundColor(Theme.Colors.win)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 32)
                    }
                    .buttonStyle(SettingsButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .pointerCursor()
                }
            } else if !model.state.enabled || model.needsSignIn {
                Spacer(minLength: 0)
                SettingsSecondaryButton(title: "Cancel", shortcut: .cancelAction, action: onClose)
            } else {
                Spacer(minLength: 0)
                SettingsSecondaryButton(title: "Cancel", shortcut: .cancelAction, action: onClose)
                SettingsPrimaryButton(
                    title: ShareSheetLogic.primaryTitle(busy: model.isBusy, problem: model.problem), minWidth: 72,
                    shortcut: .defaultAction
                ) { Task { await model.share() } }
                    .disabled(!model.canShareList)
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Divider().overlay(Theme.Colors.line) }
    }
}

/// One row of the rows card (WAG-399): a 28 px tile, a title with a subtitle, and a trailing control.
/// With an action the whole row is a button.
private struct ShareRow<Trailing: View>: View {
    let symbol: String
    let title: String
    let subtitle: String?
    let action: (() -> Void)?
    @ViewBuilder let trailing: () -> Trailing
    @State private var isHovered = false

    var body: some View {
        if let action {
            Button(action: action) { content }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .pointerCursor()
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundColor(Theme.Colors.ink2)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.side)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).knockTextStyle(Theme.Typography.rowTitle13_5w600).foregroundColor(Theme.Colors.ink)
                if let subtitle {
                    Text(subtitle).knockTextStyle(Theme.Typography.body12_5w400).foregroundColor(Theme.Colors.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHovered && action != nil ? Theme.Colors.list : Color.clear)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

/// A small switch, honey when on. Drawn here so it keeps its colour when the window is not the key window.
private struct ShareSwitch: View {
    let isOn: Bool
    let label: String
    let onChange: (Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { onChange(!isOn) } label: {
            Capsule()
                .fill(isOn ? Theme.Colors.honey500 : Theme.Colors.line2)
                .frame(width: 34, height: 20)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(Theme.Colors.win).frame(width: 16, height: 16).padding(2)
                        .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOn)
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerCursor()
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// "Change" or "View" with a chevron, at the end of a row.
private struct ShareRowTrailing: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Text(text).knockTextStyle(Theme.Typography.caption13w500)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
        }
        .foregroundColor(Theme.Colors.ink2)
    }
}

/// A small icon-only button with help text and a VoiceOver label (the arrow of the link card).
private struct ShareIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.Colors.ink)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(isHovered ? Theme.Colors.hover : Theme.Colors.win))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.Colors.line2, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .pointerCursor()
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The sign-in step (WAG-392): one line, then the code and a wait state once the browser is open.
struct SignInStepView: View {
    @ObservedObject var connect: AccountConnectModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AccountLogic.signInLine)
                .knockTextStyle(Theme.Typography.body13w400)
                .foregroundColor(Theme.Colors.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if let code = connect.account.connect {
                Text(code.userCode)
                    .font(.system(size: 22, weight: .semibold, design: .monospaced))
                    .tracking(2)
                    .foregroundColor(Theme.Colors.ink)
                    .textSelection(.enabled)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity)
                    .background(Theme.Colors.honeySoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Sign-in code \(code.userCode)")
                HStack(spacing: 8) {
                    Circle().fill(Theme.Colors.honey500).frame(width: 7, height: 7)
                        .opacity(pulse && !reduceMotion ? 0.35 : 1)
                    Text(AccountLogic.waitingLine)
                        .knockTextStyle(Theme.Typography.body12_5w400)
                        .foregroundColor(Theme.Colors.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .onAppear { withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulse = true } }
            }
            if let problem = connect.problem {
                Text(problem)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: connect.isWaiting) { if connect.isWaiting { await connect.poll() } }
    }
}

/// Cancel and "Continue in browser" for the sign-in step. Cancel while a code shows stops the sign-in; else it closes the sheet.
private struct SignInFooter: View {
    @ObservedObject var connect: AccountConnectModel
    let onClose: () -> Void

    var body: some View {
        Spacer(minLength: 0)
        SettingsSecondaryButton(title: "Cancel", shortcut: .cancelAction) {
            if connect.isWaiting { Task { await connect.cancel() } } else { onClose() }
        }
        if !connect.isWaiting {
            SettingsPrimaryButton(title: connect.buttonTitle, minWidth: 140, shortcut: .defaultAction) {
                Task { await connect.start() }
            }
            .disabled(connect.isBusy)
        }
    }
}

/// "Stop sharing" in red with an icon, at the foot of the shared sheet (WAG-399).
private struct StopSharingButton: View {
    let isBusy: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "xmark.circle").font(.system(size: 12))
                Text("Stop sharing").knockTextStyle(Theme.Typography.caption13w500)
            }
            .foregroundColor(Theme.Colors.accent.opacity(isHovered ? 0.8 : 1))
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .onHover { isHovered = $0 }
        .pointerCursor()
    }
}

/// WAG-426: one person in the list: a letter, the name, a status line and a control at the end.
private struct PersonLine<Trailing: View>: View {
    let initial: String
    let title: String
    let titleNote: String?
    let status: (text: String, picked: Bool)
    let isWaiting: Bool
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            Text(initial)
                .knockTextStyle(Theme.Typography.caption13w500)
                .foregroundColor(Theme.Colors.ink2)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.side)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 0) {
                    Text(title).knockTextStyle(Theme.Typography.rowTitle13_5w600).foregroundColor(Theme.Colors.ink)
                    if let titleNote { Text(titleNote).knockTextStyle(Theme.Typography.body13w400).foregroundColor(Theme.Colors.ink3) }
                }
                HStack(spacing: 6) {
                    if isWaiting { WaitingRing() }
                    Text(status.text)
                        .knockTextStyle(Theme.Typography.body12_5w400)
                        .foregroundColor(status.picked ? Theme.Colors.ok : (isWaiting ? Theme.Colors.honey600 : Theme.Colors.ink3))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }
}

/// A waiting reviewer: a dot with a ring that grows and fades (1.4 s). Nothing else moves. Still when Reduce Motion is on.
private struct WaitingRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grow = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .fill(Theme.Colors.honey600)
                    .frame(width: 6, height: 6)
                    .scaleEffect(grow ? 2.6 : 1)
                    .opacity(grow ? 0 : 0.6)
            }
            Circle().fill(Theme.Colors.honey600).frame(width: 6, height: 6)
        }
        .frame(width: 10, height: 10)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { grow = true }
        }
        .accessibilityHidden(true)
    }
}

/// The small text-and-chevron label of a menu button.
private struct MenuCaption: View {
    let text: String
    var highlighted = false

    var body: some View {
        HStack(spacing: 5) {
            Text(text).knockTextStyle(highlighted ? Theme.Typography.rowTitle13_5w600 : Theme.Typography.caption13w500)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }
        .foregroundColor(highlighted ? Theme.Colors.ink : Theme.Colors.ink2)
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(highlighted ? Theme.Colors.honeySoft : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// The role menu of a person: "Can answer", "Must review" and "Remove".
private struct RoleMenu: View {
    @Binding var role: PersonRole
    let label: String
    let canRemove: Bool
    let onRemove: (() -> Void)?

    var body: some View {
        Menu {
            Button { role = .answer } label: { item("Can answer", on: role == .answer) }
            Button { role = .review } label: { item("Must review", on: role == .review) }
            if canRemove, let onRemove {
                Divider()
                Button("Remove", role: .destructive, action: onRemove)
            }
        } label: {
            MenuCaption(text: role.title, highlighted: role == .review)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .pointerCursor()
        .accessibilityLabel(label)
        .accessibilityValue(role.title)
    }

    private func item(_ title: String, on: Bool) -> some View {
        if on { return AnyView(Label(title, systemImage: "checkmark")) }
        return AnyView(Text(title))
    }
}

/// The team's comments in the case (WAG-387, threads in WAG-394): a root comment with its replies, a reply field,
/// Resolve and Reopen. Plain text. Nothing shows for a case with no comments yet. The comments stay after Stop
/// sharing (WAG-391). A resolved thread folds to one line.
struct SharedCommentsSection: View {
    @ObservedObject var model: SharingModel

    var body: some View {
        if !model.comments.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("FROM YOUR TEAM")
                    .knockTextStyle(Theme.AskDoc.Typography.monoLabel10_5)
                    .foregroundColor(Theme.Colors.ink3)
                ForEach(model.threads) { thread in
                    CommentThreadView(model: model, thread: thread)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.comments.count)
        }
    }
}

/// WAG-397: the Decision tab shows one line for the team thread ("3 team comments, 1 new"). It opens the Comments tab.
struct TeamCountLine: View {
    @ObservedObject var model: SharingModel
    let onOpen: () -> Void

    var body: some View {
        if let line = MergedComments.countLine(model.comments) {
            Button(action: onOpen) {
                HStack(spacing: 6) {
                    Text(line)
                        .knockTextStyle(Theme.Typography.priorRevisionLink12w500)
                        .foregroundColor(Theme.Colors.ink2)
                    Text("\u{00B7} Show")
                        .knockTextStyle(Theme.Typography.priorRevisionLink12w500)
                        .foregroundColor(Theme.Colors.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .accessibilityHint("Opens the Comments tab")
        }
    }
}

/// One thread. With `showsLabels` (the Comments tab, WAG-397) each comment has its label: Team, Agent, You · on the page.
struct CommentThreadView: View {
    @ObservedObject var model: SharingModel
    let thread: CommentThread
    var showsLabels = false
    @State private var expanded = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var showsFolded: Bool { thread.isResolved && !expanded }

    var body: some View {
        Group {
            if showsFolded { foldedRow } else { openCard }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.list)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.Colors.line, lineWidth: 1))
        .animation(.easeOut(duration: 0.15), value: showsFolded)
    }

    private var foldedRow: some View {
        Button { expanded = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.Colors.ok)
                Text(CommentThreads.foldedLine(thread))
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerCursor()
        .accessibilityLabel(CommentThreads.foldedLine(thread))
        .accessibilityHint("Shows the thread")
    }

    private var openCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            commentView(thread.root, isRoot: true)
            ForEach(thread.replies) { reply in
                commentView(reply, isRoot: false)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) { Rectangle().fill(Theme.Colors.line2).frame(width: 2) }
            }
            if let problem = model.replyProblems[thread.id] {
                Text(problem)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.commentsClosed && !thread.isResolved { replyField }
        }
        .padding(12)
    }

    private func commentView(_ comment: SharedComment, isRoot: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let name = nameText(comment, isRoot: isRoot) {
                    Text(name)
                        .knockTextStyle(Theme.Typography.rowTitle13_5w600)
                        .foregroundColor(Theme.Colors.ink)
                        .help(comment.authorEmail ?? "")
                }
                if showsLabels { CommentLabelChip(text: MergedComments.label(comment)) }
                if let kind = SharedCommentText.kindLabel(comment) {
                    Text(kind)
                        .knockTextStyle(Theme.Typography.caption11_5w400)
                        .foregroundColor(Theme.Colors.ink3)
                }
                if comment.unread {
                    Circle().fill(Theme.Colors.honey500).frame(width: 6, height: 6)
                        .accessibilityLabel("New")
                }
                Spacer(minLength: 0)
                if isRoot { resolveButton }
            }
            if isRoot, let anchor = SharedCommentText.anchor(comment) {
                Text(anchor)
                    .knockTextStyle(Theme.Typography.body12_5w400)
                    .foregroundColor(Theme.Colors.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(comment.body)
                .knockTextStyle(Theme.Typography.body13w400)
                .foregroundColor(Theme.Colors.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The name above a comment. With labels on, the label already says "Agent" or "You · on the page", so only the round stays.
    private func nameText(_ comment: SharedComment, isRoot: Bool) -> String? {
        if showsLabels, !MergedComments.isTeam(comment) {
            return isRoot ? comment.revision.map { "Round \($0)" } : nil
        }
        return isRoot ? SharedCommentText.byline(comment) : CommentThreads.author(comment)
    }

    private var resolveButton: some View {
        QuietTextButton(title: thread.isResolved ? "Reopen" : "Resolve") {
            Task {
                await model.resolve(thread.id, resolved: !thread.isResolved)
                if thread.isResolved { expanded = false }
            }
        }
    }

    private var replyField: some View {
        let busy = model.replying.contains(thread.id)
        let canSend = CommentThreads.canSend(draft, busy: busy, commentsClosed: model.commentsClosed)
        return HStack(alignment: .bottom, spacing: 8) {
            TextField("Reply", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .focused($focused)
                .accessibilityLabel("Reply")
                .knockTextStyle(Theme.Typography.body13w400)
                .foregroundColor(Theme.Colors.ink)
                .padding(.vertical, 7)
                .padding(.horizontal, 10)
                .background(Theme.Colors.win)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Theme.Colors.honey500 : Theme.Colors.line, lineWidth: 1))
            Button { send() } label: {
                Text(busy ? "Sending..." : "Reply")
                    .knockTextStyle(Theme.Typography.buttonSm12_5w600)
                    .foregroundColor(canSend ? Theme.Colors.ink : Theme.Colors.ink3)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 12)
                    .background(canSend ? Theme.Colors.honeySoft : Theme.Colors.side)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canSend)
            .pointerCursor()
        }
    }

    private func send() {
        let text = draft
        Task { if await model.reply(to: thread.id, body: text) { draft = "" } }
    }
}

/// The small label that says whose comment it is (WAG-397): a neutral chip, like the other chips of the app.
struct CommentLabelChip: View {
    let text: String

    var body: some View {
        Text(text)
            .knockTextStyle(Theme.Typography.caption11_5w400)
            .foregroundColor(Theme.Colors.ink2)
            .padding(.vertical, 1)
            .padding(.horizontal, 7)
            .background(Theme.Colors.side)
            .clipShape(Capsule())
    }
}

/// A quiet text button, like "Change" in the Share sheet.
private struct QuietTextButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .knockTextStyle(Theme.Typography.caption13w500)
                .foregroundColor(isHovered ? Theme.Colors.ink : Theme.Colors.ink2)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerCursor()
    }
}
