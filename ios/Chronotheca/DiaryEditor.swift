import SwiftUI
import UIKit

/// Поле записи дневника.
///
/// Обычного текстового поля здесь мало по двум причинам, и обе — решения,
/// а не украшения. Отметка времени в начале строки должна быть бледнее и
/// мельче текста: она служебная, читать надо не её. И первая буква после
/// отметки должна вставать заглавной — человек начинает предложение, а не
/// продолжает строку.
///
/// Оба правила живут здесь, а не в разметке, потому что внутри одного поля
/// разным кускам текста нужен разный вид.
struct DiaryEditor: UIViewRepresentable {

    @Binding var text: String
    var size: CGFloat = 15.5
    /// Засечный — для дневника, обычный — для подробностей дела.
    var serif = true
    /// Отметки времени бледнее и мельче. В подробностях они ни к чему.
    var stamped = true
    /// Соседние страницы показывают то же поле, только без правки: иначе
    /// рядом стоят два разных способа набрать текст, и строки на повороте
    /// расходятся (P114).
    var editable = true

    /// Просьба взять ввод на себя. Её подаёт «Ввод» в заголовке дня:
    /// заголовок дописан, дальше человек пишет запись, и тянуться к ней
    /// пальцем он не должен (решение P40).
    var startEditing: Binding<Bool> = .constant(false)

    var onFocus: () -> Void = {}

    /// Поле меряется по тексту и растёт вместе с ним.
    ///
    /// Так стоит запись дневника: страница едет целиком, а поле внутри
    /// себя ничего не прокручивает. В подробностях дела наоборот — поле
    /// занимает отведённую коробку и прокручивает текст в себе.
    var grows = false

    /// Сколько поле просит себе, даже когда текста в нём нет. Нужно только
    /// там, где поле меряется по тексту.
    var minHeight: CGFloat = 0

    /// Пустое место под текстом внутри самого поля: касание туда ставит
    /// курсор в конец записи — открыл, коснулся, пишешь (P346).
    var room: CGFloat = 0

    /// Где лежит снимок, на который ссылается строка `![](…)`. Задано —
    /// значит поле рисует такие строки картинками (решение P204).
    var resolve: ((String) -> URL?)?

    /// Касание по снимку в тексте — открыть его (P216). Пусто — снимки не
    /// открываются: так на соседних страницах.
    var onOpenPhoto: ((String) -> Void)?
    /// Снимок из текста отпустили над полоской внизу — вернуть его туда
    /// (P272). Пусто — возвращать некуда.
    var onReturnPhoto: ((String) -> Void)?
    /// Касание по точке в тексте — открыть карту на ней (P213).
    var onOpenPoint: ((GeoPoint) -> Void)?
    /// Точку из текста отпустили над заголовком дня — она переходит туда
    /// (P358). Строка точки, как в файле.
    var onPointToTitle: ((String) -> Void)?

    /// Где на экране заголовок дня открытой страницы — туда можно бросить
    /// точку из текста (P358). Пусто — заголовка не видно.
    static var titleZone: CGRect = .null
    /// Снимок или точку в тексте можно взять долгим нажатием и перенести
    /// в другое место записи (P226) — без всякого режима (P362). Вид от
    /// этого не меняется: соседняя страница рисуется так же (P114).
    var moving = false
    /// Поле взяло ввод или отпустило его (P240).
    var onEditing: ((Bool) -> Void)?
    /// Отметка времени, ждущая первой буквы новой строки (P403): `nil` —
    /// не ждёт.
    var takeStamp: (() -> String?)? = nil
    /// Какое время встанет у строки, если пора (`nil` — не пора), без
    /// пометки «писали»: для надиктованной строки — её время рисуется сразу
    /// (P1073), а вписывается, когда диктовка кончилась (P869, P1042).
    var peekStamp: (() -> String?)? = nil
    /// Набрали текст в самом конце записи (P519): от этого отсчитывается час до
    /// новой отметки времени. Правка раньше по тексту — не в счёт.
    var onWrite: (() -> Void)? = nil
    /// Дело плана под пальцем (P409): снимок или точку из записи несут в
    /// план. `nil` — палец не над планом.
    var planTarget: ((CGPoint) -> UUID?)? = nil
    /// Над каким делом сейчас несут и снимок ли это: план подсвечивает
    /// дело и раздвигает строки.
    var onPlanHover: ((UUID?, Bool) -> Void)? = nil
    /// Отпустили над делом — встать под него. `true` — встало.
    var onToPlan: ((String, UUID) -> Bool)? = nil
    /// Событие Календаря под пальцем: вложение из записи встаёт под него (стадия 3).
    var planEventTarget: ((CGPoint) -> DayEvents.Mark?)? = nil
    var onToPlanEvent: ((String, DayEvents.Mark) -> Bool)? = nil
    /// Крестик у снимка → «удалить файл» (P409): в корзину на 30 дней.
    var onDeleteAttachment: ((String) -> Void)? = nil

