import SwiftUI
import Photos

/// Вкладка «Дневник»: как прошло, заголовок дня и свободный текст.
///
/// Набрана засечным шрифтом на тёплой бумаге — в отличие от плана. Это разные
/// занятия: план разглядывают, дневник читают.
struct DiaryView: View {

    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell
    @State private var health: String?
    /// Превью из полоски, которое несут, и где палец (P380).
    @State private var stripCarry: Int?
    @State private var stripSpot: CGPoint = .zero
    /// Крестик у вложения в тексте нажат — сперва вопрос (P456).
    /// Снимки сегодняшнего дня из галереи — предложением в ленте (P538).

    /// На ступень крупнее прежних 15,5 и растёт с настройкой (P274).
    static var size: CGFloat { 16.5 * Prefs.textScale }
    static var leading: CGFloat { size * 0.24 }

    var body: some View {
        page
    }

    @Environment(\.handDesk) private var hand

    private var page: some View {
        DiaryPage(
            hand: hand.map { AnyView(HandPart(desk: $0)) },
            tasks: store.tasks,
            answer: { store.answers[$0] ?? "" },
            isPast: Calendar.current.startOfDay(for: store.date) < DayStore.today(),
            isFuture: store.isFuture,
            setAnswer: { store.answers[$0] = $1 },
            title: $store.diaryTitle,
            text: $store.diaryText,
            editable: store.canEditDiary,
            // Будущий день: текста дневника ещё нет, а нижняя строка живёт —
            // вложения с неё несут в план (P994).
            stripEditable: store.canEditStrip,
            // Касание по тексту будущего дня — новое дело в плане, с курсором
            // (P1063, вместо слов «день не наступил», P424: тестировщик решил,
            // что и план не пишется). Нижнюю строку оно не закрывает (P994).
            onClosedTap: store.isFuture ? {
                guard store.canEditPlan else { return shell.closed(store.closedReason) }
                shell.asks.newTask += 1
            } : nil,
            onEmptyTap: !store.isFuture ? {
                guard store.canEditDiary else { return shell.closed(store.closedReason) }
                DiaryEditor.active?.focusEnd()
            } : nil,
            inCloud: store.away.contains(.diary),
            weather: store.weather,
            // Полоска одна на всю страницу (P408) и лежит в файле дневника
            // (P961).
            photos: store.photos.map(store.photoURL),
            points: store.photos.map { Diary.isPoint($0) ? Geo.point(in: $0) : nil },
            resolve: store.photoURL,
            onOpenPhoto: { i in
                // Точка из ленты — карта на ней (P588).
                let links = store.photos
                if links.indices.contains(i), Diary.isPoint(links[i]), let point = Geo.point(in: links[i]) {
                    return shell.showPoint(point)
                }
                shell.overlays.openedPhoto = .init(index: i)
            },
            // Брошенный в текст снимок отметку времени не ставит — это
            // знает само поле записи (P362).
            takeStamp: { store.takeStamp() },
            peekStamp: { store.peekStamp() },
            onWrite: { store.noteWriting() },
            onOpenInline: { link in
                shell.overlays.openedPhoto = .init(index: -1, url: store.photoURL(link), link: link)
            },
            onOpenPoint: { shell.showPoint($0) },
            onEditing: {
                // Где пишут — там «где был» (P402, P408).
                if $0 { shell.tab = .diary }
            },
            // Снимок, отпущенный внизу страницы, — в конец записи (P272, P620).
            onReturnPhoto: { link in
                store.moveToEnd(link)
                shell.say(T("Снимок — в конце записи", "Photo moved to the end of the entry"))
            },
            // Точка из текста — в заголовок и обратно (P358).
            onPointToTitle: { line in
                store.diaryTitle = DiaryPage.title(Geo.stripped(store.diaryTitle),
                                                   keeping: store.diaryTitle + " " + line)
            },
            onPointFromTitle: { line in
                store.pointFromTitle(line)
            },
            health: health,
            // Касание по строке «Здоровья» — она ложится в запись (P378).
            onHealth: store.canEditDiary ? { line in store.addHealthLine(line) } : nil,
            onStripCarry: { carryStrip($0, $1, $2) },
            stripCarried: stripCarry,
            onRemovePhoto: { i, delete in
                shell.say(store.removeAttachment(at: i, delete: delete))
            },
            onAnswering: { if $0 != nil { shell.tab = .diary } },
            planTarget: store.canEditPlan ? { PlanZones.task(at: $0, tasks: store.tasks) } : nil,
            onPlanHover: { hover($0, photo: $1) },
            onToPlan: { piece, task in store.textToPlan(piece, under: task) },
            planEventTarget: store.canEditPlan ? { spot in
                let mark = PlanZones.event(at: spot, tasks: store.tasks)
                if shell.eventHover != mark?.key { shell.eventHover = mark?.key }
                return mark
            } : nil,
            onToPlanEvent: { piece, mark in store.textToEvent(piece, underEvent: mark) },
            // Вопрос уже задан у самого крестика (P556): второй такой же
            // после «Удалить файл» не нужен (P561 — автор видел два подряд).
            onDeleteAttachment: { deleteFromText($0, delete: true) })
        // Взятое из полоски — над пальцем, в синей рамке (P380): рисуется
        // поверх полосы у низа экрана, а не на странице под ней (P545,
        // `StripGhostLayer`).
        .task(id: store.date) { health = await HealthDay.summary(for: store.date) }
        .onReceive(NotificationCenter.default.publisher(for: HealthDay.note)) { _ in
            Task { health = await HealthDay.summary(for: store.date) }
        }
        .onChange(of: store.diaryTitle) { _, _ in store.scheduleSave() }
        .onChange(of: store.answers) { _, _ in
            // Снимок, перенесённый в ответ, уходит из полоски (P407).
            store.settlePhotos()
            store.scheduleSave()
        }
        .onChange(of: store.diaryText) { _, _ in
            store.settlePhotos()
            store.scheduleSave()
        }
    }
}

