import SwiftUI
import UIKit
import MapKit

/// Своя карта человека: его места с названиями и дни, где он был.
///
/// Открывается глобусом внизу. Сама карта — Карты Apple со всеми их
/// жестами: двойное касание приближает, касание двумя пальцами отдаляет,
/// щипок, поворот (P217). Долгое нажатие ставит булавку и открывает
/// сверху панель «Точка» — название и что здесь было. Кнопка «Запомнить
/// точку» стоит там же, где «геоточка», и пишет точку в план или в
/// дневник — туда, откуда открыли карту (P213).
///
/// Своих серверов у приложения нет (P198). Места — файлы в папке «Места»,
/// по файлу на место.
struct MapScreen: View {

    /// Ширина своей части окна в трёх частях iPad (P1254); во весь экран — нет.
    var pane: CGFloat? = nil
    /// Маленькая карта iPad лёжа (P1439): без кнопок, строки поиска и плашки
    /// — их место у большой.
    var small = false

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var archive: Archive
    @EnvironmentObject private var shell: Shell
    /// Что на карте: спутник или схема, свои места или записи, просьбы к
    /// ней (P932) — отдельно от оболочки.
    @EnvironmentObject private var mapState: MapState

    @State private var places: [Place] = []
    /// Маленькая карта уже встала на свои места (P1442).
    @State private var settled = false
    /// Выбранная точка: поставленная долгим нажатием, нажатое место или
    /// точка из текста. Её и запомнит кнопка внизу.
    @State private var selected: Place?
    /// Что открыто сверху: плашка точки (P803: одна, без облачка перед ней).
    @State private var panel: Panel?
    @State private var focus: MapFocus?
    /// Карту уже открывали — место спрашивали (P581).
    @State private var begun = false
    /// Плашка открыта на синей точке «я здесь» (P804): сохранить — с погодой.
    @State private var me: CLLocation?
    @State private var asking = false
    /// Дни дневника, где лежит удаляемое место (P985): есть — спросить,
    /// убрать ли точку и оттуда.
    @State private var linked: [Date] = []
    @State private var searching = false
    /// В какой день искали (P1454): на новый день строка пустая.
    @State private var searchDay = Date()
    /// Найденное поиском — метки на карте (P1427, вместо списка).
    @State private var pins: [FoundPin] = []
    /// «Искать в этом районе» (P1426): слова в строке есть, карту после
    /// них сдвинули, кнопку нажали столько раз.
    @State private var areaReady = false
    @State private var areaMoved = false
    @State private var areaAsk = 0
    /// Что сейчас видно на карте — поиск ищет рядом. Не состояние экрана:
    /// карта двигается часто, перерисовывать всё незачем.
    @State private var seen = Seen()
    /// Насколько клавиатура закрывает низ карты — кнопки внизу поднимаются
    /// над ней, когда открыта панель «Точка» с полем названия (P306).
    @State private var keyboard: CGFloat = 0
    /// Лупу коснулись, клавиатура ещё не тронулась (P1287): строка поиска
    /// ждёт её и встаёт над ней одним ходом, а не внизу и прыжком.
    @State private var rising = false
    /// Сколько от низа карты до низа экрана — там нижняя строка разделов.
    /// Клавиатура закрывает и её, так что кнопки поднимаются не на всю
    /// высоту клавиатуры, а только на то, что она закрывает у самой карты
    /// (P340).
    @State private var belowMap: CGFloat = 0
    /// Высота нижней строки под картой (P1127): карта уходит под кальку.
    @Environment(\.barBelow) private var below

    final class Seen { var region: MKCoordinateRegion? }
    /// Когда поставили последнюю точку долгим нажатием.
    @State private var picked = Date.distantPast

    enum Panel { case naming }

    /// Несколько записей под одним кружком — их список (P451).
    @State private var entryList: MapEntryGroup?

