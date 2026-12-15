import SwiftUI
import UIKit

/// Название дела: одна полоса текста во всю ширину строки.
///
/// Первая строка отступает вправо — под ней стоят номер, время и
/// колокольчик. Все остальные строки — перенесённые и после «Ввода» —
/// идут из-под времени, во всю ширину плашки (P1115, автор: «чтобы больше
/// места использовать; структурирование и так есть контуром и цветом»;
/// отменяет «под началом названия» P1111 и P1052).
///
/// Отступ первой строки задаётся числом и должен в точности равняться
/// ширине головы строки: номер, время и колокольчик стоят поверх него.
/// Поэтому ширина каждой из трёх частей задана намертво, а не меряется по
/// содержимому.
///
/// Поле одно и то же и на открытой странице, и на соседних: соседняя лишь
/// не правится. Два разных способа показать название разошлись бы в
/// переносах, и текст прыгал бы на повороте страницы (P114).
struct PlanTitle: UIViewRepresentable {

    @Binding var text: String

    /// Отступ первой строки — ширина головы строки.
    var indent: CGFloat
    /// Отступ остальных строк — из-под времени, правее номера (P1115).
    var wrap: CGFloat

    var faded = false
    /// Можно ли ставить курсор и править.
    var editable = false
    /// Правят именно эту строку: поле берёт ввод на себя.
    var typing = false

    /// Правка кончилась: клавиатура ушла.
    var onDone: () -> Void = {}

    /// Долгое нажатие на текст, пока его не правят, и ход пальца после
    /// него (P361, P362): дело поднимается в тот же миг, как нажатие стало
    /// долгим, и идёт за пальцем.
    var onLift: ((Lift) -> Void)?
    /// Касание по названию, которое здесь не правят (P1351, событие
    /// Календаря): строка сама скажет, что её правят в Календаре.
    var onTap: (() -> Void)?

    static var placeholder: String { T("Без названия", "Untitled") }
    /// На ступень крупнее прежних 15 и растёт с настройкой (P274).
    static var size: CGFloat { 16 * Prefs.textScale }
    /// Шаг строчек названия (P795): ровно клетка листа — строчка за строчкой
    /// сидят на её линиях. Крупный шрифт (настройка размера) в клетку не
    /// влезает — тогда шаг по шрифту, как прежде.
    static var pitch: CGFloat {
        let line = UIFont.systemFont(ofSize: size).lineHeight
        return line + 2 <= PageTexture.cell ? PageTexture.cell : line + 3
    }
    /// Зазор между строчками — до шага (P795). Отдельного зазора после
    /// первой строки больше нет (P186): шаг в клетку и так выше голов строки.
    static var spacing: CGFloat { pitch - UIFont.systemFont(ofSize: size).lineHeight }

    /// Насколько строчка письма выше линии клетки (P797): буквы стоят над
    /// линией и хвостами опираются на неё, как пишут от руки, а не лежат
    /// на ней (P795). С плашкой по линиям клетки (P1118) — выше: хвосты
    /// букв не свисают за нижний край плашки, строка — внутри клетки.
    /// 5, а не 7 (P1162): буквы садятся ближе к низу плашки, как на строке.
    static let above: CGFloat = 5

    /// Сколько от верха строки дела до верха букв — так строчка письма
    /// встаёт на `above` выше линии клетки.
    static var lead: CGFloat { max(0, PageTexture.cell - baseline - above) }

    /// Где проходит строчка письма, считая от верха поля. По ней голова
    /// строки садится на первую строку названия (P171).
    static var baseline: CGFloat { UIFont.systemFont(ofSize: size).ascender.rounded() }

