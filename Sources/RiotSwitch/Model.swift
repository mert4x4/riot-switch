import AppKit
import Observation

struct Profile: Identifiable, Equatable {
    var name: String
    var summoner: Summoner?
    var icon: NSImage?
    var settingsDate: Date?
    var id: String { name }
    var directory: URL { Paths.store.appending(path: name) }
}

struct Job: Equatable {
    var title: String
    var steps: [String]
    var current = 0
    var cancellable = false
}

struct Outcome: Equatable {
    var success: Bool
    var title: String
    var detail: String
}

@MainActor @Observable
final class Model {
    static let shared = Model()

    private(set) var profiles: [Profile] = []
    private(set) var activeName: String?
    private(set) var client: ClientStatus?
    private(set) var hasUnsavedLogin = false
    private(set) var job: Job?
    var outcome: Outcome?
    /// Window hidden after a switch, waiting for League so the account's name and icon can be stored.
    private(set) var inBackground = false
    private var task: Task<Void, Never>?

    var active: Profile? { profiles.first { $0.name == activeName } }
    var busy: Bool { job != nil }
    /// Quitting now would interrupt a switch or a settings write halfway.
    var mustNotQuit: Bool { job.map { $0.current < $0.steps.count && !$0.cancellable } ?? false }
    var inMatch: Bool {
        guard let phase = client?.phase else { return false }
        return !["None", "Lobby", "Matchmaking", "EndOfGame", "PreEndOfGame", "WaitingForStats"].contains(phase)
    }
    var canRestore: Bool {
        guard let client, client.canUseSettings else { return false }
        return FileManager.default.fileExists(
            atPath: Paths.backups.appending(path: client.summoner.puuid + ".json").path)
    }

    // MARK: State

