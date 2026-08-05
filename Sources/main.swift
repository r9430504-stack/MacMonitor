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

        // THIS IS THE CHOICE: "This MacBook" card → become the sender.
        // ВОТ ЭТО ВЫБОР: карточка «Это MacBook» → становимся отправителем.
        let senderCard = GlassCard(emoji: "💻", title: t("Это MacBook", "This MacBook"),
                                   subtitle: t("Отсюда транслируем экран", "Sends the screen from here")) {
            RoleRouter.shared.start(role: .sender, window: self.view.window)
        }
        // THIS IS THE CHOICE: "This iMac" card → become the receiver (the screen).
        // ВОТ ЭТО ВЫБОР: карточка «Это iMac» → становимся приёмником (экраном).
        let receiverCard = GlassCard(emoji: "🖥️", title: t("Это iMac", "This iMac"),
                                     subtitle: t("Здесь показываем картинку", "Shows the picture here")) {
            RoleRouter.shared.start(role: .receiver, window: self.view.window)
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


// Device role: either the sender (MacBook) or the receiver (iMac).
// Роль устройства: либо источник (MacBook), либо приёмник (iMac).
enum Role { case sender, receiver }

// Router — switches the window to the right screen after the role is picked.
// Роутер — переключает окно на нужный экран после выбора роли.
final class RoleRouter {
    static let shared = RoleRouter()                              // one shared instance · одна общая копия

    func start(role: Role, window: NSWindow?) {
        // sender → SenderViewController, receiver → ReceiverViewController.
        let vc: NSViewController = (role == .sender) ? SenderViewController() : ReceiverViewController()
        window?.title = (role == .sender) ? t("MacMonitor — источник (MacBook)", "MacMonitor — source (MacBook)")
                                          : t("MacMonitor — экран (iMac)", "MacMonitor — screen (iMac)")
        window?.setContentSize(NSSize(width: 960, height: 640))
        window?.contentViewController = vc                        // show the chosen screen · показываем экран
        window?.center()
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
            if role == "sender" { RoleRouter.shared.start(role: .sender, window: w) }
            else if role == "receiver" { RoleRouter.shared.start(role: .receiver, window: w) }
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
