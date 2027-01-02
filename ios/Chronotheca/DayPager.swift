import SwiftUI
import UIKit
import PhotosUI
import Photos
import UniformTypeIdentifiers
import CoreTransferable
import Combine
import EventKit

/// Открытый день.
///
/// Вместе со страницей меняется всё, что к этому дню относится: имя дня,
/// день недели, дата, вкладки и полоска вложений. Неподвижны только
/// шестерёнка и три раздела внизу — то, что принадлежит приложению, а не дню.
/// Соседний день встаёт на место без загиба листа (P779).
struct DayPages: View {

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var asks: PageAsks
    @EnvironmentObject private var archive: Archive

    var body: some View {
        PageHost(clear: true) {
            DayPage(date: store.date, live: true)
                .environmentObject(vault)
                .environmentObject(store)
                .environmentObject(shell)
                .environmentObject(asks)
                .environmentObject(archive)
        }
        // Лента превью и строка вложений — одна, у низа экрана, над всеми
        // страницами (P544): не листается с днём, а с клавиатурой едет вверх.
        // Взятое из ленты превью — поверх всего (P545).
        .overlay { StripGhostLayer() }
        .onChange(of: asks.goHome) { _, want in
            guard want else { return }
            asks.goHome = false
            let days = Calendar.current.dateComponents([.day], from: store.date,
                                                       to: DayStore.today()).day ?? 0
            guard days != 0 else { return }
            hideKeyboard()
            shell.turn(days, store)
        }
        // Ушли со вкладки в режиме изменений — режим выключается сам, а не
        // остаётся включённым за спиной (P330).
        .onChange(of: shell.tab) { _, now in
            for t in DayTab.allCases where t != now { store.setEditing(t, false) }
        }
    }
}

/// Одна страница дня.
///
/// Открытый день (`live`) правится; соседние — только показываются, пока
/// едут. Правят тот день, на котором человек остановился.
struct DayPage: View {

    let date: Date
    let live: Bool
    /// Насколько видны план и дневник (P1323): у листа «Сегодня», что стоит
    /// корешком внизу, под нижней строкой просвечивала бы первая строка
    /// плана — там чистая бумага, как у прежнего корешка; встаёт в день —
    /// проступают.
    var filled: Double = 1
    /// Низ листа задан сам (P1352): короткий ли лист и насколько закрыто
    /// его нижнее поле; `nil` — как у листа в ленте (`SheetLift`, `SheetVeil`).
    var paper: (short: Bool, cover: CGFloat)? = nil

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell
    /// Просьбы странице (P965): на сегодня, на план или дневник, наверх.
    @EnvironmentObject private var asks: PageAsks
    @EnvironmentObject private var archive: Archive

    @State private var remembering = false
    /// Ширина листа, как он стоит (P1273): по ней — где «⋯» на корешке.
    @State private var sheetWidth: CGFloat = 0
    /// Куда прокручен лист — для боков страницы (P737). `@State`, а не
    /// `@StateObject` (P1368): тот подписывал на сдвиг всю страницу, и при
    /// каждом кадре прокрутки она пересчитывалась целиком — листание шло
    /// рывками (видео автора по 453: ~18 кадров в секунду). Следят за
    /// сдвигом только бока (`PageSides`).
    @State private var scroll = PageScroll()
    /// Рукопись пером открытого дня (P1330, iPad).
    /// Лист пера — один на приложение, пишут в открытый день (P1348).
    private var hand: HandDesk { .shared }

    /// Дни, чьи облачка уже прочитаны (решение P136).
    @AppStorage(Remembered.key) private var read = ""