    func makeUIView(context: Context) -> UITextView {
        // Старая раскладка текста, а не новая: только в ней можно дать
        // отдельный зазор после первой строки (P186).
        let view = TitleView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        // Строка вложений над клавиатурой (P546).
        view.inputAccessoryView = KeyboardBar.view
        view.layoutManager.delegate = context.coordinator
        view.backgroundColor = .clear
        // Ни отступов, ни полей: строчка письма должна считаться от самого
        // верха поля, иначе голова строки сядет мимо.
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.autocapitalizationType = .sentences
        view.spellCheckingType = .no
        // Без строки подсказок слов над клавишами: полоска вложений стоит
        // вплотную к клавиатуре и не съедает экран (P409).
        view.autocorrectionType = .no
        view.inlinePredictionType = .no
        // Вставлять в название картинки и вложения нельзя: в файле это
        // обычная строка (P161).
        view.allowsEditingTextAttributes = false
        // Снимок, который несут по плану, ложится под дело, а не буквами в
        // его название (P358): поле названия переносов не принимает.
        if let drop = view.textDropInteraction { view.removeInteraction(drop) }
        // Своё перетаскивание текста выключено (P1234, автор по 408 на iPad:
        // «тяну вбок — отмеченная область тянется вверх или вниз»): на iPad
        // оно включено само (на iPhone — нет) и перехватывает долгое нажатие
        // у переноса дела (P362), как прежде у записи (P374).
        view.textDragInteraction?.isEnabled = false
        view.accessibilityIdentifier = "planTitle"
        // Поле меряется по тексту и не прокручивает в себе ничего: строка
        // плана растёт вниз вместе с названием.
        view.isScrollEnabled = false
        // Обычный «Ввод» со стрелкой, а не синее «Готово» с галочкой:
        // клавиша уводит на строку ниже, как ей и положено (решение P180).
        view.returnKeyType = .default
        context.coordinator.view = view
        // Касание по точке в названии открывает карту на ней (P256).
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        let hold = UILongPressGestureRecognizer(target: context.coordinator,
                                                action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.35
        hold.delegate = context.coordinator
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.open = context.environment.openPoint
        (view as? TitleView)?.indent = indent
        (view as? TitleView)?.wrap = wrap
        view.isEditable = editable
        view.isSelectable = editable
        apply(to: view, context.coordinator)

        if typing, !view.isFirstResponder {
            view.becomeFirstResponder()
            // Курсор — туда, куда коснулись (P1325, автор: «не могу
            // поставить курсор в середину текста, он всегда становится
            // назад»); не касанием (из меню, новое дело) — в конец.
            let length = (view.text as NSString).length
            let at = min(context.coordinator.touched ?? length, length)
            context.coordinator.touched = nil
            view.selectedRange = NSRange(location: at, length: 0)
            Trace.note("дело: курсор \(at) из \(length)")
        }
        if !typing, view.isFirstResponder {
            view.resignFirstResponder()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView,
                      context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        let занято = uiView.sizeThatFits(CGSize(width: width,
                                                height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: занято.height.rounded(.up))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // MARK: - Вид

    /// Что показываем: своё название, а у пустого дела, пока его не правят, —
    /// бледное «Без названия».
    private var shown: String {
        editable ? text : (text.isEmpty ? Self.placeholder : text)
    }

    private var ink: UIColor {
        UIColor(faded || text.isEmpty ? Look.inkFaint : Look.ink)
    }

    private var style: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = wrap
        // Расстояние между строками задаёт попечитель раскладки — у первой
        // строки оно своё. Здесь ноль, чтобы оно не сложилось дважды.
        paragraph.lineSpacing = 0
        return [
            .font: UIFont.systemFont(ofSize: Self.size),
            .foregroundColor: ink,
            .paragraphStyle: paragraph,
        ]
    }

    /// Название с точками-кнопочками: координаты в строке дела стоят
    /// кнопочкой, как в дневнике, а в файле — той же ссылкой (P256).
    func styled() -> NSAttributedString {
        let out = NSMutableAttributedString(string: shown, attributes: style)
        for (range, point) in Geo.points(inText: shown).reversed() {
            let token = (shown as NSString).substring(with: range)
            out.replaceCharacters(in: range, with: Self.chip(point, token: token, style: style))
        }
        indentContinuation(out)
        return out
    }

    /// Строки после «Ввода» — из-под времени, как перенесённые (P1115;
    /// прежде под названием, P1052).
    func continuationStyle() -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.firstLineHeadIndent = wrap
        paragraph.headIndent = wrap
        paragraph.lineSpacing = 0
        return paragraph
    }

    func indentContinuation(_ text: NSMutableAttributedString) {
        let ns = text.string as NSString
        let first = ns.range(of: "\n")
        guard first.location != NSNotFound, NSMaxRange(first) < ns.length else { return }
        text.addAttribute(.paragraphStyle, value: continuationStyle(),
                          range: NSRange(location: NSMaxRange(first), length: ns.length - NSMaxRange(first)))
    }

    static func chip(_ point: GeoPoint, token: String,
                     style: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let piece = NSMutableAttributedString(attachment: PointChip(tile: point))
        let whole = NSRange(location: 0, length: piece.length)
        piece.addAttributes(style, range: whole)
        piece.addAttribute(DiaryEditor.lineKey, value: token, range: whole)
        return piece
    }

    /// Переписать содержимое, не сдвинув курсор.
    private func apply(to view: UITextView, _ coordinator: Coordinator) {
        // Оформление набора ставится всегда, даже когда текст не менялся:
        // у пустого поля только по нему и видно, где начинать строку.
        view.typingAttributes = style
        // Кнопочки каждый раз рисуются заново и на равенство не проверишь —
        // сверяется текст и то, от чего зависит вид.
        let look = "\(indent)|\(wrap)|\(faded)|\(text.isEmpty)|\(editable)"
        guard DiaryEditor.plain(view.attributedText) != shown || coordinator.look != look
        else { return }
        coordinator.look = look
        let fresh = styled()
        let было = view.selectedRange
        view.attributedText = fresh
        view.typingAttributes = style
        let длина = (view.text as NSString).length
        view.selectedRange = NSRange(location: min(было.location, длина), length: 0)
    }

    // MARK: - Поведение

    final class Coordinator: NSObject, UITextViewDelegate, NSLayoutManagerDelegate,
                             UIGestureRecognizerDelegate {
        var parent: PlanTitle
        weak var view: UITextView?
        var open: ((GeoPoint) -> Void)?
        /// С каким видом название нарисовано в последний раз.
        var look = ""

        /// Какая точка под пальцем, если под ним кнопочка.
        func point(at g: UIGestureRecognizer) -> GeoPoint? {
            guard let view = g.view as? UITextView, view.textStorage.length > 0 else { return nil }
            var p = g.location(in: view)
            p.x -= view.textContainerInset.left
            p.y -= view.textContainerInset.top
            let layout = view.layoutManager
            let glyph = layout.glyphIndex(for: p, in: view.textContainer)
            let box = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1),
                                          in: view.textContainer)
            guard box.insetBy(dx: -4, dy: -6).contains(p) else { return nil }
            let i = layout.characterIndexForGlyph(at: glyph)
            guard i < view.textStorage.length,
                  let token = view.textStorage.attribute(DiaryEditor.lineKey, at: i,
                                                         effectiveRange: nil) as? String
            else { return nil }
            return Geo.points(inText: token).first?.point
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Долгое нажатие — только пока текст не правят: при правке оно
            // принадлежит курсору и лупе.
            if g is UILongPressGestureRecognizer {
                return parent.onLift != nil && view?.isFirstResponder == false
            }
            return true
        }

        /// Где палец поднял дело — в координатах окна: поле едет вместе с
        /// делом, и мерка от него дёргала бы дело взад-вперёд (P195).
        private var start: CGPoint = .zero

        @objc func held(_ g: UILongPressGestureRecognizer) {
            let spot = g.location(in: g.view?.window)
            let way = CGSize(width: spot.x - start.x, height: spot.y - start.y)
            // След для робота на iPad (P1247): где палец и куда он ушёл.
            Trace.note(String(format: "дело: палец %.0f,%.0f ход %.0f,%.0f стадия %d",
                              spot.x, spot.y, way.width, way.height, g.state.rawValue))
            switch g.state {
            case .began:
                start = spot
                hold(g.view, true)
                parent.onLift?(.began)
            case .changed:
                parent.onLift?(.moved(way))
            case .ended:
                hold(g.view, false)
                parent.onLift?(.ended(way))
            default:
                hold(g.view, false)
                parent.onLift?(.cancelled)
            }
        }

        /// Прокрутки под поднятым делом — страница дня и листание дней.
        private var stilled: [(UIScrollView, Bool)] = []

        /// Пока дело поднято, страница под ним стоит (P1243, автор по 410
        /// на iPad: «тяну вбок — дело движется вверх-вниз, тяну вверх-вниз —
        /// вбок, а у края это считается закрытием страницы»): прокрутка
        /// страницы шла вместе с пальцем — она уводила дело и у края тянула
        /// лист в картотеку. Ход принадлежит одному делу, как у вложения в
        /// записи (P1017): прокрутки выключены, их начатый ход оборван.
        private func hold(_ view: UIView?, _ on: Bool) {
            if on {
                stilled = []
                var выше = view?.superview
                while let здесь = выше {
                    if let scroll = здесь as? UIScrollView {
                        stilled.append((scroll, scroll.isScrollEnabled))
                        scroll.isScrollEnabled = false
                        scroll.panGestureRecognizer.isEnabled = false
                        scroll.panGestureRecognizer.isEnabled = true
                    }
                    выше = здесь.superview
                }
            } else {
                for (scroll, was) in stilled { scroll.isScrollEnabled = was }
                stilled = []
            }
        }

        /// Поднятое дело ведёт палец один: страница под ним не
        /// прокручивается и не листается (P362).
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(g is UILongPressGestureRecognizer)
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            if let view = g.view as? UITextView {
                // Куда коснулись — сюда встанет курсор, когда поле станет
                // правимым (P1325). Само поле его не ставит: пока дело не
                // правят, поле не выделяется, и касание ловит строка плана.
                if !view.isFirstResponder,
                   let spot = view.closestPosition(to: g.location(in: view)) {
                    touched = view.offset(from: view.beginningOfDocument, to: spot)
                }
                Trace.note("дело: касание, правят \(view.isFirstResponder)")
            }
            if let point = point(at: g) { open?(point); return }
            if !parent.editable { parent.onTap?() }
        }

