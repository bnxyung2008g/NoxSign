import Foundation
import UIKit
import Combine

@MainActor
final class InstallManager: ObservableObject {
    @Published var session: InstallSession?
    @Published var statusText: String = ""
    @Published var errorMessage: String?

    private var server: LocalHTTPServer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func prepare(item: IPAItem, useLocalIP: Bool) async {
        stop()
        errorMessage = nil
        let fm = FileManager.default
        guard fm.fileExists(atPath: item.fileURL.path) else {
            errorMessage = "No se encontró el archivo IPA en la biblioteca."
            return
        }
        do {
            let server = LocalHTTPServer(
                ipaURL: item.fileURL,
                iconURL: AppPaths.iconURL(item.iconFile),
                title: item.title,
                bundleId: item.bundleId,
                version: item.build.isEmpty ? (item.version.isEmpty ? "1.0" : item.version) : item.build,
                useLocalIP: useLocalIP
            )
            server.onEvent = { [weak self] event in
                Task { @MainActor in
                    self?.statusText = event
                }
            }
            let port = try await server.start()
            self.server = server
            self.statusText = "Servidor local listo (puerto \(port))"
            self.session = InstallSession(
                id: UUID(),
                item: item,
                manifestURL: server.manifestURL,
                installURL: server.installURL,
                hostDisplay: server.hostDisplay,
                port: port
            )
        } catch {
            self.errorMessage = "No se pudo iniciar el servidor local: \(error.localizedDescription)"
        }
    }

    func openInstaller() {
        guard let session, let url = URL(string: session.installURL) else { return }
        beginBackground()
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            Task { @MainActor in
                self?.openInstallPage()
            }
        }
    }

    func openInstallPage() {
        guard let session, let url = URL(string: session.installPageURL) else { return }
        beginBackground()
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            Task { @MainActor in
                self?.errorMessage = "No se pudo abrir Safari. Mantén NoxSign abierta e inténtalo de nuevo."
            }
        }
    }

    private func beginBackground() {
        endBackground()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "NoxSign-OTA") { [weak self] in
            Task { @MainActor in
                self?.endBackground()
            }
        }
    }

    private func endBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    func stop() {
        server?.stop()
        server = nil
        session = nil
        statusText = ""
        endBackground()
    }
}
