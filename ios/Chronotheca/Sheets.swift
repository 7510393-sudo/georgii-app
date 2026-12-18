import EventKit
import SwiftUI

// MARK: - Настройки

/// Шестерёнка: голубая бумажка, приклеенная к верхнему левому углу.
///
/// Та же порода, что и меню страницы: рука узнаёт их одинаково, а цвет
/// говорит, к чему бумажка относится — к дню или ко всему приложению.
struct SettingsSticker: View {

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var shell: Shell
    @State private var askingTrial = false
    /// Замеры скорости — долгим нажатием на «Версия» (P910).
    @State private var showingSpeed = false
    /// Где стоит верх листка, когда он на месте (P669): мерится один раз по
    /// неподвижной подложке листка, а не по самому листку, — тот едет.
    @State private var origin: CGFloat?

    /// Высота листка: он кончается над рваным краем нижней строки (P667),
    /// за вычетом поля под последней плашкой. Известна до выезда (P669):
    /// прежде верх прокрутки мерился, когда листок уже встал, и низ листка
    /// дорастал на глазах.
    private var height: CGFloat? {
        guard let origin, shell.barTop > origin + 300 else { return nil }
        return shell.barTop - Vellum.lip - origin - 8
    }

    /// Объём папки, посчитанный заранее (P486): пока листок открывался, объём
    /// дописывался в подпись «Резервной копии», и строки ниже съезжали.
    /// Теперь он известен до открытия — приложение считает его вскоре после
    /// запуска, а листок берёт готовое.
    static var cachedBytes: Int64?

    static func warm(_ root: URL?) {
        guard let root, cachedBytes == nil else { return }
        DispatchQueue.global(qos: .utility).async {
            let total = folderBytes(root)
            DispatchQueue.main.async { cachedBytes = total }
        }
    }

