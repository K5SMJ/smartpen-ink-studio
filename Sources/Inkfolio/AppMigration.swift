import Foundation
import InkfolioKit

/// One-time copy of preferences, notebooks, backups and PINs from the research app
/// ("Neo Legacy Monitor"). Nothing belonging to that app is changed or removed.
enum AppMigration {
    private(set) static var supportFolder = AppFolders.support
    private(set) static var messages: [String] = []

    static func run() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "inkfolioMigratedPreferences") {
            let old = defaults.persistentDomain(forName: "org.neolegacykit.monitor") ?? [:]
            for (key, value) in old where key.hasPrefix("neoLegacy") && defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
            defaults.set(true, forKey: "inkfolioMigratedPreferences")
        }
        do {
            if try AppFolders.copyOnce(from: AppFolders.legacySupport, to: AppFolders.support,
                                       excluding: ["pen-pins.json"]) {
                messages.append("Copied notebooks from the earlier app; the originals are unchanged.")
            }
        } catch {
            supportFolder = AppFolders.legacySupport
            messages.append("ERROR: Could not copy earlier notebooks, so they are being used in place: \(error.localizedDescription)")
        }
        do {
            if try AppFolders.copyOnce(from: AppFolders.legacyBackups, to: AppFolders.backups) {
                messages.append("Copied pen backups to \(AppFolders.backups.lastPathComponent).")
            }
        } catch {
            messages.append("ERROR: Could not copy earlier pen backups: \(error.localizedDescription)")
        }
        guard !defaults.bool(forKey: "inkfolioMigratedPINs") else { return }
        do {
            let file = AppFolders.legacySupport.appendingPathComponent("pen-pins.json")
            let count = try PenPINStore().importPINs(from: file)
            if count > 0 { messages.append("Moved \(count) remembered PIN(s) into the Keychain.") }
            defaults.set(true, forKey: "inkfolioMigratedPINs")
        } catch {
            messages.append("ERROR: Could not copy remembered PINs to the Keychain: \(error.localizedDescription)")
        }
    }
}
