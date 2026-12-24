import SwiftUI

@main
@MainActor
struct NoxSignApp: App {
    @StateObject private var state = AppState()
    @StateObject private var installer = InstallManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .environmentObject(installer)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    Task { @MainActor in
                        await state.handleIncomingFile(url)
                    }
                }
        }
    }
}

private enum RootSheet: Identifiable {
    case groupImport(GroupImportSeed)
    case install(InstallSession)

    var id: String {
        switch self {
        case .groupImport(let seed): return "group-\(seed.id.uuidString)"
        case .install(let session): return "install-\(session.id.uuidString)"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var installer: InstallManager
    @State private var selectedTab: Int = 0
    @State private var rootSheet: RootSheet?

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                HomeView(selectedTab: $selectedTab)
                    .tabItem { Label("Firmar", systemImage: "signature") }
                    .tag(0)
                AppsView()
                    .tabItem { Label("Apps", systemImage: "square.stack.3d.up.fill") }
                    .tag(1)
                SettingsView()
                    .tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
                    .tag(2)
            }
            .tint(Theme.accent)

            if state.downloadActive {
                DownloadOverlay(name: state.downloadName, progress: state.downloadProgress)
                    .transition(.opacity)
                    .zIndex(2)
            }

            if let toast = state.toast {
                VStack {
                    Spacer()
                    ToastView(toast: toast)
                        .padding(.bottom, 78)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .zIndex(3)
                .allowsHitTesting(false)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .onReceive(state.$groupImportSeed) { seed in
            guard let seed else { return }
            rootSheet = .groupImport(seed)
        }
        .onReceive(installer.$session) { session in
            guard let session else { return }
            rootSheet = .install(session)
        }
        .sheet(item: $rootSheet, onDismiss: {
            state.clearGroupImportSeed()
            installer.stop()
        }) { sheet in
            switch sheet {
            case .groupImport(let seed):
                GroupImportSheet(seed: seed)
            case .install(let session):
                InstallSheet(session: session)
            }
        }
        .alert("No se pudo iniciar la instalación", isPresented: Binding(
            get: { installer.errorMessage != nil },
            set: { if !$0 { installer.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { installer.errorMessage = nil }
        } message: {
            Text(installer.errorMessage ?? "")
        }
    }
}
