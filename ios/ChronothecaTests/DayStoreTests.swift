import XCTest
import CoreLocation
@testable import Chronotheca

/// Правила дня: куда можно писать, а куда нельзя.
///
/// Это не украшение интерфейса, а обещание: план не переписывают задним
/// числом, а дневник не пишут наперёд. Проверяем на настоящих файлах во
/// временной папке — как в жизни.
final class DayStoreTests: XCTestCase {

    private var folder: URL!
    private var vault: Vault!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("день-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        vault = Vault()
        vault.adopt(folder)
        // Приложение больше не заводит папку само (P97) — соглашаемся за
        // человека, как он сделал бы в окне вопроса.
        XCTAssertNotNil(vault.proposal, "в пустом месте должно быть предложение")
        vault.acceptProposal()
        XCTAssertNil(vault.problem, "папка не открылась: \(vault.problem ?? "")")
        XCTAssertNotNil(vault.root)
    }

    override func tearDown() {
        vault.forget()
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func store(_ shift: Int) -> DayStore {
        let date = Calendar.current.date(byAdding: .day, value: shift, to: DayStore.today())!
        return DayStore(vault: vault, date: date)
    }

    /// P381: прошедший план правится так же, как сегодняшний — без режима.
    func testПланПрошедшегоДняПравится() {
        let вчера = store(-1)
        XCTAssertTrue(вчера.isPast)
        XCTAssertTrue(вчера.canEditPlan)
        XCTAssertNotNil(вчера.addTask())
    }

    /// Дело переименовали — ответ «Как прошло?» идёт за ним (P1484).
    func testОтветИдётЗаПереименованнымДелом() throws {
        vault.write("- [x] Врач", to: .planner, for: DayStore.today())
        let day = store(0)
        day.answers = ["Врач": "всё хорошо"]
        let i = try XCTUnwrap(day.planRows.firstIndex { $0.text == "Врач" })
        day.planRows[i].text = "Врач, осмотр"
        day.renamed(day.planRows[i].id)
        XCTAssertEqual(day.answers, ["Врач, осмотр": "всё хорошо"])
        XCTAssertTrue(day.shareText().contains("Врач, осмотр: всё хорошо"))
    }

    /// Из сотни звонков остаются ближайшие (P1480).
    func testБлижайшиеЗвонки() {
        let now = Date()
        let moments = (0..<100).map { now.addingTimeInterval(Double(100 - $0) * 60) }
        let taken = Reminders.nearest(moments, room: 10)
        XCTAssertEqual(taken, Set(90..<100))
    }

    func testПланБудущегоДняОткрыт() {
        // Ради этого планировщик и нужен: дела заводят заранее.
        let завтра = store(1)
        XCTAssertTrue(завтра.canEditPlan)
        XCTAssertTrue(store(0).canEditPlan)
    }

    func testДневникПишетсяЗаднимЧислом() {
        // Решение P63: вчерашнее дописывают и через неделю.
        XCTAssertTrue(store(-1).canEditDiary)
        XCTAssertTrue(store(-30).canEditDiary)
    }

    /// P1306: в бесплатной части дневник, вложения и три дела в день;
    /// четвёртое не добавляется. Пустая плашка дела не считается.
    func testБесплатнаяЧастьТриДела() {
        UserDefaults.standard.set(true, forKey: Plus.key)
        defer { UserDefaults.standard.removeObject(forKey: Plus.key) }
        let сегодня = store(0)
        XCTAssertTrue(сегодня.canEditDiary)
        XCTAssertTrue(сегодня.canEditPlan)
        for n in 1...3 {
            guard let id = сегодня.addTask(), let i = сегодня.index(of: id) else {
                return XCTFail("дело \(n) не добавилось")
            }
            сегодня.planRows[i].text = "дело \(n)"
        }
        XCTAssertFalse(сегодня.canAddTask)
        XCTAssertNil(сегодня.addTask(), "четвёртое — в полной части")
        // Повтор — в полной части (P1308).
        if let first = сегодня.tasks.first {
            XCTAssertEqual(сегодня.startSeries(first.id, every: .day), 0)
            XCTAssertNil(сегодня.tasks.first?.repeats)
        }
    }

    /// В полной части дел сколько угодно.
    func testПолнаяЧастьДелБезСчёта() {
        let сегодня = store(0)
        for n in 1...5 {
            guard let id = сегодня.addTask(), let i = сегодня.index(of: id) else {
                return XCTFail("дело \(n) не добавилось")
            }
            сегодня.planRows[i].text = "дело \(n)"
        }
        XCTAssertTrue(сегодня.canAddTask)
    }

    /// Дневник будущего дня открыт (P1459): запись ложится в файл своего
    /// дня, план не трогает и читается снова.
    func testДневникБудущегоДняПишется() {
        let завтра = store(1)
        XCTAssertTrue(завтра.canEditDiary)
        завтра.planRows = [.task("Поезд")]
        завтра.diaryTitle = "Перед дорогой"
        завтра.diaryText = "Письмо себе"
        завтра.save()
        let снова = store(1)
        XCTAssertEqual(снова.diaryTitle, "Перед дорогой")
        XCTAssertEqual(снова.diaryText.trimmingCharacters(in: .whitespacesAndNewlines), "Письмо себе")
        XCTAssertEqual(снова.tasks.map(\.text), ["Поезд"])
        XCTAssertTrue(store(0).diaryText.isEmpty, "запись попала в сегодня")
    }

    func testЗаголовкиБлижнихДней() {
        XCTAssertEqual(store(0).title, T("Сегодня", "Today"))
        XCTAssertEqual(store(-1).title, T("Вчера", "Yesterday"))
        XCTAssertEqual(store(-2).title, T("Позавчера", "Two days ago"))
        XCTAssertEqual(store(1).title, T("Завтра", "Tomorrow"))
        XCTAssertEqual(store(2).title, T("Послезавтра", "In two days"))
    }

    func testПустойДеньНеОставляетФайлов() {
        // Пролистывание недели вперёд не должно засевать чужую папку
        // пустыми файлами: папка не наша.
        let день = store(3)
        день.save()
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: vault.file(.planner, for: день.date)!.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: vault.file(.diary, for: день.date)!.path))
    }

    func testНаписанноеПереживаетУходИВозврат() {
        let день = store(0)
        день.planRows = [.task(time: "09:00", "Отвезти документы")]
        день.diaryText = "Был туман."
        день.save()

        день.move(by: 1)          // ушли на завтра
        день.move(by: -1)         // вернулись
        XCTAssertEqual(день.planRows.count, 1)
        XCTAssertEqual(день.planRows.first?.text, "Отвезти документы")
        XCTAssertEqual(день.planRows.first?.time, "09:00")
        XCTAssertEqual(день.diaryText, "Был туман.")
    }
}

