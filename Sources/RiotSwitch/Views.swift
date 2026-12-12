import SwiftUI

struct RootView: View {
    @Environment(Model.self) private var model
    @State private var showsTransfer = false

    var body: some View {
        Group {
            if let job = model.job {
                JobView(job: job)
            } else if let outcome = model.outcome {
                OutcomeView(outcome: outcome) {
                    model.outcome = nil
                    showsTransfer = false
                }
            } else if showsTransfer {
                TransferView { showsTransfer = false }
            } else {
                AccountsView { showsTransfer = true }
            }
        }
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 22)
        .frame(width: 420)
        .background { Backdrop(image: model.active?.icon).ignoresSafeArea() }
        .containerBackground(.ultraThinMaterial, for: .window)
        .animation(.smooth(duration: 0.3), value: model.job)
        .animation(.smooth(duration: 0.3), value: model.outcome)
        .animation(.smooth(duration: 0.3), value: showsTransfer)
        .task { await model.poll() }
        #if DEBUG
            .task {
                // Screenshots without clicking: SCREEN=transfer opens the panel, SCREEN=run starts a transfer.
                try? await Task.sleep(for: .seconds(2))
                let screen = ProcessInfo.processInfo.environment["SCREEN"]
                if screen == "transfer" { showsTransfer = true }
                if screen == "switch", let other = model.profiles.first(where: { $0.name != model.activeName }) {
                    model.activate(other)
                }
                if screen == "run", model.profiles.count > 1 {
                    model.transfer(from: model.profiles[0], to: model.profiles[1], refreshSource: true)
                }
            }
        #endif
    }
}

/// The active account's own icon, blurred, so the glass has real colour to refract.
struct Backdrop: View {
    var image: NSImage?
    var body: some View {
        GeometryReader { proxy in
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .scaleEffect(1.3)
                    .blur(radius: 60, opaque: true)
                    .opacity(0.32)
                    .clipped()
            }
        }
        .animation(.easeInOut(duration: 0.6), value: image)
        .accessibilityHidden(true)
    }
}

