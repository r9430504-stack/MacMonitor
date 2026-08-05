import AppKit

// ============================================================================
//  Built-in "How to use" guide — opened from the role-picker screen; shows a
//  scrollable help text. (The text itself is in Russian, for the app's users.)
//
//  Встроенная инструкция «Как пользоваться» — открывается из окна выбора роли.
// ============================================================================

final class InstructionsViewController: NSViewController {

    override func loadView() {
        let root = GlassBackground(frame: NSRect(x: 0, y: 0, width: 600, height: 500))

        // "Back" button — returns to the role picker · кнопка «Назад» — на экран выбора роли
        let back = ClosureButton { self.view.window?.contentViewController = RolePickerViewController() }
        back.title = t("‹ Назад", "‹ Back")
        back.isBordered = false
        back.contentTintColor = .controlAccentColor
        back.font = .systemFont(ofSize: 15, weight: .semibold)
        back.translatesAutoresizingMaskIntoConstraints = false

        // Glass panel holding the scrollable text · стеклянная панель с прокручиваемым текстом
        let panel = glassPanel(cornerRadius: 20)

        // Scroll view (in case the text is longer than the window) · прокрутка
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        // Read-only text field; the text comes from makeText() · только для чтения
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

    // Build the guide text: headings, paragraphs, spacing. The small helpers
    // style() and add() below just make adding lines easier.
    // Собираем текст инструкции; помощники style() и add() упрощают добавление строк.
    static func makeText() -> NSAttributedString {
        let s = NSMutableAttributedString()
        // style() — spacing between paragraphs · отступы между абзацами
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

        add(t("Как пользоваться MacMonitor", "How to use MacMonitor"), 24, .bold, .labelColor, after: 4)
        add(t("Приложение показывает экран MacBook на iMac — iMac становится большим монитором. Картинка и звук идут по сетевому кабелю между Маками.",
              "The app shows the MacBook's screen on the iMac — the iMac becomes a big monitor. Picture and sound travel over a network cable between the Macs."),
            14, .regular, .secondaryLabelColor, after: 16)

        add(t("Как это устроено", "How it works"), 17, .semibold, .labelColor, before: 4)
        add(t("•  Это одно и то же приложение — оно стоит на обоих Маках.\n•  Маки соединены сетевым кабелем (Ethernet / Thunderbolt). Wi-Fi не используется.\n•  На MacBook выбираешь «Это MacBook» — он отдаёт картинку.\n•  На iMac выбираешь «Это iMac» — он показывает.\n•  Мышь и клавиатура остаются на MacBook. iMac — просто экран.",
              "•  It's one and the same app — installed on both Macs.\n•  The Macs are joined by a network cable (Ethernet / Thunderbolt). Wi-Fi is not used.\n•  On the MacBook you pick “This MacBook” — it sends the screen.\n•  On the iMac you pick “This iMac” — it shows it.\n•  Mouse and keyboard stay on the MacBook. The iMac is just a screen."),
            14, .regular, .labelColor, after: 18)

        add(t("Первый раз · на MacBook", "First time · on the MacBook"), 17, .semibold, .labelColor, before: 4)
        add(t("1.  Открой MacMonitor и нажми «Это MacBook».\n2.  Появится просьба разрешить «Запись экрана» — нажми кнопку и включи MacMonitor в списке. Это нужно один раз, чтобы приложение видело экран.\n3.  Закрой приложение (⌘Q) и открой снова, опять «Это MacBook».\nГотово — MacBook отдаёт картинку и звук.",
              "1.  Open MacMonitor and click “This MacBook”.\n2.  It will ask for “Screen Recording” — click the button and turn on MacMonitor in the list. Needed once, so the app can see the screen.\n3.  Quit the app (⌘Q) and open it again, “This MacBook” once more.\nDone — the MacBook sends picture and sound."),
            14, .regular, .labelColor, after: 18)

        add(t("Первый раз · на iMac", "First time · on the iMac"), 17, .semibold, .labelColor, before: 4)
        add(t("1.  Открой MacMonitor.\n2.  Если macOS скажет, что программа «непроверенная» — это нормально, мы сделали её сами. Нажми на файле правой кнопкой → «Открыть» → ещё раз «Открыть».\n     Не пускает? Открой Терминал, впиши команду ниже, перетащи в неё файл приложения и нажми Enter (пароль не нужен):",
              "1.  Open MacMonitor.\n2.  If macOS says the app is “unverified” — that's normal, we made it ourselves. Right-click the file → “Open” → “Open” again.\n     Still blocked? Open Terminal, type the command below, drag the app into it and press Enter (no password needed):"),
            14, .regular, .labelColor, after: 6)
        add("xattr -cr ", 13, .regular, .labelColor, after: 6, mono: true)
        add(t("3.  Нажми «Это iMac».\niMac сам найдёт MacBook и покажет картинку на весь экран.",
              "3.  Click “This iMac”.\nThe iMac finds the MacBook by itself and shows the picture full-screen."),
            14, .regular, .labelColor, after: 18)

        add(t("Каждый день", "Everyday"), 17, .semibold, .labelColor, before: 4)
        add(t("•  MacBook: открыл MacMonitor → «Это MacBook».\n•  iMac: открыл MacMonitor → «Это iMac».\n•  Картинка появится сама. Клик или Esc — выйти из полного экрана.",
              "•  MacBook: open MacMonitor → “This MacBook”.\n•  iMac: open MacMonitor → “This iMac”.\n•  The picture appears by itself. Click or Esc to leave full-screen."),
            14, .regular, .labelColor, after: 18)

        add(t("Звук", "Sound"), 17, .semibold, .labelColor, before: 4)
        add(t("Идёт автоматически вместе с картинкой. Включи музыку или видео на MacBook — звук слышно из динамиков iMac.",
              "Comes automatically with the picture. Play music or a video on the MacBook — you'll hear it from the iMac's speakers."),
            14, .regular, .labelColor, after: 18)

        add(t("Если что-то не так", "If something's wrong"), 17, .semibold, .labelColor, before: 4)
        add(t("•  iMac не находит MacBook — проверь, что сетевой кабель воткнут в оба Мака и на MacBook нажато «Это MacBook». Wi-Fi тут не помогает — нужен именно кабель.\n•  Чёрный экран — закрой оба приложения (⌘Q) и открой заново: сначала MacBook, потом iMac.\n•  Картинка тормозит — на MacBook в окне трансляции переключи качество на «Плавно».",
              "•  iMac can't find the MacBook — check the network cable is plugged into both Macs and “This MacBook” is selected. Wi-Fi won't help — a cable is required.\n•  Black screen — quit both apps (⌘Q) and reopen: MacBook first, then iMac.\n•  Picture lags — on the MacBook, switch the quality to “Smooth” in the streaming window."),
            14, .regular, .labelColor, after: 20)

        return s
    }
}
