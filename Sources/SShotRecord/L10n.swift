import Foundation

/// This module's UI text, from Resources/<language>.lproj/Localizable.strings (F-014).
/// Arguments fill `%@` / `%ld` in the looked-up text.
enum L10n {
    static func tr(_ key: String, _ args: any CVarArg...) -> String {
        let format = Bundle.module.localizedString(forKey: key, value: nil, table: nil)
        return args.isEmpty ? format : String(format: format, locale: .current, arguments: args)
    }
}
