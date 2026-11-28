import SwiftUI

/// WAG-426: shown in the case, above the reply area, when the reviewers picked different things. The case stays
/// with you and the agent keeps waiting. It shows nothing otherwise.
struct ReviewersDisagreeCard: View {
    @ObservedObject var model: SharingModel

    var body: some View {
        let rows = model.disagreeRows()
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(ShareSheetLogic.disagreeTitle)
                    .knockTextStyle(Theme.Typography.rowTitle13_5w600)
                    .foregroundColor(Theme.Colors.accent)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.name)
                            .knockTextStyle(Theme.Typography.body12_5w400)
                            .foregroundColor(Theme.Colors.ink)
                        Text(row.text)
                            .knockTextStyle(Theme.Typography.body12_5w400)
                            .foregroundColor(Theme.Colors.ink3)
                    }
                }
            }
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.honeySoft)
            .cornerRadius(Theme.Radius.recommendedBlock)
            .padding(.bottom, 8)
            .accessibilityIdentifier("reviewers-disagree-card")
        }
    }
}