extension DiaryView {

    /// Превью из полоски несут (P380): над полем записи текст расступается
    /// там, куда оно ляжет; над полоской — встанет на место соседа.
    fileprivate func carryStrip(_ i: Int, _ phase: Lift, _ spot: CGPoint) {
        let links = store.photos
        // В будущем дне текст дневника закрыт, но вложение с нижней строки
        // можно унести под дело или событие плана (P994).
        guard store.canEditStrip, links.indices.contains(i) else { return }
        let intoText = store.canEditDiary
        let link = links[i]
        let line = Diary.line(link)
        let overStrip = StripZones.strip.map { spot.y >= $0.minY - 8 } ?? false
        // Над событием Календаря — встанет под него; иначе над планом — под
        // дело, в ряд (P408, P409, P588). Любое вложение: снимок, точка,
        // голос, файл (P647). Событие — первым: дела и события стоят
        // вперемешку, и ближнее дело выше пальца перехватывало перенос.
        let overEvent = overStrip || !store.canEditPlan
            ? nil : PlanZones.event(at: spot, tasks: store.tasks)
        let overTask = overStrip || overEvent != nil || !store.canEditPlan
            ? nil : PlanZones.task(at: spot, tasks: store.tasks)
        // У краёв страница едет к пальцу (P409) — но только когда палец
        // ушёл с полоски (P531): полоска сама лежит у нижнего края, и на
        // длинной записи страница уезжала от одного долгого нажатия,
        // унося превью под нижнюю строку.
        func follow() {
            guard !overStrip, intoText else {
                DiaryEditor.active?.stopFollowingStrip()
                return
            }
            DiaryEditor.active?.followStrip(at: spot) { [self] in
                carryStrip(i, .moved(.zero), stripSpot)
            }
        }
        switch phase {
        case .began:
            // Подержали — пока только крестик (P720); копия над пальцем —
            // когда повели, как в тексте записи.
            DiaryEditor.active?.holdPage(true)
            stripSpot = spot
        case .moved:
            if stripCarry == nil {
                Feel.lift()
                stripCarry = i
                // Под пальцем той же точкой, где взяли (P1314).
                let cell = StripZones.cells[i]
                let grab = cell.map { CGSize(width: $0.midX - stripSpot.x, height: $0.midY - stripSpot.y) } ?? .zero
                StripGhost.shared.show(store.photos[i], at: spot, grab: grab)
            }
            stripSpot = spot
            StripGhost.shared.spot = spot
            follow()
            hover(overTask, photo: true)
            if shell.eventHover != overEvent?.key { shell.eventHover = overEvent?.key }
            if overTask != nil || overEvent != nil {
                DiaryEditor.active?.carryOut()
            } else if overStrip || !intoText {
                DiaryEditor.active?.carryOut()
            } else {
                DiaryEditor.active?.carryIn(line, at: CGPoint(x: spot.x, y: spot.y))
            }
        case .ended:
            DiaryEditor.active?.holdPage(false)
            DiaryEditor.active?.stopFollowingStrip()
            hover(nil, photo: false)
            shell.eventHover = nil
            if let task = overTask, spot != .zero {
                DiaryEditor.active?.carryOut()
                if Diary.isPoint(link) {
                    store.stripPointToPlan(link, under: task)
                } else {
                    store.stripPhotoToPlan(link, under: task)
                }
                Feel.thud()
            } else if let mark = overEvent, spot != .zero {
                DiaryEditor.active?.carryOut()
                store.stripToEvent(link, underEvent: mark)
                Feel.thud()
            } else if overStrip || spot == .zero {
                DiaryEditor.active?.carryOut()
                if let to = StripZones.nearest(to: spot, count: links.count), to != i, spot != .zero {
                    store.movePhoto(from: i, to: to)
                    Feel.light()
                }
            } else if intoText, DiaryEditor.active?.carryEnd(landing: { StripGhost.shared.land(on: $0) }) == true {
                Feel.thud()
            }
            stripCarry = nil
            stripSpot = .zero
            StripGhost.shared.drop()
        case .cancelled:
            DiaryEditor.active?.holdPage(false)
            DiaryEditor.active?.stopFollowingStrip()
            hover(nil, photo: false)
            shell.eventHover = nil
            DiaryEditor.active?.carryOut()
            stripCarry = nil
            stripSpot = .zero
            StripGhost.shared.drop()
        }
    }