    var body: some View {
        VStack(spacing: 0) {
            // Облачко «…помнишь?» — над заголовком «Дневник» (P436).
            heading
                .zIndex(1)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(filled)
                // План и дневник уходят под шапку мягко, тая (P435): у
                // верхнего края страницы — полоса её цвета, прозрачная
                // книзу. Касания проходят насквозь.
                .overlay(alignment: .top) {
                    // Дымка — та же бумага, что у шапки (P735): прежде она
                    // была ровного цвета, и под шапкой проступала полоса.
                    background
                        .mask(LinearGradient(colors: [.black, .black.opacity(0)],
                                             startPoint: .top, endPoint: .bottom))
                        // Короче прежних 22 точек: слово «План» вверху
                        // страницы больше не тонет в дымке (P441).
                        .frame(height: 14)
                        .allowsHitTesting(false)
                }
                // Черты между шапкой и страницей больше нет (P434, прежде
                // P250): шапка — продолжение листа.
        }
        // Бумага, бока и обводка листа — на `DayPage.under` ниже страницы
        // (P850): нижние скругления листа уходят под нижнюю строку, и в покое
        // их не видно — прежде по ним проходил затёртый край страницы и
        // выдавал подделку. Всё, что на странице, — на прежних местах.
        // Затёртые бока — на всю страницу разом, без шва под шапкой (P735).
        // Под нижним полем у верха экрана — чистая бумага листа (P1352):
        // на ней надпись «Сегодня», и запись под ней скрыта. Та же бумага,
        // что под листом, — под затёртыми боками, а не поверх них.
        .overlay(alignment: .top) {
            GeometryReader { g in
                SheetCover(page: g.size.height, fixed: paper?.cover) { background }
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            GeometryReader { g in
                SheetPaper(page: g.size.height, fixed: paper?.short) { below in
                    PageSides(aged: Ru.aged(date), seed: PageTexture.seed(date), scroll: scroll, below: below)
                        .clipShape(DayPage.folder)
                }
            }
            .allowsHitTesting(false)
        }
        // Лист «Дня» — карточка с корешком (P797): бумага по контуру карточки
        // картотеки, с чёткой обводкой.
        .background(alignment: .top) {
            GeometryReader { g in
                SheetPaper(page: g.size.height, fixed: paper?.short) { _ in
                    background.clipShape(DayPage.folder)
                }
            }
        }
        // Край листа — чёткой линией (P802): у сегодняшнего фактуры нет, и
        // без линии глаз не видел, где кончается лист.
        .overlay(alignment: .top) {
            GeometryReader { g in
                SheetPaper(page: g.size.height, fixed: paper?.short) { _ in
                    SheetLine(aged: Ru.aged(date))
                }
            }
            .allowsHitTesting(false)
        }
        // Фактура страницы и вкладок отсчитывается от одной точки — клетка
        // на вкладке продолжает клетку страницы (P246).
        .coordinateSpace(name: PageTexture.space)
        // Снимок «А вот когда-то…» (P530): листок открыт, как после нажатия.
        .onAppear {
            scroll.today = Calendar.current.isDate(date, inSameDayAs: DayStore.today())
            showRememberForPreview()
        }
        .onChange(of: shell.previewRemember) { _, _ in showRememberForPreview() }
        .onChange(of: live) { _, _ in showRememberForPreview() }
        .sheet(isPresented: $remembering, onDismiss: forget) {
            if let (day, ago) = archive.remembered(for: date) {
                RememberSheet(day: day, ago: ago, open: $remembering)
            }
        }
    }

    /// Облачко «А вот когда-то…» — над заголовком «Дневник» (P436). Теперь
    /// оно есть и на соседних страницах, пока они едут (P484, P114): раньше
    /// его не было на странице, пока та не становилась открытой, и оно
    /// выскакивало через полсекунды. Нажимается только открытое.
    private var cloud: some View {
        DayCloud(date: date, live: live) {
            // Облачко уходит сразу по нажатию, не по закрытию открывшегося
            // листка (P330).
            forget()
            remembering = true
        }
    }

    private func showRememberForPreview() {
        guard shell.previewRemember > 0, live, !remembering,
              archive.remembered(for: date) != nil else { return }
        remembering = true
    }

    /// Листок прочитан — облачко уходит: оно своё дело сделало, а звать
    /// второй раз к той же записи нечестно, человек уже откликнулся (P136).
    /// Уходит не мигом, а угасая: резкое исчезновение читается как сбой.
    private func forget() {
        // Не гаснет резко, а тает в воздухе — полторы секунды (P334; было
        // 0.35, автор просил дольше и мягче).
        withAnimation(.easeOut(duration: 1.5)) {
            read = Remembered.adding(Vault.stamp(date), to: read)
        }
    }

    /// Цвет страницы — по удалённости от сегодня, одинаковый у плана и
    /// дневника; различаются они фактурой: план — в клетку, дневник — на
    /// бумаге с волокном (P245).
    private var background: some View {
        Ru.tint(date).overlay(PageTexture(tab: .diary, aged: Ru.aged(date)))
    }

    // MARK: - Шапка дня

    /// Шапка дня: корешок листа с именем дня и датой (P793, P797, P802).
    private var heading: some View {
        VStack(spacing: 2) {
            // Строка задана ростом жёстко, чтобы шапка была одной высоты на
            // любой странице (P113).
            // Корешок — тот же контур листа, что у карточек картотеки (P797):
            // имя дня и дата в нём, слева. Стрелок ‹ › больше нет (P802):
            // день меняют тягой за край; справа от корешка ничего своего —
            // видно то, что под листом (P849).
            HStack(spacing: 0) {
                titleMenu
                    .padding(.leading, 14)
                    .padding(.top, 4)
                    .frame(height: DayPage.headLine + 8)
                Spacer(minLength: 6)
            }
            .frame(height: DayPage.headLine + 8)
        }
        .padding(.leading, 8)
        .padding(.trailing, Corner.size + 14)
        // Верх поднят (P434): над шапкой воздуха меньше.
        .padding(.top, 2)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in
            if abs(w - sheetWidth) > 0.5 { sheetWidth = w }
        }
        .contentShape(Rectangle())
        .onTapGesture { hideKeyboard() }
    }

    /// Имя дня и дата; меню дня — только у «⋯» (P1142, автор: «касание
    /// заголовка можно убрать, у нас теперь есть три точки»; прежде и по
    /// имени дня, P632, P1106).
    private var titleMenu: some View { titleBlock }

    @ViewBuilder private var dayActions: some View {
        // Шаг назад и вперёд — здесь, в меню дня (P1140, автор: «стрелочки
        // шаг вперёд и шаг назад убери в меню трёх точек»; прежде кружками у
        // краёв страницы, P408, P413).
        Button {
            Feel.light()
            hideKeyboard()
            store.undo()
        } label: {
            Label(T("Шаг назад", "Undo"), systemImage: "arrow.uturn.backward")
        }
        .disabled(!store.canUndo)
        Button {
            Feel.light()
            hideKeyboard()
            store.redo()
        } label: {
            Label(T("Шаг вперёд", "Redo"), systemImage: "arrow.uturn.forward")
        }
        .disabled(!store.canRedo)
        Divider()
        Button { shell.overlays.showingFile = true } label: {
            Label(T("Показать файл этого дня", "Show this day’s file"), systemImage: "doc.text")
        }
        Button { shell.overlays.showingWeek = true } label: {
            Label(T("Неделя одним взглядом", "The week at a glance"), systemImage: "calendar")
        }
        Button {
            // Текстом — план и запись; вложения остаются в папке (P249).
            Share.present([store.shareText()])
        } label: {
            Label(T("Поделиться днём", "Share the day"), systemImage: "square.and.arrow.up")
        }
        // PDF одного дня — та же книга, срок в один день (P296).
        Button {
            let date = store.date
            let vault = vault
            store.save()
            DispatchQueue.global(qos: .userInitiated).async {
                let made = PDFBook.make(.init(from: date, to: date), vault: vault, wait: 8)
                DispatchQueue.main.async {
                    switch made {
                    case .done(let url, let left):
                        if let left { shell.say(left, for: 6) }
                        Share.present([url])
                    case .failed(let why): shell.say(why, for: 4)
                    case .empty: shell.say(T("В этом дне пока пусто — PDF соберётся, когда появится запись.", "This day is still empty — the PDF will come once there is an entry."))
                    }
                }
            }
        } label: {
            Label(T("PDF дня", "PDF of the day"), systemImage: "doc.richtext")
        }
        // Корзина (P295, P300): весь день уезжает в папку «Корзина», её
        // можно вернуть из настроек.
        Button(role: .destructive) { shell.overlays.trashAsk = true } label: {
            Label(T("Убрать день в корзину", "Move the day to the trash"), systemImage: "trash")
        }
    }