struct Avatar: View {
    var profile: Profile
    var size: CGFloat = 52
    var body: some View {
        Group {
            if let icon = profile.icon {
                Image(nsImage: icon).resizable().scaledToFill()
            } else {
                Text(profile.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

// MARK: - Accounts

struct AccountsView: View {
    @Environment(Model.self) private var model
    var openTransfer: () -> Void

    @State private var pendingSwitch: Profile?
    @State private var pendingDelete: Profile?
    @State private var renaming: Profile?
    @State private var addsAfterMatch = false
    @State private var saving = false
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Which account?").font(.title.bold())
                Text(statusText).font(.callout).foregroundStyle(.secondary)
            }

            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(Array(model.profiles.enumerated()), id: \.element.id) { index, profile in
                        row(profile, index: index)
                    }
                    if model.hasUnsavedLogin { unsavedRow }
                }
            }

            if model.profiles.isEmpty && !model.hasUnsavedLogin {
                Text("No saved accounts yet. Add one to get started.")
                    .foregroundStyle(.secondary)
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        model.inMatch ? (addsAfterMatch = true) : model.addAccount()
                    } label: {
                        Label("Add account", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .disabled(model.hasUnsavedLogin)
                    Button(action: openTransfer) {
                        Label("Copy settings", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                    }
                    .disabled(model.profiles.count < 2)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
        }
        .background {
            Button("Close") { NSApp.terminate(nil) }
                .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
        .confirmationDialog(
            "You’re in a match. Switch anyway?", isPresented: presence($pendingSwitch),
            presenting: pendingSwitch
        ) { profile in
            Button("Leave Match and Switch", role: .destructive) { model.activate(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("League will close. Leaving a match can get you penalized.")
        }
        .confirmationDialog("You’re in a match. Continue anyway?", isPresented: $addsAfterMatch) {
            Button("Leave Match and Add Account", role: .destructive) { model.addAccount() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("League will close. Leaving a match can get you penalized.")
        }
        .confirmationDialog(
            "Delete this profile?", isPresented: presence($pendingDelete),
            presenting: pendingDelete
        ) { profile in
            Button("Delete “\(profile.name)”", role: .destructive) { model.delete(profile) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "The saved sign-in and settings copy are removed from this Mac. This can’t be undone. Your Riot account isn’t affected."
            )
        }
        .alert("Rename profile", isPresented: presence($renaming), presenting: renaming) { profile in
            TextField("Profile name", text: $text)
            Button("Save") { model.rename(profile, to: text) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Save this account", isPresented: $saving) {
            TextField("Profile name", text: $text)
            Button("Save") { model.saveLogin(as: text) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Riot closes and reopens while saving.")
        }
    }

    private var statusText: String {
        guard let client = model.client else { return "League is closed" }
        return client.summoner.riotID
            + (model.inMatch ? " · in a match" : client.idle ? " · League is open" : " · in queue or post-game")
    }

    private func presence(_ item: Binding<Profile?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func row(_ profile: Profile, index: Int) -> some View {
        AccountRow(profile: profile, isActive: profile.name == model.activeName, number: index + 1) {
            if model.inMatch { pendingSwitch = profile } else { model.activate(profile) }
        } menu: {
            Button("Rename…", systemImage: "pencil") {
                text = profile.name
                renaming = profile
            }
            Button("Delete…", systemImage: "trash", role: .destructive) { pendingDelete = profile }
        }
    }

    private var unsavedRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 34)).frame(width: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("New sign-in found").font(.headline)
                Text(model.client?.summoner.riotID ?? "Not saved yet")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Save…") {
                text = ""
                saving = true
            }.buttonStyle(.glassProminent)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

struct AccountRow<MenuItems: View>: View {
    var profile: Profile
    var isActive: Bool
    var number: Int
    var action: () -> Void
    @ViewBuilder var menu: MenuItems

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 14) {
                    Avatar(profile: profile)
                    VStack(alignment: .leading, spacing: 2) {
                        title.font(.title3.weight(.semibold))
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if isActive {
                        Label("Active", systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.semibold)).foregroundStyle(.primary)
                    } else if number < 10 {
                        Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(.quaternary, in: .rect(cornerRadius: 7))
                            .help("Press \(number) to switch")
                    }
                }
                .padding([.vertical, .leading], 14)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .modifier(NumberShortcut(number: number))
            Menu {
                menu
            } label: {
                // The menu style dims its label, so draw the visible dots on top of it.
                Color.clear.frame(width: 28, height: 40).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .overlay {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).allowsHitTesting(false)
            }
            .padding(.horizontal, 10)
            .accessibilityLabel("Options for \(profile.name)")
        }
        .glassEffect(
            isActive ? .regular.tint(.accentColor.opacity(0.3)).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 24)
        )
        .contextMenu { menu }
    }

    private var title: Text {
        guard let summoner = profile.summoner else { return Text(profile.name) }
        let tag = Text("#\(summoner.tagLine)").fontWeight(.regular).foregroundStyle(.secondary)
        return Text("\(summoner.gameName) \(tag)")
    }

    private var subtitle: String {
        guard let summoner = profile.summoner else { return "Details load when League is open" }
        return profile.name + (summoner.summonerLevel.map { " · Level \($0)" } ?? "")
    }
}

private struct NumberShortcut: ViewModifier {
    var number: Int
    func body(content: Content) -> some View {
        if number < 10 {
            content.keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        } else {
            content
        }
    }
}

// MARK: - Settings transfer

struct TransferView: View {
    @Environment(Model.self) private var model
    var close: () -> Void
    @State private var sourceName = ""
    @State private var targetName = ""
    @State private var refreshSource = false

    private var source: Profile? { model.profiles.first { $0.name == sourceName } }
    private var target: Profile? { model.profiles.first { $0.name == targetName } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Copy settings").font(.title.bold())
                Text("Keybinds, HUD, sound and camera. Runes and item sets aren’t copied.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    side("From", $sourceName, source)
                    Button {
                        swap(&sourceName, &targetName)
                    } label: {
                        Image(systemName: "arrow.right").font(.headline).frame(width: 22, height: 26)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .help("Swap direction").accessibilityLabel("Swap direction")
                    side("To", $targetName, target)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Get the latest settings first", isOn: $refreshSource)
                    .toggleStyle(.switch).controlSize(.small)
                    .disabled(source?.settingsDate == nil)
                Text(note).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Button("Back", action: close).keyboardShortcut(.cancelAction).buttonStyle(.glass)
                if model.canRestore {
                    Button("Restore previous", systemImage: "arrow.uturn.backward") { model.restoreSettings() }
                        .buttonStyle(.glass)
                        .help("Restores the backup made before copying to \(model.client?.summoner.riotID ?? "")")
                }
                Spacer()
                Button("Copy") {
                    if let source, let target {
                        model.transfer(from: source, to: target, refreshSource: refreshSource)
                    }
                }
                .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                .disabled(
                    source == nil || target == nil || sourceName == targetName || model.client?.idle == false)
            }
            .controlSize(.large)
        }
        .onAppear {
            // Copy from the profile that already has stored settings, otherwise from the active one.
            let from = model.profiles.first { $0.settingsDate != nil } ?? model.active ?? model.profiles.first
            sourceName = from?.name ?? ""
            targetName = model.profiles.first { $0.name != sourceName }?.name ?? ""
            sourceChanged()
        }
        .onChange(of: sourceName) { sourceChanged() }
    }

    private func sourceChanged() {
        refreshSource = source?.settingsDate == nil
        if sourceName == targetName {
            targetName = model.profiles.first { $0.name != sourceName }?.name ?? ""
        }
    }

    private var note: String {
        if model.inMatch { return "You’re in a match. Wait for it to end before copying." }
        if model.client?.idle == false { return "League is busy. Leave the queue and return to the main screen." }
        if sourceName == targetName { return "Choose two different accounts." }
        guard let date = source?.settingsDate else {
            return "This account’s settings aren’t stored yet, so it will be opened first."
        }
        if refreshSource { return "League will open with each account in turn. This can take a few minutes." }
        let style = Date.FormatStyle(date: .long, time: .shortened, locale: Locale(identifier: "en_US"))
        return "Using settings stored on \(date.formatted(style))"
    }

    private func side(_ title: String, _ selection: Binding<String>, _ profile: Profile?) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            if let profile { Avatar(profile: profile, size: 60) }
            Picker(title, selection: selection) {
                ForEach(model.profiles) { Text($0.summoner?.gameName ?? $0.name).tag($0.name) }
            }
            .labelsHidden().buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

// MARK: - Progress and result

struct JobView: View {
    @Environment(Model.self) private var model
    var job: Job
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(job.title).font(.title.bold()).lineLimit(2)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(job.steps.enumerated()), id: \.offset) { index, step in
                    HStack(spacing: 12) {
                        Group {
                            if index < job.current {
                                Image(systemName: "checkmark.circle.fill")
                            } else if index == job.current {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "circle").foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 20, height: 20)
                        Text(step).foregroundStyle(index > job.current ? .secondary : .primary)
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(18)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            if job.cancellable {
                Button("Cancel") { model.cancel() }
                    .keyboardShortcut(.cancelAction).buttonStyle(.glass).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OutcomeView: View {
    var outcome: Outcome
    var close: () -> Void
    private var blockedByMacOS: Bool { outcome.detail.contains("App Management") }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: outcome.success ? "checkmark" : "exclamationmark")
                .font(.system(size: 28, weight: .semibold))
                .frame(width: 68, height: 68)
                .glassEffect(.regular.tint((outcome.success ? Color.green : .orange).opacity(0.5)), in: .circle)
                .accessibilityHidden(true)
            Text(outcome.title).font(.title2.bold())
            if !outcome.detail.isEmpty {
                Text(
                    blockedByMacOS
                        ? "macOS blocked writing to League’s settings file. Allow Riot Switch under App Management, then try again."
                        : outcome.detail
                )
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            HStack(spacing: 10) {
                if blockedByMacOS {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(
                            URL(
                                string:
                                    "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!)
                    }.buttonStyle(.glass)
                }
                Button("OK", action: close).keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
            }
            .controlSize(.large).padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }
}
