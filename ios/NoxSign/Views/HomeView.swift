import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    private enum HomeSheet: Identifiable {
        case urlImport
        case sign(IPAItem)

        var id: String {
            switch self {
            case .urlImport: return "url-import"
            case .sign(let item): return "sign-\(item.id.uuidString)"
            }
        }
    }

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var installer: InstallManager
    @Binding var selectedTab: Int

    @State private var selectedAppID: UUID?
    @State private var showIPAImporter = false
    @State private var activeSheet: HomeSheet?
    @State private var isImportingIPA = false
    @State private var preparingAppID: UUID?

    private var ipaTypes: [UTType] {
        var types: [UTType] = []
        if let declared = UTType("com.bnxyung7.noxsign.ipa") { types.append(declared) }
        if let byExtension = UTType(filenameExtension: "ipa") { types.append(byExtension) }
        types.append(.data)
        return types
    }

    private var selectedItem: IPAItem? {
        if let selectedAppID, let match = state.apps.first(where: { $0.id == selectedAppID }) {
            return match
        }
        return state.apps.first
    }

    private var recentApps: [IPAItem] {
        Array(state.apps.prefix(6))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        header
                        certificateSection
                        ipaSection
                        if let item = selectedItem {
                            actionSection(item)
                        }
                        if state.apps.count > recentApps.count {
                            Button {
                                selectedTab = 1
                            } label: {
                                Label("Ver todas las apps", systemImage: "square.stack.3d.up.fill")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                        footer
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 40)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .fileImporter(isPresented: $showIPAImporter, allowedContentTypes: ipaTypes, allowsMultipleSelection: false) { result in
                handleIPAImport(result)
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .urlImport:
                    ImportURLSheet()
                case .sign(let item):
                    SignSheet(item: item)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text("FIRMAR E INSTALAR · ON-DEVICE")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .tracking(1.3)
            }
            Spacer()
            BadgeView(text: "v\(AppInfo.version)", color: Theme.accentAlt)
        }
    }

    // MARK: - Paso 1: certificado

    private var certificateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepHeader(number: "1", title: "Certificado", done: state.activeGroup != nil)
            if let group = state.activeGroup {
                activeGroupCard(group)
            } else {
                importGroupCard
            }
        }
    }

    private var importGroupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.cardSoft)
                    Image(systemName: "key.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Theme.textPrimary)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Importa tu certificado")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("Archivo .p12 con su contraseña + perfil .mobileprovision")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            Text("Sin certificado no se puede firmar. Todo se guarda solo en este iPhone.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                state.presentGroupImport()
            } label: {
                Label("Importar certificado", systemImage: "plus.circle.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .card()
    }

    private func activeGroupCard(_ group: CertificateGroup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.cardSoft)
                    Image(systemName: "key.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(Theme.textPrimary)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.name)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                    Text(group.appID)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                    Text("Equipo \(group.teamID) · \(group.deviceSummary)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.success)
            }
            HStack(spacing: 7) {
                ExpiryBadge(group: group)
                if group.isWildcard {
                    BadgeView(text: "COMODÍN", color: Theme.accentAlt)
                }
                if group.provisionsAllDevices {
                    BadgeView(text: "ENTERPRISE", color: Theme.accentAlt)
                }
                Spacer(minLength: 0)
            }
            if group.isExpired {
                ErrorBanner(text: "Certificado o perfil vencido. Importa uno vigente para poder firmar.")
            }
            if !group.provisionsAllDevices {
                Text("Tu iPhone debe estar registrado en este perfil para que la app instalada funcione.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if state.groups.count > 1 {
                    Menu {
                        ForEach(state.groups) { candidate in
                            Button {
                                state.setActive(candidate)
                            } label: {
                                if candidate.id == group.id {
                                    Label(candidate.name, systemImage: "checkmark")
                                } else {
                                    Text(candidate.name)
                                }
                            }
                        }
                    } label: {
                        Label("Cambiar", systemImage: "arrow.left.arrow.right")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                Button {
                    state.presentGroupImport()
                } label: {
                    Label("Importar otro", systemImage: "plus")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            NavigationLink {
                GroupDetailView(groupID: group.id)
            } label: {
                HStack {
                    Text("Ver detalles del certificado")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    // MARK: - Paso 2: IPA

    private var ipaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepHeader(number: "2", title: "Elige la IPA", done: selectedItem != nil)
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    showIPAImporter = true
                } label: {
                    HStack(spacing: 8) {
                        if isImportingIPA {
                            ProgressView().tint(.black)
                            Text("Importando…")
                        } else {
                            Label("Elegir IPA", systemImage: "square.and.arrow.down.fill")
                        }
                    }
                }
                .buttonStyle(PrimaryButtonStyle(disabled: isImportingIPA))
                .disabled(isImportingIPA)

                Button {
                    activeSheet = .urlImport
                } label: {
                    Label("Descargar desde URL", systemImage: "link")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)

                if !state.apps.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(recentApps) { item in
                            appChoiceRow(item)
                        }
                    }
                } else {
                    Text("Aún no tienes IPAs. Elige un archivo .ipa desde Archivos.")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textMuted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 6)
                }
            }
            .card()
        }
    }

    private func appChoiceRow(_ item: IPAItem) -> some View {
        let selected = selectedItem?.id == item.id
        return Button {
            selectedAppID = item.id
        } label: {
            HStack(spacing: 12) {
                AppIconView(iconFile: item.iconFile, title: item.title, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                    Text("\(item.kind.label) · v\(item.version.isEmpty ? "—" : item.version) · \(item.sizeText)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(selected ? Theme.textPrimary : Theme.textMuted)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.cardSoft.opacity(selected ? 1.0 : 0.5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(selected ? Color.white.opacity(0.55) : Theme.stroke, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Paso 3: firmar / instalar

    private func actionSection(_ item: IPAItem) -> some View {
        let blocked = state.activeGroup == nil || state.activeGroup?.isExpired == true
        return VStack(alignment: .leading, spacing: 10) {
            stepHeader(number: "3", title: item.kind == .signed ? "Instalar" : "Firmar", done: false)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AppIconView(iconFile: item.iconFile, title: item.title, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(Theme.textPrimary)
                            .lineLimit(1)
                        Text(item.bundleId)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                        Text("v\(item.versionSummary) · \(item.sizeText)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                    }
                    Spacer(minLength: 0)
                }
                if item.kind == .signed {
                    Button {
                        install(item)
                    } label: {
                        HStack(spacing: 8) {
                            if preparingAppID == item.id {
                                ProgressView().tint(.black)
                                Text("Preparando…")
                            } else {
                                Label("Instalar en este iPhone", systemImage: "arrow.down.app.fill")
                            }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(disabled: preparingAppID != nil))
                    .disabled(preparingAppID != nil)
                    Text(installHint(item))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button {
                        activeSheet = .sign(item)
                    } label: {
                        Label("Firmar IPA", systemImage: "signature")
                    }
                    .buttonStyle(PrimaryButtonStyle(disabled: blocked))
                    .disabled(blocked)
                    Text(blocked ? "Primero importa un certificado vigente." : "Se abrirán las opciones de firma. Puedes cambiar el Bundle ID y el nombre antes de firmar.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                NavigationLink {
                    AppDetailView(item: item)
                } label: {
                    HStack {
                        Text("Ver detalle")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .card()
        }
    }

    private func installHint(_ item: IPAItem) -> String {
        if let groupName = item.signedWith?.nonEmpty {
            return "Firmada con \(groupName). Pulsa Instalar y confirma el diálogo de iOS."
        }
        return "Pulsa Instalar y confirma el diálogo de iOS."
    }

    private func stepHeader(number: String, title: String, done: Bool) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(done ? Color.white : Theme.cardSoft)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(Color.black)
                } else {
                    Text(number)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                }
            }
            .frame(width: 24, height: 24)
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Spacer()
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

    // MARK: - Acciones

    private func install(_ item: IPAItem) {
        guard preparingAppID == nil else { return }
        preparingAppID = item.id
        Task { @MainActor in
            await installer.prepare(item: item, useLocalIP: state.useLocalIP)
            preparingAppID = nil
        }
    }

    private func handleIPAImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.pathExtension.lowercased() == "ipa" else {
                state.showToast("Selecciona un archivo .ipa", style: .error)
                return
            }
            importIPA(url)
        case .failure(let error):
            state.showToast("No se pudo seleccionar: \(error.localizedDescription)", style: .error)
        }
    }

    private func importIPA(_ url: URL) {
        guard !isImportingIPA else { return }
        isImportingIPA = true
        Task { @MainActor in
            let item = await state.importIPAFile(url)
            isImportingIPA = false
            if let item {
                selectedAppID = item.id
            }
        }
    }
}