    /// Имя дня, дата и «⋯» (P1106, тестировщик: «удалила день, только
    /// прочитав в инструкции; было бы удобно что-то вроде трёх точек»;
    /// вместо едва заметной «▾» за датой). Меню — по касанию и на имя, и на
    /// «⋯». На соседних страницах «⋯» тоже есть — одним кодом (P114).
    private var titleBlock: some View {
        // Имя и дата — тем же кодом, что корешок «Сегодня» сам по себе
        // (`DayTabHead`, P1319).
        DayTabHead(title: live ? store.title : DayPage.title(for: date), date: date,
                   width: titleWidth) {
            Group {
                if live {
                    Menu { dayActions } label: { DayDots(ribbon: shell.ribbon, live: live) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(T("Действия дня", "Day actions"))
                } else {
                    DayDots(ribbon: shell.ribbon, live: live)
                }
            }
            .opacity(shell.daySmall ? 0 : 1)
        }
    }

    /// Ширина имени дня с «⋯»: корешок листа (`folder.tabShare` ширины) без
    /// отступа слева (8 + 14) и зазора до его скругления справа.
    /// Ширина — по самому листу (P1273, автор по 418 на iPad: «лёжа три
    /// точки на месте, повернёшь стоя — они в середине корешка»): мерка
    /// окна (`AppWindow.page`) после поворота могла остаться от маленькой
    /// части трёх частей. Пока лист не измерен — по мерке окна.
    private var titleWidth: CGFloat {
        DayPage.headWidth(sheet: sheetWidth > 0 ? sheetWidth : AppWindow.page.width)
    }

    /// Контур листа «Дня» (P797): корешок во всю высоту шапки, шире, чем у
    /// карточек, — в нём имя дня и дата.
    // Плечо справа от корешка — на 8 точек выше (P853: щель была широка).
    static let folder = FolderShape(tabHeight: headLine + 6, tabShare: 0.56, roundBottom: true, soft: true)

    /// Ширина имени дня с «⋯» (`DayTabHead`): корешок листа
    /// (`folder.tabShare` ширины) без отступа слева (8 + 14) и зазора до
    /// его скругления справа.
    static func headWidth(sheet: CGFloat) -> CGFloat {
        FolderShape.tabWidth(sheet, share: folder.tabShare) - 22 - 14
    }
    /// Насколько лист продолжается ниже страницы — под нижнюю строку (P850).
    /// Ещё на высоту полоски «Сегодня» (P907): когда лист уходит вверх,
    /// надпись «Сегодня» с датой едет на этом чистом поле под шагами и «＋»,
    /// а не поверх них.
    /// Поле под страницей — до низа экрана и с запасом (P1244, автор по 411
    /// на iPad: «между страницей „Сегодня“ и низом экрана щель, в неё видно
    /// прошлое»; «нижняя часть в первые миллиметры движения пропадает»).
    /// Нижняя строка с отступом под ней — 84 точки на iPhone, 86–90 на iPad
    /// (P1242 подняла её на 16); прежние 20 + 56 не доставали до низа на
    /// 8–14 точек: под корешком «Сегодня» внизу был виден лист прошлого, а
    /// срез поднимаемого листа (P1238) вставал выше края экрана.
    static let cover: CGFloat = 40
    static let under: CGFloat = cover + FollowRibbon.peekTop
    /// Бумага листа — ещё ниже, за низ экрана (P1124): нижняя строка теперь
    /// полупрозрачная, и скругления листа под ней были бы видны.
    static let reach: CGFloat = under + 90

    /// Линия края листа и корешков позади (P802).
    static let edge = Color(light: 0xB8A67C, dark: 0x5A4E33)

    /// Высота строки заголовка. Одна на всех страницах: шапка не должна
    /// менять рост от того, горит стрелка или нет (P113).
    /// Выше прежних 31: стрелки на 50% крупнее (P425).
    static let headLine: CGFloat = 38

    /// Воздух над названием экрана. Один на всех трёх экранах, чтобы
    /// название не прыгало по высоте при переходе между ними.
    static let airAbove: CGFloat = 12

    /// Есть ли у дня имя — позавчера … послезавтра (P425).
    static func named(_ date: Date) -> Bool {
        abs(Calendar.current.dateComponents([.day], from: DayStore.today(), to: date).day ?? 9) <= 2
    }

    static func title(for date: Date) -> String {
        let n = Calendar.current.dateComponents([.day], from: DayStore.today(), to: date).day ?? 0
        switch n {
        case -2: return T("Позавчера", "Two days ago")
        case -1: return T("Вчера", "Yesterday")
        case  0: return T("Сегодня", "Today")
        case  1: return T("Завтра", "Tomorrow")
        case  2: return T("Послезавтра", "In two days")
        default: return Ru.weekday(date).capitalized
        }
    }

    // MARK: - Содержимое

    @ViewBuilder private var content: some View {
        if shell.probingSide {
            // Только для снимков: страница, нарисованная соседским способом,
            // но в той же оправе. Два снимка ложатся друг на друга, и всякое
            // расхождение видно сразу, а не на ощупь при перелистывании.
            SideDay(date: date)
        } else if live {
            // План сверху, дневник ниже — одним листом (P408).
            DaySheet(date: date, home: asks.freshStart,
                     land: asks.landing, landDiary: asks.landOnDiary,
                     onDiary: { [shell] in shell.lookingAtDiary = $0 },
                     diaryMark: AnyView(cloud),
                     strip: AnyView(AttachBar(live: live)),
                     onPull: { [shell, store] dir in
                         // Дотянули до порога и отпустили — лента картотеки
                         // открыта (P769, P777): доезжает, пока вчера не встанет
                         // над нижней строкой, а завтра — под строкой поиска.
                         // У прошедшего дня и вверх, и вниз — картотека на его
                         // месте (P826, вместо «вверх — сегодня» P801): снизу
                         // записанные дни после него. В сегодня — повторное
                         // касание «Дневника».
                         let ribbon = shell.ribbon
                         // Поверх листа поднимается «Сегодня» (P1447).
                         guard !ribbon.rise.glide.running else { return }
                         guard shell.screen == .today, shell.overlays.movingTask == nil, shell.deck.isPulled else {
                             if ribbon.inHand {
                                 // Лист несли рукой (P923) — он просто на место.
                                 ribbon.lifting.stop()
                                 ribbon.carry(0)
                                 // Лента стояла открытой (P1422) — место дня
                                 // снова под листом.
                                 if store.isToday { ribbon.park() }
                                 shell.go(.pullBack)
                             } else {
                                 ribbon.glide(to: 0) { shell.go(.pullBack); ribbon.release() }
                             }
                             return
                         }
                         hideKeyboard()
                         // Толчка нет: он был на пороге (P800; прежде
                         // второй — по отпусканию, два на одно движение).
                         // Сначала ход, раздел — когда лента встала (P828):
                         // смена раздела в миг отпускания перестраивала весь
                         // экран, ход на это время вставал и потом догонял
                         // прыжком (видео автора к 251). Запись дня — тоже
                         // после хода: она шла посреди него.
                         ribbon.opened()
                         // Не сегодняшний день (P834, P875) — сразу в свою
                         // карточку: лист, где его отпустили, уменьшается к
                         // краю, куда его тянули, и тает, а лента в ту же
                         // меру доезжает до его карточки (P877, автор: «чтобы
                         // карточка не уходила за край и растворялась, а
                         // уменьшалась и вставала в своё гнездо»).
                         // День пишется, когда карточка села (P923), — не
                         // посреди её хода.
                         if !store.isToday {
                             // Ход листа назад, если шёл, обрывается (P930):
                             // иначе он довёл бы лист на место посреди посадки.
                             ribbon.lifting.stop()
                             shell.go(.fold(card: Vault.stamp(store.date),
                                            store.isFuture ? .future : .past))
                             ribbon.release()
                             store.prune()
                             return
                         }
                         // Лист уже ехал назад («не дотянули»), а отпустили
                         // его за порогом (P930; след автора к 295: «✗ день →
                         // день · отпустили за порогом»). Прерванный ход
                         // назад договаривает «тягу вернули» — тяга
                         // продолжается, иначе картотека встала бы открытой
                         // на вид, а по состоянию — закрытой.
                         ribbon.interrupt()
                         ribbon.lifting.stop()
                         if case .day = shell.deck {
                             shell.go(.pull(Deck.Side(dir), today: true))
                             ribbon.stand(dir)
                         }
                         // Лист доезжает на своё место у края сам, картотека
                         // под ним стоит (P1422; прежде лента ехала вместе с
                         // ним). Ход начинается быстро и мягко садится —
                         // палец только что вёл лист.
                         let from = ribbon.y
                         let to = ribbon.restY(dir)
                         ribbon.lifting.run(Motion.big, brisk: true,
                                            step: { p in ribbon.carry(from + (to - from) * p) }) {
                             shell.go(.released)
                             ribbon.release()
                             // Остаток движения пальца ленту дальше не
                             // катит (P892): встала на вчера или завтра.
                             ribbon.quench()
                             store.prune()
                             // Опись перечитывается, когда лента закроется
                             // (P797): перечитанная сразу после открытия, она
                             // меняла высоту карточек над днём.
                             DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                 store.save()
                             }
                         }
                     },
                     onPullMove: { [shell, store] amount, dir in
                         // «Сегодня» уже поднимается поверх этого листа — он
                         // уходит, и тянуть его нельзя (P1447): два хода
                         // накладывались, и картотека застревала.
                         guard !shell.ribbon.rise.glide.running else { return }
                         guard shell.screen == .today, shell.overlays.movingTask == nil else { return }
                         let ribbon = shell.ribbon
                         // Не сегодняшний лист несут рукой (P923): он идёт
                         // за пальцем сам, ленту под собой не двигает — она
                         // стоит там, где карточка его дня.
                         let carried = !store.isToday
                         if dir == 0 {
                             // Не дотянули или вернули палец — мягко назад.
                             guard shell.deck.isPulled else { return }
                             // Ход по кадрам (P926); палец потянул снова —
                             // ход обрывается (ниже). «Сегодня» — так же
                             // (P1422): лист наезжает на стоящую картотеку.
                             let from = ribbon.y
                             let today = store.isToday
                             ribbon.lifting.run(Motion.change, step: { p in ribbon.carry(from * (1 - p)) }) {
                                 if today { ribbon.park() }
                                 ribbon.fold.forget()
                                 shell.go(.pullBack)
                             }
                             return
                         }
                         // Картотека открыта или карточка садится — лист не
                         // тянут (`docs/71` §3).
                         guard shell.deck.canPull else { return }
                         if !shell.deck.isPulled {
                             if !carried {
                                 // Лента ещё не стоит у дня — ставим и ждём
                                 // следующего движения пальца.
                                 guard ribbon.begin() else { return }
                             }
                             ribbon.lift()
                             shell.go(.pull(Deck.Side(dir), today: store.isToday))
                             // Лента под листом — заранее на место. После
                             // «тянут» (P928): с этого мига лист в руке, и
                             // сдвиг ленты его не трогает. Прошлый день — к
                             // его карточке; «Сегодня» — сразу как открытая
                             // картотека (P1422).
                             if carried {
                                 ribbon.aim(Vault.stamp(store.date), side: store.isFuture ? -1 : 1)
                                 ribbon.prepare(Vault.stamp(store.date), future: store.isFuture)
                             } else {
                                 ribbon.stand(dir)
                             }
                         } else if shell.deck.side != Deck.Side(dir) {
                             shell.go(.pull(Deck.Side(dir), today: store.isToday))
                             // Палец перешёл через край — картотека другой
                             // стороны (лист в этот миг закрывает экран).
                             if !carried { ribbon.stand(dir) }
                         }
                         // Лист несут рукой, картотека под ним стоит (P923,
                         // P1422; прежде лист «Сегодня» и лента ехали одной
                         // прокруткой, и карточки тянулись за листом).
                         ribbon.lifting.stop()
                         ribbon.carry(amount * CGFloat(dir))
                     }) {
                PlanView()
            } diary: {
                DiaryView()
            }
            .environment(\.pageScroll, scroll)
            .environment(\.penRoom, shell.penWriting ? shell.penRoom : 0)
            // Черновик пера открытого дня (P1346).
            .onAppear {
                if Pen.here {
                    hand.appeared()
                    hand.load(store)
                }
            }
            .onChange(of: store.date) { _, _ in if Pen.here { hand.load(store) } }
            // Пишут пером (P1333, P1346) — пока полоса пера открыта у открытого дня.
            .onReceive(hand.$open) { open in
                let now = open && Pen.here
                if shell.penWriting != now { shell.penWriting = now }
            }
            .onDisappear {
                // Не сразу (P1373, P1386): при повороте страница уходит на
                // миг, и новая может появиться раньше, чем ушла прежняя.
                if Pen.here {
                    hand.leave()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if !hand.isShown && shell.penWriting { shell.penWriting = false }
                    }
                } else if shell.penWriting {
                    shell.penWriting = false
                }
            }
        } else {
            SideDay(date: date)
        }
    }
}

