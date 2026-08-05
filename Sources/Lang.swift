import AppKit

// ============================================================================
//  Language selection (Russian / English).
//  Простой выбор языка. Текст в коде пишем сразу на двух языках через t(ru, en).
// ============================================================================

enum AppLang: String { case ru, en }

// Current language. First launch → take it from the system; then remember the choice.
// Текущий язык. Первый запуск — из системы; дальше запоминаем выбор.
var currentLang: AppLang = {
    if let s = UserDefaults.standard.string(forKey: "MacMonitorLang"), let l = AppLang(rawValue: s) { return l }
    let sys = (Locale.preferredLanguages.first ?? "en").lowercased()
    return sys.hasPrefix("ru") ? .ru : .en
}()

// Change language and save the choice. · сменить язык и запомнить
func setLang(_ l: AppLang) {
    currentLang = l
    UserDefaults.standard.set(l.rawValue, forKey: "MacMonitorLang")
}

// Pick the Russian or English text depending on the current language.
// Выбрать русский или английский текст в зависимости от языка.
func t(_ ru: String, _ en: String) -> String { currentLang == .ru ? ru : en }

// Quality preset names in the current language. · названия режимов качества
func qualityLabels() -> [String] {
    [t("Плавно", "Smooth"), t("Баланс", "Balance"), t("Чётко", "Sharp"), t("Макс", "Max")]
}

// Small "RU | EN" language toggle. onChange is called after the language changes.
// Маленький переключатель языка. onChange вызывается после смены языка.
func makeLangToggle(onChange: @escaping () -> Void) -> NSView {
    func chip(_ title: String, _ lang: AppLang) -> ClosureButton {
        let b = ClosureButton { if currentLang != lang { setLang(lang); onChange() } }
        b.title = title
        b.isBordered = false
        b.font = .systemFont(ofSize: 13, weight: currentLang == lang ? .bold : .regular)
        b.contentTintColor = (currentLang == lang) ? .controlAccentColor : .secondaryLabelColor
        return b
    }
    let row = NSStackView(views: [chip("Рус", .ru),
                                  NSTextField(labelWithString: "·"),
                                  chip("Eng", .en)])
    row.orientation = .horizontal; row.spacing = 8; row.alignment = .centerY
    return row
}
