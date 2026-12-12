import Foundation

/// Paths shared with the `riot-switch` script.
enum Paths {
    private static let env = ProcessInfo.processInfo.environment
    static let home = URL(fileURLWithPath: env["HOME"] ?? NSHomeDirectory())
    static let store = home.appending(path: ".riot-profiles")
    static let active = store.appending(path: ".active")
    static let backups = store.appending(path: ".settings-backups")
    static let session = home.appending(
        path: "Library/Application Support/Riot Games/Riot Client/Data/RiotGamesPrivateSettings.yaml")
    static let league = URL(
        fileURLWithPath: env["RIOT_LOL_DIR"]
            ?? "/Applications/League of Legends.app/Contents/LoL")
}

struct Summoner: Codable, Equatable, Sendable {
    var gameName: String
    var tagLine: String
    var puuid: String
    var summonerLevel: Int?
    var profileIconId: Int?
    var riotID: String { "\(gameName)#\(tagLine)" }
}

struct ClientStatus: Equatable, Sendable {
    var summoner: Summoner
    var phase: String
    var settingsReady: Bool
    var idle: Bool { phase == "None" || phase == "Lobby" }
    var canUseSettings: Bool { idle && settingsReady }
}

/// Read-only access to the running League client's local API.
struct LeagueClient: Sendable {
    private final class LocalTrust: NSObject, URLSessionDelegate {
        // The client has a self-signed certificate; accept it for loopback only.
        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
            async -> (URLSession.AuthChallengeDisposition, URLCredential?)
        {
            guard challenge.protectionSpace.host == "127.0.0.1",
                let trust = challenge.protectionSpace.serverTrust
            else { return (.performDefaultHandling, nil) }
            return (.useCredential, URLCredential(trust: trust))
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config, delegate: LocalTrust(), delegateQueue: nil)
    }()

    static func get(_ path: String) async throws -> Data {
        let lock = try String(contentsOf: Paths.league.appending(path: "lockfile"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ":")
        guard lock.count == 5, let url = URL(string: "\(lock[4])://127.0.0.1:\(lock[2])\(path)")
        else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue(
            "Basic " + Data("riot:\(lock[3])".utf8).base64EncodedString(),
            forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    static func status() async -> ClientStatus? {
        do {
            let decoder = JSONDecoder()
            let me = try decoder.decode(Summoner.self, from: await get("/lol-summoner/v1/current-summoner"))
            guard !me.gameName.isEmpty else { return nil }
            let phase = try decoder.decode(String.self, from: await get("/lol-gameflow/v1/gameflow-phase"))
            let ready = try decoder.decode(Bool.self, from: await get("/lol-game-settings/v1/ready"))
            return ClientStatus(summoner: me, phase: phase, settingsReady: ready)
        } catch { return nil }
    }
}

struct ScriptError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// Runs the bundled `riot-switch` script, which owns all account-changing logic.
enum Script {
    static func run(_ arguments: String...) async throws {
        guard let script = Bundle.main.url(forResource: "riot-switch", withExtension: nil)
        else { throw ScriptError(message: "riot-switch is missing from the app bundle.") }
        try await Task.detached {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-f", script.path] + arguments
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":/opt/homebrew/bin:/usr/local/bin"
            env["LC_ALL"] = "en_US.UTF-8"
            process.environment = env
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let last = output.split(separator: "\n").last.map(String.init) ?? "Unknown error"
                throw ScriptError(message: last.replacingOccurrences(of: "riot-switch: ", with: ""))
            }
        }.value
    }
}
