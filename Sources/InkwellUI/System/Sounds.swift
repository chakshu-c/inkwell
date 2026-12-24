import AppKit

/// The alert sounds that come with macOS, plus any of your own in ~/Library/Sounds.
@MainActor
enum Sounds {
    static let none = ""

    static let names: [String] = {
        let folders = [
            URL(fileURLWithPath: "/System/Library/Sounds"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Sounds"),
        ]
        let files = folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        let playable = files.filter { ["aiff", "aif", "wav", "caf", "mp3", "m4a"].contains($0.pathExtension.lowercased()) }
        return Set(playable.map { $0.deletingPathExtension().lastPathComponent }).sorted()
    }()

    static func play(_ name: String, volume: Double) {
        guard name != none, volume > 0, let sound = NSSound(named: name) else { return }
        sound.stop()
        sound.volume = Float(volume)
        sound.play()
    }
}
