import Foundation

/// This module's UI text, from Resources/<language>.lproj/Localizable.strings (F-014).
/// Arguments fill `%@` / `%ld` in the looked-up text.
enum L10n {
    static func tr(_ key: String, _ args: any CVarArg...) -> String {
        text(key, in: .module, args)
    }

    /// Looks `key` up in `bundle` (a language's .lproj bundle, so tests can check English).
    static func text(_ key: String, in bundle: Bundle, _ args: [any CVarArg] = []) -> String {
        let format = bundle.localizedString(forKey: key, value: nil, table: nil)
        return args.isEmpty ? format : String(format: format, arguments: args)
    }

    /// Count-dependent text: `<key>.one` when `count` is 1, `<key>.other` otherwise; `%ld` is the count.
    /// `extra` fills the arguments after the count.
    static func plural(_ key: String, _ count: Int, in bundle: Bundle = .module, _ extra: any CVarArg...) -> String {
        text(count == 1 ? "\(key).one" : "\(key).other", in: bundle, [count] + extra)
    }

    /// The bundle of one language's strings, for checking a translation without switching the system language.
    static func bundle(language: String) -> Bundle? {
        Bundle.module.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
    }
}