/// Куда прокручен лист дня (P737): бока страницы едут вместе с ним.
/// Отдельная коробочка — при прокрутке перерисовываются только бока, а не
/// вся страница.
final class PageScroll: ObservableObject {
    @Published var y: CGFloat = 0 {
        didSet { if today { Self.todayY = y } }
    }
    /// Лист сегодняшнего дня (P1190): по его сдвигу полоска «Сегодня» под
    /// поднятым листом берёт тот же кусок затёртых боков, что у листа.
    /// Новый лист «Сегодня» — встающий снизу или сверху, соседний при
    /// листании, открытый заново — продолжает бока с того места, где они
    /// были у прежнего (P1321): прежде он начинал с нуля и сбивал общий
    /// сдвиг, и корешок, полоска и лист менялись рисунком боков.
    var today = false {
        didSet {
            guard today, !oldValue else { return }
            joined = false
            if let raw { join(raw) } else { y = Self.todayY }
        }
    }
    static var todayY: CGFloat = 0
    /// Последняя прокрутка листа, как её мерит `DaySheet`.
    private var raw: CGFloat?
    /// Добавка к прокрутке у листа «Сегодня» (P1321).
    private var base: CGFloat = 0
    private var joined = true

    /// Лист прокрутили — бока едут вместе с ним.
    func scrolled(to now: CGFloat) {
        raw = now
        if today && !joined { join(now) } else { y = now + base }
    }

