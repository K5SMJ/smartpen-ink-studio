import Foundation
import InkStudioKit

/// One-time copy of preferences, notebooks and backups from earlier names of the app
/// ("Smartpen Inkfolio", then "Neo Legacy Monitor"). Nothing of theirs is changed or removed.
enum AppMigration {
    private(set) static var supportFolder = AppFolders.support
    private(set) static var messages: [String] = []

    static func run() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "inkStudioMigratedPreferences") {
            // Newest first: a value already copied is not overwritten.
            for domain in ["com.k5smj.smartpen-inkfolio", "org.neolegacykit.monitor"] {
                for (key, value) in defaults.persistentDomain(forName: domain) ?? [:]
                where key.hasPrefix("inkfolio") || key.hasPrefix("neoLegacy") || key.hasPrefix("NSWindow Frame") {
                    let renamed = key.hasPrefix("inkfolio") ? "inkStudio" + key.dropFirst("inkfolio".count) : key
                    if defaults.object(forKey: renamed) == nil { defaults.set(value, forKey: renamed) }
                }
            }
            defaults.set(true, forKey: "inkStudioMigratedPreferences")
        }
        for source in [AppFolders.inkfolioSupport, AppFolders.legacySupport] {
            do {
                if try AppFolders.copyOnce(from: source, to: AppFolders.support, excluding: ["pen-pins.json"]) {
                    messages.append("Copied notebooks from the earlier app; the originals are unchanged.")
                }
            } catch {
                supportFolder = source
                messages.append("ERROR: Could not copy earlier notebooks, so they are being used in place: \(error.localizedDescription)")
                break
            }
        }
        for source in [AppFolders.inkfolioBackups, AppFolders.legacyBackups] {
            do {
                if try AppFolders.copyOnce(from: source, to: AppFolders.backups) {
                    messages.append("Copied pen backups to \(AppFolders.backups.lastPathComponent).")
                }
            } catch {
                messages.append("ERROR: Could not copy earlier pen backups: \(error.localizedDescription)")
                break
            }
        }
        guard !defaults.bool(forKey: "inkStudioMigratedPINs") else { return }
        do {
            let file = AppFolders.legacySupport.appendingPathComponent("pen-pins.json")
            let count = try PenPINStore().importPINs(from: file)
            if count > 0 { messages.append("Moved \(count) remembered PIN(s) into the Keychain.") }
            defaults.set(true, forKey: "inkStudioMigratedPINs")
        } catch {
            messages.append("ERROR: Could not copy remembered PINs to the Keychain: \(error.localizedDescription)")
        }
    }
}
