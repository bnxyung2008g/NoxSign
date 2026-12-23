import Foundation
import AVFoundation
import UIKit
import Combine

@MainActor
final class UDIDCaptureManager: ObservableObject {
    @Published var isRunning = false
    @Published var statusText = ""
    @Published var errorMessage: String?
    @Published var lastCapture: CapturedUDID?
    @Published var pageURL = ""

    private var server: UDIDCaptureServer?
    private var player: AVAudioPlayer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func start() async {
        guard !isRunning else { return }
        errorMessage = nil
        lastCapture = nil
        statusText = "Iniciando servidor local…"
        do {
            let server = UDIDCaptureServer()
            server.onEvent = { [weak self] event in
                Task { @MainActor in
                    self?.statusText = event
                }
            }
            server.onCapture = { [weak self] captured in
                Task { @MainActor in
                    guard let self else { return }
                    self.lastCapture = captured
                    self.statusText = "UDID capturado: \(captured.udid)"
                }
            }
            let port = try await server.start()
            self.server = server
            self.pageURL = server.pageURL
            self.isRunning = true
            self.statusText = "Servidor listo (puerto \(port))"
        } catch {
            self.errorMessage = "No se pudo iniciar el registro: \(error.localizedDescription)"
            self.isRunning = false
            self.pageURL = ""
        }
    }

    func stop() {
        server?.stop()
        server = nil
        stopKeepAlive()
        endBackground()
        isRunning = false
        pageURL = ""
        statusText = ""
        lastCapture = nil
        errorMessage = nil
    }

    func openProfilePage() {
        guard isRunning, let url = URL(string: pageURL), !pageURL.isEmpty else { return }
        startKeepAlive()
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            Task { @MainActor in
                self?.errorMessage = "No se pudo abrir Safari. Toca de nuevo «Abrir en Safari»."
            }
        }
    }

    // Keeps the app alive while the user leaves NoxSign to accept the profile in Settings.
    private func startKeepAlive() {
        beginBackground()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            guard let data = UDIDCaptureManager.silentWAV() else { return }
            let player = try AVAudioPlayer(data: data)
            player.numberOfLoops = -1
            player.volume = 1.0
            player.prepareToPlay()
            player.play()
            self.player = player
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
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "NoxSign-UDID") { [weak self] in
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