    private func join(_ now: CGFloat) {
        base = Self.todayY - now
        joined = true
        y = Self.todayY
    }
}

private struct PageScrollKey: EnvironmentKey {
    static let defaultValue: PageScroll? = nil
}

extension EnvironmentValues {
    var pageScroll: PageScroll? {
        get { self[PageScrollKey.self] }
        set { self[PageScrollKey.self] = newValue }
    }
}

/// «＋» внизу страницы (P615) и всё, что она открывает: галерея, камера,
/// запись голоса, файлы, место. Её же просьбы исполняет и «＋» над
/// клавиатурой (`KeyboardBar.ask`).
struct AttachBar: View {

    /// Полоска открытой страницы: она исполняет просьбы кнопок над
    /// клавиатурой (P279).
    var live = false

    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var asks: PageAsks
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var vault: Vault

    @State private var choosing = false
    @State private var recording = false
    @State private var browsing = false
    @State private var shooting = false

    var body: some View {
        // Одна «＋» справа над нижней строкой (P610, P615): пять кнопок
        // строки вложений ушли в её меню.
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            // Кнопка пера — у открытого дня, слева от «＋» (P1353, автор:
            // «кнопку ставить на ту страницу, на которой письмо будет
            // расшифровываться»): едет со страницей, на картотеке и на
            // корешке «Сегодня» её нет. Лист поднят — она на его верхней
            // строке, на том же месте.
            if live && Pen.here { PagePen() }
            PlusMenu(id: "strip.plus")
        }
        .padding(.horizontal, 12)
        // У маленького «Дня» iPad лёжа кнопок нет (P1439).
        .opacity(shell.daySmall ? 0 : 1)
        // Где полоска на экране — сюда возвращают снимок из текста (P547).
        // Уходящая страница не стирает место: новая открытая уже сообщила своё.
        .reportsY { [live] y in if live, let y { KeyboardBar.pillTarget = y } }
        .onChange(of: asks.keyboardAsk) { _, ask in
            guard live, let ask else { return }
            asks.keyboardAsk = nil
            hideKeyboard()
            switch ask {
            case .photo: open { choosing = true }
            case .camera: open { shooting = true }
            case .audio:
                open { recording = true }
            case .files: open { browsing = true }
            case .place: notePlaceHere()
            }
        }
        // Системное окно галереи: приложению не нужно разрешение на всю
        // галерею — оно получает только те снимки, которые выбрал человек.
        // Снимки и видео вместе, без предела на число (P214).
        .sheet(isPresented: $choosing) {
            LibraryPicker(limit: Plus.open ? 0 : 1) { results in
                choosing = false
                if !results.isEmpty { take(results) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $recording) {
            Recorder(done: keepVoice, cancel: { recording = false })
                .keysHigh()
        }
        .fullScreenCover(isPresented: $shooting) {
            CameraPicker { data in
                shooting = false
                guard let data else { return }
                // Снимок с камеры приложения — ещё и в «Фото» iPhone, в полном
                // размере (P903, автор: «класть и в галерею»): прежде
                // единственным экземпляром был сжатый снимок в архиве. «Фото»
                // не разрешили — в просмотре снимка остаётся кнопка «В Фото».
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    let allowed = status == .authorized || status == .limited
                    if allowed {
                        PHPhotoLibrary.shared().performChanges {
                            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                        }
                    }
                    DispatchQueue.main.async {
                        if store.addPhoto(data, camera: !allowed) {
                            shell.say(T("Снимок положен в папку «", "Photo saved to the “") + vault.name(.photos) + T("»", "” folder"))
                        } else if store.keepForLater(data, kind: .photos, name: "") {
                            // Не лёг в папку — остаётся у приложения и дойдёт сам (P904).
                            shell.say(T("Снимок пока не лёг в папку — приложение хранит его и доложит само",
                                        "The photo has not reached your folder yet — the app is keeping it and will add it"))
                        } else if allowed {
                            shell.say(T("В папку снимок не лёг — он есть в «Фото»",
                                        "The photo did not reach your folder — it is in Photos"))
                        } else {
                            shell.say(T("Снимок не сохранился — попробуйте ещё раз.", "The photo wasn’t saved — please try again."))
                        }
                    }
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $browsing) {
            // Окно открывается там, где его оставили (P384): папку ему
            // больше не подсказываем — подсказанная папка уводила со
            // страницы «Обзор», с которой проще всего дойти до любого файла.
            DocumentPicker(pick: keepFiles)
        }
    }

    /// Вложение кладётся в ряд внизу страницы, в файл дневника — и в
    /// будущем дне тоже (P961). В закрытый день — нельзя, и об этом говорится.
    private func open(_ show: () -> Void) {
        guard store.canEditDiary else { return shell.closed(store.closedReason) }
        // Бесплатная часть (P1134): одно вложение в сутки — второе открывает
        // окно пробы и покупки.
        guard store.canAttach else { return Purchase.shared.open() }
        show()
    }

    /// Голос готов: файл — в «Аудио», ссылка — в файл дня (P209).
    private func keepVoice(_ url: URL) {
        recording = false
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty
        else { return shell.say(T("Голосовая запись не сохранилась — попробуйте ещё раз.", "The voice note wasn’t saved — please try again.")) }
        let name = Vault.moment(store.date) + ".m4a"
        guard store.addAttachment(data, to: .audio, name: name) else {
            // Не лёг в папку — голос остаётся у приложения и дойдёт сам (P904).
            return shell.say(store.keepForLater(data, kind: .audio, name: name)
                ? T("Голос пока не лёг в папку — приложение хранит его и доложит само",
                    "The voice note has not reached your folder yet — the app is keeping it and will add it")
                : T("Голосовая запись не сохранилась — попробуйте ещё раз.", "The voice note wasn’t saved — please try again."))
        }
        shell.say(T("Голос положен в папку «", "Voice note saved to the “") + vault.name(.audio) + T("»", "” folder"))
    }

    /// Документы выбраны: копии — в «Документы» под своими именами (P209).
    private func keepFiles(_ urls: [URL]) {
        browsing = false
        guard !urls.isEmpty else { return }
        var kept = 0
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if store.addAttachment(data, to: .documents, name: url.lastPathComponent) { kept += 1 }
        }
        shell.say(kept == urls.count ? T("Положено в папку «", "Saved to the “") + vault.name(.documents)
                                        + T("»: \(kept)", "” folder: \(kept)")
                                     : T("Не удалось положить файлов: \(urls.count - kept)", "Files not saved: \(urls.count - kept)"))
    }

    /// Место, где человек сейчас, — в ряд внизу страницы, в файл дневника,
    /// и в будущем дне тоже (P615, P961). Место узнаётся только по этому
    /// нажатию (A9).
    private func notePlaceHere() {
        guard store.canEditDiary else { return shell.closed(store.closedReason) }
        Feel.light()
        Locator.shared.current { location in
            DispatchQueue.main.async {
                guard let location else {
                    return shell.say(T("Место не определилось — разрешите приложению знать, где вы, в Настройках \(Device.word).",
                                       "Could not find where you are — allow location for the app in \(Device.word) Settings."))
                }
                // Под последним текстом записи, как всё новое (P615).
                if store.writePoint(GeoPoint(title: "", at: location.coordinate)) {
                    shell.say(T("Место добавлено", "Place added"))
                }
            }
        }
    }

    /// Долгое нажатие на «место» — карта; точка с неё ляжет туда, где был
    /// курсор.
    /// Видео из окна галереи — копией во временный файл: система уберёт
    /// своё, как только окно закроется (P525).
    private static func copiedMovie(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                guard let url else { return cont.resume(returning: nil) }
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString + "." + ext)
                do {
                    try FileManager.default.copyItem(at: url, to: copy)
                    cont.resume(returning: copy)
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    /// Снимок из окна галереи — данными, как они лежат в галерее.
    private static func loadedImage(_ provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                cont.resume(returning: data)
            }
        }
    }

