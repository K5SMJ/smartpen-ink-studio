import Foundation
import InkStudioKit

/// Creates the app's folder, and copies in notebooks and backups from where earlier builds and names
/// of the app ("Smartpen Inkfolio", then "Neo Legacy Monitor") kept them. Nothing there is changed.
enum AppMigration {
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
        var copied = true
        for source in [AppFolders.previousSupport, AppFolders.inkfolioSupport, AppFolders.legacySupport] {
            // PINs of earlier names are imported separately below.
            let excluded = source == AppFolders.previousSupport ? [] : ["pen-pins.json"]
            do {
                if try AppFolders.copyOnce(from: source, to: AppFolders.support, excluding: excluded) {
                    messages.append("Copied notebooks from \(source.path); the originals are unchanged.")
                }
            } catch {
                AppFolders.support = source
                copied = false
                messages.append("ERROR: Could not copy earlier notebooks, so they are being used in place: \(error.localizedDescription)")
                break
            }
        }
        // Skipped after a failure: creating the new folder would stop the copy being retried.
        if copied {
            do {
                let manager = FileManager.default
                try manager.createDirectory(at: AppFolders.support, withIntermediateDirectories: true)
                // Unlike Library, the home folder is readable by other accounts.
                try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: AppFolders.support.path)
            } catch {
                messages.append("ERROR: Could not prepare the app folder: \(error.localizedDescription)")
            }
            for source in [AppFolders.previousBackups, AppFolders.inkfolioBackups, AppFolders.legacyBackups] {
                do {
                    if try AppFolders.copyOnce(from: source, to: AppFolders.backups) {
                        messages.append("Copied pen backups from \(source.path).")
                    }
                } catch {
                    messages.append("ERROR: Could not copy earlier pen backups: \(error.localizedDescription)")
                    break
                }
            }
        }
        guard !defaults.bool(forKey: "inkStudioMigratedPINs") else { return }
        do {
            let file = AppFolders.legacySupport.appendingPathComponent("pen-pins.json")
            let count = try PenPINStore().importPINs(from: file)
            if count > 0 { messages.append("Copied \(count) remembered PIN(s) from the earlier app.") }
            defaults.set(true, forKey: "inkStudioMigratedPINs")
        } catch {
            messages.append("ERROR: Could not copy remembered PINs: \(error.localizedDescription)")
        }
    }
}
