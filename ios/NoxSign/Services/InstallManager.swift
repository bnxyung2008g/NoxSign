import Foundation
import AVFoundation
import UIKit
import Combine

@MainActor
final class InstallManager: ObservableObject {
    @Published var session: InstallSession?
    @Published var statusText: String = ""
    @Published var errorMessage: String?

    private var server: LocalHTTPServer?
    private var player: AVAudioPlayer?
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
                version: item.version.isEmpty ? (item.build.isEmpty ? "1.0" : item.build) : item.version,
                useLocalIP: useLocalIP
            )
            server.onEvent = { [weak self] event in
                Task { @MainActor in
                    self?.statusText = event
                }
            }
            let port = try await server.start()
            self.server = server
            startKeepAlive()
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
        startKeepAlive()
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            Task { @MainActor in
                self?.openInstallPage()
            }
        }
    }

    func openInstallPage() {
        guard let session, let url = URL(string: session.installPageURL) else { return }
        startKeepAlive()
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            Task { @MainActor in
                self?.errorMessage = "No se pudo abrir Safari. Mantén NoxSign abierta e inténtalo de nuevo."
            }
        }
    }

    // Silent audio keeps the local OTA server alive while iOS downloads the IPA in the background.
    private func startKeepAlive() {
        beginBackground()
        if player?.isPlaying == true { return }
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try audioSession.setActive(true)
            guard let data = InstallManager.silentWAV() else { return }
            let newPlayer = try AVAudioPlayer(data: data)
            newPlayer.numberOfLoops = -1
            newPlayer.volume = 1.0
            newPlayer.prepareToPlay()
            newPlayer.play()
            player = newPlayer
        } catch {
            // Audio keep-alive is best effort; the background task still covers the first seconds.
        }
    }

    private func stopKeepAlive() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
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
        stopKeepAlive()
    }

    private static func silentWAV() -> Data? {
        let sampleRate: UInt32 = 8000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples: UInt32 = sampleRate
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = numSamples * UInt32(blockAlign)
        var data = Data()
        func append(_ text: String) {
            data.append(Data(text.utf8))
        }
        func appendLE32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        func appendLE16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        append("RIFF")
        appendLE32(36 + dataSize)
        append("WAVE")
        append("fmt ")
        appendLE32(16)
        appendLE16(1)
        appendLE16(channels)
        appendLE32(sampleRate)
        appendLE32(byteRate)
        appendLE16(blockAlign)
        appendLE16(bitsPerSample)
        append("data")
        appendLE32(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
