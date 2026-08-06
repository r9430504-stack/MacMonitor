import AppKit
import WebKit    // WebKit — чтобы показать анимированную HTML-инструкцию прямо в приложении

// ============================================================================
//  Built-in "How to use" guide — shows the animated instruction.html bundled
//  inside the app, so the app and its instruction are one whole.
//
//  Встроенная инструкция «Как пользоваться» — показывает анимированную
//  instruction.html прямо внутри приложения (приложение и инструкция — одно целое).
// ============================================================================

final class InstructionsViewController: NSViewController {

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 640))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // "Back" button — returns to the role picker · кнопка «Назад»
        let back = ClosureButton { self.view.window?.contentViewController = RolePickerViewController() }
        back.title = t("‹ Назад", "‹ Back")
        back.isBordered = false
        back.contentTintColor = .controlAccentColor
        back.font = .systemFont(ofSize: 15, weight: .semibold)
        back.translatesAutoresizingMaskIntoConstraints = false

        // The instruction itself — the same animated page as the web guide.
        // Сама инструкция — та же анимированная страница, что и веб-версия.
        let web = WKWebView()
        web.translatesAutoresizingMaskIntoConstraints = false
        if let url = Bundle.main.url(forResource: "instruction", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            web.loadHTMLString(html, baseURL: url.deletingLastPathComponent())   // load as UTF-8 → кириллица не ломается
        } else {
            web.loadHTMLString("<p style='font-family:-apple-system;padding:40px'>Инструкция не найдена.</p>", baseURL: nil)
        }

        root.addSubview(back)
        root.addSubview(web)
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: root.topAnchor, constant: 40),   // ниже кружков окна
            back.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            web.topAnchor.constraint(equalTo: back.bottomAnchor, constant: 6),
            web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        self.view = root
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.setContentSize(NSSize(width: 780, height: 660))   // побольше окно под инструкцию
        view.window?.center()
    }
}