    /// Отметка времени в начале строки: «08:15 » и дальше текст.
    /// В прошедший день за временем идёт дата, когда писали:
    /// «08:15 25.09.26 » (P227, P232).
    static let stamp = try! NSRegularExpression(
        pattern: #"^(\d{2}:\d{2}(?: [AP]M)?(?: \d{2}\.\d{2}\.\d{2})?)[  ]"#)

    /// Отметка и сразу за ней строчная буква — её поднимают в заглавную
    /// после диктовки (P815).
    static let lowAfterStamp = try! NSRegularExpression(
        pattern: #"^\d{2}:\d{2}(?: [AP]M)?(?: \d{2}\.\d{2}\.\d{2})?[  ]+(\p{Ll})"#)

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        // Метка для проверок движения (P552).
        view.accessibilityIdentifier = "diaryText"
        view.delegate = context.coordinator
        // Над клавиатурой — строка вложений, частью самой клавиатуры, как в
        // Diarium (P546); лента превью — конец страницы, клавиатура её
        // закрывает, пока страницу не подняли.
        view.inputAccessoryView = KeyboardBar.view
        // Своё перетаскивание поля выключено (P374): оно перехватывало
        // долгое нажатие на снимок или точку, поднимало свою копию и, не
        // найдя, куда её положить, возвращало назад. Переносит только своё
        // долгое нажатие — с раздвиганием текста.
        view.textDragInteraction?.isEnabled = false
        context.coordinator.view = view
        // Касание по снимку или точке в тексте открывает их, а не ставит
        // курсор рядом (P213, P216).
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        let carry = UILongPressGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.carried(_:)))
        carry.minimumPressDuration = Cross.hold
        carry.delegate = context.coordinator
        view.addGestureRecognizer(carry)
        // Подержали вложение и отпустили — оно не открывается (P561).
        // Касание по тексту не ждёт: там долгое нажатие сразу не берётся.
        tap.require(toFail: carry)
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 40, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.autocapitalizationType = .sentences
        view.spellCheckingType = .no
        // Без строки подсказок слов над клавишами: полоска вложений стоит
        // вплотную к клавиатуре и не съедает экран (P409).
        view.autocorrectionType = .no
        view.inlinePredictionType = .no
        // Вставлять в запись картинки и вложения нельзя: файл должен
        // читаться обычным текстовым редактором. Разрешённое оформление
        // порождает в тексте знак-заместитель, который виден как «OBJ»
        // в пунктирной рамке (решение P161).
        view.allowsEditingTextAttributes = false
        // Клавиатура уезжает движением пальца вниз по тексту.
        view.keyboardDismissMode = .interactive
        // Растущее поле не отбирает движение пальца у страницы: прокручивать
        // ему нечего, а пружинило бы оно вместо неё (решение P175).
        view.alwaysBounceVertical = !grows
        view.scrollsToTop = false
        view.isEditable = editable
        view.isSelectable = editable
        // Прокрутка включена всегда, даже там, где не правят. Без прокрутки
        // поле само подбирает себе высоту, и строки ложатся не так, как в
        // таком же поле рядом: на повороте страницы текст перескакивает из
        // одной строки в две. Одинаковое поле — одинаковые строки (P114).
        view.isScrollEnabled = true
        return view
    }

    /// Поле записи открытого дня — в него несут из полоски (P380).
    static weak var active: Coordinator?

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if editable && grows { DiaryEditor.active = context.coordinator }
        view.isEditable = editable
        view.isSelectable = editable
        context.coordinator.resolve = resolve

        // Поле сверяется с записью без знаков-заместителей. Пока идёт
        // диктовка, система держит в поле свой временный знак; переписать
        // из-за него поле — вырвать знак у неё из рук, и он остаётся в
        // тексте «OBJ» (решение P197).
        if context.coordinator.previewing {
            // Идёт перенос — в поле показано, как ляжет взятое; запись
            // поменяется, когда палец отпустят.
        } else if view.isFirstResponder, Coordinator.dictating(view) {
            // Идёт диктовка (P815): поле сейчас её. Переписать его целиком —
            // и она продолжит писать с прежнего места, слово ляжет вокруг
            // другого слова.
        } else if view.isFirstResponder, view.attributedText.length > 0,
                  let pushed = context.coordinator.pushed, pushed == text,
                  DiaryEditor.plain(view.attributedText) != text {
            // Запись та же, что поле само отдало последний раз, — значит,
            // впереди поле (P993): диктовка вписала слова, не сказав полю
            // (признак диктовки у нынешнего iPhone не срабатывает). Прежде
            // поле переписывалось этой старой записью — пропадали буквы и
            // обрывалась диктовка (замеры автора по 316: «поле 442 · запись
            // 434»). Теперь поле догоняет запись, а не наоборот.
            let now = DiaryEditor.plain(view.attributedText)
            StampTrace.note("запись догнала поле · поле \((now as NSString).length)"
                            + " · запись \((text as NSString).length)")
            let coordinator = context.coordinator
            coordinator.pushed = now
            let record = $text
            DispatchQueue.main.async {
                // Поле с тех пор отдало новее — не перебивать.
                guard coordinator.pushed == now else { return }
                record.wrappedValue = now
            }
        } else if DiaryEditor.plain(view.attributedText) != text || view.attributedText.length == 0 {
            if view.isFirstResponder {
                // Сколько знаков в поле и в записи (P991): видно, старее ли
                // запись набранного или просто другая.
                StampTrace.note("поле переписано из записи · поле \((view.text as NSString).length)"
                                + " · запись \((text as NSString).length)")
            }
            context.coordinator.pushed = text
            context.coordinator.freshRow = nil
            let selection = view.selectedRange
            view.attributedText = Self.styled(text, size: size, serif: serif, stamped: stamped,
                                              resolve: resolve)
            view.typingAttributes = Self.body(size, serif: serif)
            context.coordinator.remember(view)
            view.selectedRange = selection.location <= (view.text as NSString).length
                ? selection
                : NSRange(location: (view.text as NSString).length, length: 0)
            context.coordinator.loadPhotos()
            // Только что оформлено целиком — следующий оборот его не трогает.
            context.coordinator.styledKey = context.coordinator.key(view)
        } else {
            context.coordinator.restyle(view)
        }

        if startEditing.wrappedValue {
            // Сбрасываем просьбу сразу. Фокус берём не здесь же, а на
            // следующем обороте: `becomeFirstResponder` внутри этого же
            // прохода перерисовки зовёт `onFocus` (он ставит отметку
            // времени) прямо сейчас, но запись обновится только со
            // следующим проходом — а он поверх свежего текста восстановит
            // старое, ещё безвременное место курсора. Вне прохода перерисовки
            // отметка и перевод курсора в конец успевают попасть в один и
            // тот же, уже свежий проход (P302).
            //
            // И сбрасываем тоже не здесь (P389): запись в просьбу прямо во
            // время перерисовки система вправе молча не принять. Тогда
            // просьба оставалась висеть, и каждая следующая перерисовка —
            // хотя бы от касания по заголовку — снова забирала курсор в
            // запись, на прежнее место в конце строки. Лечилось только
            // перезапуском. Теперь сброс — на следующем обороте, вместе с
            // фокусом, и только один раз, сколько бы перерисовок ни прошло.
            let ask = startEditing
            DispatchQueue.main.async {
                guard ask.wrappedValue else { return }
                ask.wrappedValue = false
                view.becomeFirstResponder()
            }
        }
        // Вложение только что встало в запись — курсор не рядом с ним, а
        // на строке под ним (P1474).
        context.coordinator.leaveRowSoon()
    }

    /// Сколько места поле просит себе.
    ///
    /// Растущее поле просит ровно столько, сколько занял текст. Тогда
    /// страница дневника едет целиком: «Как прошло?» и заголовок уходят
    /// вверх вместе с записью, а не висят над ней, пока текст ползёт под
    /// ними (решение P175).
    ///
    /// Остальные поля меряются как обычно — по отведённой им коробке.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView,
                      context: Context) -> CGSize? {
        guard grows, let width = proposal.width, width > 0 else { return nil }
        let занято = uiView.sizeThatFits(CGSize(width: width,
                                                height: .greatestFiniteMagnitude))
        return CGSize(width: width,
                      height: max(minHeight, занято.height.rounded(.up) + room))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // MARK: - Вид

    static func body(_ size: CGFloat, serif: Bool) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = UIFontMetrics(forTextStyle: .body)
            .scaledValue(for: size * 0.24)
        // Размер подгоняется под системную настройку текста — ровно так же,
        // как это делает обычный текст на соседней странице. Без этого после
        // поворота страницы текст «мельчает»: рядом стояли два разных шрифта.
        let base = serif
            ? Prefs.serifUIFont(size)
            : UIFont.systemFont(ofSize: size)
        let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: base)
        return [
            .font: font,
            .foregroundColor: UIColor(Look.ink),
            .paragraphStyle: paragraph,
            paintKey: paint(font),
        ]
    }

    /// Чем окрашен кусок текста — своей меткой рядом со шрифтом (P868).
    /// Знак, которого нет в шрифте записи (смайлик, ♥, редкая буква),
    /// iPhone сам рисует другим шрифтом и переписывает шрифт у этого куска.
    /// Сличение по шрифту видело в такой строке «не тот шрифт» и после
    /// каждой буквы красило её заново — курсор терял место, и буква
    /// оказывалась справа от него. Метку iPhone не трогает.
    static let paintKey = NSAttributedString.Key("chronotheca.paint")

    static func paint(_ font: UIFont) -> String {
        "\(font.fontName)|\(font.pointSize)"
    }

    /// Вид отметки времени: моноширинный и бледный.
    static func stampLook(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
        let font = UIFont.monospacedSystemFont(ofSize: size * 0.84, weight: .regular)
        return [.font: font, .foregroundColor: UIColor(Look.inkFaint), paintKey: paint(font)]
    }

    /// Знак-заместитель вложения. Система ставит его туда, где в тексте
    /// было что-то не буквенное; в простом тексте он рисуется как «OBJ» в
    /// пунктирной рамке и попадает в файл записи, где ему совсем не место.
    ///
    /// Откуда он берётся, зависит от клавиатуры и способа ввода, поэтому
    /// перекрыт и источник (правка оформления запрещена), и следствие: знак
    /// убирается из текста, что бы его ни поставило (решение P161).
    static let placeholder: Character = "\u{FFFC}"

    static func clean(_ text: String) -> String {
        text.contains(placeholder) ? text.filter { $0 != placeholder } : text
    }

    static func styled(_ text: String, size: CGFloat, serif: Bool, stamped: Bool,
                       resolve: ((String) -> URL?)? = nil,
                       glowing: Bool = false) -> NSAttributedString {
        let out = NSMutableAttributedString(string: clean(text),
                                            attributes: body(size, serif: serif))
        defer { if let resolve { placePhotos(in: out, resolve: resolve, glowing: glowing) } }
        guard stamped else { return out }
        let ns = text as NSString
        var start = 0
        while start <= ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: start, length: 0))
            if let m = stamp.firstMatch(in: text, range: lineRange), m.numberOfRanges > 1 {
                out.addAttributes(stampLook(size), range: m.range(at: 1))
            }
            if let place = placeRange(in: ns, line: lineRange) {
                out.addAttributes(placeLook(size), range: place)
            }
            if lineRange.length == 0 { break }
            start = lineRange.location + lineRange.length
            if start >= ns.length { break }
        }
        return out
    }

    // MARK: - Место в тексте

    /// Строка `geo:широта,долгота` — место, вписанное долгим нажатием на
    /// геоточку. Служебная, как отметка времени: бледнее и моноширинная
    /// (P165, P207).
    static func placeRange(in ns: NSString, line: NSRange) -> NSRange? {
        let content = ns.substring(with: line).trimmingCharacters(in: .newlines)
        guard content.hasPrefix("geo:"), Geo.parse(content) != nil else { return nil }
        return NSRange(location: line.location, length: (content as NSString).length)
    }

    static func placeLook(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
        let font = UIFont.monospacedSystemFont(ofSize: size * 0.8, weight: .regular)
        return [.font: font, .foregroundColor: UIColor(Look.accent), paintKey: paint(font)]
    }

    // MARK: - Снимки в тексте

    /// Метка снимка в поле: на экране — картинка, в файле — строка-ссылка.
    static let photoKey = NSAttributedString.Key("chronotheca.photo")

    /// Размер снимка в тексте. Задан числом: картинка, пришедшая с диска
    /// позже текста, встаёт в уже отведённое место и ничего не сдвигает
    /// (P113).
    /// Снимок в тексте — в пять строк дневника высотой и столько же в
    /// ширину (P383; прежде — как превью в поиске, 86, P348). Тот же
    /// размер — у снимков под делами плана и в полоске внизу страницы.
    /// Ровно четыре в ширину экрана (P431) — и в тексте, и в ленте внизу
    /// (P557): отступ 16 по бокам и три промежутка. Прежде промежутков не
    /// было, а в тексте снимки в ряду разделяет пробел — четвёртый снимок
    /// не помещался и уходил на следующую строку (снимок автора).
    /// На iPad — на 15% крупнее, чем на iPhone (P1246, автор по 411: на
    /// iPad четверть ширины — 196–284 точки, снимок занимал пол-экрана):
    /// от iPhone шириной 393 точки — 84 × 1,15 = 96 точек, сколько бы ни
    /// было ширины; в ряд их помещается больше четырёх.
    static var photoSize: CGSize {
        let width = UIDevice.current.userInterfaceIdiom == .pad ? 393 : AppWindow.bounds.width
        var side = floor((width - 32 - 3 * photoGap) / 4)
        if UIDevice.current.userInterfaceIdiom == .pad { side = floor(side * 1.15) }
        return CGSize(width: side, height: side)
    }

    /// Промежуток между снимками в ряд (P557): с запасом на пробел между
    /// снимками в тексте при самом крупном шрифте записи. Тот же — в ленте.
    static let photoGap: CGFloat = 8

    /// Текст поля таким, каким он ляжет в файл: снимки — обратно строками
    /// `![](…)`, чужие знаки-заместители — вон (P161, P204).
    static func plain(_ s: NSAttributedString) -> String {
        let ns = s.string as NSString
        var out = ""
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { attributes, range, _ in
            if let link = attributes[photoKey] as? String {
                out += Array(repeating: Diary.line(link), count: range.length)
                    .joined(separator: "\n")
            } else if let line = attributes[lineKey] as? String {
                // Точкой становится только сама кнопочка. Буква, набранная
                // вплотную за ней, могла унаследовать метку, — она остаётся
                // буквой (P256).
                var chips = 0
                for ch in ns.substring(with: range) {
                    if ch == placeholder {
                        out += (chips > 0 ? "\n" : "") + line
                        chips += 1
                    } else {
                        out += String(ch)
                        chips = 0
                    }
                }
            } else {
                out += clean(ns.substring(with: range))
            }
        }
        return out
    }

    /// Где в поле то место записи, что стоит в файле на отступе `plain`.
    /// Снимок и точка в поле — один знак, а в файле — целая строка.
    static func viewOffset(plain target: Int, in s: NSAttributedString) -> Int {
        let ns = s.string as NSString
        var seen = 0
        var found = s.length
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { attributes, range, stop in
            var line: String?
            if let link = attributes[photoKey] as? String { line = Diary.line(link) }
            if let l = attributes[lineKey] as? String { line = l }
            if let line {
                let each = (line as NSString).length
                for k in 0..<range.length {
                    if seen >= target { found = range.location + k; stop.pointee = true; return }
                    seen += each + (k < range.length - 1 ? 1 : 0)
                }
            } else {
                let piece = (clean(ns.substring(with: range)) as NSString).length
                if seen + piece >= target {
                    let inside = piece == range.length ? target - seen : range.length
                    found = range.location + max(0, min(inside, range.length))
                    stop.pointee = true
                    return
                }
                seen += piece
            }
        }
        return found
    }

    /// Метка точки в поле: на экране — кнопочка, в файле — та же строка,
    /// что была (P213).
    static let lineKey = NSAttributedString.Key("chronotheca.line")

    /// Заменить строки-ссылки на картинки.
    static func placePhotos(in out: NSMutableAttributedString,
                            resolve: (String) -> URL?, glowing: Bool = false) {
        let ns = out.string as NSString
        // Последнее — точка своей строкой: она квадратом, как снимок (P559).
        var found: [(NSRange, String, GeoPoint?, Bool)] = []
        var start = 0
        while start < ns.length {
            let line = ns.lineRange(for: NSRange(location: start, length: 0))
            let content = ns.substring(with: line).trimmingCharacters(in: .newlines)
            let range = NSRange(location: line.location, length: (content as NSString).length)
            let row = Diary.objects(in: content)
            if let link = Diary.picture(in: content) {
                // Снимок, голос, видео, документ своей строкой — квадратной
                // плиткой, как снимок (P456; прежде голос и документ были
                // кнопочкой с именем, P377): переносятся, раздвигают строки,
                // возвращаются в полоску и удаляются крестиком так же.
                found.append((range, link, nil, false))
            } else if row.count > 1 {
                // Несколько вложений в одной строке — рядом, через пробел
                // (P348): снимки, голос, файлы и точки вперемешку (P560).
                // Каждое — своим квадратом, пробел остаётся.
                for piece in row {
                    let at = NSRange(location: line.location + piece.range.location,
                                     length: piece.range.length)
                    if let point = piece.point {
                        found.append((at, piece.link, point, true))
                    } else {
                        found.append((at, piece.link, nil, false))
                    }
                }
            } else if let point = Geo.point(in: content) {
                found.append((range, content, point, true))
            } else if content.contains("geo:") {
                // Точка посреди строки — тоже кнопочка (P256).
                for (r, point) in Geo.points(inText: content) {
                    found.append((NSRange(location: line.location + r.location, length: r.length),
                                  (content as NSString).substring(with: r), point, false))
                }
            }
            // Снимок посреди фразы — тоже картинка, а не буквы (P357): так
            // он мог лечь при переносе, и выглядеть набором цифр не должен.
            if Diary.picture(in: content) == nil, row.count < 2 {
                for piece in Diary.anywhere(in: content) where Diary.kind(of: piece.link) == .photo {
                    found.append((NSRange(location: line.location + piece.range.location,
                                          length: piece.range.length), piece.link, nil, false))
                }
            }
            guard line.length > 0 else { break }
            start = line.location + line.length
        }
        // С конца к началу: замена не сдвигает того, что ещё впереди.
        for (range, link, point, own) in found.sorted(by: { $0.0.location < $1.0.location }).reversed() {
            let attachment: NSTextAttachment
            let file = point == nil && Diary.picture(in: link).map { Diary.kind(of: $0) != .photo } == true
            if let point, own {
                attachment = PointChip(tile: point, glowing: glowing)
            } else if let point {
                // Все точки — квадратом, одинаково (P637): «кнопочки» с булавкой
                // больше нет ни в тексте, ни в ответах, ни в заголовке.
                attachment = PointChip(tile: point, glowing: glowing)
            } else if file, let inner = Diary.picture(in: link) {
                attachment = FileChip(link: inner)
            } else {
                attachment = PhotoAttachment(link: link, url: resolve(link))
            }
            let piece = NSMutableAttributedString(attachment: attachment)
            let whole = NSRange(location: 0, length: piece.length)
            piece.addAttributes(out.attributes(at: range.location, effectiveRange: nil),
                                range: whole)
            piece.addAttribute(point == nil && !file ? photoKey : lineKey, value: link, range: whole)
            out.replaceCharacters(in: range, with: piece)
        }
    }

    /// Ссылка на голос, видео или документ — `[Голос](…)`, не снимок.
    static let fileLink = try! NSRegularExpression(
        pattern: #"(?<!!)\[[^\]\n]*\]\((<[^>\n]+>|[^)\s]+)\)"#)

    /// Поставить вложение своей строкой за абзацем, где `drop` (в тексте
    /// записи); снимок к снимкам — рядом в ту же строку (P348, P380).
    /// Возвращает текст и где стоит вложение.
    static func putting(_ piece: String, at drop: Int, into text: String) -> (String, Int) {
        let ns = text as NSString
        guard ns.length > 0 else { return (piece, 0) }
        let spot = min(max(drop, 0), ns.length)
        let para = ns.paragraphRange(for: NSRange(location: min(spot, ns.length - 1), length: 0))
        var j = para.location + para.length
        if j > para.location, ns.character(at: j - 1) == 10 { j -= 1 }
        let above = ns.substring(with: NSRange(location: para.location, length: j - para.location))
            .trimmingCharacters(in: .whitespaces)
        if above.isEmpty {
            let out = ns.replacingCharacters(in: NSRange(location: para.location,
                                                         length: j - para.location), with: piece)
            return (out, para.location)
        }
        // Вложение к вложениям — рядом в ту же строку, какого бы вида они
        // ни были (P560).
        let isPhoto = { (s: String) in !Diary.objects(in: s).isEmpty }
        let lead = isPhoto(piece) && isPhoto(above) ? " " : "\n"
        let out = ns.replacingCharacters(in: NSRange(location: j, length: 0), with: lead + piece)
        return (out, j + (lead as NSString).length)
    }

    /// Есть ли в поле строка-ссылка, ещё не ставшая картинкой: её только
    /// что бросили в текст или вписали руками.
    static func hasLoosePicture(_ text: String) -> Bool {
        guard text.contains("![") || text.contains("geo:") || text.contains("](") else { return false }
        return text.components(separatedBy: "\n").contains {
            Diary.picture(in: $0) != nil
                || Diary.pictures(in: $0).contains { Diary.kind(of: $0.link) == .photo }
                || Diary.objects(in: $0).count > 1
                || Diary.anywhere(in: $0).contains { Diary.kind(of: $0.link) == .photo }
                || Geo.point(in: $0) != nil
                // Посреди строки — когда точка дописана: за ней пробел или
                // она в скобках с названием. Иначе кнопочкой стали бы
                // цифры, которые ещё набирают (P256).
                || $0.range(of: #"\]\(geo:[^)\s]+\)|geo:-?\d+(\.\d+)?,\s?-?\d+(\.\d+)?\s"#,
                            options: .regularExpression) != nil
        }
    }

    /// Прочитать с диска снимки, стоящие в поле пустыми клетками, — и
    /// поставить на их место. Общее для записи и строк «Как прошло?» (P407).
    static func loadPhotos(in view: UITextView) {
        let storage = view.textStorage
        storage.enumerateAttribute(.attachment,
                                   in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            guard let photo = value as? PhotoAttachment, !photo.loaded,
                  let url = photo.url else { return }
            photo.loaded = true
            Task.detached(priority: .userInitiated) {
                guard let got = Photo.load(url, side: Photo.thumbSide) else { return }
                let framed = PhotoAttachment.frame(got)
                await MainActor.run { [weak view] in
                    Photo.cache.setObject(framed, forKey: PhotoAttachment.key(url))
                    photo.image = framed
                    guard let view else { return }
                    let storage = view.textStorage
                    storage.enumerateAttribute(.attachment,
                                               in: NSRange(location: 0, length: storage.length)) { v, r, stop in
                        guard (v as? PhotoAttachment) === photo else { return }
                        // Та же вложенная картинка кладётся заново — и поле
                        // перерисовывает её клетку.
                        storage.beginEditing()
                        storage.addAttribute(.attachment, value: photo, range: r)
                        storage.endEditing()
                        stop.pointee = true
                        // Где снимок в окне — роботу на iPad (P1247), чтобы
                        // взять его пальцем.
                        if Vault.isUITest, view.window != nil,
                           let a = view.position(from: view.beginningOfDocument, offset: r.location),
                           let b = view.position(from: a, offset: 1),
                           let range = view.textRange(from: a, to: b) {
                            let box = view.convert(view.firstRect(for: range), to: nil)
                            if !box.isNull, !box.isInfinite {
                                Trace.note(String(format: "снимок в тексте: %.0f,%.0f окно %.0f,%.0f",
                                                  box.midX, box.midY,
                                                  view.window?.bounds.width ?? 0, view.window?.bounds.height ?? 0))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Поведение

    final class Coordinator: NSObject, UITextViewDelegate,
                             UIGestureRecognizerDelegate {
        fileprivate var parent: DiaryEditor

        /// Где лежат снимки — обновляется с каждым обновлением поля.
        var resolve: ((String) -> URL?)?
        /// До какого мига поле, взявшее ввод, не ставит отметку времени:
        /// в запись принесли снимок или переставили точку, а не пишут
        /// дальше (прежде это делал режим изменений, P362).
        private var quietUntil = Date.distantPast

        /// Поле, за которым присматривает этот попечитель.
        weak var view: UITextView?

        /// Верхняя кромка клавиатуры в окне. Пусто — клавиатуры нет.
        private var keyboardTop: CGFloat?

        init(_ parent: DiaryEditor) {
            self.parent = parent
            super.init()
            let вести = NotificationCenter.default
            вести.addObserver(self, selector: #selector(keyboardMoved(_:)),
                              name: UIResponder.keyboardWillChangeFrameNotification,
                              object: nil)
            вести.addObserver(self, selector: #selector(keyboardGone(_:)),
                              name: UIResponder.keyboardWillHideNotification,
                              object: nil)
            // Микрофон выключили — первая буква за отметкой (P815).
            вести.addObserver(self, selector: #selector(inputModeChanged(_:)),
                              name: UITextInputMode.currentInputModeDidChangeNotification,
                              object: nil)
        }

        @objc private func inputModeChanged(_: Notification) {
            StampTrace.note("ввод: " + (view?.textInputMode?.primaryLanguage ?? "—"))
            // Сразу и ещё раз, когда пройдёт «хвост» диктовки (P881).
            for delay in [0.0, Self.dictationTail + 0.1] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, let view = self.view else { return }
                    self.restyle(view)
                    self.stampDictated(view)
                }
            }
        }

        /// Диктовка начала новую строку в конце записи, когда пора ставить
        /// время (P869): где эта строка и какое время ей поставить. Время
        /// берётся в миг первых слов.
        private var dictatedLine: (at: Int, stamp: String)?
        /// Проверка после диктовки уже назначена (P956).
        private var checkPending = false

        /// Идёт диктовка — запомнить строку, куда она пишет, если это чистая
        /// строка в конце записи без отметки и время ставить пора.
        func noteDictation(_ view: UITextView, at location: Int, end: Int) {
            guard dictatedLine == nil else { return }
            guard parent.stamped, parent.editable else {
                StampTrace.note("диктовка: время в этой записи не ставится")
                return
            }
            let storage = view.textStorage
            let ns = storage.string as NSString
            guard location <= ns.length, end <= ns.length,
                  Self.atEnd(storage, from: end) else {
                StampTrace.note("диктовка: не в конце записи")
                return
            }
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            // Строка уже с отметкой — время на месте; но запомнить её (P956):
            // если отметку потом снимет сама диктовка, она встанет обратно.
            if let m = DiaryEditor.stamp.firstMatch(in: storage.string, range: line),
               m.numberOfRanges > 1, m.range(at: 1).location == line.location {
                dictatedLine = (line.location, ns.substring(with: m.range(at: 1)) + " ")
                StampTrace.note("диктовка: строка с отметкой")
                return
            }
            // До места диктовки в строке — только пробелы.
            let before = ns.substring(with: NSRange(location: line.location,
                                                    length: location - line.location))
            // Или строка была пустой несколько секунд назад (P1095, «Замеры»
            // автора по 365: первые слова диктовки пришли как с клавиатуры —
            // «+7 зн., диктовка нет», — а следующие считались серединой
            // строки, и время ставилось только в конце).
            let blank = before.allSatisfy({ $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
            let fresh = freshLine.map { $0.at == line.location && Date().timeIntervalSince($0.when) < 10 } ?? false
            guard blank || fresh else {
                StampTrace.note("диктовка: не с начала строки")
                return
            }
            if !blank { StampTrace.note("диктовка: строка начата недавно — время в её начало") }
            guard let stamp = parent.peekStamp?() else {
                StampTrace.note("диктовка: время не пора (писали меньше часа назад)")
                return
            }
            dictatedLine = (line.location, stamp)
            StampTrace.note("диктовка: строка запомнена")
            showGhost(view, stamp: stamp)
        }

        /// Время на надиктованной строке, пока идёт диктовка (P1073, автор:
        /// «во время диктовки не ставится время — только когда уводишь
        /// курсор»). Сам текст во время диктовки трогать нельзя — правка
        /// обрывает её (P815, P881), поэтому время сперва нарисовано: строка
        /// начинается с отступа ровно под него (вырез в поле набора, текст
        /// не меняется), а в отступе — то же время тем же шрифтом. Диктовка
        /// кончилась — вырез снят, время вписано в текст на то же место, и
        /// ничто не сдвигается.
        private var stampGhost: UILabel?

        private func showGhost(_ view: UITextView, stamp: String) {
            let label = stampGhost ?? UILabel()
            label.attributedText = NSAttributedString(string: stamp,
                                                      attributes: DiaryEditor.stampLook(parent.size))
            label.sizeToFit()
            if stampGhost == nil {
                label.alpha = 0
                view.addSubview(label)
                stampGhost = label
                UIView.animate(withDuration: Motion.change) { label.alpha = 1 }
            }
            placeGhost(view)
            StampTrace.note(String(format: "диктовка: время нарисовано у %.0f,%.0f, %.0f×%.0f (знак %ld из %ld)",
                                   label.frame.minX, label.frame.minY,
                                   label.bounds.width, label.bounds.height,
                                   dictatedLine?.at ?? -1, view.textStorage.length))
        }

        /// Сверка места времени уже назначена (P1093).
        private var replacePending = false

        /// Вырез и время — к началу строки диктовки.
        private func placeGhost(_ view: UITextView) {
            guard let label = stampGhost else { return }
            guard let d = dictatedLine, d.at <= view.textStorage.length,
                  let pos = view.position(from: view.beginningOfDocument, offset: d.at) else {
                return clearGhost(view)
            }
            // Раскладка строк — свежая (P1093, снимки автора по 364: время
            // нарисовано строкой ниже надиктованной, а в текст встало
            // верно). Поле раскладывает строки лениво: сразу после слов
            // диктовки место знака бывает прикидкой, и время уезжало.
            if let layout = view.textLayoutManager {
                layout.ensureLayout(for: layout.documentRange)
            }
            let caret = view.caretRect(for: pos)
            guard caret.height > 0, caret.minY.isFinite else {
                StampTrace.note("диктовка: нет места для времени (курсор без высоты)")
                return
            }
            let inset = view.textContainerInset
            let cut = CGRect(x: 0, y: caret.minY - inset.top,
                             width: ceil(label.bounds.width), height: max(caret.height - 2, 1))
            let now = view.textContainer.exclusionPaths.first?.bounds
            let y = caret.minY + (caret.height - label.bounds.height) * 0.7
            if abs(label.frame.minY - y) > 1, label.frame.minY != 0 {
                StampTrace.note(String(format: "диктовка: время перенесено к y %.0f (знак %ld из %ld)",
                                       y, d.at, view.textStorage.length))
            }
            let spot = CGPoint(x: inset.left, y: y)
            if label.frame.origin != spot {
                // Уже видно — переезжает плавно, а не скачком (P893).
                if label.frame.minY != 0 {
                    UIView.animate(withDuration: Motion.tap) { label.frame.origin = spot }
                } else {
                    label.frame.origin = spot
                }
            }
            if now != cut {
                view.textContainer.exclusionPaths = [UIBezierPath(rect: cut)]
                // Вырез сдвигает строки — сверить место ещё раз, когда
                // поле их переложит.
                guard !replacePending else { return }
                replacePending = true
                DispatchQueue.main.async { [weak self, weak view] in
                    guard let self else { return }
                    self.replacePending = false
                    if let view { self.placeGhost(view) }
                }
            }
        }

        /// Время вписано или диктовку бросили — нарисованное время и вырез
        /// уходят.
        private func clearGhost(_ view: UITextView) {
            guard stampGhost != nil || !view.textContainer.exclusionPaths.isEmpty else { return }
            stampGhost?.removeFromSuperview()
            stampGhost = nil
            view.textContainer.exclusionPaths = []
        }

        /// Проверить надиктованную строку, когда пройдёт «хвост» диктовки
        /// (P956): конец диктовки iPhone сообщает не всегда — микрофон
        /// выключили, а смены способа ввода не пришло, и время ставилось
        /// только по уходу из записи.
        private func checkDictationSoon() {
            guard !checkPending else { return }
            checkPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.dictationTail + 0.2) { [weak self] in
                guard let self else { return }
                self.checkPending = false
                guard let view = self.view else { return }
                if Self.dictating(view) { self.checkDictationSoon(); return }
                self.stampDictated(view)
                // Пока говорили, краску не трогали (P815) — докрасить сейчас,
                // а не с первой правкой (P1464). Текст тот же, что красили
                // прежде, — сверить всё равно: диктовка могла его переписать.
                self.styledKey = ""
                self.restyle(view)
            }
        }

        /// Диктовка отпустила поле (P869): строка, которую она начала в
        /// конце записи, — с отметкой времени в начале. Пока говорят, время
        /// только нарисовано (P1073); вписывается здесь.
        /// `true` — отметка поставлена (и поле уже обновлено).
        @discardableResult
        func stampDictated(_ view: UITextView) -> Bool {
            guard let d = dictatedLine, !Self.dictating(view) else { return false }
            dictatedLine = nil
            clearGhost(view)
            let storage = view.textStorage
            let ns = storage.string as NSString
            guard parent.stamped, parent.editable, d.at <= ns.length,
                  d.at == 0 || ns.character(at: d.at - 1) == 10,
                  Self.lineHasText(ns, from: d.at) else {
                StampTrace.note("после диктовки: строка сдвинулась или пуста")
                return false
            }
            let line = ns.lineRange(for: NSRange(location: d.at, length: 0))
            if DiaryEditor.stamp.firstMatch(in: storage.string, range: line) != nil {
                StampTrace.note("после диктовки: отметка на месте")
                return false
            }
            StampTrace.note("после диктовки: время поставлено")
            // Пробелы, которые диктовка оставила в начале строки, — вон.
            var lead = d.at
            while lead < ns.length, [32, 9, 0xA0].contains(ns.character(at: lead)) { lead += 1 }
            let cut = NSRange(location: d.at, length: lead - d.at)
            let sel = view.selectedRange
            let added = (d.stamp as NSString).length - cut.length
            placing = true
            storage.replaceCharacters(
                in: cut,
                with: NSAttributedString(string: d.stamp,
                                         attributes: DiaryEditor.body(parent.size, serif: parent.serif)))
            var moved = sel
            if moved.location >= NSMaxRange(cut) { moved.location += added }
            else if moved.location > d.at { moved.location = d.at + (d.stamp as NSString).length }
            view.selectedRange = NSRange(location: min(moved.location, storage.length),
                                         length: moved.length)
            placing = false
            parent.onWrite?()
            // Своя правка — не диктовка (P1091).
            asked = true
            textViewDidChange(view)
            return true
        }

        /// Идёт диктовка: в поле временный текст системы или включён
        /// микрофон. Пока так, поле не правит текст само — ни отметку, ни
        /// заглавную букву, ни краску (P815): правка посреди диктовки сбивала
        /// ей место, и слова ложились вокруг других слов.
        static func dictating(_ view: UITextView) -> Bool {
            let now = view.markedTextRange != nil || view.textInputMode?.primaryLanguage == "dictation"
            if now { dictationSeen = Date() }
            // Между кусками фразы временного текста у диктовки на миг нет —
            // а правка поля в этот миг выключала диктовку через несколько букв
            // (P881, автор по 269). Пока с последнего её следа не прошло двух
            // секунд, она всё ещё идёт.
            // Тихая диктовка (P1091) знака о себе не подаёт, кроме самих
            // слов: между фразами бывают паузы в несколько секунд, а правка
            // поля посреди диктовки её обрывает (P815). Время уже нарисовано
            // — вписать его в текст можно и позже.
            return now || Date().timeIntervalSince(dictationSeen) < dictationTail
                || Date().timeIntervalSince(spokenSeen) < spokenTail
        }

        /// Когда последний раз пришли слова тихой диктовки (P1091).
        static var spokenSeen = Date.distantPast
        /// Сколько после них поле ещё не правит текст.
        static let spokenTail: TimeInterval = 8

        /// Когда последний раз видели диктовку в поле.
        private static var dictationSeen = Date.distantPast
        /// Сколько после её последнего следа поле ещё не правит текст.
        static let dictationTail: TimeInterval = 2

        /// Строчная первая буква за отметкой времени в строке под курсором —
        /// заглавной (P815). Диктовка и набор росчерком вставляют слова
        /// сами, мимо правила для одной буквы; поэтому буква поднимается
        /// потом — когда курсор ушёл со строки (`start` — её начало) или из
        /// записи (P960). Длина та же — курсор и всё после буквы остаются
        /// на местах.
        func raiseFirst(_ view: UITextView, line start: Int? = nil) {
            guard parent.stamped, parent.editable, !placing, !Self.dictating(view),
                  view.markedTextRange == nil else { return }
            let storage = view.textStorage
            let ns = storage.string as NSString
            let at = min(start ?? view.selectedRange.location, ns.length)
            let line = ns.lineRange(for: NSRange(location: at, length: 0))
            guard let m = DiaryEditor.lowAfterStamp.firstMatch(in: storage.string, range: line),
                  m.numberOfRanges > 1 else { return }
            let r = m.range(at: 1)
            let low = ns.substring(with: r)
            let up = low.uppercased()
            guard up != low, (up as NSString).length == r.length else { return }
            let sel = view.selectedRange
            StampTrace.note("буква за отметкой поднята")
            placing = true
            storage.replaceCharacters(in: r, with: up)
            view.selectedRange = sel
            placing = false
            let pushedText = DiaryEditor.plain(view.attributedText)
            pushed = pushedText
            parent.text = pushedText
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            parent.onEditing?(true)
            if Date() > quietUntil { parent.onFocus() }
            // Клавиатура могла подняться раньше — например, человек писал
            // заголовок дня и перешёл в запись. Тогда вестей о ней больше
            // не будет, и место надо освободить самому.
            DispatchQueue.main.async { [weak self] in self?.makeRoom(scroll: true) }
            // Курсор по касанию система ставит чуть позже — тогда и решать,
            // нужна ли новая строка (P1465).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, let view = self.view else { return }
                self.leaveRow(view)
                guard !self.onLastWord(view) else { return }
                self.startRow(view)
            }
        }

        /// Куда и когда коснулись поля в последний раз.
        private var touched: (at: CGPoint, when: Date)?
        /// Перевод строки, поставленный под записью после паузы, — пока в
        /// новой строке ничего не написано (P1465).
        fileprivate(set) var freshRow: Int?

        /// Коснулись самих слов последней строки, а не места за ними или под
        /// ними: слово правят — курсор остаётся в нём.
        private func onLastWord(_ view: UITextView) -> Bool {
            guard let touched, Date().timeIntervalSince(touched.when) < 1.5 else { return false }
            let end = view.caretRect(for: view.endOfDocument)
            return touched.at.y < end.maxY && touched.at.x < end.maxX + 8
        }

        /// Нужен ли перевод строки, чтобы с курсора в конце записи начать
        /// новую: `nil` — курсор не в конце, пусть стоит, где поставили.
        static func rowBreak(_ text: NSString, caret: Int) -> Bool? {
            guard text.length > 0, caret <= text.length else { return nil }
            let rest = text.substring(from: caret)
            guard rest.allSatisfy({ $0.isWhitespace }) else { return nil }
            return text.character(at: text.length - 1) != 10
        }

        /// Пора ставить время, а курсор — в конце записи: он встаёт на новую
        /// строку под ней (P1465). Само время — с первой буквой (P1042).
        private func startRow(_ view: UITextView) {
            guard view.isFirstResponder, parent.stamped, parent.editable, !previewing, !placing,
                  Date() > quietUntil, !Self.dictating(view), view.selectedRange.length == 0,
                  parent.peekStamp?() != nil,
                  parent.text == DiaryEditor.plain(view.attributedText),
                  let needed = Self.rowBreak(view.textStorage.string as NSString,
                                             caret: view.selectedRange.location) else { return }
            let storage = view.textStorage
            if needed {
                placing = true
                freshRow = storage.length
                storage.append(NSAttributedString(
                    string: "\n", attributes: DiaryEditor.body(parent.size, serif: parent.serif)))
                placing = false
                push(view)
            }
            view.selectedRange = NSRange(location: storage.length, length: 0)
            // Второй раз — когда страница уже выросла на новую строку (P1467).
            for delay in [0, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.showCaret(animated: true)
                }
            }
        }

        /// Ушли, ничего не написав, — новой строки как не было (P1465).
        private func dropFreshRow(_ view: UITextView) {
            defer { freshRow = nil }
            let storage = view.textStorage
            // Запись уже другая (сменился день) — чужую не трогать.
            guard let at = freshRow, Self.stillFresh(storage, at: at),
                  parent.text == DiaryEditor.plain(view.attributedText) else { return }
            let caret = view.selectedRange
            placing = true
            storage.deleteCharacters(in: NSRange(location: at, length: 1))
            view.selectedRange = NSRange(location: min(caret.location > at ? caret.location - 1 : caret.location,
                                                       storage.length), length: 0)
            placing = false
            push(view)
        }

        /// Своя новая строка всё ещё пуста: последняя в записи или чистая
        /// строка сразу под вложением (P1474).
        static func stillFresh(_ storage: NSAttributedString, at: Int) -> Bool {
            let ns = storage.string as NSString
            guard at >= 0, at < ns.length, ns.character(at: at) == 10 else { return false }
            if at == ns.length - 1 { return true }
            guard at > 0, ns.character(at: at - 1) == 10 else { return false }
            return objectRow(storage, at: at - 1) != nil
        }

        // MARK: - Курсор не стоит рядом с вложением (P1474)

        /// Куда уйти курсору из строки вложения.
        enum Step: Equatable {
            /// Готовое место: пустая строка или конец соседней.
            case move(Int)
            /// Под вложением чистой строки нет — поставить её здесь.
            case open(Int)
        }

        /// Как курсор попал в строку вложения.
        enum Way { case tap, fromAbove, fromBelow, erased }

        /// Строка только из вложений, где стоит `at`, — без перевода строки.
        static func objectRow(_ storage: NSAttributedString, at: Int) -> NSRange? {
            let ns = storage.string as NSString
            guard at >= 0, at <= ns.length else { return nil }
            var row = ns.paragraphRange(for: NSRange(location: at, length: 0))
            if row.length > 0, ns.character(at: NSMaxRange(row) - 1) == 10 { row.length -= 1 }
            return photoRow(row, in: storage) ? row : nil
        }

        /// Вложение для поля — знак в строке, и место «за знаком» у него
        /// есть всегда. Писать там нельзя (P392), поэтому и курсору там не
        /// место: снизу — на строку под вложением, стёрли или идут вверх —
        /// в конец текста над ним. `nil` — курсор стоит, где можно писать.
        static func step(_ storage: NSAttributedString, caret: Int, way: Way) -> Step? {
            guard let row = objectRow(storage, at: caret) else { return nil }
            let ns = storage.string as NSString
            // Перед вложением, с которого запись начинается, писать можно:
            // иначе над ним ничего не вписать.
            if caret == 0, way != .fromAbove { return nil }
            let up = way == .erased || way == .fromBelow || (way == .tap && caret == row.location)
            if up {
                var start = row.location
                while start > 0 {
                    guard let above = objectRow(storage, at: start - 1) else { return .move(start - 1) }
                    start = above.location
                }
            }
            let end = NSMaxRange(row)
            guard end < ns.length else { return .open(end) }
            let next = end + 1
            guard next < ns.length else { return .move(next) }
            let below = ns.substring(with: ns.lineRange(for: NSRange(location: next, length: 0)))
            if below.allSatisfy({ $0.isWhitespace }) { return .move(next) }
            if way == .tap { return .open(next) }
            // Идут стрелкой мимо вложений — к тексту под ними.
            var at = next
            while let more = objectRow(storage, at: at) {
                at = NSMaxRange(more)
                guard at < ns.length else { return .open(at) }
                at += 1
            }
            return .move(at)
        }

        /// Где курсор стоял до строки вложения.
        private var caretWas = 0
        /// Последняя правка стёрла знак.
        private var erasing = false
        private var leaving = false

        /// Уйти из строки вложения — следующим оборотом: сейчас поле ещё
        /// занято своей правкой или перерисовкой.
        func leaveRowSoon() {
            guard !leaving, let view, view.isFirstResponder else { return }
            guard Self.objectRow(view.textStorage, at: view.selectedRange.location) != nil else {
                caretWas = view.selectedRange.location
                erasing = false
                return
            }
            leaving = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.leaving = false
                if let view = self.view { self.leaveRow(view) }
            }
        }

        private func leaveRow(_ view: UITextView) {
            guard view.isFirstResponder, parent.editable, !previewing, !placing,
                  !Self.dictating(view), view.markedTextRange == nil,
                  view.selectedRange.length == 0 else { return }
            let caret = view.selectedRange.location
            let tapped = touched.map { Date().timeIntervalSince($0.when) < 0.8 } ?? false
            let way: Way = erasing ? .erased : tapped ? .tap : caretWas > caret ? .fromBelow : .fromAbove
            guard let step = Self.step(view.textStorage, caret: caret, way: way) else { return }
            erasing = false
            switch step {
            case .move(let at):
                view.selectedRange = NSRange(location: at, length: 0)
            case .open:
                guard parent.text == DiaryEditor.plain(view.attributedText) else { return }
                // Прежняя такая строка осталась пустой — второй не копить.
                dropFreshRow(view)
                guard case .open(let at)? = Self.step(view.textStorage, caret: view.selectedRange.location,
                                                      way: way) else { return leaveRowSoon() }
                let last = at == view.textStorage.length
                placing = true
                view.textStorage.replaceCharacters(
                    in: NSRange(location: at, length: 0),
                    with: NSAttributedString(string: "\n",
                                             attributes: DiaryEditor.body(parent.size, serif: parent.serif)))
                freshRow = at
                view.selectedRange = NSRange(location: last ? at + 1 : at, length: 0)
                placing = false
                push(view)
            }
            caretWas = view.selectedRange.location
            setTyping(view)
            DispatchQueue.main.async { [weak self] in self?.showCaret(animated: true) }
        }

        /// Своя правка поля — в запись.
        private func push(_ view: UITextView) {
            remember(view)
            let now = DiaryEditor.plain(view.attributedText)
            pushed = now
            parent.text = now
        }

        func textViewDidEndEditing(_ view: UITextView) {
            parent.onEditing?(false)
            scrub()
            dropFreshRow(view)
            stampDictated(view)
            raiseFirst(view)
            makeRoom(scroll: false)
        }

        /// Вычистить из поля знаки-заместители, оставив курсор на месте.
        ///
        /// Зовётся, когда поле отпускает ввод: диктовка к этому времени
        /// кончилась, и поле снова принадлежит нам (решение P197).
        func scrub() {
            guard let view else { return }
            let storage = view.textStorage
            let ns = storage.string as NSString
            var курсор = view.selectedRange
            var i = ns.length - 1
            var changed = false
            storage.beginEditing()
            while i >= 0 {
                // Свои снимки не трогаем: это картинки на месте строк-ссылок.
                if ns.character(at: i) == 0xFFFC,
                   storage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) == nil,
                   storage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) == nil {
                    storage.deleteCharacters(in: NSRange(location: i, length: 1))
                    if i < курсор.location { курсор.location -= 1 }
                    changed = true
                }
                i -= 1
            }
            storage.endEditing()
            guard changed else { return }
            view.selectedRange = NSRange(
                location: min(курсор.location, storage.length), length: 0)
            let pushedText = DiaryEditor.plain(storage)
            pushed = pushedText
            parent.text = pushedText
            restyle(view)
        }

        // MARK: - Касание по снимку и точке

        /// Что оказалось под пальцем в начале касания, и когда.
        private var pressed: (photo: String?, point: GeoPoint?)?
        private var pressedAt = Date.distantPast

        /// Снимок или точка под пальцем.
        private func hit(_ at: CGPoint, in view: UITextView) -> (photo: String?, point: GeoPoint?)? {
            guard let position = view.closestPosition(to: at) else { return nil }
            let storage = view.textStorage
            let offset = view.offset(from: view.beginningOfDocument, to: position)
            for i in [offset, offset - 1] where i >= 0 && i < storage.length {
                guard storage.attribute(.attachment, at: i, effectiveRange: nil) != nil,
                      let start = view.position(from: view.beginningOfDocument, offset: i),
                      let end = view.position(from: start, offset: 1),
                      let range = view.textRange(from: start, to: end),
                      view.firstRect(for: range).insetBy(dx: -4, dy: -4).contains(at)
                else { continue }
                if let link = storage.attribute(DiaryEditor.photoKey, at: i,
                                                effectiveRange: nil) as? String {
                    guard parent.onOpenPhoto != nil else { return nil }
                    return (photo: link, point: nil)
                }
                if let line = storage.attribute(DiaryEditor.lineKey, at: i,
                                                effectiveRange: nil) as? String,
                   let point = Geo.point(in: line) {
                    guard parent.onOpenPoint != nil else { return nil }
                    return (photo: nil, point: point)
                }
                // Голос или файл в тексте — открыть, как из полоски (P377).
                if let line = storage.attribute(DiaryEditor.lineKey, at: i,
                                                effectiveRange: nil) as? String,
                   let link = Diary.picture(in: line) {
                    guard parent.onOpenPhoto != nil else { return nil }
                    return (photo: link, point: nil)
                }
            }
            return nil
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if let view { touched = (touch.location(in: view), Date()) }
            if g is UILongPressGestureRecognizer {
                guard parent.moving, let view else { return false }
                // Только кандидат (P597): касание ещё не долгое нажатие.
                // Прежде здесь сразу ставилось `taken` — и после любого
                // касания или прокрутки с пальцем на снимке в записи оно
                // оставалось. Тогда перенос из ленты считал, что идёт
                // перенос внутри записи, и не кончался: в записи оставалась
                // пунктирная рамка, вложение — в ленте (снимки автора 22.10).
                maybeTaken = attachment(at: touch.location(in: view), in: view)
                return maybeTaken != nil
            }
            guard let view, parent.onOpenPhoto != nil || parent.onOpenPoint != nil else {
                return false
            }
            pressed = hit(touch.location(in: view), in: view)
            pressedAt = Date()
            return pressed != nil
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(g is UILongPressGestureRecognizer)
        }

        // MARK: - Перенос снимка и точки по тексту (P226)

        /// Место в тексте поля, где лежит взятое, — только пока идёт
        /// перенос внутри записи.
        private var taken: Int?
        /// Вложение под пальцем, пока нажатие ещё не стало долгим (P597).
        private var maybeTaken: Int?
        /// Взятое — строкой, как в файле: его несут и в ответ «Как прошло?»
        /// (P407).
        private var takenPiece: String?

        /// Дело плана под пальцем, если взятое может туда встать: снимок
        /// или точка (P409).
        private func planTask(_ g: UIGestureRecognizer) -> UUID? {
            guard let piece = takenPiece, !Diary.objects(in: piece).isEmpty
            else { return nil }
            return parent.planTarget?(g.location(in: g.view?.window))
        }

        /// Событие Календаря под пальцем — то же для вложения (стадия 3).
        private func planEvent(_ g: UIGestureRecognizer) -> DayEvents.Mark? {
            guard let piece = takenPiece, !Diary.objects(in: piece).isEmpty else { return nil }
            return parent.planEventTarget?(g.location(in: g.view?.window))
        }

        static func isPhotoLine(_ piece: String) -> Bool {
            Diary.picture(in: piece).map { Diary.kind(of: $0) == .photo } ?? false
        }
        /// Картинка взятого, которая идёт за пальцем.
        private var ghost: UIView?

        /// Где центр несомого от пальца (P1314, как принято у Apple: вещь
        /// остаётся под пальцем в той же точке, за какую её взяли; отменяет
        /// подъём над пальцем P349, P593, P1009). Не меняется весь перенос.
        private var grab = CGPoint.zero

        /// Снимок или точка под пальцем — их место в тексте поля.
        private func attachment(at at: CGPoint, in view: UITextView) -> Int? {
            guard let position = view.closestPosition(to: at) else { return nil }
            let storage = view.textStorage
            let offset = view.offset(from: view.beginningOfDocument, to: position)
            for i in [offset, offset - 1] where i >= 0 && i < storage.length {
                guard storage.attribute(.attachment, at: i, effectiveRange: nil) != nil,
                      storage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) != nil
                        || storage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) != nil,
                      let start = view.position(from: view.beginningOfDocument, offset: i),
                      let end = view.position(from: start, offset: 1),
                      let range = view.textRange(from: start, to: end),
                      view.firstRect(for: range).insetBy(dx: -4, dy: -4).contains(at)
                else { continue }
                return i
            }
            return nil
        }

        /// Синяя черта там, куда ляжет взятое (P1314, вместо пунктирной
        /// рамки P593 и расступания текста на ходу P374, P1014): текст под
        /// пальцем стоит на месте, место показывает черта — между абзацами
        /// лёжа, в ряду вложений стоя. Лежит в самом поле и едет с ним.
        private var mark: UIView?
        /// Дымка над взятым на его прежнем месте (P1314): видно, откуда
        /// взяли, и не кажется, что вложений два.
        private var veil: UIView?

        /// Взята точка, а не снимок.
        private func takenIsPoint(_ view: UITextView) -> Bool {
            guard let i = taken else { return false }
            return takenIsPoint(at: i, in: view)
        }

        private func takenIsPoint(at i: Int, in view: UITextView) -> Bool {
            guard i < view.textStorage.length else { return false }
            guard let line = view.textStorage.attribute(DiaryEditor.lineKey, at: i,
                                                        effectiveRange: nil) as? String
            else { return false }
            return Geo.point(in: line) != nil
                && view.textStorage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) == nil
        }

        /// Любое вложение записи — снимок, голос, файл или точка.
        private func takenIsAttachment(at i: Int, in view: UITextView) -> Bool {
            i < view.textStorage.length
                && view.textStorage.attribute(.attachment, at: i, effectiveRange: nil) != nil
                && (view.textStorage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) != nil
                    || view.textStorage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) != nil)
        }

        // MARK: - Крестик у точки (P362) и у снимка (P392)

        /// Показать предмет крупнее, с крестиком «удалить» на углу — тем же,
        /// что у вложений везде (`Cross`, P713).
        private func arm(_ i: Int, in view: UITextView) {
            let photo = view.textStorage.attribute(DiaryEditor.photoKey, at: i,
                                                   effectiveRange: nil) as? String
            guard let window = view.window,
                  let line = photo ?? view.textStorage.attribute(DiaryEditor.lineKey, at: i,
                                                                 effectiveRange: nil) as? String,
                  let picture = (view.textStorage.attribute(.attachment, at: i, effectiveRange: nil)
                                 as? NSTextAttachment)?.image,
                  let start = view.position(from: view.beginningOfDocument, offset: i),
                  let end = view.position(from: start, offset: 1),
                  let range = view.textRange(from: start, to: end)
            else { return }
            let rect = view.convert(view.firstRect(for: range), to: window)
            let place = CGRect(x: rect.midX - picture.size.width / 2, y: rect.midY - picture.size.height / 2,
                               width: picture.size.width, height: picture.size.height)
            // Квадрат — снимок, файл и точка своей строкой или в ряду (P560);
            // кнопочка — точка посреди фразы.
            let square = picture.size.height >= 40
            // Подпись крестика — по виду вложения.
            let point = Geo.point(in: line) != nil
            let label = photo != nil ? T("Убрать снимок из текста", "Remove photo from text")
                : point ? T("Удалить точку", "Delete place") : T("Удалить файл", "Delete file")
            Cross.show(at: place, picture: picture, chip: !square, label: label,
                       onCross: { [weak self, weak view] in
                guard let self, let view else { return }
                // Удаляется то самое, если оно ещё на своём месте.
                guard i < view.textStorage.length,
                      (view.textStorage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) as? String
                        ?? view.textStorage.attribute(DiaryEditor.lineKey, at: i,
                                                      effectiveRange: nil) as? String) == line
                else { return }
                // Снимок: спросить — в полоску внизу или удалить файл
                // (P409; прежде крестик молча уводил в полоску, P392).
                if let link = photo {
                    self.askAbout(link, in: view)
                } else if point {
                    // Точка — тоже после вопроса, тем же окошком (P563).
                    self.askPoint(at: i, line: line, in: view)
                } else {
                    // Голос и файл — тот же вопрос, что у снимка: в корзину.
                    self.askAbout(line, in: view)
                }
            })
        }

        /// Что сделать со снимком из текста: убрать в полоску внизу или
        /// удалить файл — в корзину на 30 дней (P371, P409).
        /// Удалить точку из записи — после вопроса, как и файл (P563): всё
        /// удаляется по одному лекалу.
        private func askPoint(at i: Int, line: String, in view: UITextView) {
            let sheet = UIAlertController(title: T("Удалить точку?", "Delete the place?"),
                                          message: nil, preferredStyle: .alert)
            sheet.addAction(UIAlertAction(title: T("Удалить точку", "Delete place"),
                                          style: .destructive) { [weak self, weak view] _ in
                guard let self, let view, i < view.textStorage.length,
                      view.textStorage.attribute(DiaryEditor.lineKey, at: i,
                                                 effectiveRange: nil) as? String == line
                else { return }
                self.remove(at: i, in: view)
            })
            sheet.addAction(UIAlertAction(title: T("Отмена", "Cancel"), style: .cancel))
            var top = view.window?.rootViewController
            while let next = top?.presentedViewController { top = next }
            top?.present(sheet, animated: true)
        }

        private func askAbout(_ link: String, in view: UITextView) {
            // Окошко посередине экрана, над клавиатурой (P556): лист,
            // привязанный ко всему полю записи, вставал под клавиатуру.
            // Тот же вопрос и те же слова, что у превью в ленте.
            let sheet = UIAlertController(title: T("Что сделать с файлом?", "What should happen to the file?"),
                                          message: nil, preferredStyle: .alert)
            if let delete = parent.onDeleteAttachment {
                sheet.addAction(UIAlertAction(title: T("Удалить файл — в корзину на 30 дней",
                                                       "Delete the file — trash for 30 days"),
                                              style: .destructive) { _ in delete(link) })
            }
            sheet.addAction(UIAlertAction(title: T("Отмена", "Cancel"), style: .cancel))
            var top = view.window?.rootViewController
            while let next = top?.presentedViewController { top = next }
            top?.present(sheet, animated: true)
        }

        private func disarm() {
            Cross.hide()
        }

        /// Точка над заголовком дня — отпустить здесь значит перенести её в
        /// заголовок (P358).
        private func overTitle(_ g: UIGestureRecognizer, in view: UITextView) -> Bool {
            guard takenIsPoint(view), let window = view.window,
                  !DiaryEditor.titleZone.isNull else { return false }
            let spot = g.location(in: window)
            return DiaryEditor.titleZone.insetBy(dx: -8, dy: -10).contains(spot)
        }

        /// Палец со взятым снимком ниже страницы — над полоской превью:
        /// отпустить здесь значит вернуть снимок вниз (P272, P349).
        private func overStrip(_ g: UIGestureRecognizer, in view: UITextView) -> Bool {
            // Пока несут, в поле показан текст с вложением на новом месте, и
            // прежнее место взятого может оказаться за концом текста — тогда
            // чтение по нему роняло приложение (сбой 27.10, P646). Снимок ли
            // это — по строке взятого, а не по полю.
            guard let window = view.window, page(over: view) != nil,
                  let piece = takenPiece, Self.isPhotoLine(piece)
            else { return false }
            // Считается сам палец, а не поднятая над ним картинка: её край
            // уже над полоской, когда палец ещё на странице.
            let y = g.location(in: window).y
            // Лента и строка вложений — конец самой записи (P546), а не низ
            // экрана: над ними — значит вниз, в ленту (P547). Прежде
            // считался только низ страницы — снимок из текста не возвращался.
            if let strip = StripZones.strip, y >= strip.minY - 8, y <= strip.maxY + 60 { return true }
            if let pill = KeyboardBar.pillTarget, y >= pill - KeyboardBar.attachHeight { return true }
            // Низ экрана — уже не «назад в ленту» (P1240, автор по видео 410
            // на iPad: «фотографии по-прежнему дёргаются»): у низа страница
            // подъезжает за пальцем (P1225) — и чем ближе к краю, тем
            // быстрее, — а последние 24 точки считались возвратом в ленту:
            // место под снимком пропадало и появлялось снова, текст прыгал,
            // а отпущенный у края снимок уходил назад. Назад — только над
            // самой лентой или строкой вложений.
            return false
        }

        /// Где палец взял снимок или точку — в окне.
        private var takenAt: CGPoint = .zero
        /// Когда отпустили долгое нажатие — касание в тот же миг не считается.
        private var heldEnded = Date.distantPast
        /// Идёт перенос: в поле уже показано, как ляжет взятое (P374).
        fileprivate(set) var previewing = false {
            // Пока шёл перенос, поле красилось по-своему — после него
            // оформление кладётся заново (P664).
            didSet { styledKey = "" }
        }
        /// С каким текстом поле оформлено в последний раз (P664): пока он
        /// тот же, оформление не перекладывается — лишняя перекладка
        /// перерисовывает картинки.
        var styledKey = ""
        /// Что поле последний раз отдало в запись или взяло из неё (P993):
        /// запись, равная этому, не новее поля.
        var pushed: String?
        /// Поле до переноса — чтобы вернуть его, если перенос отменили.
        private var before: NSAttributedString?
        /// Запись, как она станет после переноса.
        private var result: String?
        /// Где начинались абзацы поля до переноса — верх каждого (P584).
        /// Место под пальцем считается по ним, а не по полю, уже
        /// раздвинутому показом: высокий снимок раздвигал строки, под
        /// пальцем оказывалась другая строка, место прыгало — и снимок
        /// вставал не туда, выдавливая текст и точки.
        private var paraTops: [Para] = []
        /// Абзац поля до переноса: начало, верх и низ, места вложений ряда.
        private typealias Para = (start: Int, top: CGFloat, bottom: CGFloat, cells: [(index: Int, rect: CGRect)])
        /// Что несут из полоски — строка вложения (P584).
        private var carriedPiece: String?

        private func measureParagraphs(_ view: UITextView) {
            let storage = view.textStorage
            let ns = storage.string as NSString
            func rect(_ k: Int, _ length: Int) -> CGRect? {
                guard let s = view.position(from: view.beginningOfDocument, offset: k),
                      let e = view.position(from: s, offset: length),
                      let range = view.textRange(from: s, to: e) else { return nil }
                return view.firstRect(for: range)
            }
            var out: [Para] = []
            var k = 0
            while k < ns.length {
                let para = ns.paragraphRange(for: NSRange(location: k, length: 0))
                var end = NSMaxRange(para)
                if end > para.location, ns.character(at: end - 1) == 10 { end -= 1 }
                // Ряд вложений — где стоит каждое: встать можно между ними.
                var cells: [(index: Int, rect: CGRect)] = []
                let row = NSRange(location: para.location, length: end - para.location)
                if Self.photoRow(row, in: storage) {
                    for c in row.location..<NSMaxRange(row) where ns.character(at: c) == 0xFFFC {
                        if let r = rect(c, 1) { cells.append((c, r)) }
                    }
                }
                if let r = rect(para.location, min(1, para.length)) {
                    let low = end > para.location ? rect(end - 1, 1).map(\.maxY) ?? r.maxY : r.maxY
                    out.append((para.location, r.minY, max(r.maxY, low), cells))
                }
                k = max(NSMaxRange(para), k + 1)
            }
            paraTops = out
        }

        /// Место в поле до переноса, над которым палец: начало абзаца, а в
        /// ряду вложений — между ними, по их местам.
        private func paragraph(at point: CGPoint) -> Int {
            guard let para = paraTops.last(where: { $0.top <= point.y }) ?? paraTops.first else { return 0 }
            guard let last = para.cells.last else { return para.start }
            return para.cells.first(where: { $0.rect.midX > point.x })?.index ?? last.index + 1
        }

        @objc func carried(_ g: UILongPressGestureRecognizer) {
            // Пока несут — разделы не листаются (P799).
            switch g.state {
            case .began:
                Hold.report?(true)
                // Пока несут вложение по тексту, лист за край не тянется
                // (P1017, автор по 331: «при движении с геоточкой вверх
                // закрылась страница»; у низа листа ход пальца вверх был ещё
                // и тягой в картотеку — как у полоски до P958).
                if maybeTaken != nil, let view, let page = page(over: view) {
                    page.isScrollEnabled = false
                    roomBelow(page, true)
                }
            case .ended, .cancelled, .failed:
                Hold.report?(false)
                if let view, let page = page(over: view) {
                    page.isScrollEnabled = true
                    roomBelow(page, false)
                }
            default: break
            }
            if g.state == .began {
                taken = maybeTaken
                maybeTaken = nil
            }
            guard let view, let i = taken else { return }
            let at = g.location(in: view)
            quietUntil = Date().addingTimeInterval(1.5)
            switch g.state {
            case .began:
                takenAt = g.location(in: g.view?.window)
                disarm()
                // Прочие жесты поля — лупа, выделение — отпускают палец.
                for other in view.gestureRecognizers ?? [] where other !== g && other.isEnabled {
                    other.isEnabled = false
                    other.isEnabled = true
                }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                // Точка — сразу крупнее и с крестиком, ещё под пальцем
                // (P374): «удалить» видно, не отпуская. Повели — крестик
                // уходит, точка идёт за пальцем.
                // Снимок — так же (P392): рамка и крестик на месте; повели —
                // крестик уходит, снимок идёт над пальцем.
                // Любое вложение — снимок, голос, файл или точка — одинаково
                // (стадия 1): долгое нажатие — крестик, повели — перенос.
                if takenIsAttachment(at: i, in: view) {
                    arm(i, in: view)
                } else {
                    lift(i, g, in: view)
                }
                finger = g.location(in: g.view?.window)
                takenPiece = DiaryEditor.plain(view.textStorage.attributedSubstring(
                    from: NSRange(location: i, length: 1)))
                startPump()
            case .changed:
                let spot = g.location(in: g.view?.window)
                finger = spot
                if ghost == nil {
                    guard hypot(spot.x - takenAt.x, spot.y - takenAt.y) >= 10 else { return }
                    disarm()
                    lift(i, g, in: view)
                }
                let local = g.location(in: ghost?.superview ?? view)
                ghost?.center = CGPoint(x: local.x + grab.x, y: local.y + grab.y)
                // След для робота на iPad (P1247): палец и копия — в окне.
                if let ghost, let host = ghost.superview {
                    let c = host.convert(ghost.center, to: nil)
                    Trace.note(String(format: "вложение: палец %.0f,%.0f копия %.0f,%.0f сдвиг %.0f,%.0f",
                                      spot.x, spot.y, c.x, c.y, grab.x, grab.y))
                }
                // Над полоской снимок бледнеет — видно, что отпустить здесь
                // значит вернуть его вниз; над заголовком — то же для точки.
                // Над делом плана — встанет под него (P409): план подсвечивает
                // дело, запись остаётся как была.
                // Сначала событие Календаря, если палец прямо над ним: дела и
                // события стоят в плане вперемешку, и ближнее дело выше пальца
                // перехватывало перенос (замечание автора к 182, P647).
                let overEvent = planEvent(g) != nil
                let toPlan = overEvent ? nil : planTask(g)
                parent.onPlanHover?(toPlan, takenPiece.map(Self.isPhotoLine) ?? false)
                let away = toPlan != nil || overEvent || overStrip(g, in: view) || overTitle(g, in: view)
                ghost?.alpha = away && toPlan == nil ? 0.5 : 0.9
                if away { restore(view) } else { previewSoon(view) }
            case .ended:
                stopPump()
                heldEnded = Date()
                let toEvent = planEvent(g)
                // Подсветка события гаснет: спрашиваем «пустое место» (P651).
                _ = parent.planEventTarget?(.zero)
                let toPlan = toEvent == nil ? planTask(g) : nil
                parent.onPlanHover?(nil, false)
                let back = toPlan == nil && overStrip(g, in: view)
                let up = toPlan == nil && overTitle(g, in: view)
                let moved = ghost != nil
                let flying = ghost
                ghost = nil
                // Подержали и отпустили, не сдвинув: точка так и стоит
                // крупнее, с крестиком; снимок — на месте.
                guard moved else {
                    taken = nil
                    takenPiece = nil
                    rowSlots = nil
                    return
                }
                // Отпустили — ложится ровно под пальцем, даже если черта
                // ещё не успела показать это место (P406).
                if !back, !up, toPlan == nil, toEvent == nil { preview(at, in: view) }
                let done = result
                let piece = takenPiece
                let aimed = mark?.frame
                restore(view)
                // Копия тает там, где её отпустили, — кроме переноса в
                // тексте: там она садится на своё место (ниже).
                if back || up || toPlan != nil || toEvent != nil { Self.fade(flying) }
                Self.fade(veil)
                veil = nil
                taken = nil
                takenPiece = nil
                rowSlots = nil
                // Отпустили над делом плана — уходит из записи под него
                // (P409).
                if let task = toPlan, let piece {
                    if parent.onToPlan?(piece, task) == true {
                        remove(at: i, in: view)
                        Feel.light()
                    }
                    return
                }
                // Отпустили над событием Календаря — вложение встаёт под него.
                if let event = toEvent, let piece {
                    if parent.onToPlanEvent?(piece, event) == true {
                        remove(at: i, in: view)
                        Feel.light()
                    }
                    return
                }
                // Точку отпустили над заголовком дня — она уходит туда (P358).
                if up, let line = view.textStorage.attribute(DiaryEditor.lineKey, at: i,
                                                             effectiveRange: nil) as? String,
                   Geo.point(in: line) != nil,
                   let toTitle = parent.onPointToTitle {
                    remove(at: i, in: view)
                    Feel.light()
                    toTitle(line)
                    return
                }
                // Отпустили ниже страницы, над полоской превью — снимок
                // возвращается туда, откуда его взяли (P272).
                if back, let link = (view.textStorage.attribute(DiaryEditor.photoKey, at: i,
                                                                effectiveRange: nil) as? String)
                    ?? (view.textStorage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) as? String)
                        .flatMap(Diary.picture(in:)),
                   let giveBack = parent.onReturnPhoto {
                    Feel.light()
                    giveBack(link)
                    return
                }
                // Встаёт туда, где показывала черта: текст расходится одним
                // ходом, копия садится на место (P1314).
                if let done, let piece {
                    Feel.light()
                    settle(done, in: view)
                    land(flying, piece: piece, near: aimed, in: view)
                    let pushedText = done
                    pushed = pushedText
                    parent.text = pushedText
                } else {
                    Self.fade(flying)
                }
            default:
                stopPump()
                parent.onPlanHover?(nil, false)
                _ = parent.planEventTarget?(.zero)
                takenPiece = nil
                heldEnded = Date()
                Self.fade(ghost)
                ghost = nil
                Self.fade(veil)
                veil = nil
                restore(view)
                taken = nil
                rowSlots = nil
            }
        }

        /// Поднять взятое под пальцем — с синей кромкой (P374) и тенью.
        private func lift(_ i: Int, _ g: UIGestureRecognizer, in view: UITextView) {
            let picture = (view.textStorage.attribute(.attachment, at: i, effectiveRange: nil)
                           as? NSTextAttachment)?.image
            let shadow = UIImageView(image: picture)
            shadow.alpha = 0.9
            shadow.layer.shadowOpacity = 0.3
            shadow.layer.shadowRadius = 8
            shadow.layer.borderColor = UIColor(Look.glow).cgColor
            shadow.layer.borderWidth = 2.6
            shadow.layer.cornerRadius = min(8, (picture?.size.height ?? 0) / 2)
            // Точка посреди фразы — маленькая кнопочка: над пальцем она
            // крупнее, чтобы её было видно (P349). Едет только она сама —
            // строки целиком в синей рамке больше нет (P561, прежде P380).
            let small = (picture?.size.height ?? 0) < 40
            let grown = CGAffineTransform(scaleX: small ? 1.8 : 1.1, y: small ? 1.8 : 1.1)
            // Тень снимка — поверх всего окна: её можно донести и до
            // полоски внизу, за край страницы (P272).
            let host: UIView = view.window ?? view
            let spot = g.location(in: host)
            // Взяли — остаётся под пальцем той же точкой, где взяли (P1314).
            grab = .zero
            if let start = view.position(from: view.beginningOfDocument, offset: i),
               let end = view.position(from: start, offset: 1),
               let range = view.textRange(from: start, to: end) {
                let own = view.firstRect(for: range)
                let rect = view.convert(own, to: host)
                if !rect.isNull, !rect.isInfinite, rect.width > 0 {
                    let size = picture?.size ?? own.size
                    let cover = UIView(frame: CGRect(x: own.midX - size.width / 2, y: own.midY - size.height / 2,
                                                     width: size.width, height: size.height).insetBy(dx: -1, dy: -1))
                    cover.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.6)
                    cover.layer.cornerRadius = 7
                    cover.isUserInteractionEnabled = false
                    cover.alpha = 0
                    view.addSubview(cover)
                    UIView.animate(withDuration: Motion.tap) { cover.alpha = 1 }
                    Self.fade(veil)
                    veil = cover
                    // Палец ушёл на 10 точек, пока жест решался, — копия
                    // начинает со своего места и дальше идёт за ним вплотную.
                    let press = view.window.map { host.convert(takenAt, from: $0) } ?? spot
                    grab = CGPoint(x: rect.midX - press.x, y: rect.midY - press.y)
                }
            }
            shadow.center = CGPoint(x: spot.x + grab.x, y: spot.y + grab.y)
            host.addSubview(shadow)
            UIView.animate(withDuration: Motion.tap, delay: 0,
                           options: [.curveEaseOut, .allowUserInteraction]) {
                shadow.transform = grown
            }
            ghost = shadow
            before = view.attributedText.copy() as? NSAttributedString
            measureParagraphs(view)
            result = nil
            previewing = true
            rowSlots = slots(around: i, in: view)
        }

        /// Снимок взят из ряда снимков (P418): где стоят снимки ряда до
        /// переноса. Место в ряду считается по ним, а не по ряду, уже
        /// раздвинутому показом, — иначе место перескакивало туда-обратно
        /// и снимок дёргался под пальцем.
        private var rowSlots: (band: CGRect, cells: [(index: Int, rect: CGRect)],
                               original: NSAttributedString)?

        private func slots(around i: Int, in view: UITextView)
            -> (band: CGRect, cells: [(index: Int, rect: CGRect)], original: NSAttributedString)? {
            let storage = view.textStorage
            // Любое вложение ряда — снимок, файл или точка (P560).
            func object(_ k: Int) -> Bool {
                storage.attribute(DiaryEditor.photoKey, at: k, effectiveRange: nil) != nil
                    || storage.attribute(DiaryEditor.lineKey, at: k, effectiveRange: nil) != nil
            }
            guard i < storage.length, object(i),
                  let original = view.attributedText.copy() as? NSAttributedString
            else { return nil }
            let ns = storage.string as NSString
            let para = ns.paragraphRange(for: NSRange(location: i, length: 0))
            var end = NSMaxRange(para)
            if end > para.location, ns.character(at: end - 1) == 10 { end -= 1 }
            let row = NSRange(location: para.location, length: end - para.location)
            guard Self.photoRow(row, in: storage) else { return nil }
            var cells: [(index: Int, rect: CGRect)] = []
            for k in row.location..<NSMaxRange(row) where object(k) {
                guard let start = view.position(from: view.beginningOfDocument, offset: k),
                      let stop = view.position(from: start, offset: 1),
                      let range = view.textRange(from: start, to: stop) else { continue }
                cells.append((k, view.firstRect(for: range)))
            }
            guard cells.count > 1 else { return nil }
            let band = cells.map(\.rect).reduce(cells[0].rect) { $0.union($1) }
                .insetBy(dx: -40, dy: -28)
            return (band, cells, original)
        }

        /// Показать, куда ляжет взятое, если отпустить палец здесь (P1314):
        /// текст стоит, `result` — запись после переноса, черта — место.
        private func preview(_ at: CGPoint, in view: UITextView) {
            let was = result
            defer { if result != was, result != nil { Feel.tick() } }
            // Внутри своего ряда — по местам вложений до переноса (P418).
            if let row = rowSlots, let i = taken, row.band.contains(at) {
                let others = row.cells.filter { $0.index != i }
                let k = others.filter { $0.rect.midX < at.x }.count
                let drop = k < others.count ? others[k].index : (others.last?.index ?? i) + 1
                result = placed(from: i, to: drop, in: row.original)?.0
                placeMark(result == nil ? nil
                          : Self.bar(between: k > 0 ? others[k - 1].rect : nil,
                                     and: k < others.count ? others[k].rect : nil),
                          in: view)
                return
            }
            // Всё считается по полю до переноса (P584): оно и не меняется.
            guard let original = before else { return }
            let drop = paragraph(at: at)
            let next: (String, Int)?
            if let piece = carriedPiece {
                let plainDrop = (DiaryEditor.plain(original.attributedSubstring(
                    from: NSRange(location: 0, length: min(drop, original.length)))) as NSString).length
                next = DiaryEditor.putting(piece, at: plainDrop, into: DiaryEditor.plain(original))
            } else if let i = taken {
                next = placed(from: i, to: drop, in: original)
            } else {
                return
            }
            result = next?.0
            placeMark(result == nil ? nil : markRect(at: at, drop: drop, in: view), in: view)
        }

        /// Черта стоя между двумя вложениями ряда (или у края ряда).
        private static func bar(between left: CGRect?, and right: CGRect?) -> CGRect? {
            guard let side = left ?? right else { return nil }
            let x: CGFloat
            if let left, let right { x = (left.maxX + right.minX) / 2 } else if let left { x = left.maxX + 4 } else { x = side.minX - 4 }
            return CGRect(x: x - 1.5, y: side.minY, width: 3, height: side.height)
        }

        /// Где черта: в ряду вложений — стоя, там, куда встанет вложение;
        /// иначе — лёжа под абзацем, за которым оно встанет своей строкой.
        private func markRect(at point: CGPoint, drop: Int, in view: UITextView) -> CGRect? {
            guard let n = paraTops.lastIndex(where: { $0.top <= point.y }) ?? (paraTops.isEmpty ? nil : 0)
            else { return nil }
            let para = paraTops[n]
            // Между этим абзацем и следующим — посередине промежутка.
            let gap = n + 1 < paraTops.count ? max(para.bottom, paraTops[n + 1].top) : para.bottom + 4
            let storage = view.textStorage
            var object = false
            if let piece = carriedPiece {
                object = !Diary.objects(in: piece).isEmpty
            } else if let i = taken, i < storage.length {
                object = storage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) != nil
                    || storage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) != nil
            }
            let cells = para.cells.filter { $0.index != taken }
            if object, let last = cells.last {
                // Из полоски — в конец ряда (`putting`); из текста — между.
                guard carriedPiece == nil, let k = cells.firstIndex(where: { $0.index >= drop }) else {
                    return Self.bar(between: last.rect, and: nil)
                }
                return Self.bar(between: k > 0 ? cells[k - 1].rect : nil, and: cells[k].rect)
            }
            let left = view.textContainerInset.left + view.textContainer.lineFragmentPadding
            let right = view.bounds.width - view.textContainerInset.right - view.textContainer.lineFragmentPadding
            return CGRect(x: left, y: (para.bottom + gap) / 2 - 1.5, width: max(0, right - left), height: 3)
        }

        /// Черта — на новое место ходом, появляется и уходит проступанием
        /// (P893: ничто не появляется разом).
        private func placeMark(_ rect: CGRect?, in view: UITextView) {
            guard let rect else {
                if let mark { Self.fade(mark) }
                mark = nil
                return
            }
            if let mark, mark.superview === view {
                // Лёжа ↔ стоя — не тянуть одну в другую: старая тает, новая проступает.
                if (mark.frame.width > mark.frame.height) == (rect.width > rect.height) {
                    UIView.animate(withDuration: Motion.tap, delay: 0,
                                   options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                        mark.frame = rect
                    }
                    return
                }
                Self.fade(mark)
            }
            let line = UIView(frame: rect)
            line.backgroundColor = UIColor(Look.glow)
            line.layer.cornerRadius = 1.5
            line.isUserInteractionEnabled = false
            line.alpha = 0
            view.addSubview(line)
            UIView.animate(withDuration: Motion.tap, delay: 0, options: [.allowUserInteraction]) {
                line.alpha = 1
            }
            mark = line
        }

        /// Убрать вид проступанием, а не разом.
        private static func fade(_ v: UIView?) {
            guard let v else { return }
            UIView.animate(withDuration: Motion.tap, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                v.alpha = 0
            } completion: { _ in v.removeFromSuperview() }
        }

        /// Новая запись встаёт одним ходом (P1314): прежнее поле поверх
        /// нового тает, строки не перескакивают разом.
        private func settle(_ text: String, in view: UITextView) {
            // Только видимая часть поля: запись бывает длиннее экрана.
            let seen = page(over: view).map { view.convert($0.bounds, from: $0).intersection(view.bounds) }
                ?? view.bounds
            if !seen.isEmpty, let host = view.superview,
               let shot = view.resizableSnapshotView(from: seen, afterScreenUpdates: false, withCapInsets: .zero) {
                shot.frame = view.convert(seen, to: host)
                shot.isUserInteractionEnabled = false
                host.addSubview(shot)
                show(text, in: view)
                UIView.animate(withDuration: Motion.change, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                    shot.alpha = 0
                } completion: { _ in shot.removeFromSuperview() }
            } else {
                show(text, in: view)
            }
        }

        /// Где в поле стоит вложение `piece` — ближнее к месту черты.
        private func placeOf(_ piece: String, near aimed: CGRect?, in view: UITextView) -> CGRect? {
            let storage = view.textStorage
            let want = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            var best: CGRect?
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value != nil,
                      DiaryEditor.plain(storage.attributedSubstring(from: range))
                        .trimmingCharacters(in: .whitespacesAndNewlines) == want,
                      let s = view.position(from: view.beginningOfDocument, offset: range.location),
                      let e = view.position(from: s, offset: 1),
                      let r = view.textRange(from: s, to: e) else { return }
                let rect = view.firstRect(for: r)
                guard !rect.isNull, !rect.isInfinite else { return }
                guard let aimed, let was = best else { best = rect; return }
                if hypot(rect.midX - aimed.midX, rect.midY - aimed.midY)
                    < hypot(was.midX - aimed.midX, was.midY - aimed.midY) { best = rect }
            }
            return best
        }

        /// Отпущенная копия садится на место вложения и тает (P1314).
        private func land(_ flying: UIView?, piece: String, near aimed: CGRect?, in view: UITextView) {
            guard let flying, let host = flying.superview,
                  let rect = placeOf(piece, near: aimed, in: view) else { return Self.fade(flying) }
            let to = view.convert(CGPoint(x: rect.midX, y: rect.midY), to: host)
            UIView.animate(withDuration: Motion.change, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                flying.center = to
                flying.transform = .identity
            } completion: { _ in Self.fade(flying) }
        }

        // MARK: - Из полоски в текст (P380)

        /// Снимок, голос или файл из полоски несут над полем: черта
        /// показывает, куда он ляжет. `false` — палец не над полем.
        @discardableResult
        func carryIn(_ piece: String, at global: CGPoint) -> Bool {
            guard let view, let window = view.window else { return false }
            let at = view.convert(global, from: window)
            guard view.bounds.insetBy(dx: -10, dy: -30).contains(at) else {
                carryOut()
                return false
            }
            quietUntil = Date().addingTimeInterval(1.5)
            if !previewing {
                before = view.attributedText.copy() as? NSAttributedString
                measureParagraphs(view)
                previewing = true
            }
            carriedPiece = piece
            preview(at, in: view)
            return true
        }

        /// Палец ушёл с поля — черты нет.
        func carryOut() {
            guard let view, previewing, taken == nil else { return }
            restore(view)
        }

        /// Отпустили над полем — вложение встаёт туда, где была черта;
        /// `landing` узнаёт, где оно стоит теперь (в окне), — туда садится копия.
        @discardableResult
        func carryEnd(landing: (CGRect) -> Void = { _ in }) -> Bool {
            guard let view, previewing, taken == nil, let done = result, let piece = carriedPiece else {
                carryOut()
                return false
            }
            let aimed = mark?.frame
            restore(view)
            settle(done, in: view)
            if let rect = placeOf(piece, near: aimed, in: view) { landing(view.convert(rect, to: nil)) }
            let pushedText = done
            pushed = pushedText
            parent.text = pushedText
            return true
        }

        /// Перенос кончился: черты нет, поле как есть.
        private func restore(_ view: UITextView) {
            placeMark(nil, in: view)
            before = nil
            result = nil
            previewing = false
            shownSpot = nil
            carriedPiece = nil
            paraTops = []
        }

        private func show(_ text: String, in view: UITextView) {
            view.attributedText = DiaryEditor.styled(text, size: parent.size, serif: parent.serif,
                                                     stamped: parent.stamped, resolve: resolve)
            view.typingAttributes = DiaryEditor.body(parent.size, serif: parent.serif)
            loadPhotos()
        }

        // MARK: - Перенос мягко (P406)

        /// Где палец — в окне.
        private var finger: CGPoint = .zero
        /// Где палец был, когда черта в последний раз встала, — в поле.
        private var shownSpot: CGPoint?
        private var pump: CADisplayLink?

        /// Пока несут — каждый кадр: у краёв страница сама едет к пальцу,
        /// черта показывает, куда ляжет взятое.
        private func startPump() {
            stopPump()
            shownSpot = nil
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            pump = link
        }

        private func stopPump() {
            pump?.invalidate()
            pump = nil
        }

        /// Превью из полоски несут (P409): у верхнего и нижнего края страница
        /// едет к пальцу, а несущий узнаёт, что под пальцем теперь другое.
        private var stripFollow: (() -> Void)?

        func followStrip(at global: CGPoint, moved: @escaping () -> Void) {
            finger = global
            stripFollow = moved
            if pump == nil { startPump() }
        }

        /// Пока превью из ленты несут, страница пальцем не листается (P539):
        /// жест превью теперь совместный с прокрутками вокруг. Сама к пальцу
        /// у края она по-прежнему едет — это не палец, а приложение.
        func holdPage(_ hold: Bool) {
            guard let view, let page = page(over: view) else { return }
            page.isScrollEnabled = !hold
        }

        /// Насколько страница прокручена — по ней план сдвигает запомненные
        /// места строк, пока страница едет за пальцем (P648).
        func pageOffset() -> CGFloat {
            guard let view, let page = page(over: view) else { return 0 }
            return page.contentOffset.y
        }

        func stopFollowingStrip() {
            stripFollow = nil
            if taken == nil { stopPump() }
        }

        @objc private func tick() {
            guard let view else { return }
            if let follow = stripFollow {
                if scrollTowardFinger(view) { follow() }
                return
            }
            guard ghost != nil, taken != nil else { return }
            if scrollTowardFinger(view) { ghostFollows() }
            previewSoon(view)
        }

        /// Палец у верхнего или нижнего края страницы — страница едет туда:
        /// тем быстрее, чем ближе к краю. `true` — уехала.
        private func scrollTowardFinger(_ view: UITextView) -> Bool {
            guard let page = page(over: view), let window = view.window else { return false }
            let seen = page.convert(page.bounds, to: window)
            let bottom = min(seen.maxY, keyboardTop ?? .infinity)
            let band: CGFloat = 90
            // Вверху край встречает само несомое, а не палец (P1225): снимок
            // висит над пальцем на подъём, и упирался в верх экрана раньше,
            // чем палец входил в полосу, — страница стояла (видео автора на
            // iPad). Внизу первым край встречает палец.
            var high = finger.y
            if let ghost, let host = ghost.superview {
                high = min(high, host.convert(ghost.frame, to: nil).minY + 20)
            }
            var step: CGFloat = 0
            if high < seen.minY + band {
                step = -max(0, seen.minY + band - high) / band * 9
            } else if finger.y > bottom - band {
                step = max(0, finger.y - (bottom - band)) / band * 9
            }
            guard abs(step) > 0.3 else { return false }
            let lowest = -page.adjustedContentInset.top
            let highest = max(lowest, page.contentSize.height + page.adjustedContentInset.bottom
                              - page.bounds.height)
            let to = min(max(page.contentOffset.y + step, lowest), highest)
            guard to != page.contentOffset.y else { return false }
            page.contentOffset.y = to
            return true
        }

        /// Сколько места добавлено под концом страницы, пока несут.
        private var addedRoom: CGFloat = 0

        /// Пока вложение несут, под концом страницы — пустое место (P1225):
        /// страница у края едет дальше конца записи, и место под последней
        /// строкой выходит из-под нижней строки и «Сегодня» (автор: «экран
        /// не подтягивается, вложение упёрлось в край»). Отпустили — места
        /// нет, страница плавно возвращается к концу.
        private func roomBelow(_ page: UIScrollView, _ on: Bool) {
            let room: CGFloat = 240
            if on {
                guard addedRoom == 0 else { return }
                addedRoom = room
                page.contentInset.bottom += room
                return
            }
            guard addedRoom > 0 else { return }
            page.contentInset.bottom = max(0, page.contentInset.bottom - addedRoom)
            addedRoom = 0
            let highest = max(-page.adjustedContentInset.top,
                              page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height)
            if page.contentOffset.y > highest {
                UIView.animate(withDuration: Motion.big, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                    page.contentOffset.y = highest
                }
            }
        }

        /// Страница уехала — несомое остаётся под пальцем.
        private func ghostFollows() {
            guard let ghost, let host = ghost.superview else { return }
            let local = host.convert(finger, from: nil)
            ghost.center = CGPoint(x: local.x + grab.x, y: local.y + grab.y)
            let c = host.convert(ghost.center, to: nil)
            Trace.note(String(format: "вложение: страница едет, палец %.0f,%.0f копия %.0f,%.0f",
                              finger.x, finger.y, c.x, c.y))
        }

        /// Показать, куда ляжет взятое, — когда палец сдвинулся хоть на
        /// несколько точек. Текст не меняется, черта лёгкая: каждый кадр
        /// можно (P1314, вместо раза в 0,16 с и наплыва P406, P1231).
        private func previewSoon(_ view: UITextView) {
            guard previewing || ghost != nil else { return }
            let at = view.convert(finger, from: nil)
            if let was = shownSpot, hypot(was.x - at.x, was.y - at.y) < 3 { return }
            shownSpot = at
            preview(at, in: view)
        }


        /// Убрать точку из текста — вместе с пробелом рядом, а если она
        /// стояла своей строкой — с этой строкой (P358).
        private func remove(at i: Int, in view: UITextView) {
            let storage = view.textStorage
            let start = (DiaryEditor.plain(storage.attributedSubstring(
                from: NSRange(location: 0, length: i))) as NSString).length
            let piece = DiaryEditor.plain(storage.attributedSubstring(
                from: NSRange(location: i, length: 1)))
            let text = DiaryEditor.plain(storage) as NSString
            var cut = NSRange(location: start, length: (piece as NSString).length)
            let after = NSMaxRange(cut) < text.length ? text.character(at: NSMaxRange(cut)) : 10
            let before = cut.location > 0 ? text.character(at: cut.location - 1) : 10
            if after == 32 || (after == 10 && before == 10 && NSMaxRange(cut) < text.length) {
                cut.length += 1
            } else if before == 32 || before == 10 && cut.location > 0 {
                cut.location -= 1
                cut.length += 1
            }
            let result = text.replacingCharacters(in: cut, with: "")
            view.attributedText = DiaryEditor.styled(result, size: parent.size, serif: parent.serif,
                                                     stamped: parent.stamped, resolve: resolve)
            view.typingAttributes = DiaryEditor.body(parent.size, serif: parent.serif)
            loadPhotos()
            let pushedText = result
            pushed = pushedText
            parent.text = pushedText
        }

        /// Куда ляжет снимок или точка, если отпустить их здесь: запись после
        /// переноса и где в ней (в буквах записи) стоит взятое. `nil` — с
        /// места не сдвинется.
        ///
        /// Точка — значок в строке: встаёт ровно туда, где отпустили, посреди
        /// текста (P259). Снимок встаёт своей строкой в конец абзаца — или
        /// рядом со снимками, если над ними (P204, P348, P357).
        private func placed(from i: Int, to drop: Int,
                            in storage: NSAttributedString) -> (String, Int)? {
            let ns = storage.string as NSString
            guard i < storage.length else { return nil }
            func plainLength(_ upTo: Int) -> Int {
                (DiaryEditor.plain(storage.attributedSubstring(
                    from: NSRange(location: 0, length: upTo))) as NSString).length
            }
            let piece = DiaryEditor.plain(storage.attributedSubstring(
                from: NSRange(location: i, length: 1)))
            let text = DiaryEditor.plain(storage) as NSString

            // Точка, как и снимок, встаёт только своей строкой (P380): строку
            // текста она больше не рвёт.
            let para = ns.paragraphRange(for: NSRange(location: min(drop, ns.length), length: 0))
            var j = para.location + para.length
            if j > para.location, ns.character(at: j - 1) == 10 { j -= 1 }
            // Снимок над рядом снимков — встаёт в ряд туда, куда показали:
            // так снимки меняются местами (P409; прежде — всегда в конец ряда).
            if storage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) != nil
                || storage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) != nil,
               Self.photoRow(NSRange(location: para.location, length: j - para.location), in: storage) {
                let spot = min(max(drop, para.location), j)
                guard spot != i, spot != i + 1 else { return nil }
                var cut = NSRange(location: plainLength(i), length: (piece as NSString).length)
                let after = NSMaxRange(cut) < text.length ? text.character(at: NSMaxRange(cut)) : 10
                let before = cut.location > 0 ? text.character(at: cut.location - 1) : 10
                if before == 32 {
                    cut.location -= 1
                    cut.length += 1
                } else if after == 32 {
                    cut.length += 1
                } else if NSMaxRange(cut) < text.length, after == 10 {
                    cut.length += 1
                } else if cut.location > 0, before == 10 {
                    cut.location -= 1
                    cut.length += 1
                }
                var target = plainLength(spot)
                if target >= NSMaxRange(cut) {
                    target -= cut.length
                } else if target > cut.location {
                    target = cut.location
                }
                let rest = text.replacingCharacters(in: cut, with: "") as NSString
                target = min(max(target, 0), rest.length)
                let left = target > 0 ? rest.character(at: target - 1) : 10
                let right = target < rest.length ? rest.character(at: target) : 10
                let lead = left != 10 && left != 32 ? " " : ""
                let trail = right != 10 && right != 32 ? " " : ""
                let out = rest.replacingCharacters(in: NSRange(location: target, length: 0),
                                                   with: lead + piece + trail)
                return (out, target + (lead as NSString).length)
            }
            guard j != i, j != i + 1 else { return nil }
            // Вынуть взятое — и поставить тем же правилом, что и из ленты
            // (P586): своей строкой за абзацем, к ряду вложений — в ряд, на
            // пустую строку — на неё. Прежде у переноса в тексте, из ленты и
            // броска системой были три своих правила, и они расходились.
            var cut = NSRange(location: plainLength(i), length: (piece as NSString).length)
            var target = plainLength(para.location)
            let after = NSMaxRange(cut) < text.length ? text.character(at: NSMaxRange(cut)) : 10
            let before = cut.location > 0 ? text.character(at: cut.location - 1) : 10
            // Снимок из ряда (P348) уходит со своим пробелом, ряд остаётся
            // строкой; одинокий снимок — со своим переводом строки.
            if before == 32 {
                cut.location -= 1
                cut.length += 1
            } else if after == 32 {
                cut.length += 1
            } else if NSMaxRange(cut) < text.length, after == 10 {
                cut.length += 1
            } else if cut.location > 0, before == 10 {
                cut.location -= 1
                cut.length += 1
            }
            if target >= NSMaxRange(cut) {
                target -= cut.length
            } else if target > cut.location {
                target = cut.location
            }
            let rest = text.replacingCharacters(in: cut, with: "")
            return DiaryEditor.putting(piece, at: target, into: rest)
        }

        /// Строка поля — только снимки рядом (и пробелы между ними).
        static func photoRow(_ range: NSRange, in storage: NSAttributedString) -> Bool {
            guard range.length > 0, NSMaxRange(range) <= storage.length else { return false }
            let ns = storage.string as NSString
            var photos = 0
            for k in range.location..<NSMaxRange(range) {
                // Любое вложение ряда — снимок, файл или точка (P560).
                if ns.character(at: k) == 0xFFFC,
                   storage.attribute(DiaryEditor.photoKey, at: k, effectiveRange: nil) != nil
                    || storage.attribute(DiaryEditor.lineKey, at: k, effectiveRange: nil) != nil {
                    photos += 1
                } else if ns.character(at: k) != 32 {
                    return false
                }
            }
            return photos > 0
        }

        // Долгое нажатие на снимок или точку iPhone сам превращал в меню
        // «Скопировать изображение / Сохранить в Фото» (P380) — его нет:
        // у вложений в записи свои касание и долгое нажатие.
        func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem,
                      defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? { nil }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem,
                      defaultAction: UIAction) -> UIAction? { nil }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            // Метка касания не снимается здесь: поле может спросить
            // разрешения писать уже после этого — и должно получить отказ.
            guard g.state == .ended, let got = pressed else { return }
            // Это было долгое нажатие, а не касание: точка с крестиком
            // остаётся на экране, карта не открывается (P374).
            // Несут ли что-то сейчас — по картинке над пальцем (P418).
            guard Date().timeIntervalSince(heldEnded) > 0.4, ghost == nil, !Cross.shown else { return }
            maybeTaken = nil
            if let link = got.photo { parent.onOpenPhoto?(link) }
            if let point = got.point { parent.onOpenPoint?(point) }
        }

        /// Касание пришлось на снимок или точку — клавиатура не нужна:
        /// человек открывает, а не пишет. Иначе заодно ставилась бы
        /// отметка времени.
        func textViewShouldBeginEditing(_ view: UITextView) -> Bool {
            !(pressed != nil && Date().timeIntervalSince(pressedAt) < 1.5)
        }

        /// Курсор переставлен: за вложением пишут обычными буквами.
        func textViewDidChangeSelection(_ view: UITextView) {
            if view.typingAttributes[DiaryEditor.lineKey] != nil
                || view.typingAttributes[DiaryEditor.photoKey] != nil {
                view.typingAttributes = DiaryEditor.body(parent.size, serif: parent.serif)
            }
            raiseLeftLine(view)
            // Посреди правки поле не трогаем — спросит `textViewDidChange`.
            if !asked, !placing { leaveRowSoon() }
        }

        /// Начало строки, где курсор стоял в прошлый раз (P960).
        private var caretLine: Int?

        /// Курсор ушёл на другую строку — первая буква за отметкой в той,
        /// что он оставил, заглавной (P960). Прежде буква поднималась сразу
        /// после правки, и диктовка от этого выключалась после первых слов.
        private func raiseLeftLine(_ view: UITextView) {
            guard !placing else { return }
            let ns = view.textStorage.string as NSString
            let here = ns.lineRange(for: NSRange(location: min(view.selectedRange.location, ns.length),
                                                 length: 0)).location
            defer { caretLine = here }
            guard let left = caretLine, left != here, left < ns.length,
                  left == 0 || ns.character(at: left - 1) == 10 else { return }
            // Строку дописали словом или диктовкой без отметки — время в её
            // начало, теперь, когда с неё ушли (P1042): посреди диктовки поле
            // текст не правит (P960).
            if dictatedLine?.at == left { stampDictated(view) }
            // Длина буквы та же — курсор и начало его строки на местах.
            raiseFirst(view, line: left)
        }

        // MARK: - Время в начало строки (P1042)

        /// Своя правка текста идёт — вести о курсоре от неё не в счёт.
        private var placing = false

        /// Есть ли что-нибудь, кроме пробелов, от `from` до конца строки.
        private static func lineHasText(_ ns: NSString, from: Int) -> Bool {
            var i = from
            while i < ns.length {
                let c = ns.character(at: i)
                if c == 10 { return false }
                if c != 32 && c != 9 && c != 0xA0 { return true }
                i += 1
            }
            return false
        }

        // MARK: - Снимки

        /// Прочитать с диска картинки снимков, которые пока стоят пустыми
        /// клетками, и поставить их на место.
        func loadPhotos() {
            guard let view else { return }
            DiaryEditor.loadPhotos(in: view)
        }

        // MARK: - Клавиатура

        @objc private func keyboardMoved(_ note: Notification) {
            guard let view, let window = view.window,
                  let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey]
                    as? CGRect
            else { return }
            // Полоска вложений — часть клавиатуры (P279): верх клавиатуры
            // уже её верх.
            // Строка вложений над клавиатурой — её часть (P546): верх
            // клавиатуры уже её верх.
            keyboardTop = window.convert(frame, from: nil).minY
            makeRoom(scroll: true)
            // Страница получает место под клавиатуру чуть позже самой
            // клавиатуры (P516): первая прокрутка к курсору видела ещё
            // короткую страницу и ничего не делала — строку, в которой
            // пишут, закрывало клавиатурой, пока не набирали букву.
            // Поэтому курсор доводится до глаз ещё раз, когда место уже есть.
            for delay in [0.3, 0.65] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.showCaret(animated: true)
                }
            }
        }

        @objc private func keyboardGone(_: Notification) {
            keyboardTop = nil
            makeRoom(scroll: false)
        }

        /// Освободить место под клавиатурой и довести курсор до глаз.
        ///
        /// Приложение нарочно не отдаёт клавиатуре весь экран: шестерёнка и
        /// нижние разделы стоят на месте всегда (P113). Значит, поле само
        /// отмеряет, сколько его закрыто снизу, и на столько же отступает
        /// изнутри — после чего курсор доводится обычной прокруткой поля,
        /// той же, какой человек листает текст рукой.
        ///
        /// Отступает только то поле, в котором пишут: у соседних страниц
        /// поле точно такое же, и трогать их нельзя — разойдутся строки
        /// (P114). Решение P174.
        private func makeRoom(scroll: Bool) {
            guard let view, let window = view.window else { return }
            let место = view.convert(view.bounds, to: window)
            // Отступ изнутри нужен только полю в коробке: растущему поле
            // место под клавиатурой отводит сама страница.
            let закрыто = view.isFirstResponder && !parent.grows
                ? (keyboardTop.map { max(0, место.maxY - $0) } ?? 0)
                : 0
            if view.contentInset.bottom != закрыто {
                view.contentInset.bottom = закрыто
                view.verticalScrollIndicatorInsets.bottom = закрыто
            }
            guard scroll, view.isFirstResponder else { return }
            // Прокрутка — следующим оборотом: к этому времени и курсор
            // стоит на месте, и высота поля пересчитана.
            DispatchQueue.main.async { [weak self] in self?.showCaret(animated: true) }
        }

        /// Довести курсор до глаз.
        ///
        /// Сперва — прокруткой самого поля: так устроены подробности дела,
        /// где поле стоит в отведённой коробке. Если внутри прокручивать
        /// нечего — поле подобрало себе высоту по тексту, как в дневнике, —
        /// едет вся страница, ровно настолько, насколько курсор зашёл под
        /// клавиатуру (решение P175).
        /// Касание по пустому месту под записью (P1110, автор: «логично, если
        /// я нажал на любое место дневника, даже внизу, — курсор на строке,
        /// готовой к печати»): как в «Заметках» — курсор в конец записи,
        /// клавиатура.
        func focusEnd() {
            guard let view, view.isEditable else { return }
            if !view.isFirstResponder { view.becomeFirstResponder() }
            view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
            // Пора ставить время — сразу на новую строку (P1465).
            startRow(view)
            DispatchQueue.main.async { [weak self] in self?.showCaret(animated: true) }
        }

        func showCaret(animated: Bool) {
            guard let view, view.isFirstResponder, let window = view.window,
                  let top = keyboardTop, let end = view.selectedTextRange?.end
            else { return }
            view.scrollRangeToVisible(view.selectedRange)

            let курсор = view.convert(view.caretRect(for: end), to: window)
            let ниже = курсор.maxY + 16 - top
            guard ниже > 0, let страница = page(over: view) else { return }
            let предел = max(0, страница.contentSize.height
                             + страница.adjustedContentInset.bottom
                             - страница.bounds.height)
            let куда = min(страница.contentOffset.y + ниже, предел)
            Trace.note(String(format: "курсор под клавиатурой на %.0f, страница %.0f → %.0f, предел %.0f",
                              ниже, страница.contentOffset.y, куда, предел))
            guard куда > страница.contentOffset.y else { return }
            // Плавно — своим ходом, а не `setContentOffset(animated:)` (P1467):
            // тот обрывался, когда страница в это же время получала место под
            // клавиатуру, и строка с курсором оставалась за ней до первой буквы.
            guard animated else {
                страница.contentOffset.y = куда
                return
            }
            UIView.animate(withDuration: Motion.change, delay: 0,
                           options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]) {
                страница.contentOffset.y = куда
            }
        }

        /// Ближайшая прокрутка над полем — сама страница дневника.
        private func page(over view: UITextView) -> UIScrollView? {
            var выше = view.superview
            while let здесь = выше {
                if let scroll = здесь as? UIScrollView { return scroll }
                выше = здесь.superview
            }
            return nil
        }

        /// Последняя правка добавила буквы (P558): только она — «писали».
        /// Стёртые пустые строки под записью, перенос строки, вставленный
        /// снимок — не набор, и час до новой отметки времени от них не
        /// отсчитывается заново.
        private var typedLetters = false

        /// Пишут в конце записи: за курсором — только пустые строки, пробелы
        /// и вложения (P595). Прежде «в конце» значило — в самом последнем
        /// знаке поля, а запись часто кончается пустой строкой под курсором:
        /// тогда время не вставало с первой буквы, а набор не считался
        /// «писали», и время появлялось позже, посреди уже написанного.
        static func atEnd(_ storage: NSAttributedString, from location: Int) -> Bool {
            let ns = storage.string as NSString
            guard location <= ns.length else { return true }
            for i in location..<ns.length {
                let c = ns.character(at: i)
                if c == 10 || c == 32 || c == 9 || c == 0xFFFC { continue }
                return false
            }
            return true
        }

        /// Длина текста при прошлой правке — для следа диктовки (P1088).
        private var lastLength = 0
        /// Текст при прошлой правке — откуда началась тихая диктовка (P1092).
        private var lastText: NSString = ""
        /// Строка, которая была пустой, когда в неё начали писать (P1095):
        /// где она и когда. Первые слова диктовки иногда приходят как с
        /// клавиатуры — по ней видно, что строка начата ими.
        private var freshLine: (at: Int, when: Date)?

        /// Первый знак, где прежний текст и новый расходятся (P1092).
        private func changeStart(_ now: NSString) -> Int {
            var from = 0
            let common = min(lastText.length, now.length)
            while from < common, lastText.character(at: from) == now.character(at: from) { from += 1 }
            return from
        }

        /// Поле переписано из записи — запомнить его как «прежний текст»,
        /// чтобы первая правка после этого не казалась диктовкой (P1092).
        func remember(_ view: UITextView) {
            lastLength = view.textStorage.length
            lastText = NSString(string: view.textStorage.string)
        }
        /// Правку спрашивали через `shouldChangeTextIn` — значит, она с
        /// клавиатуры, вставка или подсказка, а не тихая диктовка (P1091).
        private var asked = false

        func textViewDidChange(_ view: UITextView) {
            if stampGhost != nil { placeGhost(view) }
            // След (P1088, P1101): сколько знаков пришло или ушло разом —
            // и пока строка диктовки запомнена (у автора по 368 слова на
            // миг пропадали, а в следе этого не было).
            let length = view.textStorage.length
            let marked = view.markedTextRange != nil
            if marked || abs(length - lastLength) > 1 {
                StampTrace.note("поле: \(length - lastLength >= 0 ? "+" : "")\(length - lastLength) зн."
                                + (marked ? ", временный текст" : "")
                                + (dictatedLine != nil ? ", строка диктовки" : ""))
            }
            let now = view.textStorage.string as NSString
            let from = changeStart(now)
            // Диктовка нынешнего iPhone (P1091, автор: «слова появляются
            // постепенно, по ходу речи»): слова ложатся в поле без
            // временного текста и без смены способа ввода, и мимо вопроса
            // «можно ли вписать» — поле узнавало о диктовке только по её
            // последней правке, в конце. Теперь: прибыло несколько знаков
            // разом, а вопроса не было — это диктовка; запомнить строку и
            // нарисовать время сразу.
            let grown = length - lastLength
            if !asked, !placing, grown > 1 {
                Self.spokenSeen = Date()
                StampTrace.note("диктовка: слова пришли без клавиатуры")
                // Где правка началась — по совпадающему началу прежнего и
                // нового текста (P1092): диктовка переписывает фразу целиком.
                let sel = view.selectedRange
                noteDictation(view, at: min(from, sel.location), end: NSMaxRange(sel))
            }
            // Правка легла в пустую строку — запомнить её начало (P1095).
            if !placing, from <= lastText.length {
                let was = lastText.lineRange(for: NSRange(location: from, length: 0))
                let old = lastText.substring(with: was)
                if old.allSatisfy({ $0 == " " || $0 == "\t" || $0 == "\u{00A0}" || $0 == "\n" }) {
                    freshLine = (was.location, Date())
                }
            }
            asked = false
            // Правка выше своей новой строки сдвинула её (P1474).
            if !placing, let at = freshRow, from < at { freshRow = at + grown }
            erasing = grown < 0
            lastLength = length
            lastText = now
            // Диктовка пишет — запомнить её строку; отпустила — время в
            // начало строки, если его там нет (P869).
            if Self.dictating(view), !placing {
                let sel = view.selectedRange
                if let marked = view.markedTextRange {
                    let from = view.offset(from: view.beginningOfDocument, to: marked.start)
                    let to = view.offset(from: view.beginningOfDocument, to: marked.end)
                    noteDictation(view, at: from, end: to)
                } else {
                    noteDictation(view, at: sel.location, end: NSMaxRange(sel))
                }
                checkDictationSoon()
            }
            let text = DiaryEditor.plain(view.attributedText)
            pushed = text
            parent.text = text
            if typedLetters, view.isFirstResponder,
               Self.atEnd(view.textStorage, from: view.selectedRange.location) {
                parent.onWrite?()
            }
            typedLetters = false
            if resolve != nil, DiaryEditor.hasLoosePicture(view.text) {
                // Строку-ссылку только что бросили или вписали — рисуем её
                // картинкой. Курсор остаётся примерно там, где был.
                StampTrace.note("поле переписано: ссылка стала картинкой")
                let at = view.selectedRange.location
                view.attributedText = DiaryEditor.styled(text, size: parent.size,
                                                         serif: parent.serif,
                                                         stamped: parent.stamped,
                                                         resolve: resolve)
                view.typingAttributes = DiaryEditor.body(parent.size, serif: parent.serif)
                view.selectedRange = NSRange(location: min(at, view.textStorage.length), length: 0)
                loadPhotos()
            } else {
                restyle(view)
            }
            leaveRowSoon()
            // Букву за отметкой поднимает уход со строки (P960), не правка.
            // Строка прибавилась — курсор мог уйти под клавиатуру.
            DispatchQueue.main.async { [weak self] in self?.showCaret(animated: false) }
        }

        /// Первая буква строки после отметки времени набирается заглавной.
        ///
        /// Не только при наборе: диктовка вставляет целую фразу разом, и её
        /// первая буква должна вести себя так же.
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange,
                      replacementText text: String) -> Bool {
            asked = true
            typedLetters = text.contains { !$0.isWhitespace && $0 != "\u{FFFC}" }
            // Диктовка пишет сама (P815): правка вместо неё и «нет» в ответ
            // сбивали ей место — слова ложились вокруг других слов, а первая
            // буква оставалась строчной. Букву поднимет `raiseFirst` потом.
            if Self.dictating(view) {
                noteDictation(view, at: range.location, end: NSMaxRange(range))
                return true
            }
            if let decided = keepObjectsApart(view, range, text) {
                asked = false
                return decided
            }
            // Время не ставится заранее (P1042, автор: «чтобы время
            // вставлялось после первой буквы» — тогда iPhone видит начало
            // строки и сам пишет с заглавной, как в Заметках; отменяет
            // отметку под курсором до первой буквы P711 и её мерцание P1039).
            // Одна буква с клавиатуры — время встаёт перед ней сразу (P403,
            // ниже). Слово или фраза разом (диктовка, подсказка, росчерк) —
            // поле их не трогает: строка запоминается, время встаёт в её
            // начало, когда с неё уйдут.
            if range.length == 0, (text as NSString).length > 1,
               text.contains(where: { !$0.isWhitespace && $0 != "\u{FFFC}" }),
               Self.atEnd(view.textStorage, from: range.location) {
                noteDictation(view, at: range.location, end: NSMaxRange(range))
                return true
            }
            // Первая буква в новой строке под записью — и только тогда
            // перед ней встаёт время (P403). Буква — заглавная.
            // Только с чистой строки и только буквой: пробел и продолжение
            // начатой строки отметку не зовут (P528) — в P520 пробел после
            // паузы перебрасывал текст на новый абзац с отметкой.
            // Строка чистая — перед курсором начало записи или перевод строки;
            // после курсора — ничего, кроме пустых строк и вложений (P595).
            if range.length == 0, Self.atEnd(view.textStorage, from: range.location),
               let first = text.first, !first.isWhitespace, !text.contains("\u{FFFC}"),
               range.location == 0
                || (view.textStorage.string as NSString).character(at: range.location - 1) == 10,
               (text as NSString).length == 1,
               let stamp = parent.takeStamp?() {
                let piece = stamp + String(first).uppercased() + String(text.dropFirst())
                view.textStorage.replaceCharacters(
                    in: range,
                    with: NSAttributedString(string: piece,
                                             attributes: DiaryEditor.body(parent.size, serif: parent.serif)))
                view.selectedRange = NSRange(location: range.location + (piece as NSString).length, length: 0)
                textViewDidChange(view)
                return false
            }
            // Одна буква с клавиатуры. Слово целиком (росчерк, подсказка)
            // поле принимает как есть и поднимает букву потом (P815).
            guard parent.stamped, (text as NSString).length == 1,
                  let first = text.first, first.isLowercase else { return true }
            let before = (view.text as NSString).substring(to: range.location)
            guard let line = before.components(separatedBy: .newlines).last,
                  line.range(of: #"^\d{2}:\d{2}( [AP]M)?( \d{2}\.\d{2}\.\d{2})?[  ]+$"#,
                             options: .regularExpression) != nil
            else { return true }

            let upper = String(first).uppercased() + String(text.dropFirst())
            // Правка — в самом тексте поля, а не заменой всего текста:
            // иначе снимки в нём превратились бы в знаки-заместители.
            view.textStorage.replaceCharacters(in: range, with: upper)
            let after = range.location + (upper as NSString).length
            view.selectedRange = NSRange(location: after, length: 0)
            let now = DiaryEditor.plain(view.attributedText)
            pushed = now
            parent.text = now
            asked = false
            restyle(view)
            return false
        }

        // MARK: - Вложение — своя строка (P392)

        /// Снимок, точка, голос или файл в поле (знак вложения с нашей
        /// меткой).
        private func isObject(_ i: Int, in storage: NSTextStorage) -> Bool {
            guard i >= 0, i < storage.length,
                  (storage.string as NSString).character(at: i) == 0xFFFC else { return false }
            return storage.attribute(DiaryEditor.photoKey, at: i, effectiveRange: nil) != nil
                || storage.attribute(DiaryEditor.lineKey, at: i, effectiveRange: nil) != nil
        }

        /// В строке есть вложение и есть буквы: так быть не должно.
        static func mixed(_ s: NSString, objects: Set<Int>, in para: NSRange) -> Bool {
            var object = false, letters = false
            for i in para.location..<NSMaxRange(para) {
                if objects.contains(i) { object = true; continue }
                let c = s.character(at: i)
                if c != 32, c != 10, c != 13, c != 9, c != 0xA0 { letters = true }
            }
            return object && letters
        }

        /// Одно вложение — одна строка (P392). Вложение не стирается
        /// клавишей и не заменяется набранным — только крестиком. Буквы,
        /// набранные в строке вложения, уходят своей строкой — над ним, если
        /// курсор стоял перед ним, и под ним, если после. Стереть перевод
        /// строки так, чтобы текст въехал в строку вложения, нельзя. Прежде
        /// снимок под курсором заменялся набранным, а в строку с точкой можно
        /// было дописывать — хотя перенесённая точка встаёт своей строкой.
        /// `nil` — правка обычная, решает поле.
        private func keepObjectsApart(_ view: UITextView, _ range: NSRange, _ text: String) -> Bool? {
            // Диктовка ставит свой временный знак — его не трогаем (P197).
            guard !text.contains("\u{FFFC}") else { return nil }
            let storage = view.textStorage
            let old = storage.string as NSString
            guard NSMaxRange(range) <= old.length else { return nil }
            var objects = Set<Int>()
            for i in 0..<old.length where old.character(at: i) == 0xFFFC && isObject(i, in: storage) {
                objects.insert(i)
            }
            guard !objects.isEmpty else { return nil }
            if objects.contains(where: { NSLocationInRange($0, range) }) { return false }
            // Строка, где вложение уже стоит посреди слов (записи до этого
            // правила), правится как раньше — только само вложение не
            // стирается.
            if Self.mixed(old, objects: objects, in: old.paragraphRange(for: range)) { return nil }
            let added = text as NSString
            let new = old.replacingCharacters(in: range, with: text) as NSString
            let shift = added.length - range.length
            let moved = Set(objects.map { $0 >= NSMaxRange(range) ? $0 + shift : $0 })
            let touched = new.paragraphRange(for: NSRange(location: range.location, length: added.length))
            guard Self.mixed(new, objects: moved, in: touched) else { return nil }
            // Стирали — и текст въехал бы в строку вложения: не стираем.
            guard added.length > 0, range.length == 0 else { return false }
            let para = old.paragraphRange(for: NSRange(location: range.location, length: 0))
            let first = objects.filter { NSLocationInRange($0, para) }.min() ?? para.location
            var end = NSMaxRange(para)
            if end > para.location, old.character(at: end - 1) == 10 { end -= 1 }
            let at: Int, piece: String, caret: Int
            if range.location <= first {
                at = para.location
                piece = text + "\n"
                caret = at + added.length
            } else {
                at = end
                // Пишут за вложением, стоящим последним в записи: своя строка
                // — и, как всякая новая строка в конце, с отметкой времени
                // (P591; прежде отметку здесь обходили).
                var typed = text
                if at == old.length, let first = text.first, !first.isWhitespace,
                   let stamp = parent.takeStamp?() {
                    typed = stamp + String(first).uppercased() + String(text.dropFirst())
                }
                piece = "\n" + typed
                caret = at + 1 + (typed as NSString).length
            }
            storage.replaceCharacters(in: NSRange(location: at, length: 0),
                                      with: NSAttributedString(string: piece,
                                                               attributes: DiaryEditor.body(parent.size, serif: parent.serif)))
            view.selectedRange = NSRange(location: min(caret, storage.length), length: 0)
            textViewDidChange(view)
            return false
        }

        /// Чем поле оформлено: шрифт и текст (P664).
        func key(_ view: UITextView) -> String {
            "\(parent.size)|\(parent.serif)|" + (view.text ?? "")
        }

        /// Перекрасить отметки времени, не сдвинув курсор.
        ///
        /// Краска кладётся на тот же текст, а не заменяет его новым: замена
        /// выдёргивала у диктовки её временный знак, и в записи оставалось
        /// «OBJ» (решение P197). Заодно курсор и выделение не трогаются.
        /// Какой шрифт где должен быть: текст, отметка времени, место (P856).
        /// Сличается метка краски, а не сам шрифт (P868): шрифт у знаков,
        /// которых в нём нет, iPhone подменяет сам.
        struct Paint {
            let body: String?
            let stamp: String
            let place: String?

            /// Строка уже окрашена как надо — трогать её незачем.
            func fits(_ storage: NSTextStorage, line: NSRange, stamp: NSRange?, place: NSRange?) -> Bool {
                guard NSMaxRange(line) <= storage.length else { return false }
                let ns = storage.string as NSString
                var right = true
                storage.enumerateAttribute(DiaryEditor.paintKey, in: line, options: []) { value, range, stop in
                    // Вложения и перевод строки — не в счёт.
                    let piece = ns.substring(with: range)
                    if piece.allSatisfy({ $0 == "\u{FFFC}" || $0.isNewline }) { return }
                    let have = value as? String
                    let want: String?
                    if let place, NSIntersectionRange(range, place).length > 0 {
                        want = NSEqualRanges(NSUnionRange(range, place), place) ? self.place : nil
                    } else if let stamp, NSIntersectionRange(range, stamp).length > 0 {
                        want = NSEqualRanges(NSUnionRange(range, stamp), stamp) ? self.stamp : nil
                    } else {
                        want = body
                    }
                    // Новая буква приходит без метки: свою метку iPhone в
                    // шрифт набора не переносит (P991). Шрифт у неё тот же,
                    // что у записи, — значит, окрашена верно. Прежде строку
                    // под курсором перекрашивали после каждой буквы, и
                    // клавиатура теряла буквы (замеры автора по 316:
                    // «краска: строк 1» после каждой правки).
                    if have == nil, want != nil,
                       let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont,
                       DiaryEditor.paint(font) == want { return }
                    if have == nil || have != want { right = false; stop.pointee = true }
                }
                return right
            }
        }

        func restyle(_ view: UITextView) {
            // Посреди диктовки краску не трогаем (P815) — докрасится, когда
            // она отпустит поле.
            guard !Self.dictating(view) else { return }
            let text = view.text ?? ""
            let now = key(view)
            guard now != styledKey else {
                setTyping(view)
                return
            }
            styledKey = now
            let ns = text as NSString
            let body = DiaryEditor.body(parent.size, serif: parent.serif)
            let stampLook = DiaryEditor.stampLook(parent.size)
            let look = Paint(body: body[DiaryEditor.paintKey] as? String,
                            stamp: stampLook[DiaryEditor.paintKey] as? String ?? "",
                            place: DiaryEditor.placeLook(parent.size)[DiaryEditor.paintKey] as? String)
            let storage = view.textStorage
            // Краска кладётся только на строки, где она не та (P856). Прежде
            // каждая буква перекрашивала всё поле разом, и iPhone на миг
            // терял место курсора: набранная буква оказывалась справа от
            // него, следующая ложилась перед ней — почти на каждой строке.
            // Отметка ищется в начале каждой строки — так же, как при
            // первой раскраске поля.
            var stale: [(line: NSRange, stamp: NSRange?, place: NSRange?)] = []
            var start = 0
            while start < ns.length {
                let line = ns.lineRange(for: NSRange(location: start, length: 0))
                let place = parent.stamped ? DiaryEditor.placeRange(in: ns, line: line) : nil
                var stamp: NSRange?
                if parent.stamped, let m = DiaryEditor.stamp.firstMatch(in: text, range: line),
                   m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound {
                    stamp = m.range(at: 1)
                }
                // Время есть, а слов за ним ещё нет, и отметкой оно не
                // окрашено: время назвали голосом (P1464). Подождать слов —
                // иначе следующая фраза диктовки ложится бледной, как время.
                if let mark = stamp, !Self.lineHasText(ns, from: NSMaxRange(mark)),
                   (storage.attribute(DiaryEditor.paintKey, at: mark.location,
                                      effectiveRange: nil) as? String) != look.stamp {
                    stamp = nil
                }
                if !look.fits(storage, line: line, stamp: stamp, place: place) {
                    stale.append((line, stamp, place))
                }
                guard line.length > 0 else { break }
                start = line.location + line.length
            }
            if !stale.isEmpty {
                storage.beginEditing()
                for item in stale {
                    storage.addAttributes(body, range: item.line)
                    if let place = item.place {
                        storage.addAttributes(DiaryEditor.placeLook(parent.size), range: place)
                    }
                    if let stamp = item.stamp {
                        storage.addAttributes(stampLook, range: stamp)
                    }
                }
                storage.endEditing()
            }
            setTyping(view)
        }

        /// Шрифт набора — только если он не тот (P881). Прежде он ставился
        /// заново после каждой буквы, и клавиатура иногда теряла заглавную
        /// после точки: смена шрифта набора сбрасывает ей подсказку регистра.
        /// Сличается сам шрифт, а не метка `paintKey` (P991): свою метку
        /// iPhone в шрифт набора не переносит, и по замерам автора шрифт
        /// набора сменялся после каждой буквы — сбивал набор и диктовку.
        func setTyping(_ view: UITextView) {
            let body = DiaryEditor.body(parent.size, serif: parent.serif)
            let now = (view.typingAttributes[.font] as? UIFont).map(DiaryEditor.paint)
            let want = (body[.font] as? UIFont).map(DiaryEditor.paint)
            if now != want {
                StampTrace.note("шрифт набора сменён")
                view.typingAttributes = body
            }
        }
    }
}
