import SwiftUI
import UniformTypeIdentifiers

struct AppsView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "Todas"
        case imported = "Importadas"
        case signed = "Firmadas"

        var id: String { rawValue }
    }

    @EnvironmentObject private var state: AppState
    @State private var query: String = ""
    @State private var filter: Filter = .all
    @State private var showImporter = false
    @State private var showURLSheet = false

    private var ipaTypes: [UTType] {
        var types: [UTType] = []
        if let declared = UTType("com.bnxyung7.noxsign.ipa") { types.append(declared) }
        if let byExtension = UTType(filenameExtension: "ipa") { types.append(byExtension) }
        types.append(.data)
        return types
    }

    private var filtered: [IPAItem] {
        state.apps.filter { item in
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .imported: matchesFilter = item.kind == .imported
            case .signed: matchesFilter = item.kind == .signed
            }
            let needle = query.trimmed.lowercased()
            let matchesQuery = needle.isEmpty
                || item.title.lowercased().contains(needle)
                || item.bundleId.lowercased().contains(needle)
                || item.fileName.lowercased().contains(needle)
            return matchesFilter && matchesQuery
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenTitle(title: "Aplicaciones", subtitle: "Biblioteca y archivos IPA", systemImage: "square.stack.3d.up.fill")
                        actionButtons
                        searchBar
                        filterPicker
                        if filtered.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(filtered) { item in
                                    NavigationLink(value: item) {
                                        AppRow(item: item)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 36)
                }
            }
            .navigationDestination(for: IPAItem.self) { item in
                AppDetailView(item: item)
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: ipaTypes, allowsMultipleSelection: false) { result in
                handleImportResult(result)
            }
            .sheet(isPresented: $showURLSheet) {
                ImportURLSheet()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                showImporter = true
            } label: {
                Label("Importar IPA", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(PrimaryButtonStyle())

            Button {
                showURLSheet = true
            } label: {
                Label("Desde URL", systemImage: "link")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.textMuted)
            TextField("Buscar app o bundle ID", text: $query)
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

    private var filterPicker: some View {
        HStack(spacing: 8) {
            ForEach(Filter.allCases) { option in
                Button {
                    filter = option
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(filter == option ? .white : Theme.textSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(filter == option ? Theme.accent : Theme.card)
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("\(filtered.count)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textMuted)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(Theme.textMuted)
            Text(state.apps.isEmpty ? "Biblioteca vacía" : "Sin resultados")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text(state.apps.isEmpty
                 ? "Importa una IPA desde Archivos, descárgala desde una URL o añade una fuente AltStore."
                 : "Prueba con otro nombre, bundle ID o filtro.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .card()
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.pathExtension.lowercased() == "ipa" else {
                state.showToast("Selecciona un archivo .ipa", style: .error)
                return
            }
            Task { @MainActor in
                await state.importIPAFile(url)
            }
        case .failure(let error):
            state.showToast("No se pudo seleccionar: \(error.localizedDescription)", style: .error)
        }
    }
}

struct ImportURLSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var nameText = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                VStack(alignment: .leading, spacing: 16) {
                    Text("Descargar IPA")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("Pega el enlace directo a un archivo .ipa. Se descargará y se añadirá a tu biblioteca para firmarla.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                    TextField("https://…/app.ipa", text: $urlText)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundColor(Theme.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(Theme.card)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .stroke(Theme.stroke, lineWidth: 1)
                                )
                        )
                    TextField("Nombre del archivo (opcional)", text: $nameText)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(Theme.card)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .stroke(Theme.stroke, lineWidth: 1)
                                )
                        )
                    Spacer()
                    Button("Descargar e importar") {
                        let value = urlText.trimmed
                        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
                              scheme == "http" || scheme == "https" else {
                            state.showToast("URL inválida", style: .error)
                            return
                        }
                        let name = nameText.trimmed.nonEmpty
                        dismiss()
                        Task { @MainActor in
                            await state.downloadAndImport(urlString: value, suggestedName: name)
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(disabled: urlText.trimmed.isEmpty))
                    .disabled(urlText.trimmed.isEmpty)
                }
                .padding(20)
            }
            .navigationTitle("Desde URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
