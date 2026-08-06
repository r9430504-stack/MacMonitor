import AppKit   // Apple's UI toolkit: windows, buttons, text… · инструменты Apple для интерфейса

// ============================================================================
//  MacMonitor — turn an iMac into an external monitor for a MacBook.
//  This file: app startup + the first screen where you pick the device role.
//
//  MacMonitor — превращает iMac в монитор для MacBook.
//  Этот файл: запуск приложения + первый экран, где выбираешь роль устройства.
// ============================================================================


// A button that calls a given closure when clicked.
// Кнопка, которая при нажатии вызывает переданную функцию (замыкание).
final class ClosureButton: NSButton {
    private var onClick: () -> Void = {}          // what to run on click · что делать по клику

    convenience init(onClick: @escaping () -> Void) {
        self.init(frame: .zero)
        self.onClick = onClick                     // remember the function · запомнили функцию
        self.target = self
        self.action = #selector(clicked)           // on click → call clicked() · при клике вызвать clicked()
    }
    @objc private func clicked() { onClick() }      // click → run stored function · клик → запускаем функцию
}


// Builds a styled label for a card: emoji, title, small subtitle.
// Собирает оформленную подпись карточки: эмодзи, заголовок, мелкий текст.
func cardTitle(emoji: String, title: String, subtitle: String) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.alignment = .center                          // center everything · выравниваем по центру
    p.lineSpacing = 4
    let s = NSMutableAttributedString()
    s.append(NSAttributedString(string: emoji + "\n",
        attributes: [.font: NSFont.systemFont(ofSize: 38), .paragraphStyle: p]))          // big emoji · большой эмодзи
    s.append(NSAttributedString(string: title + "\n",
        attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .semibold),
                     .paragraphStyle: p, .foregroundColor: NSColor.labelColor]))          // bold title · жирный заголовок
    s.append(NSAttributedString(string: subtitle,
        attributes: [.font: NSFont.systemFont(ofSize: 12),
                     .paragraphStyle: p, .foregroundColor: NSColor.secondaryLabelColor])) // grey subtitle · серый текст
    return s
}

// Builds a card-style button (fallback simple variant; the main look is GlassCard).
// Собирает кнопку-карточку (запасной простой вариант; основной вид — GlassCard).
func makeCard(emoji: String, title: String, subtitle: String, onClick: @escaping () -> Void) -> NSButton {
    let b = ClosureButton(onClick: onClick)
    b.bezelStyle = .regularSquare
    b.attributedTitle = cardTitle(emoji: emoji, title: title, subtitle: subtitle)
    (b.cell as? NSButtonCell)?.usesSingleLineMode = false      // allow multiple lines · разрешаем несколько строк
    (b.cell as? NSButtonCell)?.lineBreakMode = .byWordWrapping
    b.translatesAutoresizingMaskIntoConstraints = false
    b.heightAnchor.constraint(equalToConstant: 150).isActive = true
    return b
}


// First screen: "Which device is this — MacBook or iMac?"
// Первый экран: «Кто это устройство — MacBook или iMac?»
final class RolePickerViewController: NSViewController {
    override func loadView() {
        // Glass gradient background (see Glass.swift) · фон со стеклянным градиентом
        let root = GlassBackground(frame: NSRect(x: 0, y: 0, width: 600, height: 460))

        // Big title · крупный заголовок
        let title = NSTextField(labelWithString: "MacMonitor")
        title.font = .systemFont(ofSize: 34, weight: .bold); title.alignment = .center

        // Subtitle question · подзаголовок-вопрос
        let subtitle = NSTextField(labelWithString: t("Кто это устройство?", "Which device is this?"))
        subtitle.font = .systemFont(ofSize: 16); subtitle.textColor = .secondaryLabelColor; subtitle.alignment = .center

        // Language toggle (RU / EN) — reloads this screen in the chosen language.
        // Переключатель языка — перезагружает экран на выбранном языке.
        let lang = makeLangToggle { self.view.window?.contentViewController = RolePickerViewController() }

        // THIS IS THE CHOICE: universal roles — works for ANY Mac, not just MacBook/iMac.
        // ВОТ ЭТО ВЫБОР: универсальные роли — для ЛЮБОГО Мака, не только MacBook/iMac.
        // "Send screen" → pick the source mode next (mirror / new display).
        let senderCard = GlassCard(emoji: "📤", title: t("Отдавать экран", "Send screen"),
                                   subtitle: t("Этот Мак отдаёт картинку", "This Mac sends the picture")) {
            self.view.window?.contentViewController = SourceModeViewController()
        }
        // "Be a monitor" → this Mac shows the picture.
        let receiverCard = GlassCard(emoji: "🖥️", title: t("Быть монитором", "Be a monitor"),
                                     subtitle: t("Этот Мак показывает картинку", "This Mac shows the picture")) {
            RoleRouter.shared.startReceiver(window: self.view.window)
        }

        // Put the two cards in a row · ставим две карточки в ряд
        let buttons = NSStackView(views: [senderCard, receiverCard])
        buttons.orientation = .horizontal; buttons.distribution = .fillEqually; buttons.spacing = 20

        // "How to use" link → opens the built-in guide · ссылка «Как пользоваться»
        let help = ClosureButton { self.view.window?.contentViewController = InstructionsViewController() }
        help.title = t("❔  Как пользоваться", "❔  How to use")
        help.isBordered = false
        help.contentTintColor = .controlAccentColor
        help.font = .systemFont(ofSize: 14, weight: .medium)

        // Stack everything vertically, centered · складываем в вертикальную колонку по центру
        let stack = NSStackView(views: [lang, title, subtitle, buttons, help])
        stack.orientation = .vertical; stack.spacing = 18; stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(30, after: subtitle)
        stack.setCustomSpacing(26, after: buttons)

        root.addSubview(stack)
        NSLayoutConstraint.activate([                                   // center in the window · по центру окна
            stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            buttons.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.82),
        ])
        self.view = root
    }
}


