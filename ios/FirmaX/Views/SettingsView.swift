import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        ScreenTitle(title: "Ajustes", subtitle: "Instalación, almacenamiento y más", systemImage: "gearshape.fill")
                        installSection
                        storageSection
                        communitySection
                        aboutSection
                        legalNote
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 36)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var installSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Instalación")
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $state.useLocalIP) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Usar IP local para instalar")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                        Text("El servidor OTA se anuncia con la IP de tu red (Wi‑Fi o datos) en lugar de 127.0.0.1. Actívalo si el instalador no inicia la descarga.")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "network", title: "Método actual", value: state.useLocalIP ? "IP local (LAN)" : "Loopback 127.0.0.1")
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "lock.fill", title: "Servidor", value: "HTTP local temporal")
            }
            .card()
        }
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Almacenamiento")
            VStack(alignment: .leading, spacing: 12) {
                InfoRow(icon: "internaldrive.fill", title: "Espacio usado", value: state.storageText)
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "square.stack.3d.up.fill", title: "IPAs en biblioteca", value: "\(state.apps.count)")
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "key.fill", title: "Grupos guardados", value: "\(state.groups.count)")
                Button {
                    state.cleanupTemps()
                } label: {
                    Label("Limpiar archivos temporales", systemImage: "sparkles")
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Las IPAs se guardan en Documentos/FirmaX y son visibles desde la app Archivos. Los grupos viven en Application Support y las contraseñas en el Keychain.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
        }
    }

    private var communitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Comunidad", subtitle: "Únete y comparte")
            CommunityLinksView()
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Acerca de")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.gradient)
                        Image(systemName: "signature")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundColor(.white)
                    }
                    .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Firma X")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                        Text("Firmador e instalador IPA on-device · v1.0.0")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                }
                Text("Importa tu certificado y perfil, descarga o importa IPAs, fírmalas con zsign en tu iPhone e instálalas por OTA local. Todo el proceso ocurre en el dispositivo.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider().overlay(Theme.stroke)
                Link(destination: URL(string: "mailto:jaykonjustin@gmail.com")!) {
                    HStack(spacing: 10) {
                        Image(systemName: "envelope.fill")
                            .foregroundColor(Theme.accentAlt)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("BNXYUNG7")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundColor(Theme.textPrimary)
                            Text("jaykonjustin@gmail.com")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Theme.textMuted)
                    }
                }
            }
            .card()
        }
    }

    private var legalNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Uso responsable")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textMuted)
            Text("Firma X no incluye certificados, perfiles ni apps. Usa únicamente certificados de desarrollador que controles y contenido que tengas permiso para firmar o instalar. Firma X no verifica la autenticidad del certificado contra Apple.")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            Text("© 2026 BNXYUNG7. Todos los derechos reservados.")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textMuted)
                .padding(.top, 2)
        }
        .padding(.horizontal, 4)
    }
}
