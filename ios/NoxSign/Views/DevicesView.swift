import SwiftUI
import UIKit

struct DevicesView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var capture = UDIDCaptureManager()

    private enum ActiveSheet: Identifiable {
        case capture
        case add
        case edit(RegisteredDevice)

        var id: String {
            switch self {
            case .capture: return "capture"
            case .add: return "add"
            case .edit(let device): return "edit-\(device.id.uuidString)"
            }
        }
    }

    @State private var query = ""
    @State private var activeSheet: ActiveSheet?
    @State private var deviceToDelete: RegisteredDevice?

    private var filtered: [RegisteredDevice] {
        let needle = query.trimmed.lowercased()
        guard !needle.isEmpty else { return state.devices }
        return state.devices.filter { device in
            device.udid.lowercased().contains(needle)
                || device.name.lowercased().contains(needle)
                || device.model.lowercased().contains(needle)
                || device.iosVersion.lowercased().contains(needle)
                || device.note.lowercased().contains(needle)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenTitle(title: "UDIDs", subtitle: "Registro y cobertura de dispositivos", systemImage: "iphone.gen3")
                        summaryCard
                        captureCard
                        searchBar
                        HStack {
                            SectionTitle(title: "Dispositivos", subtitle: "\(filtered.count) de \(state.devices.count)")
                            Spacer()
                            Button {
                                activeSheet = .add
                            } label: {
                                Label("Añadir", systemImage: "plus")
                            }
                            .buttonStyle(SmallPillButtonStyle(tint: Theme.accent))
                        }
                        if filtered.isEmpty {
                            emptyCard
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(filtered) { device in
                                    DeviceCard(
                                        device: device,
                                        covered: coverage(for: device),
                                        onEdit: { activeSheet = .edit(device) },
                                        onCopy: { copyUDID(device) },
                                        onDelete: { deviceToDelete = device }
                                    )
                                }
                            }
                        }
                        exportSection
                        footerNote
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 36)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .capture:
                    UDIDCaptureSheet(capture: capture)
                case .add:
                    DeviceFormSheet(editing: nil)
                case .edit(let device):
                    DeviceFormSheet(editing: device)
                }
            }
            .confirmationDialog("¿Eliminar este dispositivo?", isPresented: Binding(
                get: { deviceToDelete != nil },
                set: { if !$0 { deviceToDelete = nil } }
            ), titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) {
                    if let device = deviceToDelete {
                        state.deleteDevice(device)
                        deviceToDelete = nil
                    }
                }
                Button("Cancelar", role: .cancel) {
                    deviceToDelete = nil
                }
            } message: {
                Text(deviceToDelete?.udid ?? "")
            }
        }
    }

    private func coverage(for device: RegisteredDevice) -> Bool? {
        guard state.activeGroup != nil else { return nil }
        return state.deviceIsCovered(device)
    }

    private func copyUDID(_ device: RegisteredDevice) {
        UIPasteboard.general.string = device.udid
        state.showToast("UDID copiado")
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                SummaryTile(value: "\(state.devices.count)", label: "Registrados", icon: "iphone.gen3", color: Theme.accent)
                SummaryTile(value: "\(state.coveredDeviceCount)", label: "Cubiertos", icon: "checkmark.shield.fill", color: Theme.success)
            }
            if let group = state.activeGroup {
                HStack(spacing: 8) {
                    Image(systemName: group.provisionsAllDevices ? "building.2.fill" : "doc.badge.gearshape.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.accentAlt)
                    Text(group.provisionsAllDevices
                         ? "Grupo activo Enterprise: cubre todos los UDIDs."
                         : "Grupo activo «\(group.name)»: el perfil incluye \(group.deviceCount) UDIDs.")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            } else {
                Text("Sin grupo activo: importa un certificado y perfil en Grupos para comprobar la cobertura.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private var captureCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accentAlt.opacity(0.14))
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.accentAlt)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Registro automático")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("Captura el UDID de este dispositivo con un perfil temporal y guárdalo en tu lista.")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            Button {
                activeSheet = .capture
            } label: {
                Label("Registrar UDID de este dispositivo", systemImage: "qrcode.viewfinder")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button {
                state.syncAllProfiles()
            } label: {
                Label("Sincronizar UDIDs de mis perfiles", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .card()
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.textMuted)
            TextField("Buscar UDID, nombre, modelo o iOS", text: $query)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(Theme.textMuted)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
        )
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 32, weight: .semibold))
                .foregroundColor(Theme.textMuted)
            Text(state.devices.isEmpty ? "Sin dispositivos" : "Sin resultados")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text(state.devices.isEmpty
                 ? "Usa el registro automático, sincroniza los UDIDs de tus perfiles o añade uno manualmente."
                 : "Prueba con otro UDID, nombre o modelo.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
        .card()
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Exportar", subtitle: "Comparte o guarda tu lista de UDIDs")
            if state.devices.isEmpty {
                Text("Añade al menos un UDID para exportar la lista en CSV.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 14)
            } else {
                ShareLink(item: state.devicesExportText) {
                    Label("Exportar lista (CSV)", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var footerNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Theme.textMuted)
            Text("Los UDIDs se guardan solo en este dispositivo (Application Support). El perfil de registro se elimina cuando quieras desde Ajustes › Perfil descargado.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

struct SummaryTile: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.16))
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(color)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.cardSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
        )
    }
}

struct DeviceCard: View {
    let device: RegisteredDevice
    let covered: Bool?
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    private var displayName: String {
        if let name = device.name.nonEmpty { return name }
        if let model = device.model.nonEmpty { return model }
        return "Dispositivo"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accent.opacity(0.16))
                    Image(systemName: "iphone.gen3")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(Theme.accent)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                    if !device.detailLine.isEmpty {
                        Text(device.detailLine)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Text(device.udid)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(Theme.accentAlt)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 4)
                Menu {
                    Button {
                        onCopy()
                    } label: {
                        Label("Copiar UDID", systemImage: "doc.on.doc")
                    }
                    Button {
                        onEdit()
                    } label: {
                        Label("Editar", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("Eliminar", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Theme.textMuted)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.cardSoft))
                }
            }
            HStack(spacing: 7) {
                coverageBadge
                BadgeView(text: device.source.uppercased(), color: Theme.textMuted)
                Spacer(minLength: 0)
            }
            if let note = device.note.nonEmpty {
                Text(note)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(2)
            }
        }
        .card(padding: 14)
    }

    @ViewBuilder
    private var coverageBadge: some View {
        if let covered {
            if covered {
                BadgeView(text: "CUBIERTO", color: Theme.success)
            } else {
                BadgeView(text: "FUERA DEL PERFIL", color: Theme.warning)
            }
        } else {
            BadgeView(text: "SIN GRUPO", color: Theme.textMuted)
        }
    }
}

