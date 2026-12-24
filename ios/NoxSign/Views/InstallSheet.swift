import SwiftUI
import UIKit

struct InstallSheet: View {
    @EnvironmentObject private var installer: InstallManager
    @Environment(\.dismiss) private var dismiss
    let session: InstallSession

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        headerCard
                        statusCard
                        Button {
                            installer.openInstaller()
                        } label: {
                            Label("Instalar ahora", systemImage: "arrow.down.app.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        Text("Se abrirá el diálogo de iOS «¿Instalar app?». Pulsa Instalar y espera; NoxSign mantiene el servidor activo en segundo plano.")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 6)
                        Button {
                            installer.openInstallPage()
                        } label: {
                            Label("Abrir página de instalación en Safari", systemImage: "safari.fill")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        stepsCard
                        serverCard
                        Button {
                            installer.stop()
                            dismiss()
                        } label: {
                            Label("Cerrar y detener servidor", systemImage: "stop.circle.fill")
                        }
                        .buttonStyle(DangerButtonStyle())
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle("Instalar IPA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var headerCard: some View {
        VStack(spacing: 12) {
            AppIconView(iconFile: session.item.iconFile, title: session.item.title, size: 82)
                .shadow(color: Color.white.opacity(0.14), radius: 18, x: 0, y: 8)
            Text(session.item.title)
                .font(.system(size: 21, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(session.item.bundleId)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 7) {
                BadgeView(text: "v\(session.item.version.isEmpty ? "1.0" : session.item.version)", color: Theme.accent)
                BadgeView(text: session.item.sizeText, color: Theme.accentAlt)
                BadgeView(text: "OTA LOCAL", color: Theme.accentAlt)
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: 18)
    }

    private var statusCard: some View {
        HStack(spacing: 10) {
            if installer.statusText.contains("enviada") || installer.statusText.contains("Confirma") {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(Theme.success)
            } else {
                ProgressView()
                    .tint(Theme.accentAlt)
            }
            Text(installer.statusText.isEmpty ? "Esperando al instalador de iOS…" : installer.statusText)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Spacer()
        }
        .card(padding: 14)
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Cómo se instala")
            InstallStep(number: "1", title: "Pulsa Instalar ahora", detail: "NoxSign sirve el manifest y la IPA firmada desde este iPhone.")
            InstallStep(number: "2", title: "Confirma en iOS", detail: "Acepta «Instalar app» cuando aparezca el diálogo del sistema.")
            InstallStep(number: "3", title: "Espera a que termine", detail: "No fuerces el cierre de NoxSign hasta que aparezca la app en el inicio.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Servidor local")
            InfoRow(icon: "network", title: "Dirección", value: "\(session.hostDisplay):\(session.port)", monospaced: true)
            Divider().overlay(Theme.stroke)
            Text(session.manifestURL)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.textMuted)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if session.hostDisplay == "127.0.0.1" {
                Text("Si iOS no inicia la descarga, prueba «Abrir página de instalación en Safari» o activa «Usar IP local para instalar» en Ajustes.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct InstallStep: View {
    let number: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text(detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