    /// Положить выбранные снимки в папку и показать их в дневнике дня.
    @MainActor
    private func take(_ items: [PHPickerResult]) {
        Task {
            var added = 0
            var videos = 0
            if items.count > 3 { shell.say(T("Кладу в папку: \(items.count)…", "Saving to the folder: \(items.count)…")) }
            for item in items {
                if item.itemProvider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                    // Видео — в «Видео»; крупное — до 1080p, если так в
                    // настройках (P214, P365).
                    guard let source = await Self.copiedMovie(item.itemProvider)
                    else { continue }
                    let file = await Movie.shrunk(source)
                    defer {
                        try? FileManager.default.removeItem(at: source)
                        if file != source { try? FileManager.default.removeItem(at: file) }
                    }
                    let ext = file.pathExtension.isEmpty ? "mov" : file.pathExtension
                    guard let data = try? Data(contentsOf: file, options: .mappedIfSafe)
                    else { continue }
                    if store.addAttachment(data, to: .videos,
                                           name: Vault.moment(store.date) + "." + ext.lowercased()) {
                        added += 1
                        videos += 1
                    }
                    continue
                }
                guard let data = await Self.loadedImage(item.itemProvider) else { continue }
                if store.addPhoto(data) { added += 1 }
            }
            if added == items.count {
                if added == 1 {
                    shell.say(videos == 1 ? T("Видео положено в папку «", "Video saved to the “") + vault.name(.videos) + T("»", "” folder")
                                          : T("Фотография положена в папку «", "Photo saved to the “") + vault.name(.photos) + T("»", "” folder"))
                } else {
                    shell.say(T("Положено в папку: \(added)", "Saved to the folder: \(added)"))
                }
            } else {
                shell.say(T("Не удалось положить: \(items.count - added)", "Not saved: \(items.count - added)"))
            }
        }
    }
}

/// Соседний день — только чтобы его было видно, пока он едет.
///
/// Рисует ровно те же страницы, что и открытый день, только без правки.
/// Иначе при повороте содержимое перескакивает: человек видел одно, а
/// получил другое.
struct SideDay: View {