    var body: some View {
        ZStack(alignment: .top) {
            NativeMap(places: mapState.entries ? [] : places, days: days,
                      entries: mapState.entries ? entries : [],
                      found: shownPins,
                      selected: selected, focus: focus,
                      satellite: mapState.satellite,
                      onLongPress: longPress, onPlace: choose, onDay: openDay,
                      onEntries: openEntries,
                      onFound: openPin,
                      onSelected: { withAnimation { panel = .naming } },
                      onTapEmpty: tapEmpty,
                      onRegion: { seen.region = $0 },
                      // Карту двигают пальцем — клавиатура уходит (P803).
                      onDrag: {
                          hideKeyboard()
                          if searching, !areaMoved { areaMoved = true }
                      },
                      onMe: here,
                      // На широком iPad нижняя строка — посередине, вдвое
                      // короче (P1222): «Правовые документы» слева — у самого
                      // низа (P1229).
                      under: small ? 0 : shell.spread ? 10 : below,
                      small: small)
                // До самого низа экрана, под кальку нижней строки (P1127):
                // прежде карта обрезалась по старой высоте строки.
                .padding(.bottom, -below)
            // Справа сверху, под шестерёнкой и на одной линии с ней (P1016):
            // «мои места / записи», «схема / спутник», все места. Плашка
            // точки уже экрана и их не закрывает — они видны всегда
            // (отменяет «пока плашка открыта, их нет» P461).
            side
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .opacity(small ? 0 : 1)
            areaButton
                .opacity(small ? 0 : 1)
            if let selected, panel == .naming {
                // Новая булавка — новая панель: поля не должны
                // остаться от прежней точки.
                PointPanel(place: selected, typeAtOnce: selected.file == nil && me == nil && !isPin(selected) && (pane == nil || shell.screen == .map),
                           done: name,
                           remove: selected.file == nil ? nil : { ask(selected) },
                           navigate: { MapActions.navigate($0) },
                           save: { save($0, to: $1) })
                    // На iPad — втрое уже, в левом верхнем углу, как в
                    // «Картах» (P1229, автор: «чрезмерно растянутая в ширину
                    // плашка»); на 10% шире (P1236: «слишком маленькая»).
                    // В трёх частях (P1254) — не шире своей части.
                    .frame(width: UIDevice.current.userInterfaceIdiom == .pad
                           ? min(pane ?? AppWindow.bounds.width, max(396, AppWindow.bounds.width * 1.1 / 3)) : nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // У маленькой карты — сама точка, без плашки; сделали
                    // карту большой — плашка на месте (P1439).
                    .opacity(small ? 0 : 1)
                    .id(selected.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            // Поиск — лупой внизу справа, строка над клавиатурой (P803;
            // прежде вверху между уголками, P283).
        }
        .animation(.easeOut(duration: Motion.tap), value: panel)
        // Плашка точки открыта — строки поиска нет, а лупа на месте (P1435,
        // автор: «надо, чтобы лупа всегда была на экране, но в виде кнопки»).
        .overlay(alignment: .bottom) { bar.opacity(small ? 0 : 1) }
        // Вернулись в приложение на другой день — вчерашний поиск убран; в тот
        // же день слова и метки ждут (P1454). Возвращение на «Сегодня» после
        // паузы — для iPad на подставке, который в фон не уходит (P1408).
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            dropOldSearch()
        }
        .onChange(of: shell.homeAsk) { _, _ in dropOldSearch() }
        .onChange(of: panel) { _, now in
            // Плашку открыли, пока искали, — поиск закрывается. Найденное
            // стоит метками (P1427) — поиск ждёт под плашкой: закрыли её —
            // можно коснуться следующей.
            if now != nil, searching, pins.isEmpty {
                withAnimation(.easeOut(duration: Motion.change)) { searching = false }
            }
        }
        // Вкладка у правого края посередине (P855): подсказывает, что
        // экран смахивается к «Дневнику». Касаний не берёт — край
        // по-прежнему тянется пальцем (P840). Возвращена (P1150).
        // В трёх частях (P1254) вбок не смахивают — вкладки нет.
        .overlay(alignment: .trailing) { if pane == nil { SwipeTab() } }
        .background(Look.chrome)
        .background(GeometryReader { geo in
            let bottom = geo.frame(in: .global).maxY
            Color.clear
                .onAppear { belowMap = max(0, AppWindow.bounds.height - bottom) }
                .onChange(of: bottom) { _, now in
                    belowMap = max(0, AppWindow.bounds.height - now)
                }
        })
        // Нижние разделы приложения клавиатура не поднимает нигде (P113) —
        // значит, и кнопки карты сами должны подняться над ней, пока
        // открыто поле названия новой точки (P306). Высота клавиатуры
        // считается до самого края экрана (P308), а низ карты стоит выше
        // края — на нижней строке разделов; её высота вычитается (P340).
        .keyboardHeight($keyboard, toScreenEdge: true)
        .confirmationDialog(T("Удалить точку?", "Delete the place?"), isPresented: $asking, titleVisibility: .visible) {
            // Точка есть и в дневнике — спросить, убрать ли её и оттуда (P985).
            if linked.isEmpty {
                Button(T("Удалить точку", "Delete place"), role: .destructive) { remove(diary: false) }
            } else {
                Button(T("Удалить только точку", "Delete the place only"), role: .destructive) { remove(diary: false) }
                Button(T("Удалить и из дневника", "Delete from the diary too"), role: .destructive) { remove(diary: true) }
            }
            Button(T("Оставить точку", "Keep place"), role: .cancel) { }
        } message: {
            Text(selected?.file == nil ? T("Булавка уйдёт с карты.", "The pin will leave the map.")
                 : T("Файл этой точки будет удалён из папки «", "The file of this place will be deleted from the “")
                   + vault.name(.places) + T("».", "” folder.")
                   + (linked.isEmpty ? ""
                      : T(" Эта точка есть в дневнике — дней: \(linked.count).",
                          " This place is also in the diary — days: \(linked.count).")))
        }
        // Карта собрана заранее и ждёт на плашке (P581): о месте и о своих
        // местах — только когда её открыли, а не когда собрали.
        .onAppear {
            if shell.screen == .map { opened() }
            settle()
        }
        .onChange(of: small) { _, _ in settle() }
        // Снимок CI «плашка точки» (P813): записанное место с открытой плашкой.
        .onChange(of: mapState.previewPoint) { _, _ in
            choose(Place(name: "Café on the corner",
                          coordinate: CLLocationCoordinate2D(latitude: 51.50135, longitude: -0.14189),
                          text: "Coffee with Anna", file: "preview.md"))
        }
        .onChange(of: shell.screen) { _, now in if now == .map { opened() } }
        // Места пришли «Сверить» (P1293) — карта, открытая или маленькая,
        // берёт их без нового открытия раздела.
        .onReceive(NotificationCenter.default.publisher(for: Places.changed)) { _ in
            places = Places.known
            settle()
        }
        // Карта ещё не ушла с экрана, а человек уже коснулся точки в
        // тексте, — плашка открывается и тогда.
        .onChange(of: mapState.focus) { _, point in
            if let point { show(point) }
        }
        // Второе нажатие на «Карту» — к тому месту, где вы сейчас (P577).
        .onChange(of: mapState.home) { _, _ in
            hideKeyboard()
            Locator.shared.current { location in
                guard let at = location?.coordinate else {
                    return shell.say(T("Не удалось узнать, где вы. Проверьте, разрешено ли приложению место.",
                                     "Could not find where you are. Check that the app may use Location."))
                }
                focus = MapFocus(center: at, meters: 2000)
            }
        }
        .sheet(isPresented: $mapState.list) {
            PlacesList(places: places) { place in
                mapState.list = false
                choose(place)
                focus = MapFocus(center: place.coordinate, meters: 1500)
            }
        }
        .sheet(item: $entryList) { group in
            MapEntriesList(entries: group.entries) { date in
                entryList = nil
                openDay(date)
            }
        }
    }

    /// Точек дней на карте больше нет (P294): на карте — только свои
    /// места человека.
    private var days: [MapDay] { [] }

    /// Записи на карте (P451): день — на каждом своём месте, по точкам в
    /// тексте, заголовке, под делами и в ответах. Близкие точки одного
    /// дня — одно место.
    private var entries: [MapEntry] {
        // Только дни с точками (P572): прежде для каждого дня архива искался
        // файл обложки — на архиве за десять лет карта открывалась секундами.
        // Дни с точками отобраны заранее, при смене описи (P579).
        archive.withPoints.flatMap { day -> [MapEntry] in
            var seen = Set<String>()
            let cover = day.cover.flatMap { link -> (URL, Bool)? in
                let kind = Diary.kind(of: link)
                guard kind == .photo || kind == .video,
                      let url = vault.mediaURL(link, for: day.date) else { return nil }
                return (url, kind == .video)
            }
            return day.points.compactMap { at -> MapEntry? in
                let key = String(format: "%.4f,%.4f", at.latitude, at.longitude)
                guard seen.insert(key).inserted else { return nil }
                return MapEntry(stamp: day.stamp, date: day.date, at: at,
                                cover: cover?.0, video: cover?.1 ?? false, line: Self.line(of: day))
            }
        }
    }

    /// Чем день назван в списке записей: заголовок, начало записи, первое
    /// дело — без точек и ссылок.
    private static func line(of day: Archive.Day) -> String {
        let title = Geo.stripped(day.title).trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { return title }
        if let first = day.preview.split(separator: "\n").first {
            return Geo.stripped(String(first)).trimmingCharacters(in: .whitespaces)
        }
        return day.tasks.first(where: { $0.isTask }).map { Geo.stripped($0.text) } ?? ""
    }

    /// Долгое нажатие ставит свою точку — только в «Моих местах»: на карте
    /// записей своих мест не видно, и новая булавка там сбивала бы.
    private func longPress(_ at: CLLocationCoordinate2D) {
        guard mapState.entries else { return pick(at) }
        shell.say(T("Свои точки ставятся в «Моих местах» — переключатель справа сверху.",
                    "You add your own places in “My places” — the switch at the top right."))
    }

    /// Одна запись — сразу её день; несколько — список (P451).
    private func openEntries(_ found: [MapEntry]) {
        var seen = Set<String>()
        let unique = found.sorted { $0.stamp > $1.stamp }.filter { seen.insert($0.stamp).inserted }
        if unique.count == 1, let one = unique.first {
            openDay(one.date)
        } else if !unique.isEmpty {
            entryList = MapEntryGroup(entries: unique)
        }
    }

    // MARK: - Справа сверху

    private var side: some View {
        VStack(spacing: 8) {
            // Переключатель: два значка в одной капсуле, выбранный — залит.
            VStack(spacing: 0) {
                sideMode(entries: false, icon: "mappin.and.ellipse",
                         label: T("Мои места", "My places"))
                Rectangle().fill(Look.inkFaint.opacity(0.4)).frame(width: 26, height: 0.8)
                sideMode(entries: true, icon: "photo.on.rectangle.angled",
                         label: T("Записи на карте", "Entries on the map"))
            }
            .background(Capsule().fill(Look.chrome.opacity(0.82)))
            .overlay(Capsule().strokeBorder(Look.inkFaint.opacity(0.4), lineWidth: 0.8))
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.18), radius: 3, x: 1.5, y: 1.5)

            // Все места списком — сразу под переключателем (P1229, автор:
            // «„Показать все мои места“ дублирует верхнюю кнопку
            // переключателя — убрать, кнопку поставить между переключателем и
            // картой»). Прежде — меню из двух строк (P632).
            Button {
                Feel.light()
                mapState.list = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Look.accent)
                    .frame(width: MapSide.button, height: MapSide.button)
                    .background(Circle().fill(Look.chrome.opacity(0.82)))
                    .overlay(Circle().strokeBorder(Look.inkFaint.opacity(0.4), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.18), radius: 3, x: 1.5, y: 1.5)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(T("Все места списком", "All places as a list"))

            Button {
                Feel.light()
                mapState.satellite.toggle()
            } label: {
                Image(systemName: mapState.satellite ? "map" : "globe.europe.africa.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Look.accent)
                    .frame(width: MapSide.button, height: MapSide.button)
                    .background(Circle().fill(Look.chrome.opacity(0.82)))
                    .overlay(Circle().strokeBorder(Look.inkFaint.opacity(0.4), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.18), radius: 3, x: 1.5, y: 1.5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(mapState.satellite ? T("Показать схему", "Show the map")
                                                   : T("Показать спутник", "Show satellite"))

        }
        .padding(.trailing, MapSide.trailing)
        .padding(.top, MapSide.top)
    }

    private func sideMode(entries on: Bool, icon: String, label: String) -> some View {
        let chosen = mapState.entries == on
        return Button {
            guard !chosen else { return }
            Feel.light()
            if on {
                // Со своих мест на записи — выбранная точка и её плашка
                // уходят: на карте записей их нет.
                withAnimation { panel = nil }
                selected = nil
            }
            mapState.entries = on
            if on, archive.withPoints.isEmpty {
                shell.say(T("На карте пока нет записей: поставьте точку в тексте дня — и день появится здесь.",
                            "No entries on the map yet: add a place to a day's text and the day will appear here."))
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(chosen ? Color.white : Look.accent)
                .frame(width: MapSide.button, height: MapSide.segment)
                .background(chosen ? Look.accent : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: - Искать в этом районе

    /// Полупрозрачная кнопка у верха карты (P1426, автор: «когда я
    /// передвигаю карту, должна появляться, как в картах Google»): всплывает,
    /// когда в строке есть слова, а карту сдвинули; нажали или правят
    /// слова — тает.
    private var areaButton: some View {
        ZStack(alignment: .top) {
            if searching && areaReady && areaMoved && panel == nil {
                Button {
                    Feel.light()
                    areaAsk += 1
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                        Text(T("Искать в этом районе", "Search this area"))
                            .font(Look.sans(14.5, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Look.accent)
                    .padding(.horizontal, 16)
                    .frame(height: 42)
                    .background(Capsule().fill(Look.chrome.opacity(0.82)))
                    .overlay(Capsule().strokeBorder(Look.inkFaint.opacity(0.4), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.18), radius: 3, x: 1.5, y: 1.5)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.searchArea")
                .transition(.offset(y: -14).combined(with: .opacity))
            }
        }
        // Справа — шестерёнка и столбик кнопок карты.
        .padding(.horizontal, MapSide.reserved + 4)
        .padding(.top, 10)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: Motion.change), value: searching && areaReady && areaMoved)
    }

    // MARK: - Кнопки внизу

    /// Внизу — только лупа справа (P804: «в навигатор» и «сохранить» —
    /// на плашке точки, «скопировать» — кнопка координат на ней). Отступ от
    /// клавиатуры считается по тому, где низ карты на экране сейчас (P506).
    private var bar: some View {
        GeometryReader { g in
            barRow
                .padding(.bottom, ownKeyboard
                         ? max(6, g.frame(in: .global).maxY - (AppWindow.bounds.height - keyboard))
                         : 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        // Над клавиатурой — её же ходом (P1287, как поиск картотеки P1286):
        // прежде строка вставала на место разом. Закрыли поиск — лупа
        // проступает, а не появляется разом.
        .animation(SearchBar.keysMove, value: keyboard)
        .animation(.easeOut(duration: Motion.tap), value: rising)
        .animation(.easeOut(duration: Motion.change), value: searching)
        .animation(.easeOut(duration: Motion.change), value: panel)
        .onChange(of: keyboard > 0) { _, up in
            if up { rising = false }
        }
    }

    /// Клавиатура — своя, карты: открыт раздел «Карта» и ищут (P622) или
    /// открыта плашка точки — лупа видна и над клавиатурой (P1435). Чужая —
    /// с дневника, из которого коснулись места в записи, — кнопки не
    /// поднимает: прежде они оставались посреди карты (снимок автора 25.10).
    private var ownKeyboard: Bool {
        keyboard > 0 && shell.screen == .map && (searching || panel != nil)
    }

    /// Ищут — на месте лупы строка поиска, над клавиатурой (P803). Открыта
    /// плашка — снова лупа, а строка с найденным ждёт под ней невидимой:
    /// двух мест для курсора разом нет (P1435).
    private var barRow: some View {
        ZStack(alignment: .bottom) {
            if searching {
                MapSearch(open: $searching, places: places,
                          region: { seen.region },
                          ready: $areaReady, moved: $areaMoved, here: areaAsk, pick: found, show: showPins)
                    .padding(.horizontal, 8)
                    .opacity(rising || panel != nil ? 0 : 1)
                    .allowsHitTesting(panel == nil)
                    .accessibilityHidden(panel != nil)
            }
            if !searching || panel != nil {
                buttons
            }
        }
    }

    /// Лупу нажали (P1435): открытая плашка уходит, на её место — поиск.
    /// Искали до плашки — возвращается строка с теми же словами и метками.
    private func openSearch() {
        if panel != nil {
            me = nil
            selected = nil
            withAnimation(.easeOut(duration: Motion.change)) { panel = nil }
            if searching { return hideKeyboard() }
        }
        // Строка ждёт клавиатуру (P1287); внешняя клавиатура iPad
        // экранной не поднимет — тогда ждёт недолго.
        rising = keyboard == 0
        searchDay = Date()
        withAnimation(.easeOut(duration: Motion.change)) { searching = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { rising = false }
    }

    /// Искали не сегодня — строка закрывается, метки найденного уходят
    /// (P1454). Свои точки остаются. На экран в этот миг ещё не смотрят —
    /// без хода.
    private func dropOldSearch() {
        guard searching, !Calendar.current.isDateInToday(searchDay) else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { searching = false }
    }

    private var buttons: some View {
        Button(action: openSearch) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Look.ink)
                .frame(width: 52, height: 52)
                // Полупрозрачный кружок, как кнопки столбика (P1282, автор:
                // «сделать полупрозрачным круг лупы»; прежде — матовый).
                .background(Circle()
                    .fill(Look.chrome.opacity(0.7))
                    .shadow(color: .black.opacity(0.16), radius: 4, x: 2, y: 2))
                .overlay(Circle().strokeBorder(Look.inkFaint.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(T("Поиск на карте", "Search the map"))
        // Правее — полоска возврата к «Дневнику» (P805).
        .padding(.trailing, 22)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: - Действия

    /// Карту открыли: свои места — заново (их могли поменять), а в первый
    /// раз ещё и туда, где человек сейчас.
    private func opened() {
        // Карта собирается заранее и слышит клавиатуру и тогда, когда её не
        // видно (P581): ушедшая клавиатура другого экрана не должна держать
        // кнопки посреди карты (P622, снимок автора). Раздел открывают —
        // своей клавиатуры у карты в этот миг нет.
        keyboard = 0
        // Места — сразу прочитанные в прошлый раз, свежие — следом, из
        // папки в стороне от экрана (P811): чтение на главном потоке
        // держало открытие карты до секунды.
        places = Places.known
        Places.loadSoon(vault) { places = $0 }
        if begun {
            if let point = mapState.focus { show(point) }
            return
        }
        begun = true
        begin()
    }

    /// Открыть карту: на точке из текста, на месте дня, иначе — где
    /// человек сейчас. Разрешение на место просится здесь, по его жесту.
    private func begin() {
        // Опись проверяет само нажатие на «Карту» (P579) — второй раз незачем.
        if let point = mapState.focus {
            show(point)
        } else if Vault.isPreview {
            // Снимок карты (P534): все свои места разом, без вопроса о месте.
            // Для App Store — ближе (P1102): издали места — точки без
            // названий (P1099), а на витрине видны стрелки с названиями.
            if Shell.appStoreShots {
                focus = MapFocus(center: CLLocationCoordinate2D(latitude: 51.515, longitude: -0.125),
                                 meters: 7000)
            } else {
                showAll()
            }
        } else {
            // Где человек сейчас (P281, P294).
            Locator.shared.current { location in
                guard let at = location?.coordinate else { return }
                focus = MapFocus(center: at, meters: 2000)
            }
        }
    }

    /// Точка из плана или дневника: карта на ней, и сразу плашка — название,
    /// что там было, координаты (P213, P352).
    private func show(_ point: GeoPoint) {
        mapState.focus = nil
        let known = places.first { near($0.coordinate, point.at) }
        // Точка с описанием (P985): название — в поле названия, что здесь
        // было — ниже.
        selected = known ?? Place(name: point.name, coordinate: point.at, text: point.about ?? "")
        panel = .naming
        focus = MapFocus(center: point.at, meters: 1500)
    }

    /// Нашли в поиске: своё место — его плашка; чужое место или
    /// координаты — булавка, с которой работают кнопки внизу (P251).
    private func found(_ title: String, _ at: CLLocationCoordinate2D) {
        hideKeyboard()
        searching = false
        me = nil
        focus = MapFocus(center: at, meters: 1200)
        if let own = places.first(where: { near($0.coordinate, at) }) {
            choose(own)
        } else if title.isEmpty {
            // Координаты без названия — предложить назвать сразу, тем же
            // способом, что и после долгого нажатия (P330).
            selected = Place(name: "", coordinate: at)
            withAnimation { panel = .naming }
        } else {
            selected = Place(name: title, coordinate: at)
            panel = nil
        }
    }

    /// Метки найденного, кроме своих мест и открытой точки: те уже стоят на
    /// карте своими значками (P1427).
    private var shownPins: [FoundPin] {
        guard !pins.isEmpty else { return [] }
        return pins.filter { pin in
            if let selected, near(selected.coordinate, pin.at) { return false }
            return mapState.entries || !places.contains { near($0.coordinate, pin.at) }
        }
    }

    private func isPin(_ place: Place) -> Bool {
        pins.contains { near($0.at, place.coordinate) }
    }

    /// Найденное — метками (P1427, автор: «список я бы совсем упразднил,
    /// оставил бы как раз метки на карте»). Есть хоть одно на экране — карта
    /// стоит; иначе едет к первому и тем, что в шестидесяти километрах от него.
    private func showPins(_ found: [MapSearch.Found], inArea: Bool) {
        if !found.isEmpty { searchDay = Date() }
        if found.isEmpty && pins.isEmpty { return }
        pins = found.prefix(40).map { FoundPin(name: $0.title, about: $0.subtitle, at: $0.at) }
        guard !inArea, let first = found.first else { return }
        if let region = seen.region, found.contains(where: { MapSearch.inside(region, $0.at) }) { return }
        let home = CLLocation(latitude: first.at.latitude, longitude: first.at.longitude)
        fit(found.map(\.at).filter {
            home.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 60_000
        })
    }

    /// Коснулись метки найденного — плашка места, как у любой точки:
    /// назвать, сохранить, в навигатор. Остальные метки остаются.
    private func openPin(_ pin: FoundPin) {
        hideKeyboard()
        me = nil
        selected = Place(name: pin.name, coordinate: pin.at)
        withAnimation(.easeOut(duration: Motion.tap)) { panel = .naming }
    }

    /// Маленькая карта iPad на виду с самого начала (P1442): до первого
    /// открытия на ней все свои места, а не пол-Америки. Где человек сейчас —
    /// не спрашивает: разрешение просит только открытая карта (P281).
    private func settle() {
        guard small, !begun, !settled else { return }
        Places.loadSoon(vault) { found in
            settled = true
            places = found
            // Пока места читались, карту открыли или повели к точке.
            guard small, !begun, focus == nil, !found.isEmpty else { return }
            fit(found.map(\.coordinate))
        }
    }

    /// Отдалить карту так, чтобы все свои места были видны разом.
    private func showAll() {
        guard !places.isEmpty else { return shell.say(T("Своих мест на карте пока нет — отметьте первое, и оно появится здесь.", "No places of your own on the map yet — mark the first one and it will appear here.")) }
        fit(places.map(\.coordinate))
    }

    /// Карта — так, чтобы все эти точки были видны разом.
    private func fit(_ spots: [CLLocationCoordinate2D]) {
        let lats = spots.map(\.latitude), lons = spots.map(\.longitude)
        guard let s = lats.min(), let n = lats.max(), let w = lons.min(), let e = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (s + n) / 2, longitude: (w + e) / 2)
        let tall = (n - s) * 111_000
        let wide = (e - w) * 111_000 * cos(center.latitude * .pi / 180)
        focus = MapFocus(center: center, meters: max(tall, wide) * 1.5 + 1500)
    }

    private func near(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        abs(a.latitude - b.latitude) < 0.00002 && abs(a.longitude - b.longitude) < 0.00002
    }

    /// Долгое нажатие: булавка на месте пальца и панель «Точка» сверху.
    private func pick(_ at: CLLocationCoordinate2D) {
        picked = Date()
        me = nil
        selected = Place(name: "", coordinate: at)
        withAnimation { panel = .naming }
    }

    /// Нажали на своё место: оно выбрано, сверху — сразу его плашка (P803:
    /// прежде сперва облачко и в нём «Изменить»).
    private func choose(_ place: Place) {
        hideKeyboard()
        me = nil
        selected = place
        withAnimation(.easeOut(duration: Motion.tap)) { panel = .naming }
    }

    /// Касание по пустому месту карты: плашка уходит, клавиатура опускается,
    /// выбор снят (P228).
    private func tapEmpty() {
        // Палец, поставивший точку, отпускают уже после неё — это не
        // касание по пустому месту (P235). Касание после долгого нажатия
        // и так не срабатывает (`require(toFail: press)`), здесь —
        // запас на треть секунды (P1272; было 0,8 с: передумавший и
        // тут же коснувшийся карты не получал ответа).
        guard Date().timeIntervalSince(picked) > 0.3 else { return }
        guard selected != nil || panel != nil else { return }
        hideKeyboard()
        me = nil
        selected = nil
        withAnimation(.easeOut(duration: Motion.change)) { panel = nil }
    }

    private func cancel() {
        hideKeyboard()
        me = nil
        // Отмена у нового места убирает булавку; у записанного — только
        // закрывает правку.
        if selected?.file == nil { selected = nil }
        withAnimation { panel = nil }
    }

    /// «Отметить»: точка ложится в папку «Места» и остаётся на карте. Не
    /// назвали — в файле названием остаются координаты (P228), на карте —
    /// один значок (P404).
    private func name(_ given: Place) {
        hideKeyboard()
        withAnimation { panel = nil }
        var place = given
        let unnamed = place.name.trimmingCharacters(in: .whitespaces).isEmpty
        if unnamed { place.name = Geo.text(place.coordinate) }
        // Записанное место не меняли — файл не трогать. Поле названия у
        // места без названия пустое, а в файле — координаты (P985).
        if place.file != nil && place == selected { return }
        // Сохраняется и совсем пустая точка — белый кружок без названия
        // (P404; прежде такая не сохранялась и пропадала с карты, P284).
        guard let stored = Places.save(place, in: vault) else {
            selected = place
            return shell.say(T("Место не записалось — похоже, папка сейчас недоступна. Загляните в Настройки → «Хранилище».", "The place wasn’t saved — the folder seems unavailable right now. Have a look at Settings → Storage."))
        }
        places.removeAll { $0.id == place.id || ($0.file != nil && $0.file == place.file) }
        places.append(stored)
        selected = stored
    }

    /// «Удалить» на плашке: сперва — в каких днях дневника эта точка (P985).
    private func ask(_ place: Place) {
        linked = archive.withPoints
            .filter { day in day.points.contains { Geo.same($0, place.coordinate) } }
            .map(\.date)
        asking = true
    }

    private func remove(diary: Bool) {
        guard let place = selected else { return }
        if place.file != nil { Places.delete(place, in: vault) }
        if diary { forget(place.coordinate, in: linked) }
        linked = []
        places.removeAll { $0.id == place.id }
        selected = nil
        withAnimation { panel = nil }
    }

    /// Касание по синей точке «я здесь» — плашка с её координатами (P804),
    /// как у любой точки: сохранить, назвать, в навигатор.
    private func here(_ location: CLLocation) {
        hideKeyboard()
        me = location
        selected = Place(name: "", coordinate: location.coordinate)
        withAnimation { panel = .naming }
    }

    /// «В дневник» (P984, P985, P996): точка ложится в ленту внизу страницы
    /// выбранного дня (P588) — сегодня или день из календаря — с тем
    /// названием и «что здесь было», что вписаны сейчас; не вписали — в
    /// дневнике точка без подписи — её подпишут Карты (P999). К дню не переходим (P985), и это
    /// законченное действие (P996, автор: «казалось бы, действие уже
    /// сделано, а плашка не растворяется — снова решать, оставлять ли точку
    /// на карте»): плашка тает, как от «Отмены»; новая булавка своим местом
    /// не становится — точку видно в «Записях на карте» (P451). Своё место —
    /// «Отметить», по желанию.
    private func save(_ place: Place, to day: Date) {
        hideKeyboard()
        // Без названия — точка без подписи: квадратик подпишут Карты (P999).
        let point = GeoPoint(title: Self.title(of: place) ?? "", at: place.coordinate)
        let today = Calendar.current.isDate(day, inSameDayAs: DayStore.today())
        let (written, reason) = inDay(day) { () -> (Bool, String) in
            let ok = store.writePoint(point)
            // Погода — только «я здесь» в сегодня, и только когда сегодня
            // открыт и в «Дне»: ответ погоды пишется в открытый день.
            if ok, today, store.isToday, let me, near(me.coordinate, place.coordinate) {
                store.noteWeather(at: me)
            }
            return (ok, store.closedReason)
        }
        guard written else { return shell.closed(reason) }
        Feel.light()
        // Показаны свои места — подсказать, где теперь искать точку (P996).
        shell.say(mapState.entries ? T("Отправлено в дневник", "Sent to the diary")
                  : T("Отправлено в дневник · видно в «Записях на карте»",
                      "Sent to the diary · shown in “Entries on the map”"), for: 2.5)
        cancel()
    }

    /// Убрать точку из дней дневника (P985) — каждый день сперва читается,
    /// потом правится, как всякая запись.
    private func forget(_ spot: CLLocationCoordinate2D, in days: [Date]) {
        var left = 0
        for day in days {
            let gone = inDay(day) { store.removePoints(at: spot) }
            if gone == 0 { left += 1 }
        }
        if left > 0 {
            shell.say(T("Из дневника убрано не всё: дней осталось — \(left).",
                        "Not everything left the diary: days kept — \(left)."))
        }
    }

    /// Сделать что-то в другом дне и вернуться (P985): дневник остаётся на
    /// том дне, где был.
    private func inDay<R>(_ day: Date, _ work: () -> R) -> R {
        let back = store.date
        let away = !Calendar.current.isDate(back, inSameDayAs: day)
        if away { store.go(to: day) }
        let result = work()
        if away { store.go(to: back) }
        return result
    }

    /// Подпись точки в дневнике (P985): название и через « — » что здесь
    /// было — одной строкой. Ничего не вписано — `nil`.
    static func title(of place: Place) -> String? {
        let name = place.name.trimmingCharacters(in: .whitespaces)
        let named = name == Geo.text(place.coordinate) ? "" : name
        let about = place.text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if about.isEmpty { return named.isEmpty ? nil : named }
        return named.isEmpty ? about : named + GeoPoint.dash + about
    }

    private func openDay(_ date: Date) {
        store.go(to: date)
        shell.tab = .diary
        shell.screen = .today
    }
}

/// Вкладка у правого края карты (P855): со скошенными краями и стрелкой
/// влево — заметна, но не мешает карте. Выше и чуть шире прежней (P1064,
/// автор: «очень маленькая, её практически не видно»).
private struct SwipeTab: View {
    var body: some View {
        TabOutline()
            // Полупрозрачная (P1066): карта под ней видна. Плотнее и длиннее,
            // ниже середины (P1229, автор: «менее прозрачным процентов на
            // 20, чуть длиннее и вниз на сантиметр»; на iPhone — немного
            // вниз и плотнее).
            .fill(Look.chrome.opacity(0.65))
            .overlay(TabOutline().stroke(Look.inkSoft.opacity(0.65), lineWidth: 1))
            .overlay(
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Look.inkSoft)
                    .offset(x: 1))
            .frame(width: 22, height: 116)
            .offset(y: UIDevice.current.userInterfaceIdiom == .pad ? 52 : 24)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Трапеция, прижатая к краю экрана: у края шире, внутрь скошена.
private struct TabOutline: Shape {
    func path(in r: CGRect) -> Path {
        let bevel: CGFloat = 12
        var p = Path()
        p.move(to: CGPoint(x: r.maxX + 1, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + 3, y: r.minY + bevel))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + bevel + 4),
                       control: CGPoint(x: r.minX, y: r.minY + bevel + 0.5))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - bevel - 4))
        p.addQuadCurve(to: CGPoint(x: r.minX + 3, y: r.maxY - bevel),
                       control: CGPoint(x: r.minX, y: r.maxY - bevel - 0.5))
        p.addLine(to: CGPoint(x: r.maxX + 1, y: r.maxY))
        return p
    }
}
