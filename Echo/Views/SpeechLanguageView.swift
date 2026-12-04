import SwiftUI

/// Picks the language Redde listens for. On-device transcription understands one language at a
/// time; picking one downloads its speech model if it isn't on the iPhone yet.
struct SpeechLanguageView: View {
    @State private var settings = Settings.shared
    /// Nil until the list has been read.
    @State private var locales: [Locale]?
    @State private var installed: Set<String> = []
    @State private var status: Status = .idle
    /// The download for the latest pick; a new pick cancels it, so only the latest shows.
    @State private var preparing: Task<Void, Never>?

    private enum Status: Equatable { case idle, downloading, failed(String) }

    var body: some View {
        List {
            Section {
                row(id: "", title: String(localized: "iPhone's language"), detail: Self.name(Locale.current.identifier(.bcp47)))
            } footer: {
                statusText
            }
            if let locales, !locales.isEmpty {
                Section("Languages") {
                    ForEach(locales, id: \.self) { locale in
                        let id = locale.identifier(.bcp47)
                        row(id: id, title: Self.name(id), detail: installed.contains(id) ? String(localized: "Downloaded", comment: "A speech model is on the iPhone") : nil)
                    }
                }
            } else if locales != nil {
                // A device with no transcription at all: say so, where a list would never come.
                Section { Text(SpeechRecognizer.Failure.unavailable.localizedDescription).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Listening language")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if locales == nil { ProgressView() } }
        .task { await load() }
    }

    private func row(id: String, title: String, detail: String?) -> some View {
        Button {
            guard settings.speechLanguage != id else { return }
            settings.speechLanguage = id
            preparing?.cancel()
            let chosen = settings.speechLocale
            preparing = Task { await prepare(chosen) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if settings.speechLanguage == id {
                    Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var statusText: some View {
        switch status {
        case .idle:
            Text("Speak in this language in voice mode. Transcription stays on this iPhone. With “Voice for replies” set to Always this language, every reply is read in it too.")
        case .downloading:
            Label("Downloading the speech model…", systemImage: "arrow.down.circle")
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        }
    }

    private func load() async {
        let supported = await SpeechRecognizer.supportedLocales
        installed = Set(await SpeechRecognizer.readyLocales.map { $0.identifier(.bcp47) })
        locales = supported.sorted { Self.name($0.identifier(.bcp47)) < Self.name($1.identifier(.bcp47)) }
    }

    private func prepare(_ chosen: Locale) async {
        status = .downloading
        do {
            try await SpeechRecognizer.prepareAssets(for: chosen)
            let ready = Set(await SpeechRecognizer.readyLocales.map { $0.identifier(.bcp47) })
            guard !Task.isCancelled, settings.speechLocale.identifier(.bcp47) == chosen.identifier(.bcp47) else { return }
            installed = ready
            status = .idle
        } catch {
            let ready = Set(await SpeechRecognizer.readyLocales.map { $0.identifier(.bcp47) })
            guard !Task.isCancelled, settings.speechLocale.identifier(.bcp47) == chosen.identifier(.bcp47) else { return }
            installed = ready
            status = .failed(error.localizedDescription)
        }
    }

    /// "Spanish (Mexico)", in the iPhone's own language.
    static func name(_ id: String) -> String {
        Locale.current.localizedString(forIdentifier: id) ?? id
    }
}
