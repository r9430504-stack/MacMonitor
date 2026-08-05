import AppKit

// ============================================================================
//  "Liquid Glass" look: a colored gradient background + frosted (translucent)
//  glass cards and panels. Built with NSVisualEffectView, so it also works on
//  the old Intel iMac (macOS 13).
//
//  Оформление «Liquid Glass»: цветной градиент-фон + матовые стеклянные карточки.
// ============================================================================


// Background: a soft colored gradient (so the glass has something to blur).
// Фон: мягкий цветной градиент (чтобы стеклу было что размывать).
final class GlassBackground: NSView {
    private let gradient = CAGradientLayer()          // layer with a smooth color blend · слой с переливом

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        gradient.startPoint = CGPoint(x: 0, y: 1)     // gradient direction: corner to corner · направление
        gradient.endPoint = CGPoint(x: 1, y: 0)
        layer?.addSublayer(gradient)
        applyColors()                                 // set colors for the current theme · цвета под тему
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() { super.layout(); gradient.frame = bounds }     // fill the whole view · растягиваем
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); applyColors() }  // theme changed → repaint · сменилась тема

    // Gradient colors — different for dark and light themes.
    // Цвета градиента — свои для тёмной и светлой темы.
    private func applyColors() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let cg: [CGColor]
        if dark {                                     // dark theme — deep blue-purple · тёмная тема
            cg = [NSColor(srgbRed: 0.10, green: 0.12, blue: 0.26, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.06, green: 0.16, blue: 0.22, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.16, green: 0.09, blue: 0.24, alpha: 1).cgColor]
        } else {                                      // light theme — soft blue-mint-lilac · светлая тема
            cg = [NSColor(srgbRed: 0.80, green: 0.90, blue: 1.00, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.86, green: 0.96, blue: 0.93, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.92, green: 0.87, blue: 1.00, alpha: 1).cgColor]
        }
        gradient.colors = cg
    }
}


// A frosted glass panel (just a container with blur and rounded corners).
// Матовая стеклянная панель (контейнер с размытием и скруглением).
func glassPanel(cornerRadius: CGFloat = 20) -> NSVisualEffectView {
    let v = NSVisualEffectView()
    v.material = .hudWindow                            // kind of "glass" (frosted) · тип «стекла»
    v.blendingMode = .withinWindow                    // blur what's behind it in the window · размывает то, что позади
    v.state = .active
    v.wantsLayer = true
    v.layer?.cornerRadius = cornerRadius              // rounded corners · скругление
    v.layer?.masksToBounds = true
    v.layer?.borderWidth = 1
    v.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor   // thin light edge · тонкий светлый кант
    v.translatesAutoresizingMaskIntoConstraints = false
    return v
}


// A clickable glass card (the "This MacBook" / "This iMac" buttons).
// Кликабельная стеклянная карточка (кнопки «Это MacBook» / «Это iMac»).
final class GlassCard: NSView {
    private let onClick: () -> Void                   // what to do on click · что делать по клику
    private let glass = glassPanel(cornerRadius: 22)  // the glass backing · стеклянная подложка

    init(emoji: String, title: String, subtitle: String, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false
        // Soft shadow — makes the card look raised (depth) · мягкая тень для глубины
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 20
        layer?.shadowOffset = CGSize(width: 0, height: -6)

        addSubview(glass)

        // Card content: emoji, title, small subtitle · содержимое: эмодзи, заголовок, подпись
        let e = NSTextField(labelWithString: emoji); e.font = .systemFont(ofSize: 46); e.alignment = .center
        let t = NSTextField(labelWithString: title); t.font = .systemFont(ofSize: 18, weight: .semibold); t.alignment = .center
        let s = NSTextField(labelWithString: subtitle); s.font = .systemFont(ofSize: 12.5)
        s.textColor = .secondaryLabelColor; s.alignment = .center; s.maximumNumberOfLines = 2

        let v = NSStackView(views: [e, t, s])
        v.orientation = .vertical; v.spacing = 7; v.alignment = .centerX
        v.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(v)

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: 175),
            v.centerXAnchor.constraint(equalTo: glass.centerXAnchor),
            v.centerYAnchor.constraint(equalTo: glass.centerYAnchor),
            v.leadingAnchor.constraint(greaterThanOrEqualTo: glass.leadingAnchor, constant: 10),
            v.trailingAnchor.constraint(lessThanOrEqualTo: glass.trailingAnchor, constant: -10),
        ])

        // Track the mouse hovering (to highlight the card) · отслеживаем наведение мыши
        addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 22, cornerHeight: 22, transform: nil)   // shadow shape · форма тени
    }

    // Catch clicks anywhere on the card (including the text inside).
    // Ловим клики по всей площади карточки (в т.ч. по тексту).
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }
    // Hover in — brighter edge; hover out — dimmer. · навели/убрали мышь — ярче/тусклее кант
    override func mouseEntered(with event: NSEvent) {
        glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.42).cgColor
    }
    override func mouseExited(with event: NSEvent) {
        glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
    }
    override func mouseDown(with event: NSEvent) { glass.alphaValue = 0.6 }              // pressed — "sink in" · нажали
    override func mouseUp(with event: NSEvent) { glass.alphaValue = 1.0; onClick() }     // released — restore & run action · отпустили
}
