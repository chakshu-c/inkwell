import SwiftUI

/// Gives a page the room there is, and nothing else. Without it SwiftUI first tries the page on
/// infinitely narrow and infinitely wide, which for a long one costs more than drawing it.
struct Room<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear.overlay(alignment: .top) { content.frame(maxWidth: .infinity, maxHeight: .infinity) }
    }
}

/// Columns of equal width, for the same reason.
struct Columns: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 960, height: 0)).width
        let column = columnWidth(width, subviews.count)
        return CGSize(width: width, height: subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(bounds.width, subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (column + spacing), y: bounds.minY), proposal: ProposedViewSize(width: column, height: nil))
        }
    }

    private func columnWidth(_ width: CGFloat, _ count: Int) -> CGFloat {
        max(0, (width - spacing * CGFloat(max(0, count - 1))) / CGFloat(max(1, count)))
    }
}
