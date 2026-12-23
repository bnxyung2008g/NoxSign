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

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var installer: InstallManager
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                HomeView(selectedTab: $selectedTab)
                    .tabItem { Label("Inicio", systemImage: "house.fill") }
                    .tag(0)
                AppsView()
                    .tabItem { Label("Apps", systemImage: "square.stack.3d.up.fill") }
                    .tag(1)
                GroupsView()
                    .tabItem { Label("Grupos", systemImage: "key.fill") }
                    .tag(2)
                DevicesView()
                    .tabItem { Label("UDIDs", systemImage: "iphone.gen3") }
                    .tag(3)
                SettingsView()
                    .tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
                    .tag(4)
            }
            .tint(Theme.accent)
            .sheet(item: $state.groupImportSeed) { seed in
                GroupImportSheet(seed: seed)
            }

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
        .sheet(item: $installer.session, onDismiss: { installer.stop() }) { session in
            InstallSheet(session: session)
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
