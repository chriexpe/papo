//! Everybody in a call, as pictures with their names, in the middle of the page. The own person is
//! last, and nobody moves while talking.

import PapoFFI
import PapoModel
import SwiftUI

struct CallRoom: View {
    let people: [FfiCallPerson]
    let account: OpenAccount
    let open: (FfiCallPerson) -> Void

    var body: some View {
        CentredRows(gap: CGSize(width: 14, height: 26)) {
            ForEach(people, id: \.userId) { person in
                CallRoomPerson(person: person, account: account) { open(person) }
            }
        }
    }
}

private struct CallRoomPerson: View {
    let person: FfiCallPerson
    let account: OpenAccount
    let open: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 104

    var body: some View {
        Button(action: open) {
            VStack(spacing: 12) {
                CallFace(person: person, size: 64, account: account)
                    .overlay(alignment: .bottomTrailing) {
                        if let off = person.audio.offIcon { badge(off) }
                    }
                Text(verbatim: person.shownName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.top, CallFace.gap * 2)
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: person.spoken))
        .accessibilityIdentifier("call-person")
    }

    private func badge(_ icon: String) -> some View {
        Image(decorative: icon)
            .resizable()
            .frame(width: 16, height: 16)
            .foregroundStyle(Color.papoDangerText)
            .frame(width: 24, height: 24)
            .background(Color.papoTile, in: .circle)
            .offset(x: 6, y: 6)
    }
}

/// Side by side in the middle, and on to the next line where there is no more room.
private nonisolated struct CentredRows: Layout {
    let gap: CGSize

    private struct Line {
        var subviews: [LayoutSubview] = []
        var size = CGSize.zero
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(proposal.width ?? .infinity, subviews)
        let gaps = gap.height * CGFloat(max(0, lines.count - 1))
        return CGSize(
            width: proposal.width ?? lines.map(\.size.width).max() ?? 0,
            height: lines.map(\.size.height).reduce(gaps, +))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var top = bounds.minY
        for line in lines(bounds.width, subviews) {
            var leading = bounds.midX - line.size.width / 2
            for subview in line.subviews {
                subview.place(at: CGPoint(x: leading, y: top), proposal: .unspecified)
                leading += subview.sizeThatFits(.unspecified).width + gap.width
            }
            top += line.size.height + gap.height
        }
    }

    private func lines(_ width: CGFloat, _ subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            // Half a point of slack, since the width comes back rounded to the screen's pixels.
            if let last = lines.last, last.size.width + gap.width + size.width <= width + 0.5 {
                lines[lines.count - 1].size.width += gap.width + size.width
            } else {
                lines.append(Line(size: CGSize(width: size.width, height: 0)))
            }
            lines[lines.count - 1].subviews.append(subview)
            lines[lines.count - 1].size.height = max(
                lines[lines.count - 1].size.height, size.height)
        }
        return lines
    }
}