extension DayStoreTests {

    func testЗаголовокИОтветыЛожатсяВФайлДневника() {
        let день = store(0)
        день.planRows = [.task("Позвонить в поликлинику")]
        день.diaryTitle = "Туман"
        день.answers = ["Позвонить в поликлинику": "так и не собрался"]
        день.diaryText = "08:15 Проснулся раньше будильника."
        день.save()

        let на_диске = день.onDisk()
        XCTAssertTrue(на_диске.contains("title: Туман"))
        XCTAssertTrue(на_диске.contains(Diary.heading))
        XCTAssertTrue(на_диске.contains("- Позвонить в поликлинику: так и не собрался"))

        день.move(by: 1)
        день.move(by: -1)
        XCTAssertEqual(день.diaryTitle, "Туман")
        XCTAssertEqual(день.answers["Позвонить в поликлинику"], "так и не собрался")
        XCTAssertEqual(день.diaryText, "08:15 Проснулся раньше будильника.")
    }

    func testОписьВидитТоЧтоНаписано() {
        let день = store(0)
        день.planRows = [.task(time: "09:00", "Отвезти документы")]
        день.diaryTitle = "Туман"
        день.save()

        let опись = Archive(vault: vault)
        опись.reload()
        let стамп = Vault.stamp(день.date)
        XCTAssertEqual(опись.tasks(стамп).count, 1)
        XCTAssertEqual(опись.day(стамп)?.title, "Туман")
        XCTAssertEqual(опись.newestFirst.count, 1)
    }

