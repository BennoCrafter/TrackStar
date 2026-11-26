#if DEBUG
    import SQLiteData
    import SwiftUI

    /// Screenshots without tapping: `-demo quickDraw` (any `PartyMode`, or `home`) starts that
    /// mode with sample players and a song pack, in developer mode so nothing needs to play.
    enum Demo {
        static let players = ["Anna", "Ben", "Clara", "David"]

        static var step: String? {
            UserDefaults.standard.string(forKey: "demoStep")
        }

        /// Skips the setup screens when a step is asked for.
        static var setup: PartySetup? {
            guard step != nil else { return nil }
            return PartySetup(players: players.enumerated().map { PartyPlayer(name: $1, stars: $0 % 4, isRookie: $0 == 1, timeline: []) },
                              datasetIDs: ["80s-hits"])
        }

        /// Plays a few moves so `-demoStep` shows the screen asked for.
        @MainActor static func advance(_ model: AnyObject) {
            guard let step else { return }
            switch model {
            case let party as PartyModel:
                for _ in 0 ..< 6 {
                    // Some cards in every timeline first, so it looks like a game in progress.
                    party.draw(); party.startPlacing(); party.place(at: 0); party.noChallenge(); party.name(nil); party.endTurn()
                }
                guard step != "ready" else { return }
                party.draw()
                if step == "listening" { return }
                party.startPlacing()
                if step == "placing" { return }
                party.place(at: 1)
                if step == "challenge" { return }
                party.noChallenge()
                if step == "naming" { return }
                party.name(nil)
            case let jam as JamSessionModel:
                guard step != "ready" else { return }
                jam.start()
                for _ in 0 ..< 4 { jam.startPlacing(); jam.place(at: 0); jam.name(nil); jam.next() }
                if step == "listening" { return }
                jam.startPlacing()
                if step == "placing" { return }
                jam.place(at: 1)
                if step == "naming" { return }
                jam.name(nil)
            case let bet as YearBetModel:
                guard step != "ready" else { return }
                bet.draw()
                bet.bet(1984)
                if step == "guessing" { return }
                for year in [1987, 1990, 1981] { bet.bet(year) }
            case let quick as QuickDrawModel:
                guard step != "ready" else { return }
                quick.send(.next)
                if step == "playing" { return }
                quick.send(.buzz(player: 2))
            default: break
            }
        }

        static func start() async -> GameMode? {
            guard let name = UserDefaults.standard.string(forKey: "demo") else { return nil }
            UserDefaults.standard.set(true, forKey: SettingsKey.devMode)
            UserDefaults.standard.set(true, forKey: SettingsKey.hasSeenOnboarding)
            @Dependency(\.defaultDatabase) var database
            if (try? await database.read({ try Dataset.find("80s-hits").fetchOne($0) })) == nil {
                try? await Library.install(Library.info("80s-hits"))
                try? Library.activate("80s-hits")
            }
            try? await database.write { db in
                for name in players {
                    try #sql("INSERT OR IGNORE INTO \"players\" (\"name\") VALUES (\(bind: name))").execute(db)
                }
            }
            return PartyMode(rawValue: name).map { .party($0) } ?? (name == "online" ? .online : name == "cards" ? .cardGame : nil)
        }
    }
#endif
