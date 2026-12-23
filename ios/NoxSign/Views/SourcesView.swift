import SwiftUI

struct SourcesView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top, spacing: 12) {
                            ScreenTitle(title: "Fuentes", subtitle: "Repositorios AltStore / JSON", systemImage: "globe")
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(Theme.textSecondary)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(Theme.cardSoft))
                                    .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        introCard
                        if state.sources.isEmpty {
                            emptyCard
                        } else {
                            VStack(spacing: 12) {
                                ForEach(state.sources) { source in
                                    NavigationLink(value: source) {
                                        SourceCard(
                                            source: source,
                                            appCount: state.sourceApps[source.id]?.count ?? source.appCount,
                                            isLoading: state.loadingSourceIDs.contains(source.id)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            Task { await state.refreshSource(source) }
                                        } label: {
                                            Label("Actualizar", systemImage: "arrow.clockwise")
                                        }
                                        Button(role: .destructive) {
                                            state.removeSource(source)
                                        } label: {
                                            Label("Eliminar", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                        Button {
                            showAdd = true
                        } label: {
                            Label("Añadir fuente", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        noteCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 36)
                }
            }
            .navigationDestination(for: AppSource.self) { source in
                SourceDetailView(sourceID: source.id)
            }
            .sheet(isPresented: $showAdd) {
                AddSourceSheet()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var introCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Theme.accentAlt)
            Text("Añade un enlace JSON compatible con AltStore para explorar apps, elegir una versión y descargar la IPA directamente a tu biblioteca.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14)
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "globe")
                .font(.system(size: 32, weight: .semibold))
                .foregroundColor(Theme.textMuted)
            Text("Sin fuentes")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text("Añade la URL de un repositorio JSON de AltStore para ver sus apps aquí.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
        .card()
    }

    private var noteCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.warning)
            Text("Solo descarga y firma contenido que tengas derecho a usar. NoxSign no aloja IPAs ni fuentes.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

struct SourceCard: View {
    let source: AppSource
    let appCount: Int
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Theme.accent.opacity(0.16))
                Image(systemName: "globe")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.accent)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(source.name)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                Text(source.host)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text("\(appCount) apps")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.accentAlt)
                    if let updated = source.lastUpdated {
                        Text("· \(updated.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                    }
                }
            }
            Spacer(minLength: 4)
            if isLoading {
                ProgressView().tint(Theme.accentAlt)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Theme.textMuted)
            }
        }
        .card(padding: 14)
    }
}

struct SourceDetailView: View {
    @EnvironmentObject private var state: AppState
    let sourceID: UUID

    private var source: AppSource? {
        state.sources.first(where: { $0.id == sourceID })
    }

    private var apps: [SourceApp] {
        state.sourceApps[sourceID] ?? []
    }

    @State private var selectedApp: SourceApp?

