#if os(iOS)
import SwiftUI
import StaffelCore

@main
struct NachtdiffPhoneApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            PhoneRootView(model: model)
                .modifier(GameShell(model: model))
                // The emulator's web view has to live in the window; the pages cover it.
                .background(alignment: .topLeading) {
                    EmulatorAnchor()
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .preferredColorScheme(model.appearance.colorScheme)
                .tint(Palette.copper)
        }
    }
}

/// The phone shows one page at a time: the Mac's sidebar becomes a tab bar,
/// and episodes, help and settings move to the last tab.
struct PhoneRootView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView(selection: page) {
            Tab("Einsatz", systemImage: "doc.text.magnifyingglass", value: AppPage.briefing) {
                BriefingView(model: model)
                    .id(model.episode.id)
                    .buttonStyle(.bordered)
                    .statusBarBackdrop()
            }
            Tab("Terminal", systemImage: "terminal", value: AppPage.terminal) {
                TerminalView(model: model)
                    .toolbarBackground(Palette.terminalBackground, for: .tabBar)
                    .toolbarBackground(.visible, for: .tabBar)
                    .toolbarColorScheme(.dark, for: .tabBar)
            }
            Tab("Akten", systemImage: "rectangle.stack", value: AppPage.aktenwand) {
                AktenwandView(model: model)
                    .statusBarBackdrop()
            }
            Tab(model.episode.id == 7 ? "Übergabe" : "Vorwurf", systemImage: "flag", value: AppPage.vorwurf) {
                Group {
                    if model.episode.id == 7 {
                        FinaleHandoffView(model: model)
                    } else {
                        VorwurfView(model: model)
                    }
                }
                .statusBarBackdrop()
            }
            Tab("Mehr", systemImage: "ellipsis.circle", value: AppPage.help) {
                PhoneMoreView(model: model)
            }
        }
    }

    private var page: Binding<AppPage> {
        Binding(
            // The graphical Linux screen is Mac-only; a save that points there opens the briefing.
            get: { model.page == .desktop ? .briefing : model.page },
            set: { model.page = $0 }
        )
    }
}

private struct PhoneMoreView: View {
    @Bindable var model: AppModel
    @State private var showResetConfirmation = false
    @AppStorage(GameSound.enabledKey) private var soundEnabled = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ProgressSummaryView(
                        completedTracks: model.state.completedTracks,
                        trackCount: model.episode.tracks.count,
                        evidenceCount: model.state.evidences.count,
                        validatedCount: model.state.evidences.filter(\.validated).count,
                        repaired: model.state.repaired,
                        solved: model.state.solved,
                        layout: .vertical, caseID: model.episode.id
                    )
                } header: {
                    Text("Fall \(model.episode.id) · \(model.episode.title)")
                }
                Section("Episoden") {
                    ForEach(EpisodeCatalog.all) { episode in
                        Button {
                            model.selectEpisode(episode)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text("Episode \(episode.id) · \(episode.title)")
                                        .foregroundStyle(.primary)
                                    Text(episode.caseTitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: !episode.playable ? "lock" :
                                        model.episode.id == episode.id ? "play.circle.fill" : "play.circle")
                            }
                        }
                        .disabled(model.terminalBusy || !episode.playable)
                        .accessibilityLabel("Episode \(episode.id) · \(episode.title)")
                    }
                }
                Section {
                    Button {
                        model.showingZentrale = true
                    } label: {
                        Label("Zentrale", systemImage: "cube")
                    }
                    NavigationLink {
                        HelpView(model: model)
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label("Hilfe & Werkzeuge", systemImage: "questionmark.circle")
                    }
                }
                Section("Darstellung") {
                    Picker("Erscheinungsbild", selection: $model.appearance) {
                        ForEach(AppModel.AppearancePreference.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Töne und Haptik", isOn: $soundEnabled)
                }
                Section {
                    Button("Fortschritt zurücksetzen …", role: .destructive) {
                        showResetConfirmation = true
                    }
                    .disabled(model.terminalBusy)
                    .confirmationDialog("Fortschritt wirklich zurücksetzen?",
                                        isPresented: $showResetConfirmation, titleVisibility: .visible) {
                        Button("Zurücksetzen", role: .destructive) { model.resetProgress() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Der bisherige Spielstand wird gesichert. Die Übung beginnt von vorn.")
                    }
                } header: {
                    Text("Spielstand")
                } footer: {
                    if let status = model.statusMessage { Text(status) }
                }
            }
            .navigationTitle("Mehr")
        }
    }
}

private extension View {
    /// Pages without a navigation bar would scroll their text under the clock.
    func statusBarBackdrop() -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(.bar, ignoresSafeAreaEdges: .top)
        }
    }
}
#endif