        /// Куда коснулись ещё не правимого названия — место курсора (P1325).
        var touched: Int?

        init(_ parent: PlanTitle) {
            self.parent = parent
            super.init()
            let вести = NotificationCenter.default
            вести.addObserver(self, selector: #selector(keyboardMoved(_:)),
                              name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
            вести.addObserver(self, selector: #selector(keyboardGone(_:)),
                              name: UIResponder.keyboardWillHideNotification, object: nil)
        }

        /// Верх клавиатуры вместе со строкой над ней — в окне.
        private var keyboardTop: CGFloat?

        @objc private func keyboardMoved(_ note: Notification) {
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                  let window = view?.window else { return }
            keyboardTop = window.convert(frame, from: nil).minY
        }

        @objc private func keyboardGone(_: Notification) { keyboardTop = nil }

        /// Строка, которую пишут в плашке, не уходит под клавиатуру (P669):
        /// плашка растёт вниз с каждой новой строкой, и страница подъезжает
        /// ровно настолько, насколько курсор зашёл под клавиатуру, — как у
        /// записи (P175) и ответов «Как прошло?» (P406).
        func showCaret() {
            guard let view, view.isFirstResponder, let window = view.window,
                  let top = keyboardTop, let end = view.selectedTextRange?.end else { return }
            let курсор = view.convert(view.caretRect(for: end), to: window)
            let ниже = курсор.maxY + 16 - top
            guard ниже > 0 else { return }
            var выше = view.superview
            while let здесь = выше, !(здесь is UIScrollView) { выше = здесь.superview }
            guard let страница = выше as? UIScrollView else { return }
            let предел = max(0, страница.contentSize.height + страница.adjustedContentInset.bottom
                             - страница.bounds.height)
            let куда = min(страница.contentOffset.y + ниже, предел)
            guard куда > страница.contentOffset.y else { return }
            страница.setContentOffset(CGPoint(x: страница.contentOffset.x, y: куда), animated: true)
        }

        /// Строчки идут шагом в клетку листа (P795, вместо отдельного зазора
        /// после первой строки P186).
        func layoutManager(_ layoutManager: NSLayoutManager,
                           lineSpacingAfterGlyphAt glyphIndex: Int,
                           withProposedLineFragmentRect rect: CGRect) -> CGFloat {
            PlanTitle.spacing
        }

        /// Буквы, набранные сразу за кнопочкой, — обычные буквы, а не
        /// продолжение точки.
        func textViewDidChangeSelection(_ view: UITextView) {
            if view.typingAttributes[DiaryEditor.lineKey] != nil
                || view.typingAttributes[.attachment] != nil {
                view.typingAttributes = parent.style
            }
        }

        func textViewDidChange(_ view: UITextView) {
            parent.text = DiaryEditor.plain(view.attributedText)
            // Продолжение после «Ввода» — из-под времени, и то, что сейчас
            // наберут на новой строке, тоже (P652).
            parent.indentContinuation(view.textStorage)
            let first = (view.text as NSString).range(of: "\n")
            var typing = view.typingAttributes
            if first.location != NSNotFound, view.selectedRange.location > first.location {
                typing[.paragraphStyle] = parent.continuationStyle()
            } else {
                typing[.paragraphStyle] = parent.style[.paragraphStyle]
            }
            view.typingAttributes = typing
            // Когда плашка уже выросла под новую строку.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.showCaret() }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            // Кто убрал клавиатуру — для робота (P1325, автор: «при повторном
            // нажатии на строку убирает клаву»).
            Trace.note("дело: правка кончилась; " + Thread.callStackSymbols.prefix(14)
                .map { $0.split(separator: " ").dropFirst(3).prefix(1).joined() }.joined(separator: " < "))
            parent.onDone()
        }

        // «Ввод» переводит строку внутри дела (P652; прежде уводил к делу
        // ниже — P172, P180, P193). Продолжение лежит в файле строками с
        // отступом под делом, дело остаётся одним делом. Своей обработки
        // ввода у поля больше нет.
    }
}

