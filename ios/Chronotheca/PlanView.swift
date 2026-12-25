import EventKit
import Combine
import SwiftUI
import UIKit
import CoreLocation
import UniformTypeIdentifiers

// MARK: - Открытая страница

/// Вкладка «План»: дела на день.
/// Порядок плана — один для открытой и соседних страниц (P668, P114):
/// события Календаря с вложениями под ними, дела и строки под делами,
/// пустая плашка следующего дела. Открытая страница даёт строкам правку и
/// жесты, соседняя — нет; что за чем стоит, решается только здесь.
struct PlanLayout<Event: View, Task: View, Extra: View, Ghost: View>: View {

    let rows: [PlanRow]
    let events: [DayEvents.Shown]
    let ghost: Bool
    @ViewBuilder let event: (_ number: Int, _ shown: DayEvents.Shown, _ under: PlanRow?) -> Event
    @ViewBuilder let task: (_ row: PlanRow, _ number: Int) -> Task
    @ViewBuilder let extra: (_ row: PlanRow, _ line: String) -> Extra
    @ViewBuilder let ghostRow: (_ number: Int) -> Ghost

    var body: some View {
        // Порядок строк — общий для дел и событий (P1248): события, ещё не
        // поставленные на место, — наверху; поставленные — там, где их
        // отметка в файле, между делами.
        let order = PlanOrder.items(rows: rows, events: events)
        let numbers = PlanOrder.numbers(order)
        let byKey = Dictionary(events.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let placed = PlanOrder.placed(rows: rows, events: events)
        let owned = Set(events.compactMap { Plan.under($0.key, in: rows)?.id })
        ForEach(events.filter { !placed.contains($0.key) }, id: \.key) { e in
            event(numbers[.event(e.key)] ?? 0, e, Plan.under(e.key, in: rows))
        }
        ForEach(rows) { row in
            if row.isTask {
                task(row, numbers[.task(row.id)] ?? 0)
            } else if let line = row.verbatim {
                if let key = DayEvents.Mark.parse(line)?.key, placed.contains(key), let e = byKey[key],
                   Self.first(key, row.id, in: rows) {
                    event(numbers[.event(key)] ?? 0, e, Plan.under(key, in: rows))
                } else if !owned.contains(row.id) {
                    extra(row, line)
                }
            }
        }
        if ghost { ghostRow(order.count + 1) }
    }

    /// Первая ли это отметка события в файле: вторую такую же не рисовать.
    private static func first(_ key: String, _ id: UUID, in rows: [PlanRow]) -> Bool {
        rows.first { $0.verbatim.flatMap(DayEvents.Mark.parse)?.key == key }?.id == id
    }
}

struct PlanView: View {

    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell

    /// Строка, в которой сейчас правят название. Одна на всю страницу:
    /// поле само берёт ввод, когда строка названа, и само отдаёт его,
    /// когда клавиатура уходит.
    @State private var typingIn: UUID?
    /// Дело, чей ролик времени открыт (P1410).
    @State private var rollerRow: UUID?
    /// Дело, поднятое долгим нажатием (P362): оно обведено синим и идёт
    /// за пальцем. Куда его ведут — решает первый заметный ход пальца.
    @State private var lifted: UUID?
    @State private var liftAxis: Axis?
    /// Насколько поднятое дело отведено вбок: влево — удалить, вправо —
    /// сделано.
    @State private var slide: CGFloat = 0
    /// Точка в плане, у которой после долгого нажатия виден крестик.
    @State private var armedLine: UUID?
    /// Дело отвели влево — сперва вопрос (P458).
    @State private var askingDelete: UUID?
    /// Дело подержали, не сдвигая, — меню дела (P626).
    @State private var holdMenu: UUID?
    /// Точка, которую несут пальцем (P374), откуда и куда: места — в
    /// порядке видимых строк. Строки между ними расступаются на её высоту.
    @State private var lineDrag: UUID?
    @State private var lineFrom = 0
    @State private var lineTo = 0
    @State private var lineHeight: CGFloat = 0
    /// Где стояли строки, когда точку подняли: по ним, а не по
    /// расступившимся, ищется место — иначе строки дрожали бы под пальцем.
    @State private var lineSpots: [UUID: CGRect] = [:]

    /// Снимок из ряда под делом, который несут пальцем (P377): что, откуда,
    /// где палец и куда ляжет — под дело или назад в полоску.
    struct PhotoCarry: Equatable {
        let link: String
        let from: UUID
    }
    @State private var photoCarry: PhotoCarry?
    @State private var photoSpot: CGPoint = .zero
    /// Прокрутка страницы в начале переноса (P648): страница едет за пальцем
    /// у края, а места строк запомнены по началу.
    @State private var photoScroll: CGFloat = 0
    @State private var photoTo: UUID?
    /// Снимок ложится под событие Календаря — его ключ (P625).
    @State private var photoToEvent: String?
    @State private var photoEventSpots: [String: CGRect] = [:]
    @State private var photoBack = false
    @State private var photoSpots: [UUID: CGRect] = [:]
    @State private var photoStripTop: CGFloat = .infinity
    /// Снимок под делом, о котором спрашивают «что сделать с файлом» (P623).
    @State private var removingPlanPhoto: String?
    /// Снимок ведут вдоль своего же ряда — на какое место в ряду он встанет
    /// (P409): так снимки под делом меняются местами.
    @State private var photoSlot: Int?

    /// События Календаря этого дня (P376).
    @State private var events: [DayEvents.Item] = []
    /// Событие, поднятое долгим нажатием, и как его ведут.
    @State private var liftedEvent: String?
    @State private var eventAxis: Axis?
    @State private var eventSlide: CGFloat = 0
    /// Событие, о котором спрашиваем: убрать из плана или удалить.
    @State private var askingEvent: DayEvents.Shown?
    @State private var openedEvent: OpenedEvent?

    struct OpenedEvent: Identifiable {
        let id = UUID()
        let event: EKEvent
    }

    /// Сколько отвести дело вбок, чтобы отпущенное оно удалилось или
    /// отметилось.
    static let swipe: CGFloat = 90

    /// Куда повели поднятое дело (P1218): решается, когда палец ушёл на 12
    /// точек, — по тому, чего больше, вбок или вверх-вниз, поровну. Прежде
    /// вверх-вниз хватало 10 точек, а вбок нужно было 14 и с запасом в 1,2
    /// раза: чуть косое движение пальца вбок двигало дело по списку.
    static func axis(of way: CGSize) -> Axis? {
        guard hypot(way.width, way.height) >= 12 else { return nil }
        return abs(way.width) >= abs(way.height) ? .horizontal : .vertical
    }

    /// Как расступаются строки под взятым делом: пружина без рывка (P631) —
    /// прежнее быстрое замедление (0,16 с) дёргало места, когда палец
    /// стоял у границы.
    static let makeRoom = Animation.glide

    /// Дело отпущено, но ещё доезжает до своего места: настоящая перестановка
    /// в файле — когда доехало (P631).
    @State private var pendingDrop: (() -> Void)?

