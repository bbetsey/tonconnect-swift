import SwiftUI

/// The demo's shared look: grouped cards on the grouped background, nothing the
/// system does not already draw. The package brings its own look; the demo
/// stays plain around it.
enum DemoStyle {
    /// The column the screen keeps to in landscape and on iPad.
    static let columnWidth: CGFloat = 560
    static let cardRadius: CGFloat = 20
    static let spacing: CGFloat = 16
}

/// A titled card. The title is optional: the wallet card has none.
struct DemoCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DemoStyle.spacing)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: DemoStyle.cardRadius, style: .continuous))
    }
}

/// "Copied" for a moment after a tap, then the value again.
@MainActor
final class CopyFeedback: ObservableObject {
    @Published private(set) var copiedID: String?
    private var resetTask: Task<Void, Never>?

    func copy(_ value: String, id: String) {
        UIPasteboard.general.string = value
        copiedID = id
        resetTask?.cancel()
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.copiedID = nil
        }
    }
}

/// "UQAb…3xYz": the first and last characters of a long value.
func shortened(_ value: String, head: Int, tail: Int) -> String {
    guard value.count > head + tail + 1 else { return value }
    return "\(value.prefix(head))…\(value.suffix(tail))"
}