/// Поле названия, у которого курсор пустой строки стоит там, где начнётся
/// текст, а не под номером.
///
/// Пока в поле ни буквы, отступу первой строки не к чему приложиться, и
/// курсор вставал у самого левого края — под номером, временем и
/// колокольчиком. Человек заводил дело и не видел, где печатать
/// (решение P193).
final class TitleView: UITextView {
    var indent: CGFloat = 0
    var wrap: CGFloat = 0

    override func caretRect(for position: UITextPosition) -> CGRect {
        var r = super.caretRect(for: position)
        // Курсор — посередине своей клетки (P1159, автор: «курсор стоит
        // чуть выше строки»): iPhone ставит его от верха строчки, и в клетке
        // он прижимался к верхней линии, а снизу оставался просвет.
        let pitch = PlanTitle.pitch
        if pitch > r.height {
            let line = ((r.midY - textContainerInset.top) / pitch).rounded(.down)
            r.origin.y = textContainerInset.top + line * pitch + (pitch - r.height) / 2
        }
        if text.isEmpty, r.minX < indent { r.origin.x = indent; return r }
        // Пустая строка после «Ввода»: в ней ещё нет буквы с отступом
        // продолжения, и курсор вставал по первой строке — посередине
        // плашки, за временем и колокольчиком (P657). Ставим туда, где
        // начнётся текст.
        let ns = text as NSString
        let at = offset(from: beginningOfDocument, to: position)
        if at > 0, at <= ns.length, ns.character(at: at - 1) == 10,
           at == ns.length || ns.character(at: at) == 10 {
            r.origin.x = textContainerInset.left + textContainer.lineFragmentPadding + wrap
        }
        return r
    }
}

/// Что делать по касанию на точку в тексте: открыть карту на ней. Задано
/// только на открытой странице (P256).
private struct OpenPointKey: EnvironmentKey {
    static let defaultValue: ((GeoPoint) -> Void)? = nil
}

extension EnvironmentValues {
    var openPoint: ((GeoPoint) -> Void)? {
        get { self[OpenPointKey.self] }
        set { self[OpenPointKey.self] = newValue }
    }
}