struct DeviceFormSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let editing: RegisteredDevice?

    @State private var udid = ""
    @State private var name = ""
    @State private var model = ""
    @State private var iosVersion = ""
    @State private var note = ""
    @State private var errorMessage: String?

    private var isEditing: Bool {
        editing != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        intro
                        field(title: "UDID", placeholder: "00008150-XXXXXXXXXXXXXXXX", text: $udid, monospaced: true)
                        field(title: "Nombre (opcional)", placeholder: "Ej. iPhone de Justin", text: $name, monospaced: false)
                        HStack(spacing: 10) {
                            field(title: "Modelo (opcional)", placeholder: "iPhone15,2", text: $model, monospaced: true)
                            field(title: "iOS (opcional)", placeholder: "18.1", text: $iosVersion, monospaced: false)
                        }
                        field(title: "Nota (opcional)", placeholder: "Ej. dispositivo de pruebas", text: $note, monospaced: false)
                        if let errorMessage {
                            ErrorBanner(text: errorMessage)
                        }
                        Button {
                            save()
                        } label: {
                            Label(isEditing ? "Guardar cambios" : "Registrar dispositivo", systemImage: "checkmark.seal.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(disabled: udid.trimmed.isEmpty))
                        .disabled(udid.trimmed.isEmpty)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle(isEditing ? "Editar dispositivo" : "Añadir dispositivo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if let editing {
                udid = editing.udid
                name = editing.name
                model = editing.model
                iosVersion = editing.iosVersion
                note = editing.note
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isEditing ? "Actualiza los datos del dispositivo" : "Registra un UDID manualmente")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text("Formatos aceptados: 40 caracteres hexadecimales o el formato moderno 00008150-XXXXXXXXXXXXXXXX. Se guarda en mayúsculas.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field(title: String, placeholder: String, text: Binding<String>, monospaced: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            TextField(title, text: text, prompt: Text(placeholder).foregroundColor(Theme.textMuted))
                .font(.system(size: 13, weight: .medium, design: monospaced ? .monospaced : .rounded))
                .foregroundColor(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )
                )
        }
    }

    private func save() {
        let normalized = udid.normalizedUDID
        guard normalized.isValidUDID else {
            errorMessage = "UDID inválido. Debe tener 40 caracteres hexadecimales o el formato 00008150-XXXXXXXXXXXXXXXX."
            return
        }
        if var existing = editing {
            existing.udid = normalized
            existing.name = name.trimmed
            existing.model = model.trimmed
            existing.iosVersion = iosVersion.trimmed
            existing.note = note.trimmed
            state.updateDevice(existing)
        } else {
            guard state.addDevice(udid: normalized, name: name, model: model, iosVersion: iosVersion, note: note) != nil else {
                errorMessage = "No se pudo registrar el UDID."
                return
            }
            state.showToast("UDID registrado")
        }
        dismiss()
    }
}