    /// Над каким делом несут (P409): план обводит его и раздвигает строки.
    fileprivate func hover(_ id: UUID?, photo: Bool) {
        let next = id.map { Shell.PlanHover(id: $0, photo: photo) }
        guard shell.planHover != next else { return }
        withAnimation(.easeOut(duration: Motion.tap)) { shell.planHover = next }
        if next != nil { Feel.tick() }
    }

    /// Крестик у снимка в записи → «удалить файл» (P409): снимок уходит из
    /// записи, а файл — в корзину на 30 дней, как из полоски (P371).
    fileprivate func deleteFromText(_ link: String, delete: Bool) {
        let said = store.deleteFromDiary(link, delete: delete)
        if !said.isEmpty { shell.say(said) }
    }

}

/// Страница дневника.
///
/// Одна и та же и для открытого дня, и для соседних. Это не изящество, а
/// необходимость: стоит им разойтись хоть на строку — и при перелистывании
/// текст на открывающейся странице прыгает.
struct DiaryPage: View {

    /// Полоса пера над записью (P1330, iPad): у открытого листа — холст,
    /// у соседнего — картинка из тех же штрихов.
    var hand: AnyView? = nil
    @Environment(\.penAsleep) private var asleep
    let tasks: [PlanRow]
    let answer: (String) -> String
    /// День прошёл (P1012): в «Итогах дня» — только дела с ответом.
    var isPast = false
    /// День не наступил (P1055): «Итогов дня» нет — рано спрашивать.
    var isFuture = false
    var setAnswer: ((String, String) -> Void)?
    @Binding var title: String
    @Binding var text: String
    var editable = true
    /// Нижнюю строку можно править и там, где текст закрыт, — в будущем
    /// дне (P994). У соседних страниц — нет.
    var stripEditable = false
    /// Касание по закрытому тексту будущего дня (P424) — только над
    /// текстом, не над нижней строкой (P994).
    var onClosedTap: (() -> Void)? = nil
    /// Касание по пустому месту под записью дня, где пишут (P1110).
    var onEmptyTap: (() -> Void)? = nil
    private var stripOn: Bool { editable || stripEditable }
    /// Файл дневника лежит в iCloud и ещё не скачан: страница пуста не
    /// потому, что день пуст (решение P182).
    var inCloud = false
    /// Погода, когда отмечено место: бледной строкой над страницей (P208).
    var weather: String?
    /// Фотографии дня. Стоят над текстом, под заголовком (P200).
    var photos: [URL?] = []
    /// Точки в ленте (P588) — по местам ряда.
    var points: [GeoPoint?] = []
    /// Предложенные снимки дня в конце ленты (P538) — и есть ли они.
    /// Где лежат снимки, стоящие посреди текста (P204).
    var resolve: ((String) -> URL?)?
    var onOpenPhoto: ((Int) -> Void)?
    /// Возвращает `true`, если приложение поставило отметку времени: тогда
    /// курсор переезжает за неё.
    var takeStamp: (() -> String?)? = nil
    /// Время надиктованной строки, без пометки «писали» (P1073).
    var peekStamp: (() -> String?)? = nil
    var onWrite: (() -> Void)? = nil
    /// Касание по снимку посреди текста (P216) и по точке (P213).
    var onOpenInline: ((String) -> Void)?
    var onOpenPoint: ((GeoPoint) -> Void)?
    var onEditing: ((Bool) -> Void)?
    var onReturnPhoto: ((String) -> Void)?
    /// Точку перенесли из текста в заголовок дня — и обратно (P358).
    var onPointToTitle: ((String) -> Void)?
    var onPointFromTitle: ((String) -> Void)?
    /// День из «Здоровья» (P378) — слева в верхней строке, где пусто.
    var health: String? = nil
    var onHealth: ((String) -> Void)? = nil
    /// Превью из полоски несут своим жестом — в текст или на место соседа
    /// в полоске (P380).
    var onStripCarry: ((Int, Lift, CGPoint) -> Void)? = nil
    var stripCarried: Int? = nil
    /// Крестик у подержанного превью (P432): убрать со страницы или
    /// удалить в корзину — тот же вопрос, что у открытого снимка.
    var onRemovePhoto: ((Int, Bool) -> Void)? = nil
    @State private var removing: Int?
    /// В каком деле «Как прошло?» пишут — туда встаёт «место» (P407).
    var onAnswering: ((String?) -> Void)? = nil
    /// Снимок или точку из записи несут в план (P409).
    var planTarget: ((CGPoint) -> UUID?)? = nil
    var onPlanHover: ((UUID?, Bool) -> Void)? = nil
    var onToPlan: ((String, UUID) -> Bool)? = nil
    /// Событие Календаря под пальцем и вложение под него (стадия 3).
    var planEventTarget: ((CGPoint) -> DayEvents.Mark?)? = nil
    var onToPlanEvent: ((String, DayEvents.Mark) -> Bool)? = nil
    /// Крестик у снимка в записи → «удалить файл» (P409).
    var onDeleteAttachment: ((String) -> Void)? = nil