// How the source shares: mirror the current screen, or create a new virtual display.
// Как источник отдаёт: зеркалить текущий экран или создать новый виртуальный монитор.
enum SourceMode { case mirror, virtual }

// Router — switches the window to the right screen after a choice.
// Роутер — переключает окно на нужный экран после выбора.
final class RoleRouter {
    static let shared = RoleRouter()                              // one shared instance · одна общая копия

    func startSender(mode: SourceMode, window: NSWindow?) {
        let vc = SenderViewController()
        vc.mode = mode                                            // mirror or virtual · зеркало или виртуальный
        window?.title = t("MacMonitor — источник", "MacMonitor — source")
        window?.setContentSize(NSSize(width: 960, height: 640))
        window?.contentViewController = vc
        window?.center()
    }

    func startReceiver(window: NSWindow?) {
        window?.title = t("MacMonitor — монитор", "MacMonitor — monitor")
        window?.setContentSize(NSSize(width: 960, height: 640))
        window?.contentViewController = ReceiverViewController()
        window?.center()
    }
}


// Second screen for the source: choose HOW to share the screen.
// Второй экран источника: выбор, КАК отдавать экран.
final class SourceModeViewController: NSViewController {
    override func loadView() {
        let root = GlassBackground(frame: NSRect(x: 0, y: 0, width: 600, height: 460))

        let back = ClosureButton { self.view.window?.contentViewController = RolePickerViewController() }
        back.title = t("‹ Назад", "‹ Back")
        back.isBordered = false; back.contentTintColor = .controlAccentColor
        back.font = .systemFont(ofSize: 14, weight: .medium)

        let title = NSTextField(labelWithString: t("Как отдавать экран?", "How to share?"))
        title.font = .systemFont(ofSize: 26, weight: .bold); title.alignment = .center

        // Mirror: show what's already on this Mac · зеркало текущего экрана
        let mirror = GlassCard(emoji: "🪞", title: t("Зеркалить мой экран", "Mirror my screen"),
                               subtitle: t("Показать то, что уже на этом Маке", "Show what's already on this Mac")) {
            RoleRouter.shared.startSender(mode: .mirror, window: self.view.window)
        }
        // Virtual: create a separate extended display · отдельный виртуальный монитор
        let virt = GlassCard(emoji: "🖥️", title: t("Создать новый монитор", "Create a new display"),
                             subtitle: t("Отдельный виртуальный экран", "A separate virtual screen")) {
            RoleRouter.shared.startSender(mode: .virtual, window: self.view.window)
        }

        let cards = NSStackView(views: [mirror, virt])
        cards.orientation = .horizontal; cards.distribution = .fillEqually; cards.spacing = 20

        let stack = NSStackView(views: [title, cards])
        stack.orientation = .vertical; stack.spacing = 26; stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false

        back.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(back); root.addSubview(stack)
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: root.topAnchor, constant: 40),
            back.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            cards.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.82),
        ])
        self.view = root
    }
}


// Cleanly relaunch the app: start a fresh copy after a short delay, then quit.
// This gives a proper foreground instance and avoids macOS's flaky auto-relaunch
// after a permission change.
//
// Чистый перезапуск: запускаем свежую копию через полсекунды и закрываемся.
// Так получаем нормальный экземпляр на переднем плане (как ручной перезапуск).
func relaunchApp() {
    let path = Bundle.main.bundlePath
    let task = Process()
    task.launchPath = "/bin/sh"
    task.arguments = ["-c", "sleep 0.5; open \"\(path)\""]   // wait, then reopen · подождать и открыть заново
    try? task.run()
    NSApp.terminate(nil)                                     // quit this instance · закрываем текущий
}


// App entry point · точка входа приложения
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!

    // When the app is reopened (e.g. clicking its Dock icon) — bring the window
    // to the front. Помогает вернуть окно, если оно "пропало" в фон.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    // Called once when the app has launched · вызывается один раз при запуске
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Create the window · создаём окно
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true          // transparent title bar (Apple look) · прозрачная шапка
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true         // drag window by its background · таскать за любое место
        w.center(); w.title = "MacMonitor"
        w.contentViewController = RolePickerViewController()   // show the role picker · экран выбора роли
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Debug: preset the role via an env var (e.g. MACMON_ROLE=sender). Not for normal use.
        // Отладка: можно сразу задать роль через переменную окружения. Обычному пользователю не нужно.
        if let role = ProcessInfo.processInfo.environment["MACMON_ROLE"] {
            if role == "sender" { RoleRouter.shared.startSender(mode: .virtual, window: w) }
            else if role == "receiver" { RoleRouter.shared.startReceiver(window: w) }
        }
    }

    // Closing the window quits the app · закрыли окно → закрываем приложение
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}


// Actual startup: create the app, set its delegate, run. · запуск приложения
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
