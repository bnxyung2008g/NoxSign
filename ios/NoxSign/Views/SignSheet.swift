import SwiftUI
import UniformTypeIdentifiers

struct SignSheet: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var installer: InstallManager
    @Environment(\.dismiss) private var dismiss

    let item: IPAItem

    @State private var selectedGroupID: UUID?
    @State private var bundleId = ""
    @State private var displayName = ""
    @State private var version = ""
    @State private var build = ""
    @State private var minVersion = ""
    @State private var showAdvanced = true
    @State private var dylibURL: URL?
    @State private var dylibDisplayName: String?
    @State private var showDylibPicker = false
    @State private var isSigning = false
    @State private var phase = ""
    @State private var errorMessage: String?
    @State private var signedItem: IPAItem?
    @State private var signedGroupName = ""

    private var selectedGroup: CertificateGroup? {
        if let selectedGroupID, let match = state.groups.first(where: { $0.id == selectedGroupID }) {
            return match
        }
        return state.activeGroup ?? state.groups.first
    }

    private var targetBundleId: String {
        bundleId.trimmed.isEmpty ? item.bundleId : bundleId.trimmed
    }

    private var blockReason: String? {
        guard let group = selectedGroup else {
            return "No hay grupo activo. Importa un certificado .p12 y su perfil .mobileprovision."
        }
        if group.isExpired {
            return "El grupo «\(group.name)» está vencido. Importa un certificado y perfil vigentes."
        }
        let options = SignOptions(bundleId: bundleId)
        if !options.validateBundleId() {
            return "Bundle ID inválido. Usa letras, números, puntos y guiones (ej. com.ejemplo.app)."
        }
        if !CertificateService.profileSupports(bundleId: targetBundleId, appID: group.appID) {
            return "El perfil del grupo (\(group.appID)) no coincide con el bundle «\(targetBundleId)». Ajusta el Bundle ID o activa otro grupo."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                if let signedItem {
                    successView(signedItem)
                } else {
                    formView
                }
            }
            .navigationTitle(signedItem == nil ? "Firmar IPA" : "Listo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !isSigning {
                        Button("Cerrar") { dismiss() }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isSigning)
        .onAppear {
            if selectedGroupID == nil {
                selectedGroupID = state.activeGroupID ?? state.groups.first?.id
            }
            if bundleId.isEmpty { bundleId = item.bundleId }
            if displayName.isEmpty { displayName = item.title }
            if version.isEmpty { version = item.version }
            if build.isEmpty { build = item.build }
            if minVersion.isEmpty { minVersion = item.minOs }
        }
        .fileImporter(isPresented: $showDylibPicker, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            handleDylibPick(result)
        }
        .onDisappear {
            AppPaths.removeStaged(dylibURL)
        }
    }

    private var formView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                appHeader
                groupCard
                optionsCard
                dylibCard
                if let blockReason, !isSigning {
                    WarningBanner(text: blockReason)
                }
                if let errorMessage {
                    ErrorBanner(text: errorMessage)
                }
                signButton
                if isSigning {
                    VStack(spacing: 10) {
                        HStack(spacing: 9) {
                            ProgressView()
                                .tint(Theme.accentAlt)
                            Text(phase.isEmpty ? "Firmando…" : phase)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundColor(Theme.textPrimary)
                        }
                        Text("El proceso de firma puede tardar varios minutos según el tamaño de la IPA. No cierres la app.")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .card()
                }
                securityNote
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
    }

    private var appHeader: some View {
        HStack(spacing: 12) {
            AppIconView(iconFile: item.iconFile, title: item.title, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                Text(item.bundleId)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                Text("v\(item.version.isEmpty ? "—" : item.version) · \(item.sizeText)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textMuted)
            }
            Spacer()
        }
        .card(padding: 13)
    }

    private var groupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Grupo activo")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                if selectedGroup != nil, state.groups.count > 1 {
                    Menu {
                        ForEach(state.groups) { group in
                            Button {
                                state.setActive(group)
                                selectedGroupID = group.id
                            } label: {
                                if group.id == selectedGroup?.id {
                                    Label(group.name, systemImage: "checkmark")
                                } else {
                                    Text(group.name)
                                }
                            }
                        }
                    } label: {
                        Text("Cambiar")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.accentAlt)
                    }
                }
            }
            if let group = selectedGroup {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.accent.opacity(0.16))
                        Image(systemName: "key.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(Theme.accent)
                    }
                    .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.name)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                            .lineLimit(1)
                        Text(group.appID)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                        Text("Equipo \(group.teamID) · \(group.deviceSummary)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 7) {
                    ExpiryBadge(group: group)
                    if group.isWildcard {
                        BadgeView(text: "COMODÍN", color: Theme.accentAlt)
                    }
                    if group.hasEntitlements {
                        BadgeView(text: "ENTITLEMENTS", color: Theme.blue)
                    }
                }
            } else {
                Text("Importa un certificado desde la pestaña Grupos para poder firmar.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .card()
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showAdvanced.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Opciones avanzadas")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                        Text("Bundle ID, nombre, versión y mínimos")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.textMuted)
                }
            }
            .buttonStyle(.plain)

            if showAdvanced {
                Divider().overlay(Theme.stroke)
                VStack(spacing: 12) {
                    optionField(title: "Bundle ID", placeholder: item.bundleId, text: $bundleId, monospaced: true)
                    optionField(title: "Nombre visible", placeholder: item.title, text: $displayName, monospaced: false)
                    HStack(spacing: 10) {
                        optionField(title: "Versión", placeholder: item.version.isEmpty ? "1.0.0" : item.version, text: $version, monospaced: false)
                        optionField(title: "Build", placeholder: item.build.isEmpty ? "1" : item.build, text: $build, monospaced: false)
                    }
                    optionField(title: "iOS mínimo", placeholder: item.minOs.isEmpty ? "15.0" : item.minOs, text: $minVersion, monospaced: false)
                }
                if bundleId.trimmed.nonEmpty != nil {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Theme.textSecondary)
                        Text("Bundle final: \(targetBundleId)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.textSecondary)
                    }
                }
            }
        }
        .card()
    }

    private func optionField(title: String, placeholder: String, text: Binding<String>, monospaced: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            TextField(title, text: text, prompt: Text(placeholder).foregroundColor(Theme.textMuted))
                .font(.system(size: 13, weight: .medium, design: monospaced ? .monospaced : .rounded))
                .foregroundColor(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.cardSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )
                )
        }
    }

    private var dylibCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Inyectar dylib / tweak")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("Opcional · se añade a Frameworks y se enlaza al ejecutable")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                }
                Spacer()
            }
            if let dylibDisplayName, let dylibURL {
                HStack(spacing: 10) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Theme.accentAlt)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dylibDisplayName)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                            .lineLimit(1)
                        Text(dylibURL.path)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.textMuted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        AppPaths.removeStaged(dylibURL)
                        self.dylibURL = nil
                        self.dylibDisplayName = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Theme.textMuted)
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.cardSoft)
                )
            } else {
                Button {
                    showDylibPicker = true
                } label: {
                    Label("Elegir archivo .dylib", systemImage: "plus.circle.fill")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.accentAlt)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.accentAlt.opacity(0.10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Theme.accentAlt.opacity(0.25), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .disabled(isSigning)
            }
        }
        .card()
    }

    private var signButton: some View {
        Button {
            startSign()
        } label: {
            HStack(spacing: 9) {
                if isSigning {
                    ProgressView()
                        .tint(.white)
                    Text("Firmando…")
                } else {
                    Image(systemName: "signature")
                    Text("Firmar IPA")
                }
            }
        }
        .buttonStyle(PrimaryButtonStyle(disabled: blockReason != nil || isSigning))
        .disabled(blockReason != nil || isSigning)
    }

    private var securityNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.accentAlt)
            Text("La firma se hace en este dispositivo con zsign. Tu certificado, contraseña y perfil no salen del iPhone.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    private func successView(_ signed: IPAItem) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Theme.gradient)
                        .frame(width: 82, height: 82)
                    Image(systemName: "checkmark")
                        .font(.system(size: 34, weight: .heavy))
                        .foregroundColor(.white)
                }
                .shadow(color: Theme.success.opacity(0.35), radius: 24, x: 0, y: 8)
                Text("IPA firmada")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text("\(signed.title) está lista para instalarse en este dispositivo.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    AppIconView(iconFile: signed.iconFile, title: signed.title, size: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(signed.title)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                        Text(signed.bundleId)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                        Text("v\(signed.versionSummary) · \(signed.sizeText)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                    }
                    Spacer()
                }
                .card(padding: 13)

                VStack(alignment: .leading, spacing: 12) {
                    InfoRow(icon: "key.fill", title: "Grupo", value: signed.signedWith ?? signedGroupName)
                    Divider().overlay(Theme.stroke)
                    InfoRow(icon: "doc.fill", title: "Archivo", value: signed.fileName)
                    Divider().overlay(Theme.stroke)
                    InfoRow(icon: "checkmark.seal.fill", title: "Estado", value: "Firmada correctamente")
                }
                .card()

                Button {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        await installer.prepare(item: signed, useLocalIP: state.useLocalIP)
                    }
                } label: {
                    Label("Instalar ahora", systemImage: "arrow.down.app.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button("Listo") {
                    dismiss()
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 36)
        }
    }

    private func startSign() {
        guard blockReason == nil, let group = selectedGroup, !isSigning else { return }
        errorMessage = nil
        isSigning = true
        phase = "Preparando firma…"
        let options = SignOptions(
            bundleId: bundleId.trimmed,
            displayName: displayName.trimmed,
            version: version.trimmed,
            build: build.trimmed,
            minVersion: minVersion.trimmed,
            dylibPath: dylibURL
        )
        Task { @MainActor in
            do {
                let signed = try await state.sign(item: item, options: options) { message in
                    Task { @MainActor in
                        phase = message
                    }
                }
                signedGroupName = group.name
                signedItem = signed
                isSigning = false
            } catch {
                errorMessage = error.localizedDescription
                isSigning = false
            }
        }
    }

    private func handleDylibPick(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.pathExtension.lowercased() == "dylib" else {
                errorMessage = "Selecciona un archivo con extensión .dylib."
                return
            }
            do {
                let staged = try AppPaths.stagePicked(url)
                AppPaths.removeStaged(dylibURL)
                dylibURL = staged
                dylibDisplayName = url.lastPathComponent
            } catch {
                errorMessage = "No se pudo leer la dylib: \(error.localizedDescription)"
            }
        case .failure(let error):
            errorMessage = "No se pudo seleccionar la dylib: \(error.localizedDescription)"
        }
    }
}
