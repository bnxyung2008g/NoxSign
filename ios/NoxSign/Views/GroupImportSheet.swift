import SwiftUI
import UniformTypeIdentifiers

struct GroupImportSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var p12URL: URL?
    @State private var p12Name: String?
    @State private var profileURL: URL?
    @State private var profileName: String?
    @State private var showP12Picker = false
    @State private var showProfilePicker = false
    @State private var isImporting = false
    @State private var errorMessage: String?

    init(seed: GroupImportSeed? = nil) {
        _p12URL = State(initialValue: seed?.p12URL)
        _p12Name = State(initialValue: seed?.p12Name)
        _profileURL = State(initialValue: seed?.profileURL)
        _profileName = State(initialValue: seed?.profileName)
    }

    private var p12Types: [UTType] {
        var types: [UTType] = []
        if let type = UTType(filenameExtension: "p12") { types.append(type) }
        if let type = UTType(filenameExtension: "pfx") { types.append(type) }
        if let declared = UTType("com.bnxyung7.noxsign.p12") { types.append(declared) }
        types.append(.data)
        return types
    }

    private var profileTypes: [UTType] {
        var types: [UTType] = []
        if let type = UTType(filenameExtension: "mobileprovision") { types.append(type) }
        if let declared = UTType("com.bnxyung7.noxsign.mobileprovision") { types.append(declared) }
        types.append(.data)
        return types
    }

    private var canImport: Bool {
        p12URL != nil && profileURL != nil && !isImporting
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        intro
                        fileCard(
                            title: "Certificado",
                            subtitle: ".p12 o .pfx con clave privada",
                            icon: "key.fill",
                            fileName: p12Name
                        ) {
                            showP12Picker = true
                        }
                        fileCard(
                            title: "Perfil de aprovisionamiento",
                            subtitle: ".mobileprovision",
                            icon: "doc.text.fill",
                            fileName: profileName
                        ) {
                            showProfilePicker = true
                        }
                        passwordField
                        nameField
                        if let errorMessage {
                            ErrorBanner(text: errorMessage)
                        }
                        Button {
                            importGroup()
                        } label: {
                            HStack(spacing: 9) {
                                if isImporting {
                                    ProgressView().tint(.black)
                                    Text("Validando grupo…")
                                } else {
                                    Image(systemName: "checkmark.seal.fill")
                                    Text("Importar grupo")
                                }
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(disabled: !canImport))
                        .disabled(!canImport)
                        noteCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle("Nuevo grupo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !isImporting {
                        Button("Cerrar") { dismiss() }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isImporting)
        .fileImporter(isPresented: $showP12Picker, allowedContentTypes: p12Types, allowsMultipleSelection: false) { result in
            handlePick(result, isP12: true)
        }
        .fileImporter(isPresented: $showProfilePicker, allowedContentTypes: profileTypes, allowsMultipleSelection: false) { result in
            handlePick(result, isP12: false)
        }
        .onDisappear {
            AppPaths.removeStaged(p12URL)
            AppPaths.removeStaged(profileURL)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Agrupa tu certificado y perfil")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text("NoxSign valida la contraseña y las fechas del certificado y del perfil antes de guardar el grupo.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private func fileCard(title: String, subtitle: String, icon: String, fileName: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(fileName == nil ? Theme.cardSoft : Theme.success.opacity(0.16))
                    Image(systemName: fileName == nil ? icon : "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(fileName == nil ? Theme.accentAlt : Theme.success)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text(fileName ?? subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Image(systemName: "folder.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.textMuted)
            }
            .card(padding: 13)
        }
        .buttonStyle(.plain)
        .disabled(isImporting)
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Contraseña del certificado")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            HStack(spacing: 8) {
                Group {
                    if showPassword {
                        TextField("Contraseña del .p12", text: $password)
                    } else {
                        SecureField("Contraseña del .p12", text: $password)
                    }
                }
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Button {
                    showPassword.toggle()
                } label: {
                    Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.textMuted)
                }
            }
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

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nombre del grupo (opcional)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            TextField("Ej. Mi equipo", text: $name)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textPrimary)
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

    private var noteCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.accentAlt)
            Text("La contraseña se guarda en el Keychain. El .p12 y el .mobileprovision se copian a la carpeta privada de la app. Nada se envía a internet.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    private func handlePick(_ result: Result<[URL], Error>, isP12: Bool) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let ext = url.pathExtension.lowercased()
            if isP12 {
                guard ext == "p12" || ext == "pfx" else {
                    errorMessage = "Selecciona un archivo .p12 o .pfx con la clave privada."
                    return
                }
            } else {
                guard ext == "mobileprovision" else {
                    errorMessage = "Selecciona un archivo .mobileprovision."
                    return
                }
            }
            do {
                let staged = try AppPaths.stagePicked(url)
                if isP12 {
                    AppPaths.removeStaged(p12URL)
                    p12URL = staged
                    p12Name = url.lastPathComponent
                } else {
                    AppPaths.removeStaged(profileURL)
                    profileURL = staged
                    profileName = url.lastPathComponent
                }
                errorMessage = nil
            } catch {
                errorMessage = "No se pudo leer el archivo: \(error.localizedDescription)"
            }
        case .failure(let error):
            errorMessage = "No se pudo seleccionar el archivo: \(error.localizedDescription)"
        }
    }

    private func importGroup() {
        guard let p12URL, let profileURL, !isImporting else { return }
        errorMessage = nil
        isImporting = true
        let groupName = name
        let pass = password
        Task { @MainActor in
            do {
                _ = try await state.importGroup(name: groupName, p12URL: p12URL, profileURL: profileURL, password: pass)
                AppPaths.removeStaged(p12URL)
                AppPaths.removeStaged(profileURL)
                isImporting = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isImporting = false
            }
        }
    }
}