    let date: Date

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var store: DayStore

    @State private var rows: [PlanRow] = []
    @State private var title = ""
    @State private var text = ""
    @State private var answers: [String: String] = [:]
    @State private var photos: [String] = []
    @State private var weather: String?
    /// События Календаря этого дня (P376) — как на открытой странице.
    @State private var events: [DayEvents.Shown] = []
    /// День из «Здоровья» (P378) — как на открытой странице.
    @State private var health: String?
    /// Чей день сейчас лежит в полях выше: готовая страница (P679) кладётся
    /// сразу при создании, до первого кадра.
    @State private var loadedStamp: String?

    init(date: Date) {
        self.date = date
        if let page = ReadyPages.shared.page(for: date) {
            _rows = State(initialValue: page.rows)
            _title = State(initialValue: page.title)
            _text = State(initialValue: page.text)
            _answers = State(initialValue: page.answers)
            _photos = State(initialValue: page.photos)
            _weather = State(initialValue: page.weather)
            _events = State(initialValue: page.events)
            _loadedStamp = State(initialValue: Vault.stamp(date))
        }
    }

    var body: some View {
        // Та же страница, что у открытого дня: план сверху, дневник ниже
        // (P114, P408).
        // Вчерашняя страница, пока её тянут, стоит там же, где встанет
        // открытой: на дневнике, если смотрели в дневник (P424, P114).
        DaySheet(date: date,
                 landDiary: shell.lookingAtDiary,
                 diaryMark: AnyView(DayCloud(date: date, live: false)),
                 // Полоска вложений — конец страницы и у соседней (P502, P114).
                 strip: AnyView(AttachBar(live: false))) {
            plan
        } diary: {
            diary
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear(perform: load)
        // Страницу могли переиспользовать для другого дня, а запись открытого
        // дня — лечь на диск уже после первого чтения (P439).
        .onChange(of: date) { _, _ in load() }
        // Запись открытого дня легла на диск — её страница в готовых уже
        // выброшена (`DayStore.save`), соседние остаются как были (P679).
        .onChange(of: store.savedTick) { _, _ in
            loadedStamp = nil
            load()
        }
        // Событие поправили в Календаре — и соседняя страница его перечитывает
        // (P1350): прежде она держала прежнее название.
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)) { _ in
            ReadyPages.shared.forget(date)
            loadedStamp = nil
            load()
        }
    }

    private var tasks: [PlanRow] { rows.filter { $0.isTask } }

    private var plan: some View {
        PlanPage(rows: rows, isPast: date < DayStore.today(),
                 bellColor: Look.accent,
                 events: events,
                 resolve: { [vault, date] in vault.mediaURL($0, for: date) })
    }

    private var diary: some View {
        DiaryPage(tasks: tasks,
                  answer: { answers[$0] ?? "" },
                  // Те же «Итоги дня», что у открытой страницы (P1012, P114).
                  isPast: date < DayStore.today(),
                  isFuture: Calendar.current.startOfDay(for: date) > DayStore.today(),
                  title: .constant(title),
                  text: .constant(text),
                  editable: false,
                  weather: weather,
                  // Одна полоска на страницу, как у открытого дня (P408).
                  photos: photos.map { vault.mediaURL($0, for: date) },
                  // Точки ленты — тем же квадратом, что на открытой странице (P588, P114).
                  points: photos.map { Diary.isPoint($0) ? Geo.point(in: $0) : nil },
                  resolve: { [vault, date] in vault.mediaURL($0, for: date) },
                  health: health)
        .task(id: date) { health = await HealthDay.summary(for: date) }
        .onReceive(NotificationCenter.default.publisher(for: HealthDay.note)) { _ in
            Task { health = await HealthDay.summary(for: date) }
        }
    }

    /// Страница берёт готовое (`ReadyPages`, P679) и только раскладывает по
    /// полям; собранной нет — собирает сейчас, как прежде.
    private func load() {
        let stamp = Vault.stamp(date)
        guard loadedStamp != stamp else { return }
        let page = ReadyPages.shared.pageNow(for: date, vault: vault)
        rows = page.rows
        title = page.title
        text = page.text
        answers = page.answers
        photos = page.photos
        weather = page.weather
        events = page.events
        loadedStamp = stamp
    }
}

/// Список дел без правки — для соседних страниц.
///
/// Порядок строк — общий с открытой страницей (`PlanLayout`, P668), строки —
/// те же `PlanRowLine` и `PlanExtraLine`; своего здесь только то, что
/// правки и жестов нет.
struct PlanPage: View {

    let rows: [PlanRow]
    let isPast: Bool
    /// Цвет дня недели: колокольчик красится им и на соседних страницах,
    /// иначе он бледнеет на просвет и вспыхивает после поворота.
    var bellColor: Color = Look.inkFaint
    var events: [DayEvents.Shown] = []
    /// Где лежат снимки, поставленные между делами (P205).
    var resolve: ((String) -> URL?)?

    var body: some View {
        // Прошедший день — как любой: не бледнее и с теми же кнопками,
        // как на открытой странице (P114, P381). Верх страницы дня, без
        // своей прокрутки — как на открытой (P408).
        VStack(alignment: .leading, spacing: 0) {
            // В прошедшем дне пустой плашки нет (P421).
            PlanLayout(rows: rows, events: events,
                       ghost: !rows.contains { $0.isTask && PlanRow.blank($0) }) { number, e, under in
                VStack(spacing: 0) {
                    PlanRowLine(number: number, row: e.row, faded: false, bellColor: bellColor,
                                stripe: e.color.map { Color(cgColor: $0) }, past: isPast)
                    if let under, let line = under.verbatim {
                        PlanExtraLine(line: line, resolve: resolve)
                    }
                }
            } task: { row, number in
                PlanRowLine(number: number, row: row, faded: false, bellColor: bellColor, past: isPast)
            } extra: { _, line in
                PlanExtraLine(line: line, resolve: resolve)
            } ghostRow: { number in
                PlanRowLine(number: number, row: .task(PlanRow.ghostTitle(past: isPast)),
                            bellColor: bellColor, ghost: true)
            }
            // Воздух под планом — как на открытой странице (P114).
            Color.clear.frame(height: 18)
        }
    }
}


