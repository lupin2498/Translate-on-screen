import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack(path: $model.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .result:
                        ResultScreen()
                    case .settings:
                        SettingsView()
                    case .guide:
                        GuideView()
                    case .pickSource:
                        LanguagePickerView(
                            title: L10n.sourceLang,
                            languages: Languages.sources(autoLabel: L10n.autoDetect),
                            selection: $model.source)
                    case .pickTarget:
                        LanguagePickerView(
                            title: L10n.targetLang,
                            languages: Languages.targets,
                            selection: $model.target)
                    }
                }
        }
        .alert(
            L10n.appName,
            isPresented: Binding(
                get: { model.alert != nil },
                set: { shown in
                    if !shown { model.alert = nil }
                }),
            presenting: model.alert
        ) { info in
            if info.offersSettings {
                Button(L10n.openSettings) { model.openSystemSettings() }
            }
            Button(L10n.close, role: .cancel) {}
        } message: { info in
            Text(info.message)
        }
    }
}
