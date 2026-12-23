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
                        udidSection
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
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "iphone.gen3", title: "UDIDs registrados", value: "\(state.devices.count)")
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "checkmark.shield.fill", title: "Cubiertos por grupo activo", value: "\(state.coveredDeviceCount)")
                Button {
                    state.cleanupTemps()
                } label: {
                    Label("Limpiar archivos temporales", systemImage: "sparkles")
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Las IPAs se guardan en Documentos/NoxSign y son visibles desde la app Archivos. Los grupos viven en Application Support y las contraseñas en el Keychain.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
        }
    }

    private var udidSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Dispositivos y UDIDs")
            VStack(alignment: .leading, spacing: 12) {
                Text("Registra el UDID de este dispositivo con el perfil temporal y sincroniza los UDIDs de tus perfiles .mobileprovision. Los dispositivos se gestionan en la pestaña UDIDs.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    state.syncAllProfiles()
                } label: {
                    Label("Sincronizar UDIDs de todos los perfiles", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Tras usar el registro automático, puedes eliminar el perfil en Ajustes de iOS › General › VPN y gestión de dispositivos.")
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
                    BrandMark(size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppInfo.name)
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                        Text("Firmador e instalador IPA on-device · v\(AppInfo.version)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                }
                Text("Importa tu certificado y perfil, descarga o importa IPAs, fírmalas con zsign en tu iPhone, instálalas por OTA local y gestiona los UDIDs de tus dispositivos. Todo el proceso ocurre en el dispositivo.")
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
            Text("NoxSign no incluye certificados, perfiles ni apps. Usa únicamente certificados de desarrollador que controles y contenido que tengas permiso para firmar o instalar. NoxSign no verifica la autenticidad del certificado contra Apple.")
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
