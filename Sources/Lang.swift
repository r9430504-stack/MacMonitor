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

// Clear "Русский | English" segmented switch. onChange runs after the language changes.
// Явный сегментный переключатель языка. onChange вызывается после смены языка.
final class LangControl: NSSegmentedControl {
    var onChange: (() -> Void)?
    convenience init(onChange: @escaping () -> Void) {
        self.init(labels: ["Русский", "English"], trackingMode: .selectOne, target: nil, action: nil)
        self.onChange = onChange
        self.selectedSegment = (currentLang == .ru) ? 0 : 1
        self.target = self
        self.action = #selector(changed)
        self.translatesAutoresizingMaskIntoConstraints = false
    }
    @objc private func changed() {
        setLang(selectedSegment == 0 ? .ru : .en)   // 0 = Russian, 1 = English · 0 = русский, 1 = английский
        onChange?()                                  // reload the screen in the new language · перезагрузить экран
    }
}

func makeLangToggle(onChange: @escaping () -> Void) -> NSView { LangControl(onChange: onChange) }
