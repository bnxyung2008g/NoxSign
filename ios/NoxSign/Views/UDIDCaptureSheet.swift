import SwiftUI
import UIKit

struct UDIDCaptureSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var capture: UDIDCaptureManager

    @State private var copied = false
    @State private var isStarting = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard
                        stepsCard
                        statusCard
                        if let errorMessage = capture.errorMessage {
                            ErrorBanner(text: errorMessage)
                        }
                        if let captured = capture.lastCapture {
                            resultCard(captured)
                        }
                        actions
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle("Registrar UDID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if !capture.isRunning {
                await startCapture()
            }
        }
        .onChange(of: capture.lastCapture) { captured in
            guard let captured else { return }
            register(captured)
        }
        .onDisappear {
            capture.stop()
        }
    }

    private var headerCard: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.gradient)
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text("Captura automática de UDID")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text("NoxSign levanta un servidor local en 127.0.0.1 y sirve un perfil temporal de registro. Al instalarlo, iOS envía el UDID y se guarda solo en tu lista.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Pasos")
            InstallStep(number: "1", title: "Abrir en Safari", detail: "Pulsa «Abrir en Safari». Se abre la página local de NoxSign.")
            InstallStep(number: "2", title: "Descargar el perfil", detail: "Pulsa «Descargar perfil de registro» y luego «Permitir».")
            InstallStep(number: "3", title: "Instalar en Ajustes", detail: "iOS abre Ajustes › Perfil descargado. Pulsa Instalar y escribe tu código si lo pide.")
            InstallStep(number: "4", title: "UDID registrado", detail: "Vuelve a NoxSign: el UDID aparece aquí y en tu lista de dispositivos. Puedes borrar el perfil después.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Circle()
                    .fill(capture.isRunning ? Theme.success : Theme.textMuted)
                    .frame(width: 8, height: 8)
                Text(capture.isRunning ? "Servidor de registro activo" : "Servidor detenido")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                if capture.isRunning {
                    ProgressView().tint(Theme.accentAlt)
                }
            }
            if !capture.pageURL.isEmpty {
                Text(capture.pageURL)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(Theme.accentAlt)
                    .textSelection(.enabled)
            }
            if !capture.statusText.isEmpty {
                Text(capture.statusText)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func resultCard(_ captured: CapturedUDID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.success)
                Text("UDID capturado")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
            }
            if !captured.product.isEmpty || !captured.version.isEmpty {
                Text([captured.product, captured.version.isEmpty ? "" : "iOS \(captured.version)"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
            }
            Text(captured.udid)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.accentAlt)
                .textSelection(.enabled)
            if let device = state.devices.first(where: { $0.udid == captured.udid }) {
                HStack(spacing: 7) {
                    BadgeView(text: "EN TU LISTA", color: Theme.success)
                    if state.deviceIsCovered(device) {
                        BadgeView(text: "CUBIERTO", color: Theme.success)
                    } else if state.activeGroup != nil {
                        BadgeView(text: "FUERA DEL PERFIL ACTIVO", color: Theme.warning)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.success.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.success.opacity(0.30), lineWidth: 1)
                )
        )
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if capture.isRunning {
                Button {
                    capture.openProfilePage()
                } label: {
                    Label("Abrir en Safari", systemImage: "safari.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    UIPasteboard.general.string = capture.pageURL
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Enlace copiado" : "Copiar enlace local", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    capture.stop()
                    Task { @MainActor in
                        await startCapture()
                    }
                } label: {
                    Label("Reiniciar servidor", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    capture.stop()
                } label: {
                    Label("Detener registro", systemImage: "stop.circle.fill")
                }
                .buttonStyle(DangerButtonStyle())
            } else {
                Button {
                    Task { @MainActor in
                        await startCapture()
                    }
                } label: {
                    Label(isStarting ? "Iniciando…" : "Iniciar registro", systemImage: "play.circle.fill")
                }
                .buttonStyle(PrimaryButtonStyle(disabled: isStarting))
                .disabled(isStarting)
            }
        }
    }

    private func startCapture() async {
        guard !isStarting else { return }
        isStarting = true
        await capture.start()
        isStarting = false
    }

    private func register(_ captured: CapturedUDID) {
        let existed = state.devices.contains(where: { $0.udid == captured.udid })
        guard let device = state.registerCapturedUDID(captured) else {
            state.showToast("UDID inválido capturado", style: .error)
            return
        }
        state.showToast(existed ? "UDID actualizado: \(device.udid)" : "UDID registrado: \(device.udid)")
    }
}