    /// Строка плана — дело или событие Календаря (P1248), — которую сейчас
    /// ведут вверх-вниз, и на сколько строк она сдвинута.
    @State private var dragged: PlanItem?
    @State private var dragBy = 0
    /// Где стоят строки плана вместе со снимками и точками под ними — снято,
    /// когда строку взяли (P628): по этим меркам решается, куда встанет
    /// взятое, и на сколько расступаются соседи.
    @State private var dragBlocks: [PlanItem: CGRect] = [:]
    /// Высота взятого дела вместе с тем, что под ним: на столько
    /// расступаются соседи.
    @State private var dragHeight: CGFloat = PlanRowLine.height

    /// Сколько пальец прошёл от начала. Взятое дело идёт за пальцем
    /// вплотную, а расступаются соседи уже по целым строкам.
    @State private var dragOffset: CGFloat = 0

    /// Где стоят события на этой странице (P1251). У повторяющегося события
    /// ключ один во все дни, и общая мерка `PlanZones.events` бывала от
    /// соседней страницы или стёрта ею — взятое событие не вставало на
    /// место. Своя мерка у каждой страницы; ящик, а не состояние: без
    /// перерисовки на каждом сдвиге (P833).
    /// Сколько копий строки события сейчас на экране: после перестановки
    /// строка рисуется заново, и новая копия появляется раньше, чем уходит
    /// старая, — уход старой не должен стирать мерку новой.
    final class EventFrames {
        var byKey: [String: CGRect] = [:]
        var copies: [String: Int] = [:]
    }
    @State private var eventFrames = EventFrames()

    /// Насколько клавиатура закрывает страницу: строку, в которой пишут,
    /// страница держит над ней.
    @State private var keyboard: CGFloat = 0

    var body: some View {
        planBody
            // Пока дело, событие или снимок несут пальцем — разделы не
            // листаются вбок (P799): иначе ход вправо-влево уводил бы страницу.
            .onChange(of: lifted != nil || liftedEvent != nil || photoCarry != nil) { _, now in
                Hold.report?(now)
            }
    }

