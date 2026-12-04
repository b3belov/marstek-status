import SwiftUI

// Resolve to the property wrapper on SDKs where @State also names a macro.
typealias ViewState<Value> = State<Value>

struct PopoverRootView: View {
    let model: AppViewModel

    var body: some View {
        Group {
            switch model.page {
            case .dashboard:
                DashboardView(model: model)
            case .settings:
                SettingsView(model: model)
            }
        }
        .frame(width: 400, height: 600)
    }
}