/// Облачко «А вот когда-то…» одной и той же отрисовки на открытой и на
/// соседних страницах (P114, P484). Касание — только у открытой.
struct DayCloud: View {

    let date: Date
    let live: Bool
    var open: () -> Void = {}

    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var archive: Archive

    /// Дни, чьи облачка уже прочитаны (решение P136).
    @AppStorage(Remembered.key) private var read = ""

    /// Сегодняшний день, каким его видит облачко (P518): облачко бывает только
    /// на сегодняшнем и будущих днях; когда день проходит, оно тает само.
    @State private var today = DayStore.today()

    /// Прокрутка листа — по первому её ходу облачко тает (P1329).
    @Environment(\.pageScroll) private var pageScroll
    @State private var scrollAt: CGFloat?
    /// Когда облачко показалось: первые мгновения лист ещё встаёт на место,
    /// это не ход человека.
    @State private var shownAt = Date.distantFuture

    var body: some View {
        ZStack {
            // Следит за сменой суток: без этого страница, открытая в полночь,
            // продолжала бы показывать облачко уже прошедшего дня.
            Color.clear.frame(width: 0, height: 0)
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.significantTimeChangeNotification)) { _ in refreshToday() }
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
                    refreshToday()
                }
            cloud
        }
    }

    /// Облачко своё отслужило (P1329): тает и в этот день не приходит.
    private func fade(quiet: Bool = false) {
        guard live else { return }
        let stamp = Vault.stamp(date)
        guard !Remembered.has(stamp, in: read) else { return }
        if quiet {
            read = Remembered.adding(stamp, to: read)
        } else {
            withAnimation(.easeOut(duration: Motion.big)) { read = Remembered.adding(stamp, to: read) }
        }
    }

    private func refreshToday() {
        let now = DayStore.today()
        guard now != today else { return }
        // Тает так же мягко, как после прочтения (P334).
        withAnimation(.easeOut(duration: 1.5)) { today = now }
    }

    @ViewBuilder private var cloud: some View {
        if date >= today, !shell.hideCloud, archive.remembered(for: date) != nil,
           !Remembered.has(Vault.stamp(date), in: read) {
            // Те же размеры, что на прежнем корешке: половина его ширины,
            // а корешок был в половину страницы.
            let half = (AppWindow.page.width - 30) / 2
            let width = half * 0.50
            let height = width / RememberCloud.ratio
            RememberCloud(width: width) { if live { open() } }
                .frame(width: width, height: height)
                // Сидит над заголовком «Дневник», у правого края, и едет вместе
                // со страницей (P436); у края несколько миллиметров (P437);
                // ниже на две трети толщины линии рисунка (P456).
                .offset(x: -18, y: -0.2)
                .allowsHitTesting(live)
                .transition(.opacity)
                // Показалось облачко «месяц или неделю назад» — следующее
                // такое через неделю (P1013).
                .onAppear {
                    shownAt = Date()
                    guard live, date == today, let found = archive.remembered(for: date) else { return }
                    if case .years = found.ago { return }
                    NearMemory.shown(date)
                }
                // Облачко необязательное (P1329, автор: «будет раздражать, когда
                // я на него не нажал, занялся другим, вернул сегодняшний день, а
                // оно всё равно висит»; как подсказки Apple, TipKit): первое
                // своё действие — прокрутили лист, начали писать, тянут
                // картотеку, ушли в другой раздел или на другой день — и оно
                // тает; в этот день больше не приходит.
                .onReceive(pageScroll?.$y.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { y in
                    guard let start = scrollAt, Date().timeIntervalSince(shownAt) > 1 else { return scrollAt = y }
                    if abs(y - start) > 24 { fade() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    fade()
                }
                .onChange(of: shell.screen) { _, _ in fade() }
                .onChange(of: shell.deck.isLive) { _, now in if now { fade() } }
                .onDisappear { fade(quiet: true) }
        }
    }
}


/// «⋯» в корешке дня (P1106). Полная — только у открытого дня; у листа,
/// который торчит из-под картотеки, и у соседних страниц — бледная (P1140,
/// автор: «когда снизу торчит карточка, три точки на ней должны быть
/// деактивированы — человек боится нажать»). Своим видом: следит за лентой
/// только он, а не вся страница.
struct DayDots: View {
    @ObservedObject var ribbon: Ribbon
    let live: Bool

    var body: some View {
        let active = live && !ribbon.deck.isLive
        Image(systemName: "ellipsis")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Look.inkSoft)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Look.inkFaint.opacity(0.16)))
            .opacity(active ? 1 : 0.3)
            .animation(.easeOut(duration: Motion.change), value: active)
            .accessibilityHidden(true)
    }
}

/// Имя дня, дата и «⋯» в корешке листа (P1106, P1114) — одним кодом для
/// листа «Дня» и корешка «Сегодня» внизу (P1319; с P1323 корешок — сам лист `TodayStand`): прежде у
/// корешка была своя копия без «⋯», и, сменяя лист, он «менял вид» (P1318).
struct DayTabHead<Dots: View>: View {
    let title: String
    let date: Date
    let width: CGFloat
    let dots: Dots

    init(title: String, date: Date, width: CGFloat, @ViewBuilder dots: () -> Dots) {
        self.title = title
        self.date = date
        self.width = width
        self.dots = dots()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Look.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                // День недели — только у дней с именем («вчера»,
                // «завтра»…): у дальних он и так написан крупно (P425).
                // Сначала число, справа день недели (P467).
                (Text(Ru.headDate(date))
                    .foregroundColor(Look.inkSoft)
                 + Text(DayPage.named(date) ? ",  " + Ru.weekday(date) : "")
                    .foregroundColor(Ru.dayColor(date))
                    .tracking(0.4))
                    .font(Look.sans(12.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            dots
        }
        // «⋯» — всегда у правого края корешка (P1114, автор по 373: «в
        // сегодняшнем дне всё в порядке, в прошлом и будущем не на том
        // месте»).
        .frame(width: width, alignment: .leading)
    }

}