    private var planBody: some View {
        // План — верхняя часть страницы дня, без своей прокрутки: страница
        // едет целиком, план и дневник вместе (P408).
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                // Запись не дошла до папки (P900) — сказать прямо на странице.
                if let why = store.unsaved { UnsavedNote(why: why) }
                // Архив новее приложения (P953) — спокойно сказать, почему
                // не пишется.
                if Vault.newer { NewerArchiveNote() }
                if store.away.contains(.planner) {
                    PlanEmpty(inCloud: true)
                } else {
                    PlanLayout(rows: store.planRows, events: shownEvents, ghost: ghostShown) { number, e, under in
                        eventItem(e, number: number, under: under)
                    } task: { row, _ in
                        taskItem(row.id)
                    } extra: { row, line in
                        extraItem(row.id, line: line)
                    } ghostRow: { number in
                        ghost(number)
                    }
                }
                // Касание по пустому месту под планом убирает клавиатуру и
                // крестик у точки: выход — там, куда рука тянется сама.
                Color.clear
                    .frame(height: 18)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        hideKeyboard()
                        withAnimation(.easeOut(duration: Motion.tap)) { armedLine = nil }
                    }
            }
            // Касание по свободному месту вне плашек убирает курсор (P652):
            // плашки ловят касание сами, сюда доходит только мимо них.
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard typingIn != nil else { return }
                        hideKeyboard()
                        typingIn = nil
                    })
            .onChange(of: typingIn) { _, id in show(id, proxy) }
            .onChange(of: keyboard) { _, _ in show(typingIn, proxy) }
        }
        .keyboardHeight($keyboard)
        // Точка в названии дела открывает карту, как точка строкой (P256).
        .environment(\.openPoint, { point in shell.showPoint(point) })
        .onChange(of: store.date) { _, _ in
            typingIn = nil
            armedLine = nil
            reloadEvents()
        }
        // События Календаря (P376): при появлении, после правки в
        // Календаре и при возвращении в приложение.
        .onAppear(perform: startEvents)
        // Коснулись дневника будущего дня (P1063): курсор — в пустое дело,
        // если оно уже есть, иначе в новое.
        .onReceive(shell.asks.$newTask.dropFirst()) { _ in
            // Уже пишут дело — касание дневника значит «закончил» (P1457):
            // курсор уходит, пустое дело убирается (P1410). Прежде курсор
            // тут же возвращался в ту же пустую строку, и выйти было нельзя.
            guard typingIn == nil else {
                hideKeyboard()
                typingIn = nil
                return
            }
            if let blank = store.tasks.first(where: PlanRow.blank) {
                typingIn = blank.id
            } else {
                add()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            reloadEvents()
        }
        .confirmationDialog(T("Удалить дело?", "Delete the task?"),
                            isPresented: Binding(get: { askingDelete != nil },
                                                 set: { if !$0 { askingDelete = nil } }),
                            titleVisibility: .visible, presenting: askingDelete) { id in
            Button(T("Удалить", "Delete"), role: .destructive) {
                askingDelete = nil
                withAnimation(.easeOut(duration: Motion.change)) { store.delete(id) }
                Feel.light()
            }
            Button(T("Оставить", "Keep"), role: .cancel) { askingDelete = nil }
        } message: { id in
            Text(store.index(of: id).map { store.planRows[$0].text } ?? "")
        }
        .confirmationDialog(T("Дело", "Task"),
                            isPresented: Binding(get: { holdMenu != nil },
                                                 set: { if !$0 { holdMenu = nil } }),
                            titleVisibility: .hidden, presenting: holdMenu) { id in
            if let i = store.index(of: id) {
                Button(store.planRows[i].done ? T("Не сделано", "Not done") : T("Сделано", "Done")) {
                    holdMenu = nil
                    toggle($store.planRows[i])
                }
                Button(T("Время и повтор", "Time and repeat")) {
                    holdMenu = nil
                    openRoller(id)
                }
                Button(T("Перенести на другой день", "Move to another day")) {
                    holdMenu = nil
                    Feel.paper()
                    withAnimation(.pull) {
                        shell.overlays.movingTask = MovingTask(id: id, title: store.planRows[i].text)
                    }
                }
                Button(T("Удалить", "Delete"), role: .destructive) {
                    holdMenu = nil
                    let r = store.planRows[i]
                    if r.repeats != nil || (r.text.isEmpty && r.details.isEmpty) {
                        withAnimation(.easeOut(duration: Motion.change)) { store.delete(id) }
                        Feel.light()
                    } else {
                        askingDelete = id
                    }
                }
            }
        }
        .confirmationDialog(T("Событие Календаря", "Calendar event"),
                            isPresented: Binding(get: { askingEvent != nil },
                                                 set: { if !$0 { askingEvent = nil } }),
                            titleVisibility: .visible, presenting: askingEvent) { e in
            eventChoices(e)
        } message: { _ in
            Text(T("«Убрать» — событие останется в Календаре, уйдёт только из плана этого дня. "
                   + "Удалённое из Календаря шагом назад не вернуть.",
                   "“Remove” keeps the event in Calendar and only takes it off this day’s plan. "
                   + "Deleting from Calendar cannot be undone here."))
        }
        .sheet(item: $openedEvent) { o in
            EventSheet(event: o.event) {
                openedEvent = nil
                reloadEvents()
            }
            .ignoresSafeArea()
        }
        // Копия несомого снимка — над пальцем, в синей рамке (P377).
        .overlay {
            if let c = photoCarry, photoSpot != .zero {
                GeometryReader { g in
                    let o = g.frame(in: .global).origin
                    Group {
                        if Diary.isPoint(c.link), let point = Geo.point(in: c.link) {
                            PointSquare(point: point)
                                .frame(width: DiaryEditor.photoSize.width, height: DiaryEditor.photoSize.height)
                        } else {
                            PlanPhotoThumb(url: store.photoURL(c.link))
                        }
                    }
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Look.glow, lineWidth: 2.6))
                        .shadow(color: .black.opacity(0.25), radius: 8, x: 4, y: 4)
                        .scaleEffect(1.08)
                        .position(x: photoSpot.x - o.x, y: photoSpot.y - o.y - 48)
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: typingIn) { _, now in if now != nil { armedLine = nil } }
        // Дело из серии поправили или убирают — только здесь или дальше
        // тоже (P359).
        .modifier(SeriesQuestion())
        .modifier(RemoveQuestion(
            asking: Binding(get: { removingPlanPhoto != nil }, set: { if !$0 { removingPlanPhoto = nil } }),
            act: { delete in
                if let link = removingPlanPhoto { shell.say(store.removePlanRowPhoto(link, delete: delete)) }
                removingPlanPhoto = nil
            }))
        // Где пишут — там «где был» для «Открывать на» (P408).
        .onChange(of: typingIn) { _, now in if now != nil { shell.tab = .plan } }
        // Открытое и брошенное пустое дело — убрать (P1410, автор по 467:
        // «если человек ничего не написал и не поставил время, а нажал на
        // другую часть экрана — строку нужно убирать, иначе дезориентирует»):
        // курсор ушёл из него, или ролик времени закрыли ни с чем.
        .onChange(of: typingIn) { old, now in
            guard let old, old != now else { return }
            dropUntouched(old)
        }
        .onReceive(shell.overlays.$roller.map { $0?.id }.removeDuplicates()) { now in
            if now == nil, let was = rollerRow { dropUntouched(was) }
            rollerRow = now
        }
        // Прошедший день не бледнеет: он правится, как любой (P381).
    }

    /// Довести строку до глаз. С задержкой в один оборот: пока клавиатура
    /// не встала на место, высота ещё не та, и прокрутка уедет не туда.
    private func show(_ id: UUID?, _ proxy: ScrollViewProxy) {
        guard let id else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeOut(duration: Motion.change)) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    /// Пустое дело, которое так ничем и не заполнили, — прочь (P1410):
    /// на его месте снова пустая плашка следующего дела. Чуть погодя: курсор
    /// уходит и тогда, когда у этого же дела открывают ролик времени.
    private func dropUntouched(_ id: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard typingIn != id, shell.overlays.roller?.id != id,
                  let i = store.index(of: id), PlanRow.blank(store.planRows[i]) else { return }
            withAnimation(.easeOut(duration: Motion.change)) {
                store.planRows.removeAll { $0.id == id }
            }
            store.save()
        }
    }

    /// Пустая плашка следующего дела (P406): «плюса» больше нет. Касание
    /// по ней — новое дело и курсор в нём; по времени или колокольчику —
    /// новое дело и сразу ролик.
    private func add(roller: Bool = false) {
        // Четвёртое дело в бесплатной части — окно пробы и покупки (P1306).
        guard store.canEditPlan else { return shell.closed(store.closedReason) }
        guard let id = store.addTask() else { return Purchase.shared.open() }
        if roller { openRoller(id) } else { typingIn = id }
    }

    /// Пустая плашка видна, пока все дела чем-то заполнены: начали писать в
    /// новом — под ним появляется следующая (P406).
    private var ghostShown: Bool {
        // И в прошедших днях (P1230, отменяет «в прошедших нет» P421): план
        // прошедшего дня правится (P381), а нового дела в нём было не
        // завести — касание под последним делом уводило во вторую строку.
        store.canEditPlan && !store.tasks.contains(where: PlanRow.blank)
    }

    private func ghost(_ number: Int) -> some View {
        VStack(spacing: 0) {
            // Не «Без названия», а предложение помощи (P452).
            PlanRowLine(number: number,
                        row: .task(PlanRow.ghostTitle(past: store.isPast)),
                        bellColor: Look.accent,
                        onTime: { add(roller: true) },
                        onBell: { add(roller: true) },
                        ghost: true)
        }
        .contentShape(Rectangle())
        .onTapGesture { add() }
        .accessibilityLabel(T("Новое дело", "New task"))
    }

    /// Дело и черта под ним — одним куском: пока несут точку, они
    /// расступаются вместе (P374).
    @ViewBuilder private func taskItem(_ id: UUID) -> some View {
        if let i = store.index(of: id) {
            VStack(spacing: 0) {
                taskRow($store.planRows[i])
            }
            .modifier(Zone(id: id))
            .offset(y: lineShift(id) + photoShift(id))
            .animation(.easeOut(duration: Motion.tap), value: lineShift(id) + photoShift(id))
            .zIndex(dragged == .task(id) || lifted == id ? 1 : 0)
        }
    }

    private func extraItem(_ id: UUID, line: String) -> some View {
        extraLine(id: id, line: line)
            .offset(y: lineShift(id) + photoShift(id) + blockDisplaced(id))
            .animation(Self.makeRoom,
                       value: lineShift(id) + photoShift(id) + blockDisplaced(id))
            // Снимки под взятым делом идут за пальцем вместе с ним (P628).
            .offset(y: blockDragged(id))
            .zIndex(lineDrag == id || (dragged != nil && blockOwner(id).map { PlanItem.task($0) } == dragged) ? 1 : 0)
    }

    /// Строка под делом или под событием: снимки в ряд, точка, текст (P358).
    /// Одна на всех — под делом и под событием Календаря (P625).
    private func extraLine(id: UUID, line: String) -> some View {
        PlanExtraLine(line: line, resolve: store.photoURL,
                      open: { url in
                          shell.overlays.openedPhoto = .init(index: -1, url: url)
                      },
                      openPoint: { shell.showPoint($0) },
                      onCarry: store.canEditPlan
                          ? { carryLine(id, $0, at: $1) } : nil,
                      onDelete: store.canEditPlan
                          ? {
                              armedLine = nil
                              withAnimation(.easeOut(duration: Motion.change)) { store.delete(id) }
                          } : nil,
                      armed: armedLine == id,
                      carried: lineDrag == id,
                      onArm: { on in
                          withAnimation(.easeOut(duration: Motion.tap)) { armedLine = on ? id : nil }
                      },
                      onPhoto: store.canEditPlan
                          ? { carryPhoto($0, from: id, $1, at: $2) } : nil,
                      carriedPhoto: photoCarry?.from == id ? photoCarry?.link : nil,
                      onRemovePhoto: store.canEditPlan
                          ? { link in
                              // У точки нет файла — вопроса «что с файлом» нет (P630).
                              if Diary.isPoint(link) { shell.say(store.removePlanRowPhoto(link, delete: false)) }
                              else { removingPlanPhoto = link }
                          } : nil,
                      photoSlot: photoCarry?.from == id ? photoSlot : nil)
            .modifier(Zone(id: id))
    }

    private func taskRow(_ row: Binding<PlanRow>) -> some View {
        let id = row.wrappedValue.id
        // Номер — по месту среди дел и событий (P1248).
        let item = PlanItem.task(id)
        let shown = number(of: item) + (dragged == item ? carried : displaced(item))
        let up = lifted == id

        return PlanRowLine(
            number: shown,
            row: row.wrappedValue,
            faded: false,
            bellColor: Look.accent,
            // Название с продолжением после «Ввода» (P652).
            text: Binding(get: { row.wrappedValue.fullTitle },
                          set: { row.wrappedValue.setFullTitle($0) }),
            typing: typingIn == id,
            onTime: { openRoller(id) },
            onBell: { openRoller(id) },
            onCheck: { toggle(row) },
            // Правку кончила эта самая строка, а не соседняя, которой
            // только что отдали ввод: иначе курсор гас бы сразу после
            // перехода в следующее дело.
            onDone: {
                if typingIn == id { typingIn = nil }
                store.save()
                store.checkSeries(id)
            },
            onLift: { lift(row, $0) },
            // «⋯» у правимого дела — то же меню, что по долгому нажатию (P1113).
            onMenu: { holdMenu = id },
            // Поднятое дело обведено синим — тем же, что и всё, что можно
            // взять пальцем (P203, P362); и дело, под которое ляжет
            // несомый снимок (P377).
            lifted: up || photoTo == id || shell.planHover?.id == id,
            past: store.isPast,
            // Подложка «Удалить / На другой день» — на высоте рамки (P962).
            swipe: up ? slide : 0)
            // Снимок из полоски или из-под другого дела — под это дело, в
            // ряд с теми, что уже там (P358).
            .onDrop(of: store.canEditPlan ? [UTType.plainText] : [],
                    isTargeted: nil) { providers in
                PhotoDrop.read(providers) { store.putPlanPhoto($0, under: id) }
            }
            // Взятое дело идёт за пальцем, остальные расступаются по целым
            // строкам — так под ним открывается место, и видно, куда оно
            // встанет (решение P163). Вбок оно идёт только своё (P362).
            .id(id)
            .offset(x: up ? slide : 0,
                    y: dragged == item
                    ? dragOffset
                    : CGFloat(displaced(item)) * dragHeight)
            .animation(dragged == item ? nil : Self.makeRoom, value: displaced(item))
            .shadow(color: .black.opacity(dragged == item ? 0.18 : 0),
                    radius: 8, x: 3, y: 3)
            .zIndex(dragged == item || up ? 1 : 0)
            .contentShape(Rectangle())
            // Короткое нажатие ставит курсор в текст дела. Сделано —
            // касанием по номеру (P383; прежде — сдвигом вправо, P362, а
            // ещё раньше — самим долгим нажатием, P156).
            .onTapGesture {
                armedLine = nil
                guard store.canEditPlan, typingIn != id else { return }
                typingIn = id
            }
    }

    /// Что открывается под делом, отведённым вбок: справа — красная
    /// корзина (P362), слева — синий календарик «на другой день» (P383).
    /// Рисует её сама строка дела, на высоте рамки (P962).
    /// Под значком — подпись словами (P465): жесты вбок угадать нельзя,
    /// подпись говорит, что случится, если отпустить.
    static func swipeBack(_ slide: CGFloat,
                          left: String = T("Удалить", "Delete")) -> some View {
        let far = abs(slide) >= Self.swipe
        let wide = abs(slide) >= 64
        return HStack(spacing: 0) {
            if slide > 0 {
                swipeMark("calendar.badge.clock", T("На другой день", "Another day"),
                          words: wide)
                    .frame(width: slide)
                    .frame(maxHeight: .infinity)
                    .background(Look.accent.opacity(far ? 0.9 : 0.45))
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                swipeMark("trash", left, words: wide)
                    .frame(width: -slide)
                    .frame(maxHeight: .infinity)
                    .background(Color.red.opacity(far ? 0.85 : 0.4))
            }
        }
        .foregroundStyle(.white)
        .allowsHitTesting(false)
    }

    private static func swipeMark(_ icon: String, _ words: String, words show: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: show ? 15 : 19, weight: .semibold))
            if show {
                Text(words)
                    .font(Look.sans(11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)
            }
        }
    }

    /// Дело подняли долгим нажатием и ведут (P362). Первый заметный ход
    /// пальца решает, куда: вверх-вниз — переставить, влево — удалить,
    /// вправо — перенести на другой день (P383). Дальше направление не меняется: дело, которое вели вниз,
    /// не удалится от случайного ухода пальца вбок.
    private func lift(_ row: Binding<PlanRow>, _ phase: Lift) {
        let id = row.wrappedValue.id
        switch phase {
        case .began:
            guard store.canEditPlan else { return shell.closed(store.closedReason) }
            if typingIn != nil {
                hideKeyboard()
                typingIn = nil
            }
            // Прежнее дело ещё доезжало — довести, прежде чем брать новое.
            if let settle = pendingDrop {
                pendingDrop = nil
                settle()
            }
            Feel.lift()
            liftAxis = nil
            slide = 0
            armedLine = nil
            dragBlocks = takeBlocks()
            dragHeight = dragBlocks[.task(id)]?.height ?? PlanRowLine.height
            withAnimation(.easeOut(duration: Motion.tap)) { lifted = id }
        case .moved(let way):
            guard lifted == id else { return }
            if liftAxis == nil, let axis = Self.axis(of: way) { liftAxis = axis }
            // Ход решили «вверх-вниз», а палец ушёл вбок заметно дальше, чем
            // по вертикали, — значит, вели вбок: дело возвращается на своё
            // место и идёт за пальцем вбок (P1241, автор по видео 410 на
            // iPad: «дело тянется вверх или вниз», — по кадрам дело сразу
            // перескакивало на соседнюю строку и дальше только металось
            // вверх-вниз; отменяет P1227 «пока дело не сменило места»:
            // строки плана низкие, и первые точки хода, пока палец ложится,
            // успевали переставить дело, после чего вбок было уже нельзя).
            if liftAxis == .vertical,
               abs(way.width) >= 36, abs(way.width) >= abs(way.height) * 1.5 {
                liftAxis = .horizontal
                withAnimation(Self.makeRoom) {
                    dragged = nil
                    dragBy = 0
                    dragOffset = 0
                }
            }
            Trace.note(String(format: "дело: ось %@ ход %.0f,%.0f",
                              liftAxis == .vertical ? "вверх-вниз" : liftAxis == .horizontal ? "вбок" : "нет",
                              way.width, way.height))
            switch liftAxis {
            case .vertical:
                dragged = .task(id)
                dragOffset = way.height
                // Место сменилось — тихий щелчок: видно, что соседи уступили.
                let steps = dragSteps(.task(id), way.height)
                if steps != dragBy { Feel.tick() }
                dragBy = steps
            case .horizontal:
                let was = abs(slide) >= Self.swipe
                slide = way.width
                // Порог пройден — щелчок: отпустить здесь значит сделать.
                if (abs(slide) >= Self.swipe) != was { Feel.tick() }
            case nil:
                break
            }
        case .ended, .cancelled:
            guard lifted == id else { return }
            let axis = liftAxis
            let by = slide
            let real: Bool
            if case .ended = phase { real = true } else { real = false }
            if axis == .vertical {
                drop(.task(id))
                Feel.thud()
            }
            liftAxis = nil
            withAnimation(.easeOut(duration: Motion.change)) {
                lifted = nil
                slide = 0
            }
            // Подержал на месте — меню, как в iPhone; повёл — перенос (P626).
            if real, axis == nil {
                Feel.light()
                holdMenu = id
                return
            }
            guard real, axis == .horizontal else { return }
            if by <= -Self.swipe {
                // Предохранитель (P458): пустое дело и дело из серии (у него
                // свой вопрос, P359) — сразу; остальное — после вопроса.
                let r = row.wrappedValue
                if r.repeats != nil || (r.text.isEmpty && r.details.isEmpty) {
                    withAnimation(.easeOut(duration: Motion.change)) { store.delete(id) }
                    Feel.light()
                } else {
                    askingDelete = id
                }
            } else if by >= Self.swipe {
                Feel.paper()
                withAnimation(.pull) {
                    shell.overlays.movingTask = MovingTask(id: id, title: row.wrappedValue.text)
                }
            }
        }
    }

    /// Точку подержали и несут (P374). Подержали — сразу крупнее и с
    /// крестиком, с толчком; повели — крестик уходит, строки под пальцем
    /// расступаются, и видно, куда она встанет. Встаёт она только своей
    /// строкой между делами: в название дела — нет.
    private func carryLine(_ id: UUID, _ phase: Lift, at spot: CGPoint) {
        switch phase {
        case .began:
            if typingIn != nil {
                hideKeyboard()
                typingIn = nil
            }
            Feel.lift()
            lineDrag = nil
            withAnimation(.easeOut(duration: Motion.tap)) { armedLine = id }
        case .moved:
            let order = store.shownRowIDs
            if lineDrag == nil {
                guard let from = order.firstIndex(of: id) else { return }
                lineSpots = PlanZones.rows
                lineFrom = from
                lineTo = from
                lineHeight = lineSpots[id]?.height ?? 41
                withAnimation(.easeOut(duration: Motion.tap)) { armedLine = nil }
                lineDrag = id
            }
            // Место — сколько прочих строк выше пальца. Над первым делом
            // точке не стоять: она всегда под каким-нибудь делом.
            let others = order.filter { $0 != id }
            var to = others.filter { (lineSpots[$0]?.midY ?? .infinity) < spot.y }.count
            if let first = others.first, store.planRows.first(where: { $0.id == first })?.isTask == true {
                to = max(to, 1)
            }
            if to != lineTo {
                lineTo = to
                Feel.tick()
            }
        case .ended:
            PlanHold.ended = Date()
            guard lineDrag == id else { return }
            let by = lineTo - lineFrom
            lineDrag = nil
            if by != 0 {
                store.moveLine(id, by: by)
                Feel.thud()
            }
        case .cancelled:
            PlanHold.ended = Date()
            lineDrag = nil
        }
    }

    /// На сколько сдвинута строка, пока над ней несут точку.
    private func lineShift(_ id: UUID) -> CGFloat {
        guard let lineDrag, lineDrag != id, lineTo != lineFrom,
              let mine = store.shownRowIDs.firstIndex(of: id)
        else { return 0 }
        if lineTo > lineFrom, mine > lineFrom, mine <= lineTo { return -lineHeight }
        if lineTo < lineFrom, mine < lineFrom, mine >= lineTo { return lineHeight }
        return 0
    }

    // MARK: - События Календаря (P376)

    private var shownEvents: [DayEvents.Shown] {
        DayEvents.shown(events, marks: DayEvents.marks(in: store.planRows))
    }

    private func startEvents() {
        if DayEvents.on, !Vault.isPreview, DayEvents.status == .notDetermined {
            DayEvents.ask { _ in reloadEvents() }
        } else {
            reloadEvents()
        }
    }

    private func reloadEvents() {
        events = DayEvents.items(for: store.date)
    }

    /// Событие и снимки под ним — одним куском, как дело, над делами (P376, P625).
    private func eventItem(_ e: DayEvents.Shown, number: Int, under: PlanRow?) -> some View {
        let item = PlanItem.event(e.key)
        let up = dragged == item
        let room = belowEventPhoto(item) ? PlanPhotoLine.height + 1 : 0
        return VStack(spacing: 0) {
            eventRow(e, number: number + (up ? carried : displaced(item)))
            if let under, let line = under.verbatim {
                extraLine(id: under.id, line: line)
            }
        }
        .offset(y: room)
        .animation(.easeOut(duration: Motion.tap), value: room)
        // Взятое событие идёт за пальцем вместе с вложениями под ним, прочие
        // строки расступаются (P1248, как у дела P163).
        .offset(y: up ? dragOffset : CGFloat(displaced(item)) * dragHeight)
        .animation(up ? nil : Self.makeRoom, value: displaced(item))
        .shadow(color: .black.opacity(up ? 0.18 : 0), radius: 8, x: 3, y: 3)
        .zIndex(liftedEvent == e.key || up ? 1 : 0)
    }

    private func eventRow(_ e: DayEvents.Shown, number: Int) -> some View {
        let up = liftedEvent == e.key
        return VStack(spacing: 0) {
            PlanRowLine(number: number,
                        row: e.row,
                        faded: false,
                        bellColor: Look.accent,
                        stripe: e.color.map { Color(cgColor: $0) },
                        onCheck: { checkEvent(e) },
                        onLift: { eventLift(e, $0) },
                        onMenu: { askingEvent = e },
                        // Касание по названию или времени события — номер
                        // дважды вспыхивает и открывается окно события в
                        // Календаре, где его правят (P1351; отменяет «касание
                        // Календарь не открывает» P1116).
                        onLocked: { open(e) },
                        lifted: up || photoToEvent == e.key || shell.eventHover == e.key,
                        past: store.isPast,
                        swipe: up && eventSlide < 0 ? eventSlide : 0,
                        swipeWord: T("Убрать", "Remove"))
        }
        // Без пересчёта на каждом кадре свайпа вбок (P833).
        .trackFrame(appear: { frame in
                        PlanZones.events[e.key] = frame
                        eventFrames.byKey[e.key] = frame
                        eventFrames.copies[e.key, default: 0] += 1
                        PlanZones.marks[e.key] = DayEvents.Mark(key: e.key, time: e.row.time, title: e.row.text)
                    },
                    change: {
                        PlanZones.events[e.key] = $0
                        eventFrames.byKey[e.key] = $0
                    },
                    gone: {
                    let left = max(0, eventFrames.copies[e.key, default: 1] - 1)
                    eventFrames.copies[e.key] = left
                    // Новая копия уже на экране — мерки её, не стирать.
                    guard left == 0 else { return }
                    eventFrames.byKey[e.key] = nil
                    PlanZones.events[e.key] = nil
                    PlanZones.marks[e.key] = nil
                })
        .offset(x: up ? eventSlide : 0)
        .zIndex(up ? 1 : 0)
    }

    /// Событие в окне Календаря: посмотреть, поправить, напоминание.
    private func open(_ e: DayEvents.Shown) {
        guard let event = DayEvents.event(e.key, on: store.date) else {
            return shell.say(T("Это событие уже убрали из Календаря.", "This event has already been removed from Calendar."))
        }
        hideKeyboard()
        openedEvent = OpenedEvent(event: event)
    }

    /// Событие сделано или снова не сделано — касанием по номеру, как
    /// дело (P383).
    private func checkEvent(_ e: DayEvents.Shown) {
        guard store.canEditPlan else { return shell.closed(store.closedReason) }
        markEvent(e) { $0.done.toggle() }
        if !e.row.done { Feel.done() } else { Feel.light() }
    }

    /// Событие подняли долгим нажатием (P376) — как дело (P1248): вверх-вниз
    /// — встаёт между любыми строками плана, там, где расступились строки;
    /// влево — убрать или удалить. Вправо событие не ходит: его день назначен
    /// в Календаре, а сделано — касанием по номеру (P383).
    private func eventLift(_ e: DayEvents.Shown, _ phase: Lift) {
        let item = PlanItem.event(e.key)
        switch phase {
        case .began:
            guard store.canEditPlan else { return shell.closed(store.closedReason) }
            if typingIn != nil {
                hideKeyboard()
                typingIn = nil
            }
            // Прежняя строка ещё доезжала — довести, прежде чем брать новую.
            if let settle = pendingDrop {
                pendingDrop = nil
                settle()
            }
            Feel.lift()
            eventAxis = nil
            eventSlide = 0
            armedLine = nil
            dragBlocks = takeBlocks()
            dragHeight = dragBlocks[item]?.height ?? PlanRowLine.height
            withAnimation(.easeOut(duration: Motion.tap)) { liftedEvent = e.key }
        case .moved(let way):
            guard liftedEvent == e.key else { return }
            if eventAxis == nil, let axis = Self.axis(of: way) { eventAxis = axis }
            // Вели вбок заметно дальше, чем вверх-вниз, — вбок (как у дела, P1241).
            if eventAxis == .vertical,
               abs(way.width) >= 36, abs(way.width) >= abs(way.height) * 1.5 {
                eventAxis = .horizontal
                withAnimation(Self.makeRoom) {
                    dragged = nil
                    dragBy = 0
                    dragOffset = 0
                }
            }
            switch eventAxis {
            case .vertical:
                dragged = item
                dragOffset = way.height
                let steps = dragSteps(item, way.height)
                if steps != dragBy { Feel.tick() }
                dragBy = steps
            case .horizontal:
                let was = abs(eventSlide) >= Self.swipe
                eventSlide = min(0, way.width)
                if (abs(eventSlide) >= Self.swipe) != was { Feel.tick() }
            case nil:
                break
            }
        case .ended, .cancelled:
            guard liftedEvent == e.key else { return }
            let axis = eventAxis
            let by = eventSlide
            let real: Bool
            if case .ended = phase { real = true } else { real = false }
            if axis == .vertical {
                drop(item)
                Feel.thud()
            }
            eventAxis = nil
            withAnimation(.easeOut(duration: Motion.change)) {
                liftedEvent = nil
                eventSlide = 0
            }
            guard real else { return }
            if axis == nil {
                // Подержал на месте — меню события (P626).
                Feel.light()
                askingEvent = e
            } else if axis == .horizontal, by <= -Self.swipe {
                askingEvent = e
            }
        }
    }

    // MARK: - Снимки под делами (P377)

    /// Снимок из ряда под делом подняли и ведут: под какое дело он ляжет —
    /// то, чей верх выше пальца; ниже всех строк, над полоской, — назад в
    /// полоску. Строки под выбранным делом расступаются под новый ряд.
    private func carryPhoto(_ link: String, from row: UUID, _ phase: Lift, at spot: CGPoint) {
        switch phase {
        case .began:
            guard store.canEditPlan else { return shell.closed(store.closedReason) }
            if typingIn != nil {
                hideKeyboard()
                typingIn = nil
            }
            armedLine = nil
            photoSpots = PlanZones.rows
            photoEventSpots = PlanZones.events
            photoToEvent = nil
            photoStripTop = min(PlanZones.strip?.minY ?? .infinity, PlanZones.diaryTop ?? .infinity)
            photoTo = nil
            photoBack = false
            photoSlot = nil
            photoSpot = spot
            photoScroll = DiaryEditor.active?.pageOffset() ?? 0
            DiaryEditor.active?.holdPage(true)
        case .moved:
            // Подержали — пока только крестик (P720); копия над пальцем —
            // когда повели, как в тексте записи.
            if photoCarry == nil { photoCarry = PhotoCarry(link: link, from: row) }
            guard photoCarry?.link == link else { return }
            photoSpot = spot
            // У края экрана страница едет навстречу, как при переносе из
            // текста и снизу страницы (замечание автора к 180, P648).
            DiaryEditor.active?.followStrip(at: spot) { [self] in
                carryPhoto(link, from: row, .moved(.zero), at: photoSpot)
            }
            // Места строк запомнены в начале переноса, а страница с тех пор
            // могла уехать — палец переводится в те же места (P648).
            let shift = (DiaryEditor.active?.pageOffset() ?? 0) - photoScroll
            let here = CGPoint(x: spot.x, y: spot.y + shift)
            // Цель — там, где картинка (она нарисована на 48 выше пальца), а
            // не там, где палец: иначе «вниз» и «под другое дело» не
            // совпадали с тем, что видно (P623).
            let aim = CGPoint(x: here.x, y: here.y - 48)
            let back = aim.y >= photoStripTop - 8
            // Вдоль своего ряда — переставить в ряду (P409).
            let slot = back ? nil : slotInRow(row, at: here)
            if slot != photoSlot {
                photoSlot = slot
                if slot != nil { Feel.tick() }
            }
            var to: UUID?
            var toEvent: String?
            if !back, slot == nil {
                // Цели — и дела, и события Календаря: та, чей верх выше
                // картинки и ближе всех к ней (P625).
                let list = store.tasks
                let events = shownEvents
                let task = list.last { (photoSpots[$0.id]?.minY ?? .infinity) < aim.y }
                let event = events.last { (photoEventSpots[$0.key]?.minY ?? .infinity) < aim.y }
                let taskTop = task.flatMap { photoSpots[$0.id]?.minY } ?? -.infinity
                let eventTop = event.flatMap { photoEventSpots[$0.key]?.minY } ?? -.infinity
                if let event, eventTop > taskTop {
                    toEvent = event.key
                } else if let task {
                    to = task.id
                } else if let first = events.first {
                    toEvent = first.key
                } else {
                    to = list.first?.id
                }
                if to == owner(of: row) { to = nil }
                if toEvent != nil, toEvent == store.eventOwner(of: row) { toEvent = nil }
            }
            if to != photoTo || toEvent != photoToEvent || back != photoBack {
                withAnimation(.easeOut(duration: Motion.tap)) {
                    photoTo = to
                    photoToEvent = toEvent
                    photoBack = back
                }
                if to != nil || toEvent != nil || back { Feel.tick() }
            }
        case .ended, .cancelled:
            DiaryEditor.active?.holdPage(false)
            DiaryEditor.active?.stopFollowingStrip()
            guard photoCarry?.link == link else { return }
            let to = photoTo
            let toEvent = photoToEvent
            let back = photoBack
            let slot = photoSlot
            let real: Bool
            if case .ended = phase { real = true } else { real = false }
            withAnimation(.easeOut(duration: Motion.change)) {
                photoCarry = nil
                photoTo = nil
                photoToEvent = nil
                photoBack = false
                photoSlot = nil
                photoSpot = .zero
                guard real else { return }
                if let slot {
                    store.reorderPlanPhoto(link, in: row, to: slot)
                } else if back {
                    store.returnPlanPhoto(link)
                } else if let to {
                    store.putPlanPhoto(link, under: to)
                } else if let toEvent, let e = shownEvents.first(where: { $0.key == toEvent }) {
                    store.putPlanPhoto(link, underEvent: DayEvents.Mark(key: e.key, time: e.row.time,
                                                                       title: e.row.text))
                }
            }
            if real, back || to != nil || toEvent != nil || slot != nil { Feel.thud() }
        }
    }

    /// Место в своей сетке вложений под пальцем: перед каким встать.
    /// `nil` — палец не над этим рядом.
    private func slotInRow(_ row: UUID, at spot: CGPoint) -> Int? {
        guard let frame = photoSpots[row], frame.insetBy(dx: 0, dy: -6).contains(spot),
              let line = store.planRows.first(where: { $0.id == row })?.verbatim
        else { return nil }
        let count = Plan.items(in: line).count
        guard count > 1 else { return nil }
        // Сетка по четыре (P654): ряд и место в ряду.
        return PlanPhotoGrid.slot(at: CGPoint(x: spot.x - frame.minX, y: spot.y - frame.minY),
                                  width: frame.width, count: count)
    }

    /// Дело, под которым стоит строка.
    private func owner(of row: UUID) -> UUID? {
        guard let i = store.index(of: row), store.eventOwner(of: row) == nil else { return nil }
        return store.planRows[..<i].last { $0.isTask }?.id
    }

    /// На сколько сдвинута строка, пока несут снимок: под выбранным делом
    /// открывается место под новый ряд — если ряда снимков там ещё нет.
    private func photoShift(_ id: UUID) -> CGFloat {
        // Свой снимок из-под дела — или снимок из дневника и полоски (P409).
        // Под событием Календаря (P625): место под новый ряд открывается у
        // всех строк ниже события — события стоят и между делами (P1248).
        let item: PlanItem? = store.index(of: id).map { store.planRows[$0].isTask } == true
            ? .task(id) : owner(of: id).map { .task($0) }
        if belowEventPhoto(item) { return PlanPhotoLine.height + 1 }
        let target = photoCarry != nil ? photoTo
            : (shell.planHover?.photo == true ? shell.planHover?.id : nil)
        guard let to = target, let t = store.index(of: to),
              let mine = store.index(of: id), mine > t else { return 0 }
        let next = t + 1
        if next < store.planRows.count, store.planRows[next].verbatim.map(Plan.isPhotoRow) == true {
            return 0
        }
        return PlanPhotoLine.height + 1
    }

    /// Строка ниже события, под которое несут снимок, а ряда под событием
    /// ещё нет (P625): ей уступить место под новый ряд. Строка без хозяина
    /// — ниже.
    private func belowEventPhoto(_ item: PlanItem?) -> Bool {
        guard photoCarry != nil, let key = photoToEvent, store.eventPhotoRow(key) == nil else { return false }
        let list = order
        guard let t = list.firstIndex(of: .event(key)) else { return false }
        guard let item, let mine = list.firstIndex(of: item) else { return true }
        return mine > t
    }

    /// Поправить отметку события в файле плана.
    private func markEvent(_ e: DayEvents.Shown, _ change: (inout DayEvents.Mark) -> Void) {
        var mark = DayEvents.marks(in: store.planRows).first { $0.key == e.key }
            ?? DayEvents.Mark(key: e.key, time: e.row.time, title: e.row.text)
        mark.time = e.row.time
        mark.title = e.row.text
        change(&mark)
        store.setMark(mark)
    }

    @ViewBuilder private func eventChoices(_ e: DayEvents.Shown) -> some View {
        // Другое время или день — в окне события от Apple (P669): переносом
        // на день, как у дела, событие не ходит — приложение в Календарь само
        // не пишет (P376).
        Button(e.row.done ? T("Не сделано", "Not done") : T("Сделано", "Done")) {
            askingEvent = nil
            checkEvent(e)
        }
        Button(T("Перейти в календарь", "Open in Calendar")) {
            askingEvent = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { open(e) }
        }
        Button(T("Убрать из плана этого дня", "Remove from this day’s plan")) {
            withAnimation(.easeOut(duration: Motion.change)) { markEvent(e) { $0.hidden = true } }
        }
        if let event = DayEvents.event(e.key, on: store.date), event.calendar.allowsContentModifications {
            if event.hasRecurrenceRules {
                Button(T("Удалить из Календаря: только это", "Delete from Calendar: this one only"),
                       role: .destructive) { remove(event, .thisEvent) }
                Button(T("Удалить из Календаря: это и все следующие", "Delete from Calendar: this and all following"),
                       role: .destructive) { remove(event, .futureEvents) }
            } else {
                Button(T("Удалить из Календаря", "Delete from Calendar"),
                       role: .destructive) { remove(event, .thisEvent) }
            }
        }
        Button(T("Отмена", "Cancel"), role: .cancel) { }
    }

    private func remove(_ event: EKEvent, _ span: EKSpan) {
        do {
            try DayEvents.store.remove(event, span: span, commit: true)
            Feel.light()
        } catch {
            shell.say(T("Календарь не стал удалять событие — его можно удалить в самом Календаре. Причина: ", "Calendar didn’t delete the event — you can delete it in Calendar itself. Reason: ")
                      + error.localizedDescription)
        }
        reloadEvents()
    }

    /// Дело отпустили: оно встаёт туда, куда его донесли.
    ///
    /// Оно плавно доезжает до освобождённого места (P631) и только потом
    /// переставляется в файле: прежде оно прыгало с того места, где его
    /// отпустили, на новое.
    private func drop(_ item: PlanItem) {
        let by = dragBy
        let list = order
        let events = shownEvents
        // Куда оно сядет: низом на низ блока, на место которого встаёт, или
        // верхом на его верх.
        var land: CGFloat = 0
        var moved: [PlanItem]?
        // Без мерки строка всё равно встаёт туда, куда её донесли (P1251):
        // мерка нужна только, чтобы плавно доехать.
        if by != 0, let from = list.firstIndex(of: item) {
            let to = min(max(from + by, 0), list.count - 1)
            if let mine = dragBlocks[item], let target = dragBlocks[list[to]] {
                land = by > 0 ? target.maxY - mine.maxY : target.minY - mine.minY
            }
            if to != from {
                var next = list
                next.remove(at: from)
                next.insert(item, at: to)
                moved = next
            }
        }
        // След для робота на iPad (P1250): на сколько строк и встало ли.
        Trace.note("план: отпустили \(item), строк \(by), мерка \(dragBlocks[item] != nil), новый порядок \(moved != nil)")
        pendingDrop = {
            var plain = Transaction()
            plain.disablesAnimations = true
            withTransaction(plain) {
                dragged = nil
                dragBy = 0
                dragOffset = 0
                dragBlocks = [:]
                dragHeight = PlanRowLine.height
                // Дела и события — в новом порядке, со всем, что под ними (P1248).
                if let moved { store.arrange(moved, events: events) }
            }
        }
        withAnimation(Self.makeRoom) { dragOffset = land }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.glide - 0.02) {
            if let settle = pendingDrop {
                pendingDrop = nil
                settle()
            }
        }
    }

    /// «Ввод» в названии: ввод переходит к делу ниже.

    private func openRoller(_ id: UUID) {
        guard store.canEditPlan else { return shell.closed(store.closedReason) }
        // Ролик встаёт на место клавиатуры, а не поверх неё: два разных
        // способа ввода разом на экране не помещаются, и человеку пришлось
        // бы сперва убирать клавиатуру самому (решение P176).
        hideKeyboard()
        shell.overlays.roller = .init(id: id)
    }

    private func toggle(_ row: Binding<PlanRow>) {
        guard store.canEditPlan else { return shell.closed(store.closedReason) }
        row.wrappedValue.done.toggle()
        // Сделано — довольный толчок; снято — лёгкий (P267).
        if row.wrappedValue.done { Feel.done() } else { Feel.light() }
        store.save()
    }

    /// Строки плана по порядку на странице — дела и события (P1248).
    private var order: [PlanItem] { PlanOrder.items(rows: store.planRows, events: shownEvents) }

    /// Где стоят строки плана вместе с тем, что под ними (P628): дела — со
    /// снимками и точками, события — с рядом вложений под ними (P625).
    private func takeBlocks() -> [PlanItem: CGRect] {
        var blocks: [PlanItem: CGRect] = [:]
        for task in store.tasks {
            var frame = CGRect.null
            for rowID in store.blockIDs(of: task.id) {
                if let f = PlanZones.rows[rowID] { frame = frame.union(f) }
            }
            if !frame.isNull { blocks[.task(task.id)] = frame }
        }
        Trace.note("план: мерки событий \(eventFrames.byKey.keys.sorted()), показаны \(shownEvents.map(\.key))")
        for e in shownEvents {
            guard var frame = eventFrames.byKey[e.key] else { continue }
            if let under = Plan.under(e.key, in: store.planRows), let f = PlanZones.rows[under.id] {
                frame = frame.union(f)
            }
            blocks[.event(e.key)] = frame
        }
        return blocks
    }

    /// Куда встанет взятая строка: столько строк она пройдёт на самом деле.
    /// За края списка вынести её нельзя, поэтому ход подрезан.
    private var carried: Int {
        let list = order
        guard let dragged, let from = list.firstIndex(of: dragged) else { return 0 }
        let to = min(max(from + dragBy, 0), list.count - 1)
        return to - from
    }

    /// На сколько строк отодвигается соседняя строка, пока над ней проносят
    /// другую. Место под взятой должно освобождаться: иначе человек
    /// отпускает её поверх чужой строки и не понимает, куда она встанет.
    private func displaced(_ item: PlanItem) -> Int {
        let list = order
        guard let dragged, dragged != item,
              let from = list.firstIndex(of: dragged),
              let mine = list.firstIndex(of: item)
        else { return 0 }
        let to = min(max(from + dragBy, 0), list.count - 1)
        if to > from, mine > from, mine <= to { return -1 }
        if to < from, mine < from, mine >= to { return 1 }
        return 0
    }

    /// Какое дело взять за хозяина строки под ним — только пока строку тащат.
    private func blockOwner(_ row: UUID) -> UUID? {
        dragged == nil ? nil : owner(of: row)
    }

    /// Снимки и точки под взятым делом идут за пальцем (P628).
    private func blockDragged(_ row: UUID) -> CGFloat {
        guard let dragged, let owner = blockOwner(row), PlanItem.task(owner) == dragged else { return 0 }
        return dragOffset
    }

    /// Снимки и точки под делом, которое расступается, едут вместе с ним.
    private func blockDisplaced(_ row: UUID) -> CGFloat {
        guard let dragged, let owner = blockOwner(row), PlanItem.task(owner) != dragged else { return 0 }
        return CGFloat(displaced(.task(owner))) * dragHeight
    }

    /// На сколько строк сдвинулась бы взятая, если отпустить: когда её
    /// середина перешла середину соседа — вместе со снимками соседа. Меряется
    /// по снятым меркам, а не по высоте одной строки (P628): у дел со
    /// снимками и в две строки она другая, и место под взятым не сходилось с
    /// тем, где его отпускали.
    private func dragSteps(_ item: PlanItem, _ dy: CGFloat) -> Int {
        let list = order
        guard let from = list.firstIndex(of: item), let mine = dragBlocks[item]
        else { return Int((dy / PlanRowLine.height).rounded()) }
        let centre = mine.midY + dy
        var to = from
        if dy > 0 {
            for j in (from + 1)..<list.count {
                guard let b = dragBlocks[list[j]], centre > b.midY else { break }
                to = j
            }
        } else {
            for j in stride(from: from - 1, through: 0, by: -1) {
                guard let b = dragBlocks[list[j]], centre < b.midY else { break }
                to = j
            }
        }
        return to - from
    }

    /// Номер строки — по её месту среди дел и событий (P1248).
    private func number(of item: PlanItem) -> Int {
        (order.firstIndex(of: item) ?? 0) + 1
    }
}