    func poll() async {
        while !Task.isCancelled {
            if !busy && !inBackground { await refresh() }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func refresh() async {
        reload()
        client = await LeagueClient.status()
        await cacheSummoner()
    }

    private func reload() {
        let fm = FileManager.default
        activeName = (try? String(contentsOf: Paths.active, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let session = (try? String(contentsOf: Paths.session, encoding: .utf8)) ?? ""
        hasUnsavedLogin = (activeName ?? "").isEmpty && session.contains("refresh_token")
        let dirs =
            (try? fm.contentsOfDirectory(
                at: Paths.store, includingPropertiesForKeys: nil,
                options: .skipsHiddenFiles)) ?? []
        let loaded =
            dirs
            .filter { fm.fileExists(atPath: $0.appending(path: "RiotGamesPrivateSettings.yaml").path) }
            .map { dir -> Profile in
                let old = profiles.first { $0.name == dir.lastPathComponent }
                let summoner = (try? Data(contentsOf: dir.appending(path: "summoner.json")))
                    .flatMap { try? JSONDecoder().decode(Summoner.self, from: $0) }
                let attributes = try? fm.attributesOfItem(atPath: dir.appending(path: "settings.json").path)
                let icon = old?.summoner == summoner ? old?.icon : nil
                return Profile(
                    name: dir.lastPathComponent, summoner: summoner,
                    icon: icon ?? NSImage(contentsOf: dir.appending(path: "icon.jpg")),
                    settingsDate: attributes?[.modificationDate] as? Date)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if loaded != profiles { profiles = loaded }
    }

    /// Remember the active account's Riot ID and icon so they show while League is closed.
    private func cacheSummoner() async {
        guard let me = client?.summoner, let active, active.summoner != me || active.icon == nil else { return }
        // Someone signed in by hand to a different account: don't relabel the profile.
        if let known = active.summoner, known.puuid != me.puuid { return }
        if let id = me.profileIconId,
            let image = try? await LeagueClient.get("/lol-game-data/assets/v1/profile-icons/\(id).jpg")
        {
            try? image.write(to: active.directory.appending(path: "icon.jpg"))
        }
        try? JSONEncoder().encode(me).write(to: active.directory.appending(path: "summoner.json"))
        reload()
    }

    // MARK: Profiles

    func nameProblem(_ name: String) -> String? {
        if name.wholeMatch(of: /[A-Za-z0-9_-][A-Za-z0-9._-]*/) == nil {
            return "Use only letters A–Z, digits, dots, hyphens and underscores, without spaces."
        }
        if ["save", "new", "list", "ls", "delete", "rm", "help"].contains(name) || name.hasPrefix("-")
            || name.hasPrefix("settings-")
        {
            return "That name is reserved."
        }
        if profiles.contains(where: { $0.name.lowercased() == name.lowercased() }) {
            return "A profile with that name already exists."
        }
        return nil
    }

    private func checked(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        if let problem = nameProblem(name) {
            outcome = Outcome(success: false, title: "Invalid name", detail: problem)
            return nil
        }
        return name
    }

    func activate(_ profile: Profile) {
        start("Switching to \(profile.name)", ["Closing Riot and switching account"]) { _ in
            try await Script.run(profile.name)
            return nil
        }
    }

    func addAccount() {
        start("New account", ["Opening the Riot sign-in screen"]) { _ in
            try await Script.run("new")
            return Outcome(
                success: true, title: "Opening the Riot sign-in screen",
                detail: "Sign in to the new account with “Stay signed in” checked. "
                    + "The option to save it will then appear here.")
        }
    }

    func saveLogin(as rawName: String) {
        guard let name = checked(rawName) else { return }
        start("Saving \(name)", ["Saving account", "Reopening Riot"]) { step in
            try await Script.run("save", name)
            step(1, false)
            try await Script.run(name)
            return Outcome(
                success: true, title: "\(name) saved", detail: "You can now switch to it with one click.")
        }
    }

    func rename(_ profile: Profile, to rawName: String) {
        guard rawName != profile.name, let name = checked(rawName) else { return }
        do {
            try FileManager.default.moveItem(at: profile.directory, to: Paths.store.appending(path: name))
            if activeName == profile.name {
                try (name + "\n").write(to: Paths.active, atomically: true, encoding: .utf8)
            }
        } catch {
            outcome = Outcome(success: false, title: "Couldn’t rename", detail: error.localizedDescription)
        }
        reload()
    }

    func delete(_ profile: Profile) {
        start("Deleting \(profile.name)", ["Deleting profile"]) { _ in
            try await Script.run("delete", profile.name)
            return Outcome(
                success: true, title: "\(profile.name) deleted",
                detail: "Only the copy on this Mac was removed. Your Riot account is untouched.")
        }
    }

    // MARK: In-game settings

    func transfer(from source: Profile, to target: Profile, refreshSource: Bool) {
        var steps: [String] = []
        if refreshSource {
            steps += ["Switching to \(source.name)", "Waiting for League", "Reading settings"]
        }
        steps += ["Switching to \(target.name)", "Waiting for League", "Applying settings"]
        start("\(source.name) → \(target.name)", steps) { step in
            var index = 0
            if refreshSource {
                try await self.open(source, at: &index, step: step)
                step(index, false)
                index += 1
                try await Script.run("settings-save", source.name)
            }
            try await self.open(target, at: &index, step: step)
            step(index, false)
            try await Script.run("settings-apply", source.name)
            return Outcome(
                success: true, title: "Settings copied",
                detail: "\(target.name) now uses the settings from \(source.name). "
                    + "The old settings are backed up, so you can restore them.")
        }
    }

    func restoreSettings() {
        start("Restoring previous settings", ["Restoring backup"]) { _ in
            try await Script.run("settings-restore")
            return Outcome(success: true, title: "Previous settings restored", detail: "")
        }
    }

    /// Makes `profile` the signed-in account and waits until its settings are loaded.
    private func open(_ profile: Profile, at index: inout Int, step: @MainActor (Int, Bool) -> Void) async throws {
        step(index, false)
        index += 1
        let status = await LeagueClient.status()
        let alreadyOpen =
            activeName == profile.name && status != nil
            && (profile.summoner == nil || profile.summoner?.puuid == status?.summoner.puuid)
        if !alreadyOpen { try await Script.run(profile.name) }
        step(index, true)
        index += 1
        for _ in 0..<150 {
            try Task.checkCancellation()
            if let status = await LeagueClient.status(), status.canUseSettings {
                if let known = profile.summoner, known.puuid != status.summoner.puuid {
                    throw ScriptError(
                        message: "League opened with \(status.summoner.riotID), "
                            + "but \(known.riotID) was expected.")
                }
                client = status
                reload()
                await cacheSummoner()
                return
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw ScriptError(message: "League wasn’t ready within 5 minutes. It may be stuck at the sign-in screen.")
    }

    // MARK: Running

    private func start(
        _ title: String, _ steps: [String],
        _ work: @escaping @MainActor (@escaping @MainActor (Int, Bool) -> Void) async throws -> Outcome?
    ) {
        guard !busy else { return }
        outcome = nil
        job = Job(title: title, steps: steps)
        task = Task {
            do {
                let result = try await work { index, cancellable in
                    self.job?.current = index
                    self.job?.cancellable = cancellable
                }
                if let result {
                    outcome = result
                } else {
                    // Plain account switch: the launcher's work is done.
                    job?.current = steps.count
                    try? await Task.sleep(for: .seconds(1))
                    await finishInBackground()
                    return
                }
            } catch is CancellationError {
                outcome = Outcome(success: false, title: "Cancelled", detail: "The settings weren’t applied.")
            } catch {
                outcome = Outcome(success: false, title: "Couldn’t finish", detail: error.localizedDescription)
            }
            job = nil
            await refresh()
        }
    }

    func cancel() { task?.cancel() }

    private func finishInBackground() async {
        inBackground = true
        NSApp.windows.forEach { $0.orderOut(nil) }
        job = nil
        for _ in 0..<100 {
            await refresh()
            guard inBackground else { return }  // reopened by the user meanwhile
            if let me = client?.summoner, let active, active.summoner == me, active.icon != nil { break }
            try? await Task.sleep(for: .seconds(3))
            guard inBackground else { return }
        }
        NSApp.terminate(nil)
    }

    func returnToForeground() { inBackground = false }
}
