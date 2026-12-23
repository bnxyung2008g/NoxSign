import SwiftUI

struct AppDetailView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var installer: InstallManager
    @Environment(\.dismiss) private var dismiss
    let item: IPAItem

    @State private var showSign = false
    @State private var confirmDelete = false

    private var current: IPAItem {
        state.apps.first(where: { $0.id == item.id }) ?? item
    }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    hero
                    actions
                    detailsCard
                    fileCard
                    deleteButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 36)
            }
        }
        .navigationTitle("IPA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $showSign) {
            SignSheet(item: current)
        }
        .confirmationDialog("¿Eliminar esta IPA?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                state.deleteApp(current)
                dismiss()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borrará el archivo «\(current.fileName)» de la biblioteca.")
        }
    }

    private var hero: some View {
        VStack(spacing: 12) {
            AppIconView(iconFile: current.iconFile, title: current.title, size: 104)
                .shadow(color: Theme.accent.opacity(0.30), radius: 24, x: 0, y: 10)
            Text(current.title)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(current.bundleId)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 7) {
                BadgeView(
                    text: current.kind.label,
                    color: current.kind == .signed ? Theme.success : Theme.blue
                )
                if let group = current.signedWith?.nonEmpty {
                    BadgeView(text: group, color: Theme.accentAlt)
                }
                if !current.version.isEmpty {
                    BadgeView(text: "v\(current.version)", color: Theme.accent)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if current.kind == .signed {
                Button {
                    Task { @MainActor in
                        await installer.prepare(item: current, useLocalIP: state.useLocalIP)
                    }
                } label: {
                    Label("Instalar en este iPhone", systemImage: "arrow.down.app.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    showSign = true
                } label: {
                    Label("Volver a firmar", systemImage: "signature")
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                Button {
                    showSign = true
                } label: {
                    Label("Firmar IPA", systemImage: "signature")
                }
                .buttonStyle(PrimaryButtonStyle())

                Text("Las IPA importadas no se pueden instalar hasta que las firmes con tu grupo activo.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
            }
            ShareLink(item: current.fileURL) {
                Label("Compartir / Guardar en Archivos", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Información")
            InfoRow(icon: "shippingbox.fill", title: "Bundle ID", value: current.bundleId.isEmpty ? "—" : current.bundleId, monospaced: true)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "tag.fill", title: "Versión", value: current.versionSummary)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "iphone", title: "iOS mínimo", value: current.minOs.isEmpty ? "—" : current.minOs)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "internaldrive.fill", title: "Tamaño", value: current.sizeText)
            Divider().overlay(Theme.stroke)
            InfoRow(icon: "calendar", title: "Añadida", value: current.addedDate.formatted(date: .abbreviated, time: .shortened))
            if let group = current.signedWith?.nonEmpty {
                Divider().overlay(Theme.stroke)
                InfoRow(icon: "key.fill", title: "Firmada con", value: group)
            }
        }
        .card()
    }

    private var fileCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Archivo")
            Text(current.fileName)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text(current.fileURL.path)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.textMuted)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var deleteButton: some View {
        Button {
            confirmDelete = true
        } label: {
            Label("Eliminar IPA", systemImage: "trash.fill")
        }
        .buttonStyle(DangerButtonStyle())
    }
}