    /// Курсор в заголовке (P425): поле теперь UIKit, со своей приставкой.
    @State private var titleFocused = false

    /// Дело, на которое сейчас отвечают в «Как прошло?».
    @State private var askingAt: String?

    /// Поднимается по «Вводу» в заголовке: ввод переходит к тексту записи.
    @State private var toText = false

    /// Точка заголовка, у которой сейчас крестик (P362).
    @State private var armedPoint: String?

    private let size = DiaryView.size

    var body: some View {
        // Верхней строки больше нет (P406): стрелки шага — на корешке
        // «Дневник», погоды в дневнике нет, «Здоровье» и вложения — внизу
        // страницы и едут вместе с ней.
        page
    }

    /// Низ страницы: «Здоровье» строкой и полоска вложений (P406).
    /// На сколько погода и шаги опущены в место под концом записи (P1174).
    static let footerDrop: CGFloat = 34

    @ViewBuilder private var footer: some View {
        // Одной колонкой (P624): ряд, что опускается к «＋», — один на всех;
        // прежде погода и шаги сдвигались каждая отдельно и ложились друг на друга.
        VStack(alignment: .leading, spacing: 0) {
            // Погода дня — строкой внизу страницы, над вложениями, как в
            // Diarium (P406, P408).
            if let weather, Prefs.weatherOn {
                Label(Prefs.weatherText(weather), systemImage: "cloud.sun")
                    .font(Look.sans(12.5))
                    .foregroundStyle(Look.inkFaint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 16)
                    .padding(.trailing, 16 + KeyboardBar.attachHeight)
                    .padding(.top, 6)
            }
            if let health = shownHealth {
                Label(health, systemImage: "heart")
                    .font(Look.sans(12))
                    .foregroundStyle(Look.inkFaint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 16)
                    .padding(.trailing, 16 + KeyboardBar.attachHeight)
                    .padding(.top, 6)
                    .contentShape(Rectangle())
                    .onTapGesture { onHealth?(health) }
                    .accessibilityHint(T("Касание — записать в дневник", "Tap to add to the diary"))
            }
    
        }
    }

