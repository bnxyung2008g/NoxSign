import SwiftUI

struct GroupsView: View {
    @EnvironmentObject private var state: AppState
    @State private var showImport = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenTitle(title: "Grupos activos", subtitle: "Certificados, perfiles y App ID", systemImage: "key.fill")
                        introCard
                        if let active = state.activeGroup {
                            activeHero(active)
                        }
                        HStack {
                            SectionTitle(title: "Tus grupos")
                            Spacer()
                            Button {
                                showImport = true
                            } label: {
                                Label("Nuevo", systemImage: "plus")
                            }
                            .buttonStyle(SmallPillButtonStyle())
                        }
                        if state.groups.isEmpty {
                            emptyCard
                        } else {
                            VStack(spacing: 12) {
                                ForEach(state.groups) { group in
                                    GroupCard(group: group, isActive: group.id == state.activeGroupID) {
                                        state.setActive(group)
                                    }
                                }
                            }
                        }
                        Button {
                            showImport = true
                        } label: {
                            Label("Importar grupo", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        footerNote
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 36)
                }
            }
            .navigationDestination(for: CertificateGroup.self) { group in
                GroupDetailView(groupID: group.id)
            }
            .sheet(isPresented: $showImport) {
                GroupImportSheet()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var introCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Theme.accentAlt)
            Text("Un grupo combina tu certificado .p12, su contraseña y el perfil .mobileprovision. El grupo activo se usa para firmar todas las IPA.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14)
    }

    private func activeHero(_ group: CertificateGroup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Theme.accentAlt)
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    BadgeView(text: "GRUPO ACTIVO", color: Theme.accentAlt)
                    Text(group.name)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(2)
                    Text(group.appID)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                ExpiryBadge(group: group)
                BadgeView(text: group.provisionsAllDevices ? "ENTERPRISE" : "\(group.deviceCount) DISP.", color: Theme.blue)
                Spacer()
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

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "key.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundColor(Theme.textMuted)
            Text("Sin grupos")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text("Importa tu archivo .p12 / .pfx y tu .mobileprovision para crear tu primer grupo activo.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
        .card()
    }

    private var footerNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Theme.textMuted)
            Text("Las contraseñas se guardan en el Keychain del dispositivo. Los archivos del grupo viven solo dentro de esta app.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

struct GroupCard: View {
    let group: CertificateGroup
    let isActive: Bool
    let onActivate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: group) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isActive ? Theme.accent.opacity(0.20) : Theme.cardSoft)
                        Image(systemName: "seal.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(isActive ? Theme.accentAlt : Theme.textSecondary)
                    }
                    .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.name)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                            .lineLimit(1)
                        Text(group.appID)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                        Text("Equipo \(group.teamID) · \(group.profileExpires.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "sin fecha")")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.textMuted)
                }
            }
            .buttonStyle(.plain)

            Divider().overlay(Theme.stroke)

            HStack(spacing: 8) {
                ExpiryBadge(group: group)
                if group.isWildcard {
                    BadgeView(text: "COMODÍN", color: Theme.accentAlt)
                }
                if group.provisionsAllDevices {
                    BadgeView(text: "ENTERPRISE", color: Theme.blue)
                }
                Spacer()
                if isActive {
                    BadgeView(text: "ACTIVO", color: Theme.success)
                } else {
                    Button {
                        onActivate()
                    } label: {
                        Label("Activar", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(SmallPillButtonStyle())
                }
            }
        }
        .card(padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(isActive ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1.2)
        )
    }
}
