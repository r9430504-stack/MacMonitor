import AppKit

// ============================================================================
//  Встроенная инструкция «Как пользоваться».
//  Открывается из окна выбора роли и показывает прокручиваемый текст-помощь.
// ============================================================================

final class InstructionsViewController: NSViewController {

    override func loadView() {
        let root = GlassBackground(frame: NSRect(x: 0, y: 0, width: 600, height: 500))

        // Кнопка «Назад» — возвращает на экран выбора роли.
        let back = ClosureButton { self.view.window?.contentViewController = RolePickerViewController() }
        back.title = "‹ Назад"
        back.isBordered = false
        back.contentTintColor = .controlAccentColor
        back.font = .systemFont(ofSize: 15, weight: .semibold)
        back.translatesAutoresizingMaskIntoConstraints = false

        // Стеклянная панель, внутри которой лежит прокручиваемый текст.
        let panel = glassPanel(cornerRadius: 20)

        // Прокрутка (на случай, если текст длиннее окна).
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        // Текстовое поле — только для чтения, сам текст берём из makeText().
        let tv = NSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 26, height: 22)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textStorage?.setAttributedString(Self.makeText())
        scroll.documentView = tv

        panel.addSubview(scroll)
        root.addSubview(back)
        root.addSubview(panel)
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: root.topAnchor, constant: 44),
            back.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),

            panel.topAnchor.constraint(equalTo: back.bottomAnchor, constant: 10),
            panel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            panel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            panel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),

            scroll.topAnchor.constraint(equalTo: panel.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
        ])
        self.view = root
    }

    // Собираем текст инструкции: заголовки, абзацы, отступы.
    // Ниже маленькие помощники style() и add() просто упрощают добавление строк.
    static func makeText() -> NSAttributedString {
        let s = NSMutableAttributedString()
        // style() — задаёт отступы между абзацами.
        func style(_ before: CGFloat, _ after: CGFloat) -> NSMutableParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.paragraphSpacingBefore = before; p.paragraphSpacing = after; p.lineSpacing = 3
            return p
        }
        func add(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight,
                 _ color: NSColor, before: CGFloat = 0, after: CGFloat = 6, mono: Bool = false) {
            let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                            : NSFont.systemFont(ofSize: size, weight: weight)
            s.append(NSAttributedString(string: text + "\n", attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: style(before, after)]))
        }

        add("Как пользоваться MacMonitor", 24, .bold, .labelColor, after: 4)
        add("Приложение показывает экран MacBook на iMac — iMac становится большим монитором. Картинка и звук идут по сетевому кабелю между Маками.",
            14, .regular, .secondaryLabelColor, after: 16)

        add("Как это устроено", 17, .semibold, .labelColor, before: 4)
        add("•  Это одно и то же приложение — оно стоит на обоих Маках.\n•  Маки соединены сетевым кабелем (Ethernet / Thunderbolt). Wi-Fi не используется.\n•  На MacBook выбираешь «Это MacBook» — он отдаёт картинку.\n•  На iMac выбираешь «Это iMac» — он показывает.\n•  Мышь и клавиатура остаются на MacBook. iMac — просто экран.",
            14, .regular, .labelColor, after: 18)

        add("Первый раз · на MacBook", 17, .semibold, .labelColor, before: 4)
        add("1.  Открой MacMonitor и нажми «Это MacBook».\n2.  Появится просьба разрешить «Запись экрана» — нажми кнопку и включи MacMonitor в списке. Это нужно один раз, чтобы приложение видело экран.\n3.  Закрой приложение (⌘Q) и открой снова, опять «Это MacBook».\nГотово — MacBook отдаёт картинку и звук.",
            14, .regular, .labelColor, after: 18)

        add("Первый раз · на iMac", 17, .semibold, .labelColor, before: 4)
        add("1.  Открой MacMonitor.\n2.  Если macOS скажет, что программа «непроверенная» — это нормально, мы сделали её сами. Нажми на файле правой кнопкой → «Открыть» → ещё раз «Открыть».\n     Не пускает? Открой Терминал, впиши команду ниже, перетащи в неё файл приложения и нажми Enter (пароль не нужен):",
            14, .regular, .labelColor, after: 6)
        add("xattr -cr ", 13, .regular, .labelColor, after: 6, mono: true)
        add("3.  Нажми «Это iMac».\niMac сам найдёт MacBook и покажет картинку на весь экран.",
            14, .regular, .labelColor, after: 18)

        add("Каждый день", 17, .semibold, .labelColor, before: 4)
        add("•  MacBook: открыл MacMonitor → «Это MacBook».\n•  iMac: открыл MacMonitor → «Это iMac».\n•  Картинка появится сама. Клик или Esc — выйти из полного экрана.",
            14, .regular, .labelColor, after: 18)

        add("Звук", 17, .semibold, .labelColor, before: 4)
        add("Идёт автоматически вместе с картинкой. Включи музыку или видео на MacBook — звук слышно из динамиков iMac.",
            14, .regular, .labelColor, after: 18)

        add("Если что-то не так", 17, .semibold, .labelColor, before: 4)
        add("•  iMac не находит MacBook — проверь, что сетевой кабель воткнут в оба Мака и на MacBook нажато «Это MacBook». Wi-Fi тут не помогает — нужен именно кабель.\n•  Чёрный экран — закрой оба приложения (⌘Q) и открой заново: сначала MacBook, потом iMac.\n•  Картинка тормозит — на MacBook в окне трансляции переключи качество на «Плавно».",
            14, .regular, .labelColor, after: 20)

        return s
    }
}
