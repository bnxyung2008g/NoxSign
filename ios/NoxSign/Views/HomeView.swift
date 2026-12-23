import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var state: AppState
    @Binding var selectedTab: Int
    @State private var showSources = false

    private var recentApps: [IPAItem] {
        Array(state.apps.prefix(3))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        header
                        activeGroupCard
                        statsRow
                        quickActions
                        recentSection
                        communitySection
                        footer
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 36)
                }
            }
            .navigationDestination(for: IPAItem.self) { item in
                AppDetailView(item: item)
            }
            .sheet(isPresented: $showSources) {
                SourcesView()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text(AppInfo.tagline)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .tracking(1.4)
            }
            Spacer()
            BadgeView(text: "v\(AppInfo.version)", color: Theme.accentAlt)
        }
    }

    private var activeGroupCard: some View {
        Button {
            selectedTab = 2
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                if let group = state.activeGroup {
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                            Image(systemName: "key.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(Theme.accentAlt)
                        }
                        .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            BadgeView(text: "GRUPO ACTIVO", color: Theme.accentAlt)
                            Text(group.name)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundColor(Theme.textPrimary)
                                .lineLimit(1)
                            Text(group.appID)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Theme.textMuted)
                            .padding(.top, 4)
                    }
                    HStack(spacing: 8) {
                        ExpiryBadge(group: group)
                        BadgeView(text: group.provisionsAllDevices ? "ENTERPRISE" : "\(group.deviceCount) DISP.", color: Theme.blue)
                        Spacer()
                        Text(group.teamID)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(Theme.textMuted)
                    }
                } else {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(Theme.accentAlt)
                        }
                        .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            BadgeView(text: "GRUPO ACTIVO", color: Theme.accentAlt)
                            Text("Aún no hay grupo activo")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundColor(Theme.textPrimary)
                            Text("Importa tu .p12 y .mobileprovision para empezar a firmar.")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Theme.textMuted)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Theme.heroGradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Theme.accent.opacity(0.28), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var statsRow: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatCard(value: "\(state.apps.count)", label: "Apps", icon: "square.stack.3d.up.fill", color: Theme.blue)
            StatCard(value: "\(state.signedCount)", label: "Firmadas", icon: "checkmark.seal.fill", color: Theme.success)
            StatCard(value: "\(state.devices.count)", label: "UDIDs", icon: "iphone.gen3", color: Theme.accentAlt)
            StatCard(value: "\(state.groups.count)", label: "Grupos", icon: "key.fill", color: Theme.accent)
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Acciones rápidas")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                QuickActionCard(icon: "square.and.arrow.down.fill", title: "Mis IPA", subtitle: "Importar o firmar", color: Theme.blue) {
                    selectedTab = 1
                }
                QuickActionCard(icon: "key.fill", title: "Active Group", subtitle: "Certificados y perfiles", color: Theme.accentAlt) {
                    selectedTab = 2
                }
                QuickActionCard(icon: "iphone.gen3", title: "UDIDs", subtitle: "Registrar y sincronizar", color: Theme.success) {
                    selectedTab = 3
                }
                QuickActionCard(icon: "globe", title: "Fuentes", subtitle: "Repos AltStore", color: Theme.accent) {
                    showSources = true
                }
                QuickActionCard(icon: "gearshape.fill", title: "Ajustes", subtitle: "Instalación y más", color: Theme.warning) {
                    selectedTab = 4
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "Recientes")
                if !state.apps.isEmpty {
                    Button("Ver todas") { selectedTab = 1 }
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.accentAlt)
                }
            }
            if recentApps.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(Theme.textMuted)
                    Text("Biblioteca vacía")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("Importa una IPA desde Archivos, una URL o una fuente.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .card()
            } else {
                VStack(spacing: 10) {
                    ForEach(recentApps) { item in
                        NavigationLink(value: item) {
                            AppRow(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var communitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Comunidad", subtitle: "Novedades, soporte y guías")
            CommunityLinksView()
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Hecho por BNXYUNG7")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            Text("© 2026 BNXYUNG7 · jaykonjustin@gmail.com")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }
}

struct StatCard: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 13)
    }
}

struct QuickActionCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(color.opacity(0.16))
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(color)
                }
                .frame(width: 36, height: 36)
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 13)
        }
        .buttonStyle(.plain)
    }
}
