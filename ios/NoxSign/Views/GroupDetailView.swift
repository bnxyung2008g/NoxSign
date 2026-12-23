import SwiftUI
import UIKit

struct GroupDetailView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let groupID: UUID

    @State private var entitlementsText = ""
    @State private var showEntitlements = false
    @State private var entitlementsMessage: String?
    @State private var entitlementsError: String?
    @State private var confirmDelete = false

    private var group: CertificateGroup? {
        state.groups.first(where: { $0.id == groupID })
    }

    private var isActive: Bool {
        state.activeGroupID == groupID
    }

    var body: some View {
        ZStack {
            AppBackground()
            if let group {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard(group)
                        if !isActive {
                            Button {
                                state.setActive(group)
                            } label: {
                                Label("Activar este grupo", systemImage: "checkmark.seal.fill")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                        infoCard(group)
                        devicesCard(group)
                        entitlementsCard(group)
                        deleteButton
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 36)
                }
            } else {
                Text("Grupo no encontrado")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .navigationTitle("Grupo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            entitlementsText = GroupStore.entitlementsText(for: groupID)
        }
        .confirmationDialog("¿Eliminar este grupo?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                if let group {
                    state.deleteGroup(group)
                }
                dismiss()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borrarán el certificado, el perfil, los entitlements y la contraseña guardada.")
        }
    }

    private func headerCard(_ group: CertificateGroup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Theme.gradient)
                    Image(systemName: "seal.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if isActive {
                            BadgeView(text: "ACTIVO", color: Theme.success)
                        }
                        if group.isWildcard {
                            BadgeView(text: "COMODÍN", color: Theme.accentAlt)
                        }
                        if group.provisionsAllDevices {
                            BadgeView(text: "ENTERPRISE", color: Theme.blue)
                        }
                    }
                    Text(group.name)
                        .font(.system(size: 21, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text(group.appID)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            ExpiryBadge(group: group)
            if group.isExpired {
                ErrorBanner(text: "Este grupo está vencido. No se puede usar para firmar hasta importar uno vigente.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func infoCard(_ group: CertificateGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Detalles")
            InfoRow(icon: "person.2.fill", title: "Team ID", value: group.teamID.isEmpty ? "—" : group.teamID, monospaced: true)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "app.badge.fill", title: "App ID", value: group.appID, monospaced: true)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "doc.fill", title: "Perfil", value: group.profileName)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "certificate.fill", title: "Certificado", value: group.certCommonName)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "calendar.badge.clock", title: "Vence certificado", value: group.certExpires?.formatted(date: .abbreviated, time: .omitted) ?? "—")
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "calendar.badge.clock", title: "Vence perfil", value: group.profileExpires?.formatted(date: .abbreviated, time: .omitted) ?? "—")
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "iphone", title: "Dispositivos", value: group.provisionsAllDevices ? "Enterprise / todos" : "\(group.deviceCount)")
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "clock", title: "Importado", value: group.createdDate.formatted(date: .abbreviated, time: .shortened))
        }
        .card()
    }

    private func devicesCard(_ group: CertificateGroup) -> some View {
        let udids = state.profileUDIDs(for: group)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(
                title: "Dispositivos del perfil",
                subtitle: group.provisionsAllDevices ? "Enterprise · todos los dispositivos" : "\(udids.count) UDIDs en el perfil"
            )
            if group.provisionsAllDevices {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "building.2.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.blue)
                    Text("Este perfil es Enterprise y no requiere registrar UDIDs individuales: cubre cualquier dispositivo.")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if udids.isEmpty {
                Text("El perfil no incluye UDIDs. Regenera el .mobileprovision en el portal de Apple con tus dispositivos y vuelve a importarlo.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    ForEach(udids, id: \.self) { udid in
                        deviceRow(udid)
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        let added = state.syncDevices(from: group)
                        if added > 0 {
                            state.showToast("\(added) UDIDs añadidos al registro")
                        } else {
                            state.showToast("Todos los UDIDs ya estaban registrados", style: .info)
                        }
                    } label: {
                        Label("Sincronizar con mi lista", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button {
                        UIPasteboard.general.string = udids.joined(separator: "\n")
                        state.showToast("UDIDs copiados")
                    } label: {
                        Label("Copiar", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .card()
    }

    private func deviceRow(_ udid: String) -> some View {
        let registered = state.devices.contains(where: { $0.udid == udid })
        return HStack(spacing: 8) {
            Image(systemName: registered ? "checkmark.circle.fill" : "plus.circle")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(registered ? Theme.success : Theme.accentAlt)
            Text(udid)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            BadgeView(text: registered ? "REGISTRADO" : "NUEVO", color: registered ? Theme.success : Theme.accentAlt)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.cardSoft)
        )
    }

    private func entitlementsCard(_ group: CertificateGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showEntitlements.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Entitlements personalizados")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                        Text("Avanzado · opcional")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                    if group.hasEntitlements {
                        BadgeView(text: "ACTIVO", color: Theme.blue)
                    }
                    Image(systemName: showEntitlements ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.textMuted)
                }
            }
            .buttonStyle(.plain)

            if showEntitlements {
                Divider().overlay(Theme.stroke)
                Text("Plist XML que zsign usará en lugar de derivar los entitlements solo del perfil. Déjalo vacío para usar los del perfil.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $entitlementsText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 170)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.bgElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.stroke, lineWidth: 1)
                            )
                    )
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                HStack(spacing: 10) {
                    Button("Guardar") {
                        saveEntitlements(group)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("Quitar") {
                        entitlementsText = ""
                        saveEntitlements(group)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                if let entitlementsMessage {
                    Text(entitlementsMessage)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.success)
                }
                if let entitlementsError {
                    ErrorBanner(text: entitlementsError)
                }
            }
        }
        .card()
    }

    private var deleteButton: some View {
        Button {
            confirmDelete = true
        } label: {
            Label("Eliminar grupo", systemImage: "trash.fill")
        }
        .buttonStyle(DangerButtonStyle())
    }

    private func saveEntitlements(_ group: CertificateGroup) {
        entitlementsError = nil
        entitlementsMessage = nil
        do {
            let updated = try state.saveEntitlements(entitlementsText, for: group)
            entitlementsMessage = updated.hasEntitlements ? "Entitlements guardados." : "Entitlements eliminados."
        } catch {
            entitlementsError = error.localizedDescription
        }
    }
}