    var body: some View {
        ZStack {
            AppBackground()
            if let source {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        header(source)
                        if state.loadingSourceIDs.contains(sourceID) && apps.isEmpty {
                            VStack(spacing: 12) {
                                ProgressView().tint(Theme.accentAlt)
                                Text("Cargando apps de la fuente…")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundColor(Theme.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                            .card()
                        } else if apps.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "tray")
                                    .font(.system(size: 30, weight: .semibold))
                                    .foregroundColor(Theme.textMuted)
                                Text("No hay apps disponibles")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundColor(Theme.textPrimary)
                                Button("Actualizar fuente") {
                                    Task { await state.refreshSource(source) }
                                }
                                .buttonStyle(SmallPillButtonStyle())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                            .card()
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(apps) { app in
                                    Button {
                                        selectedApp = app
                                    } label: {
                                        SourceAppRow(app: app)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 36)
                }
                .refreshable {
                    await state.refreshSource(source)
                }
            } else {
                Text("Fuente no encontrada")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .navigationTitle(source?.name ?? "Fuente")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: sourceID) {
            if state.sourceApps[sourceID] == nil, let source {
                await state.refreshSource(source)
            }
        }
        .sheet(item: $selectedApp) { app in
            SourceAppDetailSheet(app: app, source: source)
        }
    }

    private func header(_ source: AppSource) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.gradient)
                Image(systemName: "globe")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(source.name)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text(source.urlString)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                HStack(spacing: 7) {
                    BadgeView(text: "\(apps.count) APPS", color: Theme.accentAlt)
                    if let id = source.identifier?.nonEmpty {
                        BadgeView(text: id, color: Theme.accent)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

struct SourceAppRow: View {
    let app: SourceApp

    var body: some View {
        HStack(spacing: 12) {
            if let iconURL = app.iconURL.flatMap({ URL(string: $0) }) {
                AsyncImage(url: iconURL) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        AppIconView(iconFile: nil, title: app.displayName, size: 52)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
            } else {
                AppIconView(iconFile: nil, title: app.displayName, size: 52)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(app.displayName)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                if let developer = app.developerName?.nonEmpty {
                    Text(developer)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if let version = app.latestVersion?.version?.nonEmpty {
                        BadgeView(text: "v\(version)", color: Theme.accent)
                    }
                    if let size = app.latestVersion?.size {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                    }
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.textMuted)
        }
        .card(padding: 12)
    }
}

extension SourceApp {
    var latestVersion: SourceVersion? {
        versions?.first
    }
}

struct SourceAppDetailSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let app: SourceApp
    let source: AppSource?

    private var versions: [SourceVersion] {
        app.versions ?? []
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        appHeader
                        if let description = app.localizedDescription?.nonEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionTitle(title: "Descripción")
                                Text(description)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundColor(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                        }
                        SectionTitle(title: "Versiones", subtitle: "Elige una para descargar e importar")
                        if versions.isEmpty {
                            Text("Esta app no tiene versiones publicadas.")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .card()
                        } else {
                            VStack(spacing: 10) {
                                ForEach(Array(versions.enumerated()), id: \.offset) { _, version in
                                    versionCard(version)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle(app.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var appHeader: some View {
        HStack(alignment: .top, spacing: 14) {
            if let iconURL = app.iconURL.flatMap({ URL(string: $0) }) {
                AsyncImage(url: iconURL) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        AppIconView(iconFile: nil, title: app.displayName, size: 76)
                    }
                }
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
            } else {
                AppIconView(iconFile: nil, title: app.displayName, size: 76)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(app.displayName)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                if let developer = app.developerName?.nonEmpty {
                    Text(developer)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.accentAlt)
                }
                if let bundle = app.bundleIdentifier?.nonEmpty {
                    Text(bundle)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                if let subtitle = app.subtitle?.nonEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private func versionCard(_ version: SourceVersion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Versión \(version.version?.nonEmpty ?? "—")")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    HStack(spacing: 8) {
                        if let date = version.date?.nonEmpty {
                            Text(date)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.textMuted)
                                .lineLimit(1)
                        }
                        Text("· \(version.sizeText)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(Theme.textMuted)
                    }
                }
                Spacer()
                if let minOS = version.minOSVersion?.nonEmpty {
                    BadgeView(text: "iOS \(minOS)+", color: Theme.blue)
                }
            }
            if let notes = version.localizedDescription?.nonEmpty {
                Text(notes)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    await state.downloadSourceApp(app, version: version, source: source)
                }
            } label: {
                Label("Descargar e importar", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Theme.gradient)
                    )
            }
            .buttonStyle(.plain)
            .disabled(version.downloadURL?.nonEmpty == nil)
            .opacity(version.downloadURL?.nonEmpty == nil ? 0.4 : 1.0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }
}

struct AddSourceSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var nameText = ""
    @State private var isAdding = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                VStack(alignment: .leading, spacing: 16) {
                    Text("Añadir fuente")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("Pega la URL de un source JSON compatible con AltStore. NoxSign leerá el índice y mostrará sus apps.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.textSecondary)
                    TextField("https://ejemplo.com/source.json", text: $urlText)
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
                    TextField("Nombre (opcional)", text: $nameText)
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
                    if let errorMessage {
                        ErrorBanner(text: errorMessage)
                    }
                    Spacer()
                    Button {
                        addSource()
                    } label: {
                        HStack(spacing: 9) {
                            if isAdding {
                                ProgressView().tint(.white)
                                Text("Comprobando fuente…")
                            } else {
                                Image(systemName: "plus.circle.fill")
                                Text("Añadir fuente")
                            }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(disabled: urlText.trimmed.isEmpty || isAdding))
                    .disabled(urlText.trimmed.isEmpty || isAdding)
                }
                .padding(20)
            }
            .navigationTitle("Fuente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !isAdding {
                        Button("Cerrar") { dismiss() }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isAdding)
    }

    private func addSource() {
        let value = urlText.trimmed
        guard !value.isEmpty, !isAdding else { return }
        errorMessage = nil
        isAdding = true
        let name = nameText
        Task { @MainActor in
            do {
                _ = try await state.addSource(urlString: value, name: name)
                isAdding = false
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isAdding = false
            }
        }
    }
}
