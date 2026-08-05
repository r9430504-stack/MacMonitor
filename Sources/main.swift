import AppKit

// ============================================================================
//  MacMonitor — нативное приложение: превращает iMac в монитор для MacBook.
//  Этап 1: каркас приложения + выбор роли.
// ============================================================================

// --- Кнопка, вызывающая замыкание при нажатии (надёжный target/action) ---
final class ClosureButton: NSButton {
    private var onClick: () -> Void = {}
    convenience init(onClick: @escaping () -> Void) {
        self.init(frame: .zero)
        self.onClick = onClick
        self.target = self
        self.action = #selector(clicked)
    }
    @objc private func clicked() { onClick() }
}

// --- Многострочная подпись карточки: эмодзи + заголовок + пояснение ---
func cardTitle(emoji: String, title: String, subtitle: String) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    p.lineSpacing = 4
    let s = NSMutableAttributedString()
    s.append(NSAttributedString(string: emoji + "\n",
        attributes: [.font: NSFont.systemFont(ofSize: 38), .paragraphStyle: p]))
    s.append(NSAttributedString(string: title + "\n",
        attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .semibold),
                     .paragraphStyle: p, .foregroundColor: NSColor.labelColor]))
    s.append(NSAttributedString(string: subtitle,
        attributes: [.font: NSFont.systemFont(ofSize: 12),
                     .paragraphStyle: p, .foregroundColor: NSColor.secondaryLabelColor]))
    return s
}

func makeCard(emoji: String, title: String, subtitle: String, onClick: @escaping () -> Void) -> NSButton {
    let b = ClosureButton(onClick: onClick)
    b.bezelStyle = .regularSquare
    b.attributedTitle = cardTitle(emoji: emoji, title: title, subtitle: subtitle)
    (b.cell as? NSButtonCell)?.usesSingleLineMode = false
    (b.cell as? NSButtonCell)?.lineBreakMode = .byWordWrapping
    b.translatesAutoresizingMaskIntoConstraints = false
    b.heightAnchor.constraint(equalToConstant: 150).isActive = true
    return b
}

// --- Экран выбора роли ---
final class RolePickerViewController: NSViewController {
    override func loadView() {
        let root = GlassBackground(frame: NSRect(x: 0, y: 0, width: 600, height: 460))

        let title = NSTextField(labelWithString: "MacMonitor")
        title.font = .systemFont(ofSize: 34, weight: .bold); title.alignment = .center

        let subtitle = NSTextField(labelWithString: "Кто это устройство?")
        subtitle.font = .systemFont(ofSize: 16); subtitle.textColor = .secondaryLabelColor; subtitle.alignment = .center

        let senderCard = GlassCard(emoji: "💻", title: "Это MacBook", subtitle: "Отсюда транслируем экран") {
            RoleRouter.shared.start(role: .sender, window: self.view.window)
        }
        let receiverCard = GlassCard(emoji: "🖥️", title: "Это iMac", subtitle: "Здесь показываем картинку") {
            RoleRouter.shared.start(role: .receiver, window: self.view.window)
        }

        let buttons = NSStackView(views: [senderCard, receiverCard])
        buttons.orientation = .horizontal; buttons.distribution = .fillEqually; buttons.spacing = 20

        let help = ClosureButton { self.view.window?.contentViewController = InstructionsViewController() }
        help.title = "❔  Как пользоваться"
        help.isBordered = false
        help.contentTintColor = .controlAccentColor
        help.font = .systemFont(ofSize: 14, weight: .medium)

        let stack = NSStackView(views: [title, subtitle, buttons, help])
        stack.orientation = .vertical; stack.spacing = 18; stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(30, after: subtitle)
        stack.setCustomSpacing(26, after: buttons)

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            buttons.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.82),
        ])
        self.view = root
    }
}

// --- Роль устройства и переключение экрана ---
enum Role { case sender, receiver }

final class RoleRouter {
    static let shared = RoleRouter()
    func start(role: Role, window: NSWindow?) {
        let vc: NSViewController = (role == .sender) ? SenderViewController() : ReceiverViewController()
        window?.title = (role == .sender) ? "MacMonitor — источник (MacBook)" : "MacMonitor — экран (iMac)"
        window?.setContentSize(NSSize(width: 960, height: 640))
        window?.contentViewController = vc
        window?.center()
    }
}

// --- Точка входа ---
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.center(); w.title = "MacMonitor"
        w.contentViewController = RolePickerViewController()
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // авто-режим для диагностики: MACMON_ROLE=sender|receiver
        if let role = ProcessInfo.processInfo.environment["MACMON_ROLE"] {
            if role == "sender" { RoleRouter.shared.start(role: .sender, window: w) }
            else if role == "receiver" { RoleRouter.shared.start(role: .receiver, window: w) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
