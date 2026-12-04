import SwiftUI

// Resolve to the property wrapper on SDKs where @State also names a macro.
typealias ViewState<Value> = State<Value>

struct PopoverRootView: View {
    static let contentSize = CGSize(width: 400, height: 700)

    let model: AppViewModel
    let updates: ReleaseUpdates

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.page {
                case .dashboard:
                    DashboardView(model: model)
                case .settings:
                    SettingsView(model: model)
                case .diagnostics:
                    DiagnosticsView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            AppFooter(updates: updates)
        }
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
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
