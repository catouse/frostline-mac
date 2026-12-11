import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    private static let preferenceKey = "Frostline.language"
    private static let stringBundles: [AppLanguage: Bundle] = {
        var bundles: [AppLanguage: Bundle] = [.system: .main]
        for language in allCases where language != .system {
            if let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj") {
                bundles[language] = Bundle(url: url)
            }
        }
        return bundles
    }()

    static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    func save(to defaults: UserDefaults = .standard) {
        if self == .system { defaults.removeObject(forKey: Self.preferenceKey) }
        else { defaults.set(rawValue, forKey: Self.preferenceKey) }
    }

    var locale: Locale {
        self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue)
    }

    func text(_ key: String) -> String {
        let bundle = Self.stringBundles[self] ?? .main
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }
}
