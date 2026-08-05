import AppKit   // AppKit — набор инструментов Apple для окон, кнопок, текста и т.д.

// ============================================================================
//  MacMonitor — приложение, которое превращает iMac в монитор для MacBook.
//  Этот файл: запуск приложения + первый экран, где выбираешь роль устройства.
// ============================================================================


// --- Кнопка, которая при нажатии вызывает переданную функцию ---
// Обычно у кнопки надо отдельно задавать "что делать при клике". Здесь мы
// упрощаем: создаёшь кнопку и сразу передаёшь ей код (замыкание onClick).
final class ClosureButton: NSButton {
    private var onClick: () -> Void = {}          // сюда запомним, что делать по клику

    convenience init(onClick: @escaping () -> Void) {
        self.init(frame: .zero)
        self.onClick = onClick                     // запомнили функцию
        self.target = self
        self.action = #selector(clicked)           // при клике вызвать clicked()
    }
    @objc private func clicked() { onClick() }      // клик → запускаем сохранённую функцию
}


// --- Красивая подпись для карточки: эмодзи сверху, заголовок, мелкий текст ---
// Возвращает "оформленный текст" (три строки с разными шрифтами/цветами).
func cardTitle(emoji: String, title: String, subtitle: String) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.alignment = .center                          // выравниваем по центру
    p.lineSpacing = 4
    let s = NSMutableAttributedString()
    s.append(NSAttributedString(string: emoji + "\n",
        attributes: [.font: NSFont.systemFont(ofSize: 38), .paragraphStyle: p]))          // большой эмодзи
    s.append(NSAttributedString(string: title + "\n",
        attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .semibold),
                     .paragraphStyle: p, .foregroundColor: NSColor.labelColor]))          // жирный заголовок
    s.append(NSAttributedString(string: subtitle,
        attributes: [.font: NSFont.systemFont(ofSize: 12),
                     .paragraphStyle: p, .foregroundColor: NSColor.secondaryLabelColor])) // серый мелкий текст
    return s
}

// Собирает кнопку-карточку с эмодзи и подписью (сейчас основной вид — GlassCard,
// эта функция оставлена как запасной простой вариант).
func makeCard(emoji: String, title: String, subtitle: String, onClick: @escaping () -> Void) -> NSButton {
    let b = ClosureButton(onClick: onClick)
    b.bezelStyle = .regularSquare
    b.attributedTitle = cardTitle(emoji: emoji, title: title, subtitle: subtitle)
    (b.cell as? NSButtonCell)?.usesSingleLineMode = false      // разрешаем несколько строк
    (b.cell as? NSButtonCell)?.lineBreakMode = .byWordWrapping
    b.translatesAutoresizingMaskIntoConstraints = false
    b.heightAnchor.constraint(equalToConstant: 150).isActive = true
    return b
}


// --- Первый экран: "Кто это устройство — MacBook или iMac?" ---
final class RolePickerViewController: NSViewController {
    override func loadView() {
        // Фон со стеклянным градиентом (см. Glass.swift)
        let root = GlassBackground(frame: NSRect(x: 0, y: 0, width: 600, height: 460))

        // Крупный заголовок "MacMonitor"
        let title = NSTextField(labelWithString: "MacMonitor")
        title.font = .systemFont(ofSize: 34, weight: .bold); title.alignment = .center

        // Подзаголовок-вопрос
        let subtitle = NSTextField(labelWithString: "Кто это устройство?")
        subtitle.font = .systemFont(ofSize: 16); subtitle.textColor = .secondaryLabelColor; subtitle.alignment = .center

        // ВОТ ЭТО ВЫБОР: карточка "Это MacBook" — по клику становимся отправителем.
        let senderCard = GlassCard(emoji: "💻", title: "Это MacBook", subtitle: "Отсюда транслируем экран") {
            RoleRouter.shared.start(role: .sender, window: self.view.window)
        }
        // ВОТ ЭТО ВЫБОР: карточка "Это iMac" — по клику становимся приёмником (экраном).
        let receiverCard = GlassCard(emoji: "🖥️", title: "Это iMac", subtitle: "Здесь показываем картинку") {
            RoleRouter.shared.start(role: .receiver, window: self.view.window)
        }

        // Ставим две карточки в ряд
        let buttons = NSStackView(views: [senderCard, receiverCard])
        buttons.orientation = .horizontal; buttons.distribution = .fillEqually; buttons.spacing = 20

        // Ссылка "Как пользоваться" — открывает встроенную инструкцию
        let help = ClosureButton { self.view.window?.contentViewController = InstructionsViewController() }
        help.title = "❔  Как пользоваться"
        help.isBordered = false
        help.contentTintColor = .controlAccentColor
        help.font = .systemFont(ofSize: 14, weight: .medium)

        // Складываем всё в вертикальную колонку по центру
        let stack = NSStackView(views: [title, subtitle, buttons, help])
        stack.orientation = .vertical; stack.spacing = 18; stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(30, after: subtitle)
        stack.setCustomSpacing(26, after: buttons)

        root.addSubview(stack)
        NSLayoutConstraint.activate([                                   // располагаем по центру окна
            stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            buttons.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.82),
        ])
        self.view = root
    }
}


// --- Роль устройства: либо источник (MacBook), либо приёмник (iMac) ---
enum Role { case sender, receiver }

// "Роутер" — переключает окно на нужный экран после выбора роли.
final class RoleRouter {
    static let shared = RoleRouter()                              // одна общая копия на всё приложение

    func start(role: Role, window: NSWindow?) {
        // В зависимости от выбора создаём нужный экран:
        // sender → SenderViewController (Sender.swift), receiver → ReceiverViewController (Receiver.swift)
        let vc: NSViewController = (role == .sender) ? SenderViewController() : ReceiverViewController()
        window?.title = (role == .sender) ? "MacMonitor — источник (MacBook)" : "MacMonitor — экран (iMac)"
        window?.setContentSize(NSSize(width: 960, height: 640))
        window?.contentViewController = vc                        // показываем выбранный экран
        window?.center()
    }
}


// --- Точка входа: с этого начинается работа приложения ---
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!

    // Вызывается один раз, когда приложение запустилось
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Создаём окно
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true          // прозрачная шапка окна (стиль Apple)
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true         // окно можно таскать за любое место
        w.center(); w.title = "MacMonitor"
        w.contentViewController = RolePickerViewController()   // показываем экран выбора роли
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Для отладки: можно сразу задать роль через переменную окружения
        // (например: MACMON_ROLE=sender). Обычному пользователю не нужно.
        if let role = ProcessInfo.processInfo.environment["MACMON_ROLE"] {
            if role == "sender" { RoleRouter.shared.start(role: .sender, window: w) }
            else if role == "receiver" { RoleRouter.shared.start(role: .receiver, window: w) }
        }
    }

    // Закрыли окно → закрываем приложение
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}


// Собственно запуск: создаём приложение, назначаем ему делегата и стартуем.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