    /// P566: опись перечитывает только изменённое — но правку файла в
    /// другом месте видит всегда: файл главнее описи.
    func testОписьВидитПравкуСнаружи() throws {
        let день = store(0)
        день.diaryTitle = "Туман"
        день.save()
        let опись = Archive(vault: vault)
        опись.reload()
        let стамп = Vault.stamp(день.date)
        XCTAssertEqual(опись.day(стамп)?.title, "Туман")

        // Правка «на Mac»: файл переписан мимо приложения.
        let файл = try XCTUnwrap(vault.file(.diary, for: день.date))
        let было = try String(contentsOf: файл, encoding: .utf8)
        Thread.sleep(forTimeInterval: 0.05)
        try было.replacingOccurrences(of: "Туман", with: "Ясно, солнце")
            .write(to: файл, atomically: true, encoding: .utf8)
        опись.reload()
        XCTAssertEqual(опись.day(стамп)?.title, "Ясно, солнце")

        // Новая опись с той же папкой — из временного хранилища, но тоже свежая.
        let снова = Archive(vault: vault)
        снова.reload()
        XCTAssertEqual(снова.day(стамп)?.title, "Ясно, солнце")
    }
}

extension DayStoreTests {

    func testДеньСОднимЗаголовкомНеПропадает() {
        // Заголовок — это уже запись. Проверка «день пустой» однажды смотрела
        // только на текст и молча выбрасывала такой день.
        let день = store(0)
        день.diaryTitle = "Туман"
        день.save()

        день.move(by: 1)
        день.move(by: -1)
        XCTAssertEqual(день.diaryTitle, "Туман")
    }
}

extension DayStoreTests {