    /// Дневник — нижняя часть страницы дня, без своей прокрутки: страница
    /// едет целиком, план и дневник вместе (P408). Короткая запись —
    /// погода, «Здоровье» и полоска всё равно внизу экрана; длинная — под
    /// ней и уходят вниз вместе со страницей.
    private var page: some View {
        VStack(spacing: 0) {
            if let hand { hand }
            VStack(alignment: .leading, spacing: 0) {
                if inCloud {
                    Text(T("Запись этого дня ещё едет из iCloud — появится, как только доедет.",
                   "This day’s entry is still on its way from iCloud — it will appear once it arrives."))
                        .font(Look.serif(size - 1))
                        .foregroundStyle(Look.inkFaint)
                        .padding(.bottom, 12)
                }
                // «Как прошло?» можно выключить в настройках (P290); в
                // бесплатной части — тоже, по её трём делам (P1306).
                if Prefs.askOn, !asked.isEmpty { askBlock }
                titleField
                textField
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            // Поверх — чтобы касание не съело поле записи под ним (P424).
            .overlay {
                if let onClosedTap {
                    Color.black.opacity(0.001).onTapGesture(perform: onClosedTap)
                }
            }
            // Режим письма (P1333): набранная часть не правится, но видна
            // без кальки — под рукописью её печатный текст (P1345).
            .modifier(PenAsleep(on: asleep, look: .open))
            // Погода и лента превью — всегда видны внизу экрана, над строкой
            // кнопок, как в Diarium (P574): пока между последними словами
            // записи и лентой есть пять строк, лента стоит внизу; запись
            // длиннее — лента уезжает вниз вместе со страницей, и пять строк
            // под словами остаются (P592). Пустые строки, что уже стоят в
            // конце записи (новая строка под отметку времени), входят в эти
            // пять: прежде они прибавлялись к ним, и выходило около восьми.
            // Есть вложения — под текстом не меньше одной пустой строки до них
            // (P649); нет — прежние пять строк для письма (P592).
            // Низ страницы под записью — одной калькой до самого низа, и под
            // строкой разделов (P1345, автор по 442: «страница разделена на
            // белые и не белые полосы»): прежде калька лежала на каждой части
            // отдельно — на вложениях, погоде, — а промежутки между ними
            // оставались голыми.
            VStack(spacing: 0) {
                Spacer(minLength: photos.isEmpty ? gapBelowText : size * 1.45)
                // Вложения без дела — у низа страницы, над погодой и шагами, рядами
                // по четыре (P649, сборка C): текст растёт — пустое место над ними
                // сокращается, а сами они стоят; когда до них остаётся одна
                // строка, текст выталкивает их вниз. Полосы под погодой нет (P640).
                if !photos.isEmpty {
                    PhotoStrip(photos: photos, points: points, onOpen: onOpenPhoto,
                               onCarry: stripOn ? onStripCarry : nil,
                               carried: stripCarried,
                               onRemove: stripOn && onRemovePhoto != nil ? { removing = $0 } : nil)
                        .modifier(RemoveQuestion(
                            asking: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            act: { delete in
                                if let i = removing { onRemovePhoto?(i, delete) }
                                removing = nil
                            }))
                        .background(Color.clear
                            // Полоска одна на страницу (P408): по ней узнают
                            // «назад в полоску» и дневник, и план. Без пересчёта
                            // на каждом кадре свайпа вбок (P833). Ленты нет — нет
                            // и места, куда возвращать (P547).
                            .trackFrame(appear: { frame in
                                            if stripOn { StripZones.strip = frame; PlanZones.strip = frame }
                                        },
                                        change: { now in
                                            if stripOn { StripZones.strip = now; PlanZones.strip = now }
                                        },
                                        gone: { if stripOn { StripZones.strip = nil; PlanZones.strip = nil } })
                        )
                }
                // Погода и шаги — вровень с «＋», слева от него, над калькой
                // (P1174, автор по 396: «шаги и погода задраны выше, чем надо»):
                // низ строки — у низа «＋», на 12 точек над нижней строкой
                // (`DaySheet.stripRoom` 46 минус 34). Прежде (P1151) — над
                // всем местом «＋»; ещё раньше (P619) опускались под «＋» и с
                // калькой ниже (P1125) уходили под неё.
                footer
                    // Строки нет — опускать нечего: пустому месту отступ вверх
                    // не нужен.
                    .padding(.bottom, (weather != nil && Prefs.weatherOn) || shownHealth != nil ? -Self.footerDrop : 0)
        
            }
            .modifier(PenAsleep(on: asleep, mark: true, below: 400))
        }
        // И пустое место под текстом будущего дня (P1090, автор по 363:
        // «дела пишутся, только если нажать ближе к заголовку дня; внизу и
        // посередине экран не реагирует») — прежде касание ловила только
        // полоса заголовка и строк записи. Снизу, под вложениями и «＋»:
        // их касания остаются их.
        .background {
            if let onClosedTap {
                Color.black.opacity(0.001).onTapGesture(perform: onClosedTap)
            } else if let onEmptyTap {
                // Пустое место под записью — курсор в её конец (P1110).
                Color.black.opacity(0.001).onTapGesture(perform: onEmptyTap)
            }
        }
    }

    /// Строка «Здоровья» вверху — пока её нет в тексте записи (P1136):
    /// касание кладёт её в текст строкой «♥ …», и вверху она уходит, чтобы не
    /// было двух одинаковых. Стёрли строку из текста — вернулась.
    private var shownHealth: String? {
        guard let health else { return nil }
        let kept = text.components(separatedBy: "\n").contains { $0.hasPrefix("♥ ") }
        return kept ? nil : health
    }

    /// Сколько места оставить под последними словами записи до ленты: пять
    /// строк, считая пустые строки, которыми запись уже кончается (P592).
    private var gapBelowText: CGFloat {
        let line = size * 1.45
        let empty = text.reversed().prefix { $0 == "\n" || $0 == " " }.filter { $0 == "\n" }.count
        return max(0, line * 5 - CGFloat(empty) * line)
    }

    /// Дела в «Итогах дня». Пока день не кончился — три первых дела; день
    /// прошёл — только те из них, на которые ответили (P1012, автор: «на
    /// следующий день, когда карточка уходит в прошлое, видна только та
    /// строка, которая прокомментирована; остальные не нужны»). Ответов
    /// нет — нет и заголовка. Строку, которую сейчас правят, не прячем.
    private var asked: [PlanRow] {
        guard !isFuture else { return [] }
        let first = Array(tasks.filter { !$0.text.isEmpty }.prefix(3))
        guard isPast else { return first }
        return first.filter {
            askingAt == $0.text || !answer($0.text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // MARK: - Как прошло

    /// Три первых дела, по строке на каждое (решение P30). Ответ пишется
    /// прямо в той же строке, за двоеточием, и, дойдя до края, продолжается
    /// с начала следующей — во всю ширину, как в тетради (решение P185).
    private var askBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Не вопрос, а заголовок: вопросы раздражают (P452).
            Text(T("Итоги дня", "How the day went"))
                .font(Look.serif(size))
                .foregroundStyle(Look.hint)
                .frame(height: size * 1.6, alignment: .leading)

            ForEach(asked, id: \.id) { task in
                askRow(task)
            }
        }
        .padding(.bottom, 12)
    }

    /// Название дела в «Как прошло?» — в одну строку, не шире восьми
    /// десятых строки (P406; прежде шести десятых — обрывалось на середине);
    /// длиннее — обрезано многоточием (P23, P36). Заголовок
    /// и три дела — четыре строки, сколько бы ни было в названиях (P397:
    /// длинное название переносилось, и блок вырастал до семи строк).
    static func short(_ text: String, width: CGFloat) -> String {
        let font = AskLine.font
        func wide(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        guard wide(text + ":") > width else { return text + ":" }
        var cut = text
        while !cut.isEmpty, wide(cut + "…:") > width { cut.removeLast() }
        return cut.trimmingCharacters(in: .whitespaces) + "…:"
    }

    private func askRow(_ task: PlanRow) -> some View {
        AskLine(label: Self.short(Geo.stripped(task.text),
                                  width: (AppWindow.page.width - 40) * 0.8),
                answer: Binding(get: { answer(task.text) },
                                set: { setAnswer?(task.text, $0) }),
                editable: editable && setAnswer != nil,
                typing: askingAt == task.text,
                onBegin: {
                    askingAt = task.text
                    onAnswering?(task.text)
                },
                onDone: {
                    if askingAt == task.text { askingAt = nil }
                    onAnswering?(nil)
                },
                onNext: { next(after: task.text) },
                resolve: resolve,
                onOpen: onOpenInline,
                onOpenPoint: onOpenPoint,
                onReturn: editable ? onReturnPhoto : nil)
            // Пустая строка стоит ровно в строку, а исписанная растёт вниз —
            // и дела, стоящие ниже, отодвигаются, освобождая место (P175).
            .frame(minHeight: size * 1.7, alignment: .leading)
    }

    /// «Ввод» в ответе: к следующему делу, а после последнего — к
    /// заголовку дня. Страница идёт сверху вниз, и «Ввод» ведёт по ней в
    /// том же порядке: ответы, заголовок, запись. Прежде последний ответ
    /// уводил прямо в запись, мимо заголовка (решение P196, уточняет P185).
    private func next(after task: String) {
        let дела = asked.map(\.text)
        if let i = дела.firstIndex(of: task), i + 1 < дела.count {
            askingAt = дела[i + 1]
        } else {
            askingAt = nil
            // Ввод уходит из поля ответа, и только потом заголовок его
            // принимает: иначе два поля перетягивают клавиатуру.
            DispatchQueue.main.async { titleFocused = true }
        }
    }

    // MARK: - Заголовок

    /// Слова заголовка — без точек: точки стоят за ними значками (P358).
    private var titleWords: Binding<String> {
        // Без точек заголовок отдаётся как есть: прежде пробел в конце
        // срезался на лету, и набрать пробел после последнего слова было
        // нельзя (P529, запись автора).
        Binding(get: { Geo.points(inText: title).isEmpty ? title : Geo.stripped(title) },
                set: { title = DiaryPage.title($0, keeping: title) })
    }

    /// Заголовок без одной точки — той, что удаляют крестиком (P362).
    static func without(_ line: String, in title: String) -> String {
        guard let r = title.range(of: line) else { return title }
        var out = title
        out.removeSubrange(r)
        return out
    }

    /// Новые слова заголовка, а точки — прежние, за словами.
    static func title(_ words: String, keeping old: String) -> String {
        let ns = old as NSString
        let points = Geo.points(inText: old).map { ns.substring(with: $0.range) }
        // Пробел, только что набранный в конце, остаётся (P529): срезается
        // лишь там, где за словами идут точки.
        guard !points.isEmpty else {
            return String(words.drop(while: { $0 == " " || $0 == "\t" }))
        }
        let head = words.trimmingCharacters(in: .whitespaces)
        return ([head] + points).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Размер заголовка дня (P1343: 18 вместо 16,5 P162 — чуть крупнее
    /// записи, чтобы его не путали с ней). Растёт с размером текста iPhone,
    /// как запись (P1290): иначе при крупном тексте был бы мельче её —
    /// теперь он переносится и место ему есть.
    static var titleSize: CGFloat { 18 * Prefs.textScale }

    private var titleField: some View {
        let points = Geo.points(inText: title)
        let ns = title as NSString
        return VStack(spacing: 0) {
          HStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                if title.isEmpty {
                    // Пока заголовок пуст и в нём курсор — подсказка, куда
                    // ведёт «Ввод» (P1342, отзыв тестировщика: всю запись
                    // написали в заголовок).
                    Text(titleFocused
                         ? T("Заголовок дня · «Ввод» — к записи", "Title of the day · Return goes to the entry")
                         : T("Заголовок дня", "Title of the day"))
                        .font(Look.serif(DiaryPage.titleSize))
                        .foregroundStyle(Look.hint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .allowsHitTesting(false)
                }
                if editable {
                    // Строки вложений и разделов — и над заголовком (P425).
                    // «Ввод» уводит из заголовка в текст записи, а не просто
                    // убирает клавиатуру (решение P40).
                    // Заголовок не отпускает клавиатуру сам (P762): запись
                    // берёт курсор прямо из него, и клавиатура остаётся на
                    // месте. Прежде заголовок сперва её убирал, а запись
                    // поднимала снова — на глазах (видео автора к 228).
                    TitleLine(text: titleWords, focused: $titleFocused, size: DiaryPage.titleSize) {
                        toText = true
                    }
                    // Высота — по строкам (P1342): заголовок переносится.
                    .fixedSize(horizontal: false, vertical: true)
                    // Заголовок взяли в руки — просьба «перейти в запись»,
                    // если вдруг висит, снимается (P389).
                    .onChange(of: titleFocused) { _, now in
                        if now { toText = false }
                    }
                } else {
                    Text(Geo.stripped(title))
                        // Тот же шрифт, что в поле открытой страницы (P759).
                        .font(Font(Prefs.titleUIFont(DiaryPage.titleSize)))
                        .foregroundStyle(Look.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // Точки в заголовке — значками за словами (P358). Касание — на
            // карту; подержать и потянуть вниз — назад в текст; подержать и
            // отпустить — крупнее и с крестиком «удалить» (P362).
            ForEach(points.indices, id: \.self) { k in
                let line = ns.substring(with: points[k].range)
                TitlePoint(point: points[k].point,
                           armed: armedPoint == line,
                           open: { onOpenPoint?(points[k].point) },
                           arm: editable ? { on in
                               withAnimation(.easeOut(duration: Motion.tap)) { armedPoint = on ? line : nil }
                           } : nil,
                           down: editable ? { onPointFromTitle?(line) } : nil,
                           delete: editable ? {
                               armedPoint = nil
                               title = DiaryPage.title(Geo.stripped(title),
                                                       keeping: DiaryPage.without(line, in: title))
                           } : nil)
            }
          }
            // Заголовок — подпись к дню, а не вывеска: место на странице
            // принадлежит записи (решение P162).
            // Не ниже строки; длинный заголовок — в несколько строк (P1342).
            .frame(minHeight: 23, alignment: .leading)
            // Где заголовок на экране — туда бросают точку из текста (P358).
            .background(GeometryReader { geo in
                let zone = geo.frame(in: .global)
                Color.clear
                    .onAppear { if editable { DiaryEditor.titleZone = zone } }
                    .onChange(of: zone) { _, now in if editable { DiaryEditor.titleZone = now } }
            })
            // Черты под заголовком нет (P680): она читалась как незакрашенная
            // щель между заголовком и текстом. Отступ до записи — полстроки
            // (P1343, автор: «отступ и чуть крупнее шрифт»; было 6): заголовок
            // и запись — два разных куска.
            .padding(.bottom, 13)
        }
        .padding(.top, 4)
    }

    // MARK: - Текст

    /// Поле записи — одно и то же и на открытой странице, и на соседних.
    /// Соседняя лишь не правится. Иначе рядом стоят два разных способа
    /// набрать текст, и строки на повороте расходятся (P114).
    private var textField: some View {
        DiaryEditor(text: $text, size: size, serif: true, stamped: true,
                    editable: editable,
                    startEditing: $toText,
                    // Под записью было пять пустых строк (P346), а с
                    // погодой, полоской и местом под ней до нижней строки
                    // набегало девять — автор просил четыре (P433): своих
                    // пустых строк у поля больше нет, остальное даёт низ
                    // страницы.
                    // Пустая запись — место на пару строк: дальше свободное
                    // место до ленты превью (P574).
                    grows: true, minHeight: size * 1.45 * 2, room: 0, resolve: resolve,
                    onOpenPhoto: onOpenInline, onReturnPhoto: onReturnPhoto,
                    onOpenPoint: onOpenPoint, onPointToTitle: onPointToTitle,
                    moving: editable, onEditing: onEditing,
                    takeStamp: takeStamp, peekStamp: peekStamp, onWrite: onWrite,
                    planTarget: planTarget, onPlanHover: onPlanHover, onToPlan: onToPlan,
                    planEventTarget: planEventTarget, onToPlanEvent: onToPlanEvent,
                    onDeleteAttachment: onDeleteAttachment)
            // Пробела между заголовком и записью нет (P649; прежде 8 точек,
            // P311): с отступом внутри самого поля выходила пустая строка.
            // Свой отступ поля сверху (8) тоже снят (P660): от заголовка до
            // первой строки было больше, чем между строками (замечание к 187).
            .padding(.top, -8)
    }
}

/// Точка в заголовке дня (P358, P362): касание — карта; подержать и
/// потянуть вниз — назад в текст записи; подержать и отпустить — крупнее и
/// с крестиком «удалить».
private struct TitlePoint: View {
    let point: GeoPoint
    var armed = false
    var open: () -> Void
    var arm: ((Bool) -> Void)?
    var down: (() -> Void)?
    var delete: (() -> Void)?

    @State private var lifted = false
    @State private var drop: CGFloat = 0
    /// Где кнопочка в окне — по ней встаёт крестик (P713).
    @State private var place: CGRect = .zero

    var body: some View {
        PointChipView(point: point)
            // Без перерисовки на каждом кадре свайпа вбок (P833).
            .trackFrame(appear: { place = $0 }, change: { place = $0 })
            .offset(y: drop)
            // Подержали — крестик сразу, ещё под пальцем, как у всех вложений
            // (P713, P720); повели — крестик уходит.
            .onChange(of: armed) { _, now in
                guard now else { Cross.hide(); return }
                guard let delete else { return }
                Cross.show(at: place, chip: true, label: T("Удалить точку", "Delete place"),
                           onCross: delete, onDismiss: { arm?(false) })
            }
            .zIndex(drop != 0 ? 1 : 0)
            .contentShape(Capsule())
            .onTapGesture {
                if armed { arm?(false) } else { open() }
            }
            .gesture(arm == nil ? nil : hold)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(T("Точка на карте: ", "Place on the map: ") + point.label)
    }

    private var hold: some Gesture {
        LongPressGesture(minimumDuration: Cross.hold)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if !lifted {
                    lifted = true
                    Feel.lift()
                    arm?(true)
                }
                if let drag { drop = max(0, drag.translation.height) }
                if drop > 10, armed { arm?(false) }
            }
            .onEnded { value in
                lifted = false
                let way = drop
                withAnimation(.easeOut(duration: Motion.tap)) { drop = 0 }
                guard case .second(true, _) = value else { return }
                // Потянули вниз, под черту заголовка, — назад в текст.
                if way > 24 {
                    arm?(false)
                    Feel.light()
                    down?()
                }
            }
    }
}

/// Что несут из ленты превью и где палец (P545): копия рисуется поверх всего
/// экрана — и поверх самой ленты, которая теперь лежит над страницей.
final class StripGhost: ObservableObject {
    static let shared = StripGhost()
    @Published var link: String?
    @Published var spot: CGPoint = .zero
    /// Где центр копии от пальца (P1314): там, где за превью взялись.
    @Published var grab: CGSize = .zero
    /// Копия садится на место в тексте — палец больше не ведёт.
    private var landing = false

    func show(_ link: String, at spot: CGPoint, grab: CGSize) {
        landing = false
        self.grab = grab
        self.spot = spot
        self.link = link
    }

    /// Отпустили над текстом: копия летит туда, где вложение встало.
    func land(on rect: CGRect) {
        landing = true
        withAnimation(.easeOut(duration: Motion.change)) {
            spot = CGPoint(x: rect.midX - grab.width, y: rect.midY - grab.height)
        }
    }

    /// Копии нет — тает, а не пропадает разом (P893); севшая — после посадки.
    func drop() {
        let shown = link
        DispatchQueue.main.asyncAfter(deadline: .now() + (landing ? Motion.change : 0)) { [self] in
            guard link == shown else { return }
            withAnimation(.easeOut(duration: Motion.tap)) { link = nil }
            landing = false
        }
    }
}

/// Копия взятого превью над пальцем, в синей рамке (P380, P545).
struct StripGhostLayer: View {
    @ObservedObject private var ghost = StripGhost.shared
    @EnvironmentObject private var store: DayStore

    var body: some View {
        GeometryReader { g in
            if let link = ghost.link, ghost.spot != .zero {
                let o = g.frame(in: .global).origin
                face(link)
                    // Каждый перенос — своя копия (P555): прежде над пальцем
                    // оставалась картинка прошлого переноса.
                    .id(link)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Look.glow, lineWidth: 2.6))
                    .shadow(color: .black.opacity(0.25), radius: 8, x: 4, y: 4)
                    // Под пальцем, где взяли (P1314; прежде выше пальца, P593).
                    .position(x: ghost.spot.x - o.x + ghost.grab.width, y: ghost.spot.y - o.y + ghost.grab.height)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func face(_ link: String) -> some View {
        if Diary.isPoint(link), let point = Geo.point(in: link) {
            // Точку несут её квадратом (P588).
            PointSquare(point: point)
                .frame(width: DiaryEditor.photoSize.width, height: DiaryEditor.photoSize.height)
        } else if Diary.kind(of: link) == .photo {
            PlanPhotoThumb(url: store.photoURL(link))
        } else {
            // Голос и документ несут той же плиткой, какой они встанут
            // в текст (P456).
            Image(uiImage: PhotoAttachment.tile(link))
        }
    }
}