    static func folderBytes(_ root: URL) -> Int64 {
        var total: Int64 = 0
        let keys: Set<URLResourceKey> = [.fileAllocatedSizeKey, .isDirectoryKey]
        if let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys)) {
            for case let url as URL in walker {
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.isDirectory != true else { continue }
                total += Int64(values.fileAllocatedSize ?? 0)
            }
        }
        return total
    }

    /// Ширина записки: шире прежних 330, но так, чтобы справа оставалась
    /// полоска страницы, — по ней видно, где человек остался (P383).
    static var width: CGFloat { min(360, AppWindow.bounds.width - 40) }

    var body: some View {
        // Белый лист, разделы на нём — жёлтыми стикерами с тенью (P600).
        Sticker(side: .trailing, title: T("Настройки", "Settings"),
                width: Self.width, height: height, onDesk: true, close: close) {
          // Длинная бумажка прокручивается: разделов стало много (P249).
          ScrollViewReader { proxy in
          ScrollView {
           // Ленивая стопка (P475): листок строился целиком — все девять
           // частей, с десятками переключателей, — ещё до того, как он
           // начинал выезжать; экран замирал на это время, а потом
           // дёргался. Теперь строится то, что видно.
           LazyVStack(spacing: 0) {
            // Вид — тетрадь на голубой записке (P367): кружки-выбор,
            // «Открыть ›», одна главная кнопка. Нажимается только кнопка.
            //
            // Язык — первым: на незнакомом языке остальное не прочитать
            // (P355). Подпись на обоих языках, чтобы её нашли с любого.
            NoteCard { languagePart }
            // Покупка — сразу под языком, на первом экране (P1209):
            // проверяющий Apple смотрел верх настроек и до «О приложении»
            // внизу не долистал.
            NoteCard { purchasePart }
            NoteCard { entriesPart }
            NoteCard { privacyPart }
            NoteCard { dayPart }
            NoteCard { pagePart }.id(Overlays.extras)
            NoteCard { lookPart }
            NoteCard {
                aboutPart
                version
            }
            // Воздух под последней строкой («Версия», P585).
            Color.clear.frame(height: 16)
           }
          }
          // Открыли подсказкой с листа пера — к «Дополнениям» (P1379),
          // когда листок уже выехал: два хода разом дают скачки (P1280).
          .onAppear {
              guard let at = shell.overlays.settingsAt else { return }
              shell.overlays.settingsAt = nil
              // Строка внутри ленивой стопки — сперва её раздел, потом она
              // сама, посередине листка (P1383).
              let card = at == Overlays.ink ? Overlays.extras : at
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                  withAnimation(.easeOut(duration: Motion.big)) { proxy.scrollTo(card, anchor: .top) }
              }
              if card != at {
                  DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Motion.big + 0.05) {
                      withAnimation(.easeOut(duration: Motion.change)) { proxy.scrollTo(at, anchor: .center) }
                  }
              }
          }
          }
          // Прокрутка — всё, что листку осталось под шапкой (P669).
          .frame(maxHeight: .infinity)
          // Строки, уехавшие за край прокрутки, пальца не ловят (P673).
          .clipShape(Rectangle())
          .contentShape(Rectangle())
        }
        .animation(nil, value: height)
        .background {
            GeometryReader { g in
                Color.clear.onAppear {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { origin = g.frame(in: .global).minY }
                }
            }
        }
        .onAppear { shell.overlays.startPull() }
        .sheet(isPresented: $showingPDF) {
            PDFSheet(vault: vault, archive: archive)
        }
        .sheet(isPresented: $showingBackup, onDismiss: measureStorage) {
            BackupSheet().environmentObject(vault)
        }
        .sheet(isPresented: $showingImport, onDismiss: { archive.reload() }) {
            ImportSheet().environmentObject(vault).environmentObject(store)
        }
        .sheet(isPresented: $showingSync, onDismiss: measureStorage) {
            SyncSheet().environmentObject(vault).environmentObject(store).environmentObject(archive)
        }
        .sheet(isPresented: $showingTrash) {
            TrashSheet(vault: vault, save: { store.save() }) {
                store.load()
                archive.reload()
            }
        }
        .confirmationDialog(T("Пройти первый запуск?", "Try the first launch?"), isPresented: $askingTrial,
                            titleVisibility: .visible) {
            Button(T("Начать пробу", "Start the trial")) {
                close()
                // Как в первый раз: сначала мультфильм, потом приветствие (P1057).
                Intro.shared.play { shell.overlays.trialWelcome = true }
            }
            Button(T("Отмена", "Cancel"), role: .cancel) { }
        } message: {
            Text(T("Приложение откроется как в первый раз: мультфильм, приветствие, образцы дней. Всё это — в отдельной пробной папке; ваши записи останутся на месте и не изменятся. Вернуться к ним — здесь же, в настройках: «К своим».",
                   "The app opens as if for the first time: the short film, welcome, sample days. All of it lives in a separate trial folder; your entries stay where they are, untouched. To return to them — here in the settings: “Back”."))
        }
        .confirmationDialog(T("Где хранить записи", "Where to keep entries"), isPresented: $choosingPlace,
                            titleVisibility: .visible) {
            // Папки самого приложения больше не предлагаем: iPhone стирает
            // её вместе с приложением (P366).
            Button(T("Выбрать папку…", "Choose a folder…")) {
                close()
                shell.overlays.picking = true
            }
            Button(T("Отмена", "Cancel"), role: .cancel) { }
        } message: {
            // Три места честно (P633, docs/50): что куда уходит и у кого копия.
            Text(T("«На \(Device.word)»: записи никуда не уходят, синхронизации нет. ", "On My \(Device.word): entries never leave the phone, no sync. ")
                 + T("«В iCloud Drive»: записи и на iPad, и на Mac, копия лежит у Apple. ", "In iCloud Drive: entries on your iPad and Mac too, and Apple keeps a copy. ")
                 + T("«В iCloud Drive» с «Расширенной защитой данных» (включается в Настройках \(Device.word)): то же, но копию прочитают только ваши устройства. ", "In iCloud Drive with Advanced Data Protection (turn it on in \(Device.word) Settings): the same, but only your own devices can read the copy. ")
                 + T("Папка переживёт удаление приложения. ", "The folder outlives deleting the app. ")
                 + T("Записи, что уже есть, приложение предложит перенести.", "The app will offer to move the entries you already have."))
        }
        // Объём памяти считается, когда листок уже выехал (P475): ответ
        // менял строку и размер листка посреди движения — отсюда дёргание.
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { measureStorage() } }
    }

    @ViewBuilder private var languagePart: some View {
        // Заголовок — на языке приложения, как всё остальное (P380).
        NoteSection(title: T("Язык", "Language"))
        // Язык — в Настройках iPhone, как у всех приложений (P633): там
        // у приложения с переводами стоит своя строка «Язык».
        NoteRow(title: T("Язык приложения", "App language"),
                info: T("Язык приложения выбирается в Настройках \(Device.word): Приложения → RollingDays → Язык.",
                          "The app’s language is chosen in \(Device.word) Settings: Apps → RollingDays → Language.")) {
            NoteButton(title: T("Открыть ›", "\(Device.word) Settings ›")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
    }

    @ViewBuilder private var entriesPart: some View {
        NoteSection(title: T("Записи", "Entries"))
        // Порядок — от того, где лежат записи, к тому, как их взять с
        // собой (P428).
        // «Данные в сохранности?» — строчкой под хранилищем, а не своей
        // строкой (P1005, свежий взгляд `docs/88` п. 11).
        place
        // Сверить с другим устройством (P1196, P1207): под хранилищем.
        NoteRow(title: T("Сверить с другим устройством", "Sync with another device")) {
            // В полной части (P1306): записи между устройствами одной
            // учётной записи идут и через iCloud Drive, копия и PDF — бесплатно.
            NoteButton(title: T("Сверить ›", "Sync ›")) {
                if Plus.open { showingSync = true } else { Purchase.shared.open() }
            }
        }
        // Жмут — и весь архив переезжает, а не только то, что будет
        // написано дальше (P325).
        NoteRow(title: T("Перенести архив", "Move the archive elsewhere")) {
            NoteButton(title: T("Выбрать ›", "Choose ›")) { choosingPlace = true }
        }
        // «Вернуться к прежней папке» больше нет (P468): перенос забирает
        // записи с собой, и прежняя папка после него пуста — возврат туда
        // открывал пустой архив. Передумал — тот же «Перенести архив».
        // Резервная копия (P368): когда была, сколько, куда. Пора — кнопка
        // мигает красным «Пора сделать» (P428).
        NoteRow(title: T("Резервная копия", "Backup"), detail: Backup.detail(size: storageBytes),
                detailColor: Backup.healthy ? Look.inkSoft : .orange, pinned: true) {
            if Backup.healthy {
                // Как прочие кнопки настроек (P979, P982).
                NoteButton(title: T("Сделать ›", "Make ›")) { showingBackup = true }
            } else {
                DueButton(title: T("Пора сделать", "Time to make one")) { showingBackup = true }
            }
        }
        // Записи за срок одной книгой (P296).
        NoteRow(title: T("PDF за выбранный срок", "PDF for a period")) {
            NoteButton(title: T("Собрать ›", "Make ›")) { showingPDF = true }
        }
        // Корзина дней (P295): вернуть или удалить навсегда.
        NoteRow(title: T("Корзина", "Trash")) {
            NoteButton(title: T("Открыть ›", "Open ›")) { showingTrash = true }
        }
        // Другие приложения — одной строкой (P1005, вместо двух строк
        // «Из другого» и «В другое»): перенос из других дневников —
        // бесплатно всегда (M14, P378); уйти можно в любой день — записи и
        // так обычные файлы (P428).
        NoteRow(title: T("Другие приложения", "Other apps")) {
            Menu {
                Button(T("Из другого приложения", "From another app")) { showingImport = true }
                Button(T("В другое приложение", "To another app")) { showingLeave = true }
            } label: {
                Text(T("Открыть ›", "Open ›"))
                    .font(Look.sans(13.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: NoteButton.width - 22)
                    .modifier(Tag(look: .plain))
            }
            .buttonStyle(.plain)
        }
        .alert(T("Как перейти в другое приложение", "How to move to another app"), isPresented: $showingLeave) {
            Button(T("Собрать PDF", "Make a PDF")) { showingPDF = true }
            Button(T("Понятно", "Got it"), role: .cancel) { }
        } message: {
            Text(T("Ничего выгружать не нужно: записи — обычные текстовые файлы Markdown в вашей папке, по дню на файл, снимки и голос — рядом в своих папках. Их открывают Obsidian, iA Writer и любой текстовый редактор: укажите им эту папку. Для чтения и печати — PDF за любой срок.",
                   "There is nothing to export: your entries are plain Markdown text files in your folder, one per day, with photos and voice next to them in their own folders. Obsidian, iA Writer and any text editor open them: point them at this folder. For reading and printing, make a PDF for any period."))
        }
    }

    @ViewBuilder private var privacyPart: some View {
        NoteSection(title: T("Защита", "Privacy"))
        // Совет — одной строчкой под замком, без новых строк (P600, по
        // docs/50): меню и так длинное. Страница в переключателе приложений
        // под замком и так прячется (P293).
        NoteRow(title: T("Замок: Face ID или код", "Lock: Face ID or passcode"),
                // Честно, что закрыто, а что нет (P1033, docs/67 §6): замок —
                // не шифрование, записи — открытые файлы в папке.
                info: T("Замок закрывает приложение от посторонних глаз. Сами записи — обычные файлы в вашей папке: их защищают код \(Device.word) и ваш Apple ID. Для полной защиты можно включить двухфакторную защиту Apple ID и «Расширенную защиту данных» в iCloud.",
                          "The lock keeps the app away from other eyes. The entries themselves are ordinary files in your folder: your \(Device.word) passcode and your Apple ID protect them. For fuller protection you can turn on two-factor authentication for your Apple ID and Advanced Data Protection in iCloud.")) {
            Lever(isOn: lockChoice)
        }
        // Чужая клавиатура с «полным доступом» видит всё набранное (P633, по
        // docs/50): выключатель, как у банковских приложений.
        NoteRow(title: T("Без чужих клавиатур", "No third-party keyboards"),
                info: T("Клавиатуры из App Store (например, Gboard или SwiftKey) могут видеть всё, что вы набираете, если у них включён «полный доступ». Когда выключатель включён, в RollingDays работает только обычная клавиатура \(Device.word). Может понадобиться перезапуск приложения.",
                          "Keyboards from the App Store (such as Gboard or SwiftKey) can see everything you type if they have “Full Access”. When this is on, only the standard \(Device.word) keyboard works in RollingDays. You may need to restart the app.")) {
            Lever(isOn: $ownKeyboardOnly)
        }
    }

    @ViewBuilder private var dayPart: some View {
        NoteSection(title: T("День", "Day"))
        // «Новый день начинается в» убрано (P915): день начинается в полночь.
        // Напоминание о дневнике (P444) — в любой час с шести утра до
        // одиннадцати вечера (P602), а не только 20, 21 или 22: списком.
        // Выключатель, как у прочих строк (P1210); час — строкой под ним,
        // пока напоминание включено.
        NoteRow(title: T("Напоминание", "Diary reminder"),
                info: T("Короткая мысль в этот час — если в дневнике сегодня пусто.",
                        "A short thought at this hour — if today’s diary is empty.")) {
            Lever(isOn: Binding(get: { evening >= 0 }, set: { on in
                withAnimation(.easeInOut(duration: Motion.change)) { setEvening(on ? eveningLast : -1) }
            }))
        }
        if evening >= 0 {
            NoteRow(title: T("В котором часу", "At what time")) {
                Menu {
                    ForEach(6..<24, id: \.self) { h in
                        Button(Clock.hour(h)) { setEvening(h) }
                    }
                } label: {
                    Text(Clock.hour(evening) + " ▾")
                        .font(Look.sans(13.5, weight: .semibold))
                        .modifier(Tag(look: .chosen))
                }
            }
            .transition(.opacity)
        }
        NoteRow(title: T("«Итоги дня»", "“How the day went”")) {
            Lever(isOn: Binding(get: { !noAsk }, set: { noAsk = !$0 }))
        }
    }

    private func setEvening(_ hour: Int) {
        evening = hour
        if hour >= 0 { eveningLast = hour }
        if hour >= 0 {
            Reminders.ask { _ in store.planEvening() }
        } else {
            store.planEvening()
        }
    }

    /// Что показывать на странице дня (P602): итоги, погода с градусами,
    /// «Здоровье», события Календаря. Прежде всё это стояло в «Дне», и
    /// градусы оказывались рядом с началом недели.
    @ViewBuilder private var pagePart: some View {
        // Всё, что приходит на страницу не от человека, — здесь и
        // выключено, пока он сам не включит (P452, P609).
        NoteSection(title: T("Дополнения", "Extras"))
        // Погоды нет — почему (P354). Текст можно выделить и прислать.
        NoteRow(title: T("Погода", "Weather"),
                info: T("Погода в шапке дня берётся из Погоды Apple, градусы — как в настройках \(Device.word). Если погоды нет, причина появится красным под выключателем. Условия Погоды Apple — по кнопке ниже.",
                        "The weather at the top of a day comes from Apple Weather; degrees follow your \(Device.word) settings. If there is no weather, the reason appears in red under the switch. Apple Weather terms are on the button below."),
                infoLink: (T("Условия", "Terms"), WeatherNote.legal)) {
            Lever(isOn: Binding(get: { !noWeather && Plus.open }, set: { on in
                // Погода — в полной части (P1306).
                guard !on || Plus.open else { return Purchase.shared.open() }
                noWeather = !on
                if on { store.fetchWeatherIfNeeded() }
            }))
        }
        if !noWeather, let trouble = store.weatherTrouble {
            Text(trouble)
                .font(Look.sans(11.5))
                .foregroundStyle(Color.red.opacity(0.8))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
        }
        // «Здоровье» в шапке дневника (P378): включили — iPhone спросит.
        // Не вышло спросить — подсказка прямо под выключателем (P503).
        if HealthDay.available {
            NoteRow(title: T("Здоровье", "Health: steps, sleep, workouts"),
                    detail: healthDetail, pinned: true,
                    info: healthHint + (health ? healthToday.map { "\n\n" + $0 } ?? "" : "")) {
                Lever(isOn: Binding(get: { health && Plus.open }, set: { on in
                    // Шаги и «Здоровье» — в полной части (P1132).
                    guard !on || Plus.open else { return Purchase.shared.open() }
                    health = on
                    if on { HealthDay.ask { healthIssue = !$0 } } else { healthIssue = false; HealthDay.changed() }
                }))
            }
            .onAppear { if health { HealthDay.ask { healthIssue = !$0 } } }
            .task(id: health) { healthToday = health ? await HealthDay.todayCheck() : nil }
        }
        // События Календаря iPhone в плане (P376).
        // Одной строкой (P852): нет доступа — строка «Доступ к Календарю»
        // ниже, второй строки здесь не надо.
        NoteRow(title: T("События Календаря", "Calendar events"),
                info: T("События из приложения «Календарь» на \(Device.word) показываются над делами дня, по времени. Какие календари и как показывать, настраивается в самом «Календаре»; о событиях напоминает тоже он. Нужен доступ к Календарю — \(Device.word) спросит один раз.",
                        "Events from the Calendar app on your \(Device.word) appear above the day’s tasks, by time. Which calendars exist and how they look is set in Calendar itself, and Calendar sends the reminders. It needs Calendar access; \(Device.word) asks once.")) {
            Lever(isOn: Binding(get: { calendarEvents }, set: { on in
                calendarEvents = on
                if on, DayEvents.status == .notDetermined { DayEvents.ask { _ in } }
            }))
        }
        if calendarEvents && eventsDenied {
            NoteRow(title: T("Доступ к Календарю", "Calendar access")) {
                NoteButton(title: T("Открыть ›", "Open ›")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        if calendarEvents {
            NoteRow(title: T("Праздники и дни рождения", "Holidays and birthdays")) {
                // Один рычажок вместо двух кнопок (P914).
                Lever(isOn: $calendarHolidays)
            }
        }
        // Расшифровка Google (P1366): включается только после предупреждения.
        // Здесь, в «Дополнениях» (P1379, автор; прежде — в «Защите»).
        if Pen.here {
            // Читает ли уже Google — строкой под выключателем (P1380, автор:
            // «скачал, ничего не изменилось»): пока словаря нет, читает Apple.
            NoteRow(title: T("Расшифровка рукописи Google", "Google handwriting recognition"),
                    detail: inkGoogle ? (inkReady
                        ? T("Словарь скачан — расшифровывает Google", "Dictionary ready — Google reads")
                        : T("Словарь ещё не скачан — пока расшифровывает Apple. Нужна сеть", "Dictionary not downloaded yet — Apple reads for now. Needs a network")) : nil,
                    info: T("Google ML Kit расшифровывает рукопись по движениям пера и обычно точнее. Словарь языка (около 20 МБ) скачивается с серверов Google один раз. Рукопись распознаётся на \(Device.word) и никуда не уходит. Выключено — расшифровывает Apple.",
                              "Google ML Kit reads handwriting from the pen’s movements and is usually more accurate. The language dictionary (about 20 MB) downloads from Google’s servers once. Handwriting is recognised on your \(Device.word) and goes nowhere. When off, Apple recognises it.")) {
                Lever(isOn: Binding(get: { inkGoogle }, set: { on in
                    if on { askingInk = true } else { inkGoogle = false }
                }))
            }
.id(Overlays.ink)
                        .task(id: inkGoogle) {
                // Словарь качается в фоне — проверять, пока листок открыт.
                if inkGoogle { HandInk.fetch() }
                while inkGoogle && !Task.isCancelled {
                    inkReady = HandInk.ready
                    if inkReady { break }
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            .alert(T("Включить расшифровку Google?", "Turn on Google recognition?"), isPresented: $askingInk) {
                Button(T("Включить", "Turn on")) {
                    inkGoogle = true
                    HandInk.fetch()
                }
                Button(T("Отмена", "Cancel"), role: .cancel) { }
            } message: {
                Text(T("Словарь языка (около 20 МБ) скачается с серверов Google один раз. Рукопись распознаётся на \(Device.word) и никуда не уходит. Google может получать общие сведения о работе библиотеки — без ваших записей.",
                       "The language dictionary (about 20 MB) will download from Google’s servers once. Handwriting is recognised on your \(Device.word) and goes nowhere. Google may receive general information about how the library works — without your entries."))
            }
        }
    }

    private var eventsDenied: Bool {
        DayEvents.status == .denied || DayEvents.status == .restricted || DayEvents.status == .writeOnly
    }

    @ViewBuilder private var lookPart: some View {
        NoteSection(title: T("Вид", "Appearance"))
        NoteRow(title: T("Тема", "Theme")) {
            Choice(options: [("system", T("системная", "system")), ("light", T("светлая", "light")),
                             ("dark", T("тёмная", "dark"))], selection: $theme)
        }
        // Шрифт — в две строки: название и первый вариант, ниже справа
        // остальные (P691).
        NoteRow(title: T("Шрифт записи", "Entry font")) {
            Choice(options: Prefs.fonts.prefix(1).map { ($0.key, $0.name) }, selection: $fontKey,
                   labelFont: { key, on in Prefs.sampleFont(key, bold: on) })
        }
        Choice(options: Prefs.fonts.dropFirst().map { ($0.key, $0.name) }, selection: $fontKey,
               labelFont: { key, on in Prefs.sampleFont(key, bold: on) })
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 12)
            .padding(.top, -3)
            .padding(.bottom, 9)
        // Гамма — одним выбором, и «Старая бумага» — её пункт (P997, автор:
        // «старая бумага — тоже цветовая гамма»; отменяет отдельный рычажок
        // P730/P737 и шалфей с лавандой P683).
        NoteRow(title: T("Цветовая гамма", "Colour scheme")) {
            SchemeChoice(tint: $calendarTint, plain: $plainPast)
        }
    }

    @ViewBuilder private var purchasePart: some View {
        NoteSection(title: T("Полная версия", "Full version"))
        // Покупка: проба, потом разовая (M14, P432, P1134).
        NoteRow(title: T("RollingDays навсегда", "RollingDays for good"), detail: Purchase.shared.summary) {
            // Листок покупки — поверх настроек; закрыли — снова настройки
            // (P458): прежде настройки закрывались, и человек терялся.
            NoteButton(title: T("Открыть ›", "Open ›")) {
                Purchase.shared.open()
            }
            .accessibilityIdentifier("settings.purchase")
        }
    }

    @ViewBuilder private var aboutPart: some View {
        NoteSection(title: T("О приложении", "About"))
        // Проба первого запуска — только для автора: долгим нажатием на
        // «Версию», в «Замерах» (P1041).
        if vault.inTrial {
            NoteRow(title: T("Идёт проба первого запуска", "Trying the first launch"),
                    detail: T("Образцы — в пробной папке. Ваши записи на месте.",
                              "The samples are in a trial folder. Your entries are untouched.")) {
                NoteButton(title: T("К своим ›", "Back ›")) {
                    close()
                    vault.endTrial()
                }
            }
        }
        // Мультфильм первого запуска ещё раз (P1057, вместо курса жестов
        // P1041).
        NoteRow(title: T("Как устроено", "How it works"),
                detail: T("Мультфильм: прошлое, будущее, карта, календарь.",
                          "A short film: past, future, map, calendar.")) {
            NoteButton(title: T("Показать ›", "Show ›")) {
                close()
                Intro.shared.play()
            }
            // Робот ролика для App Store (P1163) находит её по имени: «Show ›»
            // есть и у «Хранения».
            .accessibilityIdentifier("settings.intro")
        }
        // Письмо автору (P1289, `docs/93` п. 6): из почты самого человека, с
        // версией и устройством; само приложение ничего не отправляет.
        NoteRow(title: T("Написать автору", "Write to the author"),
                detail: T("Из вашей почты, с версией приложения и устройством.",
                          "From your own mail, with the app version and device.")) {
            NoteButton(title: T("Написать ›", "Write ›")) {
                if let url = Feedback.mail { UIApplication.shared.open(url) }
            }
            .accessibilityIdentifier("settings.write")
        }
    }

    @State private var storageBytes: Int64? = SettingsSticker.cachedBytes
    @State private var showingLeave = false

    /// Сколько места занимает вся папка — не только записи, но и снимки,
    /// голос, видео и документы. Считаем не на каждый штрих, а один раз,
    /// пока листок открыт, и в стороне от главного потока — папка может
    /// быть большой (P315).
    private func measureStorage() {
        guard let root = vault.root else { return }
        DispatchQueue.global(qos: .utility).async {
            let total = SettingsSticker.folderBytes(root)
            DispatchQueue.main.async {
                // Без движения (P485): строки ниже не должны ехать.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { storageBytes = total }
                SettingsSticker.cachedBytes = total
            }
        }
    }

    @AppStorage(Reminders.eveningKey) private var evening = -1
    /// Час, выбранный в прошлый раз: выключатель включает напоминание на нём.
    @AppStorage("reminders.eveningLast") private var eveningLast = 21
    @AppStorage(Prefs.lock) private var locked = false
    @AppStorage(Prefs.ownKeyboardOnly) private var ownKeyboardOnly = false
    @AppStorage(Prefs.inkGoogle) private var inkGoogle = false
    @State private var askingInk = false
    @State private var inkReady = false
    @AppStorage(Prefs.theme) private var theme = "system"
    @AppStorage(Prefs.font) private var fontKey = "newyork"
    @AppStorage(Prefs.noWeather) private var noWeather = false
    @AppStorage(Prefs.noAsk) private var noAsk = false
    @AppStorage(Prefs.plainPast) private var plainPast = false
    @AppStorage(DayEvents.onKey) private var calendarEvents = true
    @AppStorage(HealthDay.key) private var health = false
    /// iPhone не смог спросить разрешение на «Здоровье» — у сборки нет права
    /// (P503).
    @State private var healthIssue = false

    /// Что «Здоровье» отдало за сегодня (P604) — видно, есть ли данные.
    @State private var healthToday: String?

    private var healthDetail: String? {
        guard health else { return nil }
        if healthIssue {
            return T("У этой сборки нет права на «Здоровье» — \(Device.word) не может спросить разрешение.",
                     "This build has no Health permission, so \(Device.word) cannot ask for access.")
        }
        // Итог проверки — в окошке «i» вместе с путём (P852, прежде на виду,
        // P687): строка — одна; на виду только беда с правом.
        return nil
    }

    /// Путь, который помог автору (24.10): шагов не было с весны — iPhone
    /// их не считал, а не прятал.
    private var healthHint: String {
        T("Шаги, сон и тренировки берутся из «Здоровья» и показываются в шапке дня; \(Device.word) спросит разрешение один раз. Нет строки? Шаги считает \(Device.word): Настройки → Конфиденциальность и безопасность → Движение и фитнес → «Отслеживание фитнеса». Доступ: «Здоровье» → ваш значок → Приложения → RollingDays.",
          "Steps, sleep and workouts come from Health and show at the top of a day; \(Device.word) asks for permission once. No line? \(Device.word) counts steps: Settings → Privacy & Security → Motion & Fitness → Fitness Tracking. Access: Health → your picture → Apps → RollingDays.")
    }
    @AppStorage(DayEvents.holidaysKey) private var calendarHolidays = false
    @AppStorage(Prefs.calendarTint) private var calendarTint = "distance"
    @State private var showingTrash = false
    @State private var showingPDF = false
    @State private var showingBackup = false
    @State private var showingImport = false
    @State private var showingSync = false


    /// Замок меняется, только если телефон подтвердил владельца: иначе
    /// можно запереться и не открыть (P249).
    private var lockChoice: Binding<Bool> {
        Binding(get: { locked }, set: { want in
            LockView.check(reason: want ? T("Закрыть записи замком", "Lock your entries")
                                        : T("Снять замок с записей", "Unlock your entries")) { ok in
                if ok { locked = want } else {
                    shell.say(T("\(Device.word) не узнал вас — замок остался как был.", "The \(Device.word) didn’t recognise you — the lock stays as it was."))
                }
            }
        })
    }

    @State private var choosingPlace = false
    @State private var showingSafety = false
    @EnvironmentObject private var store: DayStore

    @EnvironmentObject private var archive: Archive
    @Environment(\.openURL) private var openURL

    /// Сколько файлов и места занято, а путь — блёкло, справочно (P316:
    /// переименовано из «Записи лежат здесь», раньше показывал только
    /// путь и число файлов, без объёма).
    ///
    /// Строка целиком — кнопка: нажатие открывает ту же папку в «Файлах».
    /// Раньше это было две строки — теперь одна (P305).
    private var place: some View {
        VStack(alignment: .leading, spacing: 0) {
            NoteRow(title: T("Хранилище", "Storage"), detail: vault.friendlyPath + "\n" + count, pinned: true) {
                NoteButton(title: T("Где ›", "Show ›")) {
                    close()
                    if let link = vault.filesLink { openURL(link) }
                }
            }
            safety
            // Без связи — «Хранить загруженным» (P633, docs/50): в iCloud
            // iPhone выгружает давно не открытые файлы, и без сети записи
            // не открываются.
            if vault.friendlyPath.hasPrefix("iCloud Drive") {
                Text(T("Без связи: в «Файлах» нажмите на папку и подержите → «Хранить загруженным».",
                       "Without a connection: in Files, press and hold the folder → “Keep Downloaded”."))
                    .font(Look.sans(11.5))
                    .foregroundStyle(Look.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            if let parent = vault.nestedIn {
                Text(T("Похоже, это папка внутри архива, а не сам архив. Прежние ", "This looks like a folder inside the archive, not the archive itself. Earlier ")
                     + T("записи, скорее всего, лежат уровнем выше — в «\(parent)». ", "entries are most likely one level up — in “\(parent)”. ")
                     + T("Нажмите «Перенести архив» и выберите саму «\(parent)»: ", "Tap “Move the archive” and choose “\(parent)” itself: ")
                     + T("приложение узнает архив и предложит перенести туда то, ", "the app will recognise the archive and offer to move there ")
                     + T("что записано здесь.", "what was written here."))
                    .font(Look.sans(11.5))
                    .foregroundStyle(Color.red.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
        }
    }

    /// «Данные в сохранности?» — строчкой сразу под хранилищем (P1005,
    /// вместо своей строки с ярлычком P326): зелёное «в сохранности» или
    /// заметное красное «не защищены», если записи живут только внутри
    /// «RollingDays» и пропадут вместе с ней. Касание — объяснение.
    private var safety: some View {
        Button {
            showingSafety = true
        } label: {
            HStack(spacing: 5) {
                if vault.onPhone {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Text(T("Данные не защищены", "Your data is not protected") + " ›")
                        .font(Look.sans(13.5, weight: .bold))
                        .foregroundStyle(.red)
                } else {
                    Text("✓ " + T("Данные в сохранности", "Your data is safe") + " ›")
                        .font(Look.sans(13, weight: .semibold))
                        .foregroundStyle(Color(red: 0.23, green: 0.6, blue: 0.35))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingSafety) {
            SafetySheet(onPhone: vault.onPhone, inCloud: vault.inCloud, stuck: vault.uploadStuck()) {
                showingSafety = false
                choosingPlace = true
            }
        }
    }

    private var count: String {
        var out = T("Файлов с записями: \(archive.files)", "Entry files: \(archive.files)")
        if let storageBytes {
            out += T(" · занято: ", " · size: ") + ByteCountFormatter.string(fromByteCount: storageBytes,
                                                              countStyle: .file)
        }
        if archive.awayFiles > 0 {
            out += T(" · ещё в iCloud: \(archive.awayFiles)", " · still in iCloud: \(archive.awayFiles)")
            out += archive.fetching ? T(", скачиваются", ", downloading") : ""
        }
        return out
    }

    private var version: some View {
        HStack {
            Text(T("Версия", "Version"))
                .font(Look.sans(12))
                .foregroundStyle(Look.inkFaint)
            Spacer()
            Text(Build.label)
                .font(Look.mono(12))
                .foregroundStyle(Look.inkSoft)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        // Замеры скорости (P910): сколько заняли запуск и открытие разделов
        // на этом телефоне с этим архивом. Для автора и для тех, кто пишет
        // о медленной работе: снимок этого окна говорит, что именно медлит.
        .onLongPressGesture { showingSpeed = true }
        .sheet(isPresented: $showingSpeed) {
            SpeedSheet(bytes: storageBytes, trial: vault.inTrial || !Build.testing ? nil : {
                // Только в TestFlight (P1005). Окно «Замеров» сперва уходит,
                // потом вопрос (P1041).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { askingTrial = true }
            })
        }
    }

    private func close() {
        shell.overlays.tuckIn()
    }
}

/// «Данные в сохранности?» — коротко, что означает ответ, и что делать,
/// если «нет» (P326).
struct SafetySheet: View {
    let onPhone: Bool
    /// Папка в iCloud: строки про «Недавно удалённые» и про записи,
    /// которые не уходят в iCloud (P575).
    var inCloud = false
    var stuck = false
    /// Закрыть и сразу открыть выбор папки — из «нет» ведёт прямо к делу.
    let moveNow: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Бумага и чернила приложения, а не системный вид (P1059): своя
        // шапка вместо строки навигации iPhone.
        VStack(spacing: 0) {
            ZStack {
                Text(T("Данные в сохранности?", "Is my data safe?"))
                    .font(Look.sans(16, weight: .semibold))
                    .foregroundStyle(Look.ink)
                HStack {
                    Spacer()
                    Button(T("Готово", "Done")) { dismiss() }
                        .font(Look.sans(16, weight: .semibold))
                        .foregroundStyle(Look.accent)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            ScrollView {
            VStack(spacing: 18) {
                Image(systemName: onPhone ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(onPhone ? Look.pin : Look.inkSoft)

                Text(onPhone ? T("Данные не защищены", "Your data is not protected") : T("Данные в сохранности", "Your data is safe"))
                    .font(Look.serif(23, weight: .semibold))
                    .foregroundStyle(Look.ink)

                Text(onPhone
                     ? T("Записи лежат внутри самой «RollingDays», на этом \(Device.word). ", "Your entries are inside RollingDays itself, on this \(Device.word). ")
                       + T("Если приложение удалить, \(Device.word) сотрёт их вместе с ним, без возврата.", "If the app is deleted, the \(Device.word) erases them with it, for good.")
                     : T("Записи лежат вне приложения, в вашей папке. Если «RollingDays» удалить, ", "Your entries are outside the app, in your own folder. If RollingDays is deleted, ")
                       + T("они останутся на месте: в «Файлах», в облаке, на других устройствах.", "they stay where they are: in Files, in the cloud, on other devices."))
                    .font(Look.sans(15))
                    .foregroundStyle(Look.inkSoft)
                    .multilineTextAlignment(.center)

                if !onPhone, inCloud {
                    if stuck {
                        Text(T("Записи этих дней пока не ушли в iCloud, и на других устройствах их ещё нет. "
                               + "Обычно в iCloud кончилось место или выключен iCloud Drive: это видно в "
                               + "«Настройки» › ваше имя › iCloud. На этом \(Device.word) записи целы.",
                               "Entries from these days have not reached iCloud yet, so other devices do not have "
                               + "them. Usually iCloud is out of space or iCloud Drive is off: see Settings › your "
                               + "name › iCloud. On this \(Device.word) the entries are safe."))
                            .font(Look.sans(15))
                            .foregroundStyle(Look.ink)
                            .multilineTextAlignment(.center)
                    }
                    Text(T("Удалили что-то по ошибке — в «Файлах» есть «Недавно удалённые»: "
                           + "iCloud Drive держит там удалённое 30 дней.",
                           "Deleted something by mistake? Files has “Recently Deleted”: "
                           + "iCloud Drive keeps deleted items there for 30 days."))
                        .font(Look.sans(13))
                        .foregroundStyle(Look.inkSoft)
                        .multilineTextAlignment(.center)
                }

                if onPhone {
                    Button {
                        moveNow()
                    } label: {
                        Text(T("Перенести архив и писать в другое место", "Move the archive and write elsewhere"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle())
                }
            }
            .padding(28)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground { PaperBack() }
    }
}

/// Номер сборки на виду.
///
/// Без него нельзя ответить на вопрос «а это новая версия или старая?» —
/// ни мне по журналам сборки, ни человеку с телефоном в руках.
enum Build {
    static var label: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Сборка из TestFlight, Xcode или проверок, а не из App Store (P1005):
    /// у TestFlight чек покупок — «sandboxReceipt», у отладки — с флагом.
    static let testing: Bool = {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
}

// MARK: - Ролик времени

/// Время дела, напоминание и повтор — одним окном (P872, автор: «чтобы не
/// крутить две рулетки, а в два движения выбрать время, периодичность и
/// напоминание»; вместо двух окон — времени и колокольчика, P152, P194).
/// Ролик один — время дела; под ним «Напомнить» только кнопками, считая от
/// этого времени (P873: второго ролика нет). В файле напоминание
/// по-прежнему точным временем «(напомнить ЧЧ:ММ)».
struct RollerSheet: View {

    let roller: Overlays.Roller

    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell
    /// Время дела.
    @State private var picked = Date()
    /// Напоминание, записанное раньше на своё время, не по кнопке.
    @State private var keptBell: String?
    @State private var bell: Bell = .off
    /// Повтор дела (P359): нет, каждый день, неделю, месяц, год.
    @State private var every: Repeat.Every?
    /// Окно покупки — поверх ролика: из-под листа ролика окно корня не
    /// откроется (P1308).
    @State private var buying = false
    @ObservedObject private var purchase = Purchase.shared

    /// Когда напомнить.
    enum Bell {
        case off, atTime, before15, before60, morning
        /// Записанное на своё время (в файле или прежним роликом): кнопки не
        /// горят, напоминание остаётся, пока не нажали другую (P873).
        case kept

        var title: String {
            switch self {
            case .off: return T("нет", "no")
            case .atTime: return T("в это время", "at the time")
            case .before15: return T("за 15 мин", "15 min before")
            case .before60: return T("за 1 час", "1 hour before")
            case .morning: return T("в 9 утра", "at 9 am")
            case .kept: return ""
            }
        }
    }

    var body: some View {
        NavigationStack {
            // Ролик посередине, слева столбиком повтор, справа — напоминание
            // (P874, автор).
            // Ролик — узкий, с просветом от кнопок (P882, автор: «окошко
            // ролика слишком широкое и чувствительное — выставляя повтор, всё
            // время задеваешь его пальцем»).
            HStack(alignment: .center, spacing: 8) {
                column(T("Повторять", "Repeat"),
                       [nil, .day, .week, .month, .year] as [Repeat.Every?],
                       chip: { kind in
                           chip(kind?.title ?? T("нет", "no"), on: every == kind) {
                               // Повтор — в полной части (P1308): снять можно всегда.
                               if kind != nil, !Plus.open { return buying = true }
                               every = kind
                           }
                       })
                // С AM/PM ролику нужно шире — иначе часы 10–12 обрезаны
                // (снимок CI к P882).
                TimeWheel(time: $picked)
                    .frame(width: Clock.twelve ? 176 : 140)
                    .clipped()
                column(T("Напомнить", "Remind"),
                       [Bell.off, .atTime, .before15, .before60, .morning],
                       chip: { kind in chip(kind.title, on: bell == kind) { bell = kind } })
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle(T("Время", "Time"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Отказ от времени — словом, а не «Отменой» (P49, P150):
                // дело остаётся без часа; напоминание «в 9 утра» и своё
                // остаётся, от времени дела — снимается.
                ToolbarItem(placement: .topBarLeading) {
                    Button(T("Без времени", "No time")) { apply(time: nil) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(T("Готово", "Done")) { apply(time: picked) }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                guard let i = store.index(of: roller.id) else { return }
                let row = store.planRows[i]
                let time = Clock.date(row.time)
                // Нет времени — ролик с 9 утра: самое частое начало дня (P330).
                picked = Clock.snap(time ?? Clock.at(9))
                bell = Self.bell(row.bell, time: row.time)
                keptBell = row.bell
                every = row.repeats?.every
            }
        }
        .presentationDetents([.height(330)])
        .sheet(isPresented: $buying) { PurchaseSheet(purchase: purchase) }
    }

    /// Какой готовый ответ у записанного напоминания.
    static func bell(_ bell: String?, time: String?) -> Bell {
        guard let bell else { return .off }
        if let t = Clock.date(time) {
            if Clock.text(t) == bell { return .atTime }
            if Clock.text(t.addingTimeInterval(-900)) == bell { return .before15 }
            if Clock.text(t.addingTimeInterval(-3600)) == bell { return .before60 }
        }
        if Clock.text(Clock.at(9)) == bell { return .morning }
        return .kept
    }

    /// Столбик готовых ответов с подписью сверху (P874).
    private func column<Item: Hashable, Chip: View>(
        _ title: String, _ items: [Item],
        chip: @escaping (Item) -> Chip) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(Look.sans(12, weight: .semibold))
                .foregroundStyle(Look.inkSoft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            ForEach(items, id: \.self) { chip($0) }
        }
        .frame(width: 86)
    }

    private func chip(_ title: String, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button {
            // Щелчок, как у будильника (P267).
            Feel.tick()
            pick()
        } label: {
            // Все кнопки одного роста и одним шрифтом (P885, автор): длинная
            // надпись — в две строки, а не мельче.
            Text(title)
                .font(Look.sans(12))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.9)
                .foregroundStyle(on ? Look.planBg : Look.accent)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(on ? Look.accent : Look.chrome, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Look.accent.opacity(0.35)))
        }
        .buttonStyle(.plain)
    }

    /// Напоминание по выбранному ответу — от времени дела `time`.
    private func bellText(_ time: Date?) -> String? {
        switch bell {
        case .off: return nil
        case .atTime: return time.map(Clock.text)
        case .before15: return time.map { Clock.text($0.addingTimeInterval(-900)) }
        case .before60: return time.map { Clock.text($0.addingTimeInterval(-3600)) }
        case .morning: return Clock.text(Clock.at(9))
        case .kept: return keptBell
        }
    }

    private func apply(time: Date?) {
        let bellValue = bellText(time)
        if let i = store.index(of: roller.id) {
            let before = store.planRows[i].repeats?.every
            store.planRows[i].time = time.map(Clock.text)
            store.planRows[i].bell = bellValue
            store.save()
            // Повтор поменяли — серия заводится или снимается; иначе, если
            // дело из серии, спросить, только ли здесь новое время (P359).
            if every != before {
                if let every {
                    let n = store.startSeries(roller.id, every: every)
                    shell.say(T("Повтор вписан в дни на год вперёд: \(n)",
                                "Repeat written into the days a year ahead: \(n)"))
                } else {
                    store.stopSeries(roller.id)
                    shell.say(T("Больше не повторяется", "No longer repeats"))
                }
            } else {
                store.checkSeries(roller.id)
            }
        }
        // Колокольчик поставлен — спросить у iPhone разрешение звонить
        // (P260). Запрещено — сказать, где разрешить.
        if bellValue != nil {
            let shell = shell
            Reminders.ask { ok in
                if !ok {
                    shell.say(T("Напоминания выключены: Настройки \(Device.word) → RollingDays → Уведомления", "Reminders are off: \(Device.word) Settings → RollingDays → Notifications"))
                }
            }
        }
        shell.overlays.roller = nil
    }
}


// MARK: - Подробности

// MARK: - Файл на диске

struct FileSheet: View {

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(T("Папка", "Folder")).font(.caption).foregroundStyle(.secondary)
                        Text(vault.displayPath)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    Divider()
                    Text(store.onDisk())
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(T("Файл на диске", "File on disk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(T("Закрыть", "Close")) { shell.overlays.showingFile = false }
                }
            }
        }
    }
}

// MARK: - Первый запуск

/// Бумага первого запуска и «Сохранности» (P1059, автор: «в общем
/// стиле»): лист цвета «сегодня» с той же фактурой, что лист дня.
struct PaperBack: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Scheme.current.today
            Image(uiImage: PageTexture.paper)
                .resizable(resizingMode: .tile)
                .opacity(scheme == .dark ? 0.2 : 0.3)
        }
        .ignoresSafeArea()
    }
}

/// Кнопка первого запуска и «Сохранности» (P1059): главная — залита
/// чернилами, второстепенная — на записке с кромкой, как в настройках.
struct PaperButtonStyle: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.sans(16, weight: .semibold))
            .foregroundStyle(prominent ? Look.planBg : Look.accent)
            .multilineTextAlignment(.center)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(prominent ? Look.accent : Look.sticker))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(prominent ? Color.clear : Look.stickerEdge, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : (enabled ? 1 : 0.6))
            .animation(.easeOut(duration: Motion.tap), value: configuration.isPressed)
    }
}

struct WelcomeView: View {

    /// Проба первого запуска из настроек (P452): любой путь ведёт в пробную
    /// папку (P1136).
    var trial = false

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var archive: Archive

    /// Своя папка в iCloud Drive доступна: iCloud включён и приложению его
    /// дали. Нет — остаётся выбрать папку самому.
    @State private var cloud = true
    /// Выбрали «На этом iPhone» — шаги в окне «Файлов» (P1139).
    @State private var onPhone = false
    @State private var starting = false

    var body: some View {
        ScrollView {
        VStack(spacing: 18) {
            Image(systemName: "book.closed")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Look.accent)
                .padding(.top, 24)

            Text(T("RollingDays", "RollingDays"))
                .font(Look.serif(32, weight: .semibold))
                .foregroundStyle(Look.ink)

            // Просто приветствие и что это (P1136, автор: «первую фразу —
            // менее сложной»).
            Text(T("Здравствуйте! Это RollingDays — дневник и план на каждый день.",
                   "Hello! This is RollingDays — a diary and a plan for every day."))
                .font(Look.serif(19))
                .foregroundStyle(Look.ink)
                .multilineTextAlignment(.center)

            // Две равные кнопки (P1139, автор: «две равнозначных кнопки и
            // короткий, внятный комментарий для неспециалиста»; вместо одной
            // «Начать» и мелкой ссылки P452): под каждой — что человек
            // получает и чем платит. Обе — папка человека, не приложения (P366).
            if onPhone {
                phoneSteps
            } else {
                Text(T("Где хранить записи?", "Where to keep your entries?"))
                    .font(Look.serif(21, weight: .semibold))
                    .foregroundStyle(Look.ink)
                    .padding(.top, 6)

                place(T("В iCloud", "In iCloud"),
                      cloud || trial
                        ? T("Записи есть на всех ваших устройствах, Apple хранит копию. Занимает место в iCloud.",
                            "Your entries are on all your devices and Apple keeps a copy. Uses your iCloud space.")
                        : T("iCloud Drive на этом \(Device.word) выключен — включается в Настройках \(Device.word).",
                            "iCloud Drive is off on this \(Device.word) — turn it on in \(Device.word) Settings."),
                      busy: starting, action: start)
                    .disabled(starting || !(cloud || trial))

                place(T("На этом \(Device.word)", "On this \(Device.word)"),
                      T("Места много, но записи только на этом телефоне. Резервные копии — ваша забота, приложение мягко напомнит.",
                        "Plenty of space, but your entries stay on this phone only. Backups are up to you — the app will gently remind you.")) {
                    withAnimation { onPhone = true }
                }
                .disabled(starting)

                Text(T("В обоих случаях записи — ваши файлы и остаются, даже если удалить приложение. Поменять можно позже, в настройках.",
                       "Either way your entries are your files and stay even if you delete the app. You can change this later in settings."))
                    .font(Look.sans(13))
                    .foregroundStyle(Look.inkSoft)
                    .multilineTextAlignment(.center)

                Button(T("У меня уже есть папка с записями", "I already have a folder with entries")) {
                    if trial { start() } else { shell.overlays.picking = true }
                }
                .font(Look.sans(14, weight: .medium))
                .foregroundStyle(Look.accent)

                if trial {
                    Text(T("Проба: записи лягут в отдельную пробную папку. Ваши настоящие записи останутся на месте.",
                           "A trial: entries go into a separate trial folder. Your real entries stay where they are."))
                        .font(Look.sans(12))
                        .foregroundStyle(Look.inkFaint)
                        .multilineTextAlignment(.center)
                    Button(T("Отмена", "Cancel")) { shell.overlays.trialWelcome = false }
                        .font(Look.sans(14, weight: .medium))
                        .foregroundStyle(Look.accent)
                }
            }

            if let problem = vault.problem {
                Text(problem)
                    .font(Look.sans(13))
                    .foregroundStyle(Look.pin)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(28)
        }
        // Бумага и чернила приложения (P1059): мультфильм кончается листом
        // «Сегодня» во весь экран — под ним лист того же цвета.
        .background(PaperBack())
        .onAppear {
            guard !trial else { return }
            Vault.cloudAvailable { ok in cloud = ok }
        }
    }

    private func start() {
        starting = true
        if trial {
            vault.startTrial()
            shell.overlays.trialWelcome = false
            shell.startOver(store)
            archive.reload()
            starting = false
            // Как у нового человека (P1135): в бесплатной части за
            // приветствием — окно пробы и покупки.
            if !Plus.open { Purchase.shared.open() }
            return
        }
        vault.useCloud { ok in
            starting = false
            if !ok { withAnimation { cloud = false } }
        }
    }

    /// Кнопка места (P1139): обе одного вида — название и под ним одна
    /// строка о том, что человек получает и чем платит.
    private func place(_ title: String, _ note: String, busy: Bool = false,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                if busy {
                    ProgressView().tint(Look.accent)
                } else {
                    Text(title).font(Look.sans(17, weight: .semibold))
                }
                Text(note)
                    .font(Look.sans(13))
                    .foregroundStyle(Look.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PaperButtonStyle(prominent: false))
    }

    /// «На этом iPhone»: папку, которая переживёт удаление приложения,
    /// iPhone даёт создать только самому человеку (P366) — три шага в окне
    /// «Файлов».
    @ViewBuilder private var phoneSteps: some View {
        Text(T("Папка на этом \(Device.word)", "A folder on this \(Device.word)"))
            .font(Look.serif(21, weight: .semibold))
            .foregroundStyle(Look.ink)
            .padding(.top, 6)
        guide(T("1. В окне нажмите «На \(Device.word)».", "1. In the window, tap “On My \(Device.word)”."))
        guide(T("2. Нажмите значок папки с плюсом и назовите её, например, «Мои записи».",
                "2. Tap the folder icon with a plus and name it, say, “My Journal”."))
        guide(T("3. Зайдите в неё и нажмите «Открыть».", "3. Go into it and tap “Open”."))
        Button {
            if trial { start() } else { shell.overlays.picking = true }
        } label: {
            Text(T("Открыть «Файлы»", "Open Files")).frame(maxWidth: .infinity)
        }
        .buttonStyle(PaperButtonStyle())
        Button(T("Назад", "Back")) { withAnimation { onPhone = false } }
            .font(Look.sans(14, weight: .medium))
            .foregroundStyle(Look.accent)
    }

    private func guide(_ text: String) -> some View {
        Text(text)
            .font(Look.sans(13))
            .foregroundStyle(Look.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 6)
    }
}

/// Замеры скорости (P910): шаги запуска и открытия разделов по часам
/// самого приложения, размер архива. Проверка на сервере мерит робота, а
/// не приложение (`docs/68`), — настоящие числа есть только здесь, на
/// телефоне человека.
private struct SpeedSheet: View {
    let bytes: Int64?
    /// Пройти первый запуск в пробной папке — для автора (P1041); `nil` —
    /// проба уже идёт.
    var trial: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Purchase.pretendFreeKey) private var pretendFree = false

    private var text: String {
        var out = Build.label + "\n"
        if let bytes {
            out += T("архив: ", "archive: ") + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + "\n"
        }
        out += "\n" + LaunchClock.lines.joined(separator: "\n")
        // След переходов картотеки (P921): «✗» — события нет в таблице.
        if !DeckTrail.lines.isEmpty {
            out += "\n\n" + DeckTrail.lines.joined(separator: "\n")
        }
        // След поля дневника и диктовки (P967): что поле сделало перед тем,
        // как диктовка выключилась. Записывался, но с 309 сюда не выводился
        // (P987) — снимок автора после обрыва был без него.
        // След листа и ленты (P1404): тяги, пороги, решения.
        if !Trace.lines.isEmpty {
            out += "\n\n" + T("Лист и лента:", "Sheet and ribbon:") + "\n"
                + Trace.lines.joined(separator: "\n")
        }
        if !StampTrace.lines.isEmpty {
            out += "\n\n" + T("Поле дневника:", "Diary field:") + "\n"
                + StampTrace.lines.joined(separator: "\n")
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Бесплатная часть на этом телефоне (P1135) — только в
                // TestFlight: в App Store её не подделать.
                if Build.testing {
                    Toggle(T("Показать бесплатную часть (только TestFlight)", "Show the free part (TestFlight only)"),
                           isOn: Binding(get: { pretendFree }, set: { on in
                               pretendFree = on
                               Task { await Purchase.shared.refresh() }
                           }))
                        .font(Look.sans(15))
                        .tint(Look.accent)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }
                Text(text)
                    .font(Look.mono(13))
                    .foregroundStyle(Look.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle(T("Замеры скорости", "Speed measurements"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let trial {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(T("Первый запуск", "First launch")) {
                            dismiss()
                            trial()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("Готово", "Done")) { dismiss() }
                }
            }
        }
    }
}


/// Письмо автору (P1289): адрес, тема и строка о версии и устройстве — в
/// почте человека; что отправить и отправлять ли, решает он сам.
enum Feedback {
    static let address = "support@rollingdays.app"

    static var mail: URL? {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let device = machine
        let os = UIDevice.current.systemVersion
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        parts.queryItems = [
            URLQueryItem(name: "subject", value: T("RollingDays: письмо автору", "RollingDays: a note to the author")),
            URLQueryItem(name: "body", value: "\n\n—\n" + T("Версия \(version) (\(build)), \(device), iOS \(os)",
                                                         "Version \(version) (\(build)), \(device), iOS \(os)")),
        ]
        return parts.url
    }

    /// Модель устройства, например «iPhone15,2».
    private static var machine: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}
