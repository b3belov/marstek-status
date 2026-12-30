import SwiftUI

// Resolve to the property wrapper on SDKs where @State also names a macro.
typealias ViewState<Value> = State<Value>

struct PopoverRootView: View {
    static let width: CGFloat = 400
    static let maxBodyHeight: CGFloat = 660
    static let maxSubpageBodyHeight: CGFloat = 605

    let model: AppViewModel
    let updates: ReleaseUpdates

    var body: some View {
        VStack(spacing: 0) {
            switch model.page {
            case .dashboard:
                DashboardView(model: model)
            case .settings:
                SettingsView(model: model)
            case .diagnostics:
                DiagnosticsView(model: model)
            }
            Divider()
            AppFooter(updates: updates)
        }
        .frame(width: Self.width)
    }
}

struct PopoverPageHeader: View {
    let title: LocalizedStringKey
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Label("Back", systemImage: "chevron.left")
            }
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(15)
    }
}