    func testПапкаВнутриАрхиваНеПлодитВторойАрхив() {
        // Человек, ищущий свою папку, заходит внутрь неё. Заводить там второй
        // архив — значит разорвать записи надвое. Именно это однажды и вышло.
        let внутри = vault.root!.appendingPathComponent(Vault.Folder.diary.rawValue)
        let корень = vault.root!
        let другой = Vault()
        другой.forget()
        другой.adopt(внутри)

        XCTAssertNil(другой.proposal, "предлагать заводить папку здесь нельзя")
        XCTAssertEqual(другой.root?.standardizedFileURL, корень.standardizedFileURL,
                       "должен найтись тот же архив, а не новый")
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: внутри.appendingPathComponent(Vault.folderName).path),
            "внутри «Дневника» не должно появиться новой папки")
        другой.forget()
    }

    func testНоваяПапкаНеЗаводитсяБезСогласия() {
        let пустое = FileManager.default.temporaryDirectory
            .appendingPathComponent("пусто-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: пустое, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: пустое) }

        // Начинаем с чистого листа: проверки делят одну память настроек,
        // и закладка соседней проверки подхватилась бы при запуске.
        let v = Vault()
        v.forget()
        v.adopt(пустое)

        XCTAssertNotNil(v.proposal, "должно быть предложение, а не молчаливое создание")
        XCTAssertNil(v.root, "до согласия ничего не выбрано")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: пустое.appendingPathComponent(Vault.folderName).path),
            "до согласия ничего не создано")

        v.acceptProposal()
        XCTAssertNotNil(v.root)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: пустое.appendingPathComponent(Vault.folderName).path))
        v.forget()
    }

    /// «Места дня» больше нет (P294): точка «где я» ложится в ряд внизу
    /// страницы (P665), а строка «место:» в файле не заводится.
    func testТочкаГдеЯНеЗаводитМестаДня() {
        let день = store(0)
        let дом = CLLocationCoordinate2D(latitude: 54.3211, longitude: -2.7456)
        день.writePoint(GeoPoint(title: "", at: дом))
        XCTAssertNil(день.place)
        XCTAssertEqual(день.photos, ["geo:54.32110,-2.74560"])
        XCTAssertEqual(день.diaryText, "")
    }

    /// Вложения в конце записи — в ряд внизу, в файле — рядами по четыре
    /// после пустой строки (P665).
    func testВложенияВКонцеЗаписиРядом() {
        let a = "![](a.jpg)", b = "![](b.jpg)"
        let четыре = [a, b, a, b].joined(separator: " ")
        let d = Diary(body: "Утро.\n\n" + четыре + "\n" + a)
        XCTAssertEqual(d.text, "Утро.")
        XCTAssertEqual(d.photos, ["a.jpg", "b.jpg", "a.jpg", "b.jpg", "a.jpg"])
        XCTAssertEqual(d.body(order: []), "Утро.\n\n" + четыре + "\n" + a)
        // Вложение посреди текста остаётся в тексте.
        let m = Diary(body: a + "\nВечер.")
        XCTAssertEqual(m.text, a + "\nВечер.")
        XCTAssertTrue(m.photos.isEmpty)
    }

    /// Вложения прежней ленты, стоявшие столбиком, — на экране рядами по
    /// четыре; файл сам не переписывается (P617).
    func testСтолбикВложенийРядами() {
        let a = "![](a.jpg)", b = "![](b.jpg)", p = "[Дом](geo:54.32110,-2.74560)"
        let столбик = ["Утро.", "", a, b, p, a, b, "Вечер.", a].joined(separator: "\n")
        XCTAssertEqual(Diary.rows(столбик),
                       ["Утро.", "", [a, b, p, a].joined(separator: " "), b, "Вечер.", a]
                        .joined(separator: "\n"))
        XCTAssertEqual(Diary.rows("Утро.\n\n" + a), "Утро.\n\n" + a)

        let вчера = Calendar.current.date(byAdding: .day, value: -1, to: DayStore.today())!
        let файл = столбик + "\n"
        vault.write(файл, to: .diary, for: вчера)
        let до = vault.reading(.diary, for: вчера).text
        let день = DayStore(vault: vault, date: вчера)
        XCTAssertTrue(день.diaryText.contains([a, b, p, a].joined(separator: " ")))
        // Последнее вложение сразу под «Вечер.» — там и стоит (P1463).
        XCTAssertTrue(день.diaryText.hasSuffix("Вечер.\n" + a))
        XCTAssertTrue(день.photos.isEmpty)
        день.save()
        XCTAssertEqual(vault.reading(.diary, for: вчера).text, до, "файл переписан без правки")
    }

    /// Точка в ряду внизу записывается в файл в ряд и читается обратно в
    /// ряд (P588, P665).
    func testТочкаВЛентеПереживаетЗапись() {
        let d = Diary(text: "Утро", photos: ["[Дом](geo:54.32110,-2.74560)", "a.jpg"])
        let back = Diary(body: d.body(order: []))
        XCTAssertEqual(back.text, "Утро")
        XCTAssertEqual(back.photos, ["[Дом](geo:54.32110,-2.74560)", "a.jpg"])
    }

    /// Точку в плане переставляют между делами; скрытые строки файла
    /// остаются на месте (P226).
    func testТочкаПереставляетсяМеждуДелами() {
        let день = store(0)
        день.planRows = [.task("Первое"), .task("Второе"),
                         .verbatim("[Дом](geo:54.32110,-2.74560)"), .verbatim("")]
        let точка = день.planRows[2].id
        день.moveLine(точка, by: -2)
        XCTAssertEqual(день.planRows.map { $0.verbatim ?? $0.text },
                       ["[Дом](geo:54.32110,-2.74560)", "Первое", "Второе", ""])
        день.moveLine(точка, by: 1)
        XCTAssertEqual(день.planRows.map { $0.verbatim ?? $0.text },
                       ["Первое", "[Дом](geo:54.32110,-2.74560)", "Второе", ""])
    }

    /// Дописывая вчерашний день, человек видит, когда дописал: к времени
    /// встаёт короткая дата (P227). В сегодняшнем — только время.
    func testВПрошедшийДеньОтметкаСДатой() {
        Clock.forced = false
        defer { Clock.forced = nil }
        let вчера = store(-1)
        XCTAssertNotNil(вчера.peekStamp()?.range(
            of: #"^\d{2}:\d{2} \d{2}\.\d{2}\.\d{2} $"#, options: .regularExpression))
        let сегодня = store(0)
        XCTAssertNotNil(сегодня.peekStamp()?.range(
            of: #"^\d{2}:\d{2} $"#, options: .regularExpression))
        let строка = "08:15 25.09.26 Дописал"
        XCTAssertEqual(DiaryEditor.stamp.firstMatch(
            in: строка, range: NSRange(location: 0, length: (строка as NSString).length))?
            .numberOfRanges, 2)
    }

    /// В день, который ещё не наступил, вложение ложится в ряд внизу
    /// страницы — в файл дневника, а не в конец плана (P961);
    /// план не трогается.
    func testВБудущийДеньВложениеВФайлДневника() throws {
        let день = store(2)
        XCTAssertTrue(день.isFuture)
        XCTAssertTrue(день.canEditDiary)
        день.planRows = [.task("Первое"), .task("Второе")]
        день.save()
        let c = CLLocationCoordinate2D(latitude: 1, longitude: 2)
        XCTAssertTrue(день.writePoint(GeoPoint(title: "", at: c)))
        XCTAssertTrue(день.writePoint(GeoPoint(title: "Дом", at: c)))
        XCTAssertEqual(день.planRows.map { $0.verbatim ?? $0.text }, ["Первое", "Второе"])
        XCTAssertEqual(день.photos, ["geo:1.00000,2.00000", "[Дом](geo:1.00000,2.00000)"])
        let план = vault.read(.planner, for: день.date)
        XCTAssertFalse(план.contains("geo:"), "в файле плана ряда нет")
        let дневник = vault.read(.diary, for: день.date)
        XCTAssertTrue(дневник.contains("geo:1.00000,2.00000"), "ряд — в файле дневника")
        // Перечитанный день видит тот же ряд.
        let снова = store(2)
        XCTAssertEqual(снова.photos, день.photos)
        XCTAssertEqual(Geo.stripped("Второе geo:1.00000,2.00000"), "Второе")
    }

    /// Прежний ряд в конце плана (файл не успел перенестись, P959) не
    /// пропадает: он читается строками плана и пишется обратно как был.
    func testПрежнийРядПланаНеТеряется() {
        let день = store(0)
        let текст = "---\ndate: \(Vault.stamp(день.date))\n---\n- [ ] Позвонить\n\n![](../../Photos/2026/a.jpg)\n"
        XCTAssertNil(Vault.write(текст, to: vault.file(.planner, for: день.date)!))
        let снова = store(0)
        XCTAssertTrue(снова.photos.isEmpty)
        XCTAssertTrue(Plan.body(from: снова.planRows).contains("![](../../Photos/2026/a.jpg)"))
    }

    /// Шаг назад возвращает план, каким он был; шаг вперёд — обратно (P261).
    func testШагНазадИВперёдВПлане() {
        let день = store(0)
        let было = день.planRows
        день.planRows = было + [.task("Новое")]
        XCTAssertEqual(день.planBack.count, 1)
        день.undoPlan()
        XCTAssertEqual(день.planRows, было)
        XCTAssertEqual(день.planAhead.count, 1)
        день.redoPlan()
        XCTAssertEqual(день.planRows.last?.text, "Новое")
        XCTAssertTrue(день.planAhead.isEmpty)
    }

    // P357, P665: снимок, оказавшийся посреди фразы, уходит «вниз» — в
    // ряд внизу страницы, а фраза снова целая.
    func testСнимокИзСерединыФразыУходитВКонец() {
        let день = store(0)
        let a = "![](../../Photos/2026/a.jpg)"
        день.diaryText = "она воо\(a)бще толкует!\nДальше."
        день.moveToEnd("../../Photos/2026/a.jpg")
        XCTAssertEqual(день.diaryText, "она вообще толкует!\nДальше.")
        XCTAssertEqual(день.photos, ["../../Photos/2026/a.jpg"])
    }

    // P409, P620: крестик у снимка в записи — снимок уходит из текста, в
    // ряды внизу он не попадает.
    func testКрестикУбираетСнимокИзЗаписи() {
        let день = store(0)
        день.diaryText = "Утро.\n![](../../Photos/2026/a.jpg)\nВечер."
        _ = день.deleteFromDiary("../../Photos/2026/a.jpg", delete: false)
        XCTAssertEqual(день.diaryText, "Утро.\nВечер.")
        XCTAssertTrue(день.photos.isEmpty)
    }

    // P383: свайп вправо — дело уходит в план другого дня вместе со
    // снимком под ним; здесь его больше нет, и «шаг назад» не вернёт его
    // вторым экземпляром.
    func testДелоПереноситсяНаДругойДень() {
        let день = store(0)
        день.planRows = [.task(time: "09:00", "Отвезти документы"),
                         .verbatim("![](../../Photos/2026/a.jpg)"),
                         .task("Позвонить")]
        день.save()
        let через3 = Calendar.current.date(byAdding: .day, value: 3, to: день.date)!
        XCTAssertTrue(день.moveTask(день.planRows[0].id, to: через3))
        XCTAssertEqual(день.planRows.map(\.text), ["Позвонить"])
        XCTAssertTrue(день.planBack.isEmpty)

        let там = store(3)
        XCTAssertEqual(там.planRows.first?.text, "Отвезти документы")
        XCTAssertEqual(там.planRows.first?.time, "09:00")
        XCTAssertTrue(там.planRows.contains { $0.verbatim == "![](../../Photos/2026/a.jpg)" },
                      "снимок под делом переехал вместе с ним")
        // На тот же день не переносится.
        XCTAssertFalse(день.moveTask(день.planRows[0].id, to: день.date))
    }

    // P403, P607: время — только с первой буквой и один раз; поле его не
    // «взводит», курсор никуда не переносит — решает час с последнего набора.
    func testВремяСПервойБуквыОдинРаз() {
        let день = store(0)
        день.diaryText = "Утро."
        день.noteWriting()
        // Писали только что — отметки нет.
        XCTAssertNil(день.takeStamp())

        // Пустая запись прошедшего дня: отметка с датой, когда писали.
        Clock.forced = false
        defer { Clock.forced = nil }
        let вчера = store(-2)
        let отметка = вчера.takeStamp()
        XCTAssertNotNil(отметка?.range(of: #"^\d{2}:\d{2} \d{2}\.\d{2}\.\d{2} $"#,
                                       options: .regularExpression))
        XCTAssertNil(вчера.takeStamp(), "отметка — один раз")
        XCTAssertEqual(вчера.diaryText, "", "текст поле само не меняет")
    }

    // P520: клавиатура уже была поднята — страница сменилась без «открытия»;
    // отметку всё равно решает час с последнего набора.
    func testОтметкаБезОткрытияПоЧасу() {
        let вчера = store(-1)
        вчера.diaryText = "Вечер."
        XCTAssertNotNil(вчера.takeStamp(), "давно не писали — отметка нужна")
        XCTAssertNil(вчера.takeStamp(), "только что — отметки нет")
        вчера.noteWriting()
        XCTAssertNil(вчера.takeStamp())
    }

    /// 12 часов (P602): отметка «09:41 PM», поле узнаёт её как отметку.
    func testОтметкаВДвенадцатиЧасах() {
        Clock.forced = true
        defer { Clock.forced = nil }
        let сегодня = store(0)
        XCTAssertNotNil(сегодня.peekStamp()?.range(
            of: #"^\d{2}:\d{2} [AP]M $"#, options: .regularExpression))
        let строка = "09:41 PM Вечером"
        XCTAssertEqual(DiaryEditor.stamp.firstMatch(
            in: строка, range: NSRange(location: 0, length: (строка as NSString).length))?
            .range(at: 1).length, 8)
        XCTAssertEqual(Clock.show("21:30"), "9:30 PM")
        XCTAssertEqual(Clock.show("00:05"), "12:05 AM")
        XCTAssertEqual(Clock.hour(12), "12 PM")
    }
}
