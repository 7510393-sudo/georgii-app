import Foundation
import CoreLocation

/// Папка пользователя.
///
/// Приложение в ней гость. Оно не владеет ни папкой, ни файлами и не хранит
/// ничего, что нельзя восстановить, прочитав папку заново. Единственное, что
/// живёт внутри приложения, — закладка на папку, чтобы не спрашивать дорогу
/// при каждом запуске. Удалите приложение — записи останутся.
final class Vault: ObservableObject {

    /// Подпапки главной папки. Имена собраны здесь, чтобы менять их в одном месте.
    ///
    /// Имена английские (P353): архив переживёт и смену языка телефона, и
    /// переезд к человеку, который по-русски не читает. Прежние, русские,
    /// больше не читаются (P920): до выхода приложения архив был один, и
    /// в нём их не осталось.
    enum Folder: String, CaseIterable {
        case diary     = "Diary"
        case planner   = "Planner"
        case photos    = "Photos"
        case videos    = "Videos"
        case audio     = "Audio"
        case documents = "Documents"
        case service   = "System"
        /// Места своей карты — по файлу на место (P207).
        case places    = "Places"

        /// Папка по имени.
        static func named(_ name: String) -> Folder? { Folder(rawValue: name) }
    }

    /// Корзина дней — не подпапка архива в строгом смысле: её заводят,
    /// только когда что-то убрали (P295).
    static let trashName = "Trash"

    /// Где в архиве `root` лежит папка. Путь брать только отсюда.
    static func folder(_ folder: Folder, in root: URL) -> URL {
        root.appendingPathComponent(folder.rawValue)
    }

    static func trash(in root: URL) -> URL {
        root.appendingPathComponent(trashName)
    }

    /// Папка открытого архива.
    func folder(_ folder: Folder) -> URL? {
        root.map { Vault.folder(folder, in: $0) }
    }

    /// Имя папки, как его видно в «Файлах», — для слов на экране.
    func name(_ folder: Folder) -> String {
        self.folder(folder)?.lastPathComponent ?? folder.rawValue
    }

    /// Имя папки, которую приложение заводит себе само (P980: «RollingDays»;
    /// прежние архивы в «Chronotheca» и «Graphomanus» читаются по закладке
    /// и не переименовываются).
    static let folderName = "RollingDays"

    /// Видимое имя приложения (`CFBundleDisplayName` в project.yml): под ним
    /// «Файлы» показывают собственную папку приложения на телефоне (P530).
    static let shownName = "RollingDays"

    /// Метка, по которой приложение узнаёт свои архивы.
    ///
    /// Узнавать по имени подпапки нельзя: у человека может лежать своя папка
    /// «Дневник» с рукописями, и приложение начнёт писать в неё. Поэтому свой
    /// архив помечается собственным файлом, который никто другой не создаёт.
    static let markerName = "chronotheca.json"
    static var markerPath: String { Folder.service.rawValue + "/" + markerName }

    /// Папка, которую разрешил открывать человек. Доступ выдан именно ей.
    @Published private(set) var granted: URL?

    /// Папка, в которой лежат записи: либо сама разрешённая, либо наша внутри неё.
    @Published private(set) var root: URL? {
        didSet { if root != oldValue { readMark() } }
    }

    /// Архив новее приложения (P953): версия формата в метке больше той,
    /// что знает приложение. Читать можно всё, писать нельзя ничего —
    /// прежнее приложение не знает, что испортило бы записью.
    private(set) static var newer = false

    /// Прочитать метку нового архива (P952, P953). Сперва снять прежний
    /// запрет: он относился к прежней папке.
    private func readMark() {
        Vault.newer = false
        guard let root else { return }
        let mark = ArchiveMark.check(root: root)
        Vault.newer = ArchiveMark.isNewer(mark)
    }

    /// Причина отказа в записи для архива новее приложения.
    static var newerReason: String {
        T("Эту папку вела более новая версия RollingDays. Обновите приложение — и пишите дальше; пока всё читается.",
          "This folder was kept by a newer version of RollingDays. Update the app to keep writing; meanwhile everything reads.")
    }
    @Published private(set) var problem: String?

    /// Заполняется, если при запуске выяснилось, что папку переименовали или
    /// передвинули. Приложение идёт за ней следом, но человек должен об этом
    /// узнать — иначе он не поймёт, куда делись записи.
    @Published var moved: String?

    private static let bookmarkKey = "vault.root.bookmark"
    private static let subpathKey = "vault.root.subpath"
    private static let lastPathKey = "vault.root.lastPath"
    private static let previousBookmarkKey = "vault.root.bookmark.previous"
    private static let previousSubpathKey = "vault.root.subpath.previous"
    private static let previousPathKey = "vault.root.lastPath.previous"
    /// Где лежат записи: «phone» — своя папка приложения на телефоне,
    /// иначе — папка, выбранная человеком (P223).
    private static let placeKey = "vault.place"
    private static let previousPlaceKey = "vault.place.previous"

    /// Записи лежат в своей папке приложения на этом iPhone.
    var onPhone: Bool { UserDefaults.standard.string(forKey: Vault.placeKey) == "phone" }

    /// Своя папка приложения в iCloud Drive (P452): «iCloud Drive ›
    /// Chronotheca». Заводится одной кнопкой «Начать», без системного окна.
    /// Остаётся в iCloud и после удаления приложения.
    static let cloudContainer = "iCloud.com.kobiashvili.diary"
    var inOwnCloud: Bool { UserDefaults.standard.string(forKey: Vault.placeKey) == "cloud" }

    /// Проба первого запуска (P452): записи пишутся в отдельную служебную
    /// папку, а настоящий архив человека ждёт нетронутым. Возврат — «Вернуться
    /// к своим записям»; пробная папка стирается, переносить из неё нечего.
    private static let trialKey = "vault.trial"
    var inTrial: Bool { UserDefaults.standard.bool(forKey: Vault.trialKey) }
    static var trialFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chronotheca trial", isDirectory: true)
    }

    /// Своя папка приложения. Её видно в «Файлах» → «На iPhone».
    static var phoneFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var accessing: URL?

    /// Путь, который можно показать человеку. Длинный и некрасивый, зато
    /// по нему папку действительно найти в «Файлах».
    var displayPath: String { root?.path.removingPercentEncoding ?? root?.path ?? "" }

    /// Путь словами «Файлов»: «iCloud Drive › Chronotheca», «На iPhone ›
    /// Chronotheca». Полный путь с «/private/var/mobile/…» ничего не говорит
    /// человеку, а так папку находят, открыв «Файлы» (решение P190).
    var friendlyPath: String { Vault.friendly(displayPath) }

    /// Записи пишутся в папку, названную как наша подпапка, — «Видео»,
    /// «Дневник». Почти наверняка это промах на ступеньку: архив лежит
    /// уровнем выше. Возвращает имя папки уровнем выше (P201).
    ///
    /// Только если уровнем выше и правда архив (P1060): своя папка в iCloud
    /// и папка на этом iPhone лежат в системной папке «Documents» — так же
    /// зовётся подпапка вложений, и на новом телефоне после «Начать»
    /// выходило ложное «это папка внутри архива» с советом перенести архив
    /// в «iCloud~com~kobiashvili~diary».
    var nestedIn: String? {
        guard let root, Folder.named(root.lastPathComponent) != nil else { return nil }
        let parent = root.deletingLastPathComponent()
        guard isOurs(parent) else { return nil }
        return parent.lastPathComponent
    }

    static func friendly(_ path: String) -> String {
        // Своя папка приложения на телефоне: в «Файлах» она лежит в «На
        // iPhone» под именем приложения (P223).
        if path.contains("/Data/Application/"), let r = path.range(of: "/Documents") {
            let tail = path[r.upperBound...].split(separator: "/").map(String.init)
            // Своя папка приложения в «Файлах» — под видимым именем
            // приложения, RollingDays, а не под внутренним (P530).
            return ([T("На \(Device.word)", "On My \(Device.word)"), Vault.shownName] + tail).joined(separator: " › ")
        }
        // Своя папка приложения в iCloud: в «Файлах» — «iCloud Drive ›
        // Chronotheca» (P452).
        if let r = path.range(of: "/Mobile Documents/iCloud~com~kobiashvili~diary/Documents") {
            let tail = path[r.upperBound...].split(separator: "/").map(String.init)
            // Первая часть пути — сама папка архива, какой бы ни была: у прежних
            // людей она «Chronotheca» или «Graphomanus», у новых — «RollingDays» (P980).
            return (["iCloud Drive"] + tail).joined(separator: " › ")
        }
        if path.contains("/Application Support/Chronotheca trial") {
            return T("Пробная папка", "Trial folder")
        }
        let places: [(String, String)] = [
            ("/Mobile Documents/com~apple~CloudDocs", "iCloud Drive"),
            ("/File Provider Storage", T("На \(Device.word)", "On My \(Device.word)")),
        ]
        for (marker, name) in places {
            if let r = path.range(of: marker) {
                let tail = path[r.upperBound...].split(separator: "/").map(String.init)
                return ([name] + tail).joined(separator: " › ")
            }
        }
        // Папка другого приложения в iCloud: «…/Mobile Documents/iCloud~md~obsidian/…».
        if let r = path.range(of: "/Mobile Documents/") {
            let tail = path[r.upperBound...].split(separator: "/").dropFirst().map(String.init)
            return (["iCloud Drive"] + tail).joined(separator: " › ")
        }
        let tail = path.split(separator: "/").suffix(2).map(String.init)
        return tail.joined(separator: " › ")
    }

    /// Ссылка, которая открывает папку прямо в «Файлах».
    ///
    /// Держится на приёме, который Apple не описывала в бумагах, но который
    /// работает давно. Перестанет — остаётся путь, показанный словами.
    var filesLink: URL? {
        guard let root else { return nil }
        let path = root.path
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? root.path
        return URL(string: "shareddocuments://" + path)
    }

    init() {
        if Vault.isPreview { usePreviewFolder() }
        else { restore() }
    }

    // MARK: - Режим показа

    /// Запуск для снимков экрана: приложение берёт временную папку внутри
    /// собственной песочницы и немного содержимого, чтобы экран было видно.
    ///
    /// Включается только переменной окружения, которую выставляет сборка снимков.
    /// В руках человека этот путь недостижим: закладка не пишется, настоящая
    /// папка не трогается.
    static var isPreview: Bool {
        ProcessInfo.processInfo.environment["CHRONOTHECA_PREVIEW"] == "1"
    }
    /// Приложение ведёт себя само (P911): проверка большого архива не
    /// трогает его роботом — робот, перебирая элементы экрана, сам держал
    /// главный поток, и замер показывал его, а не приложение.
    static var isSelfDrive: Bool {
        isUITest && ProcessInfo.processInfo.environment["CHRONOTHECA_SELFDRIVE"] == "1"
    }

    /// Приложение запустили проверки движения (P552).
    static var isUITest: Bool {
        ProcessInfo.processInfo.environment["CHRONOTHECA_UITEST"] == "1"
    }

    private func usePreviewFolder() {
        let url = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            // По-английски (P530): имя видно в настройках на снимках App Store.
            // Не «Diary»: так зовётся подпапка архива, и приложение приняло бы
            // папку снимков за папку внутри архива.
            .appendingPathComponent("My Journal")
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try makeTree(in: url)
            granted = url
            root = url
            seedPreview()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func seedPreview() {
        let today = Date()

        // Пример — на языке приложения, чтобы снимки экрана не были
        // наполовину русскими (P355).
        var plan = DayFile(body: T("""
        - [ ] 09:00 Отвезти документы нотариусу
              Малая Бронная 12, второй этаж. Взять оригинал доверенности.
        - [ ] Позвонить в поликлинику
        - [x] 15:00 Дописать вторую главу
        - [ ] Забрать посылку до восьми
        """, """
        - [ ] 09:00 Take the papers to the notary
              12 Marylebone Lane, second floor. Bring the original power of attorney.
        - [ ] Call the surgery
        - [x] 15:00 Finish the second chapter
        - [ ] Collect the parcel before eight
        """))
        plan.set("date", Vault.stamp(today))
        write(plan.text, to: .planner, for: today)

        var diary = DayFile(body: T("""
        ## How did it go?

        - Отвезти документы нотариусу: всё получилось, доверенность приняли
        - Позвонить в поликлинику: так и не собрался

        08:15 Проснулся раньше будильника, впервые за неделю. Туман над полем\
         такой плотный, что не видно второго ряда деревьев.

        23:40 В поликлинику так и не собрался. Зато глава дописана, и\
         кажется, что она вышла лучше первой.
        """, """
        ## How did it go?

        - Take the papers to the notary: all went well, they accepted the power of attorney
        - Call the surgery: never got round to it

        08:15 Woke up before the alarm, for the first time this week. The fog over the field\
         is so thick you cannot see the second row of trees.

        23:40 Never got round to calling the surgery. But the chapter is finished, and\
         it seems better than the first one.
        """))
        // Фотографии — чтобы на снимке было видно, как они стоят: одна
        // посреди текста, другая в полоске внизу (P203, P204).
        if let link = addPhoto(Photo.sample(), for: today) {
            diary.body = diary.body.replacingOccurrences(
                of: "\n\n23:40", with: "\n\n" + Diary.line(link) + "\n\n23:40")
        }
        // Второе — другое фото (P1153, автор: «дубль фотографии выглядит
        // неопрятно, так не бывает»): из фото автора для снимков App Store,
        // иначе нарисованное из дюжины пробного архива.
        let second = SeedPictures.real().dropFirst(4).first ?? SeedPictures.make().dropFirst(3).first ?? Photo.sample()
        // На витрине App Store — без него (P1156, автор: фото наполовину
        // под нижней строкой выглядит неопрятно); проверкам он нужен.
        if ProcessInfo.processInfo.environment["CHRONOTHECA_APPSTORE"] != "1",
           let link = addPhoto(second, for: today) {
            diary.body += "\n\n" + Diary.line(link)
        }
        diary.set("date", Vault.stamp(today))
        diary.set("title", T("Туман", "Fog"))
        write(diary.text, to: .diary, for: today)

        // Вчерашний день нужен для снимка прошедшего: без него не видно,
        // как выцветает закрытый план и как остаётся контрастным дневник.
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        var past = DayFile(body: T("""
        - [x] 08:30 Забрать справку в банке
        - [x] Отменить подписку
        - [ ] 19:00 Зайти к Анне (remind 18:30)
              Второй подъезд, код 42. Забрать книги.
        """, """
        - [x] 08:30 Pick up the letter at the bank
        - [x] Cancel the subscription
        - [ ] 19:00 Drop in on Anna (remind 18:30)
              Second entrance, code 42. Collect the books.
        """))
        past.set("date", Vault.stamp(yesterday))
        write(past.text, to: .planner, for: yesterday)

        var pastDiary = DayFile(body: T("""
        09:10 Справку дали без очереди — редкий день.

        22:05 У Анны просидели до одиннадцати. Книги так и не забрал.
        """, """
        09:10 Got the letter without queueing — a rare day.

        22:05 Sat at Anna’s until eleven. Never collected the books.
        """))
        pastDiary.set("date", Vault.stamp(yesterday))
        pastDiary.set("title", T("Справка и книги", "The letter and the books"))
        write(pastDiary.text, to: .diary, for: yesterday)

        // Будущие дни с делами (P983): пустые дни ленты — корешками, а
        // проверкам и снимкам нужны и полные будущие карточки.
        let ahead: [(Int, String, String)] = [
            (1, "- [ ] 10:00 Стоматолог", "- [ ] 10:00 Dentist"),
            (2, "- [ ] Купить подарок Анне", "- [ ] Buy a present for Anna"),
            (4, "- [ ] 18:30 Бассейн", "- [ ] 18:30 Swimming pool"),
            (5, "- [ ] Заплатить за телефон", "- [ ] Pay the phone bill"),
            (7, "- [ ] 09:00 Поезд в Йорк", "- [ ] 09:00 Train to York"),
            (8, "- [ ] Вернуть книги в библиотеку", "- [ ] Return the library books"),
            (11, "- [ ] 19:00 Ужин у Петровых", "- [ ] 19:00 Dinner at the Petrovs’"),
            (15, "- [ ] Продлить страховку", "- [ ] Renew the insurance"),
            (24, "- [ ] 12:00 Обед с Олей", "- [ ] 12:00 Lunch with Olga"),
            (45, "- [ ] Оплатить домен", "- [ ] Pay for the domain"),
        ]
        for (offset, ru, en) in ahead {
            guard let date = Calendar.current.date(byAdding: .day, value: offset, to: today) else { continue }
            var plan = DayFile(body: T(ru, en))
            plan.set("date", Vault.stamp(date))
            write(plan.text, to: .planner, for: date)
        }

        // Тот же день год назад — чтобы облачко «…помнишь?» было видно
        // в работе, а не только на словах.
        let lastYear = Calendar.current.date(byAdding: .year, value: -1, to: today) ?? today
        var old = DayFile(body: T("""
        07:40 Первый по-настоящему холодный день. Иней на перилах, и\
         видно дыхание.

        21:15 Перебирал бумаги, нашёл письмо, о котором забыл. Читал дважды.
        """, """
        07:40 The first really cold day. Frost on the railings, and\
         you can see your breath.

        21:15 Sorted through papers, found a letter I had forgotten. Read it twice.
        """))
        old.set("date", Vault.stamp(lastYear))
        old.set("title", T("Иней на перилах", "Frost on the railings"))
        write(old.text, to: .diary, for: lastYear)

        // Снимки прошедших дней месяца (P1083, автор: «делай» — снимки дня в
        // клетках календаря, P1056, на снимках магазина и CI были не видны:
        // у образцовых дней не было фото). Через день-два, с позавчера и
        // раньше; вчерашний день — свой, для снимка прошедшего. Только один
        // раз: при повторном запуске снимки не множатся. Для App Store —
        // настоящие фото автора, если они переданы (P1086).
        let real = SeedPictures.real()
        let pictures = real.isEmpty ? SeedPictures.make() : real
        for (n, back) in [2, 3, 5, 6, 8, 10, 11, 13, 15, 16, 18, 20].enumerated() where !pictures.isEmpty {
            guard let date = Calendar.current.date(byAdding: .day, value: -back, to: today),
                  let url = file(.diary, for: date),
                  !FileManager.default.fileExists(atPath: url.path),
                  let link = addPhoto(pictures[n % pictures.count], for: date)
            else { continue }
            var day = DayFile(body: Diary.line(link))
            day.set("date", Vault.stamp(date))
            write(day.text, to: .diary, for: date)
        }

        // Копия будто сделана (P530): на снимке настроек — спокойная строка
        // «Сделать», а не красное «Пора сделать». Только во временной
        // папке снимков; настоящую копию это не трогает.
        Backup.record(size: 2_400_000, complete: true, missing: 0)

        // Свои места на карте — для снимка карты (P534): Лондон, где живёт
        // автор. Только один раз: при повторном запуске те же имена легли
        // бы рядом с номерами.
        if Places.all(in: self).isEmpty {
            let spots: [(String, String, Double, Double)] = [
                ("Дом", "Home", 51.5465, -0.1058),
                ("Кофе у реки", "Coffee by the river", 51.5052, -0.0911),
                ("Воскресные прогулки", "Sunday walks", 51.5608, -0.1630),
                ("Родители", "Mum and Dad", 51.4613, -0.1156),
                ("Где мы познакомились", "Where we met", 51.4769, -0.0005),
                ("Идея для романа", "Idea for the novel", 51.5300, -0.1276),
                ("Ночь костров", "Bonfire night", 51.5390, -0.1608),
            ]
            for (ru, en, lat, lon) in spots {
                let place = Place(name: T(ru, en),
                                  coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                Places.save(place, in: self)
            }
        }
        if Vault.isBigArchive { seedBigArchive(before: today) }
    }

    /// Проверка большого архива (P567): только в симуляторе, по переменной
    /// окружения — десять лет дней с планом и записью, чтобы мерить, не
    /// замедляется ли приложение с ростом архива. В руках человека не
    /// включается.
    static var isBigArchive: Bool {
        isPreview && ProcessInfo.processInfo.environment["CHRONOTHECA_BIG"] == "1"
    }

    /// Большой архив сложен — проверка движения ждёт этого (P589).
    @Published private(set) var bigReady = false

    /// В стороне (P589): со снимками архив пишется минуту-другую, и запуск,
    /// который ждал бы его, симулятор прерывал.
    private func seedBigArchive(before today: Date) {
        guard let root else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            Vault.seedBigArchive(in: root, before: today)
            DispatchQueue.main.async { self.bigReady = true }
        }
    }

    /// Десять лет выдуманных дней в папке `root` — для симулятора и для
    /// «Проверки скорости» на телефоне (P581). Второй раз не пишет.
    static func seedBigArchive(in root: URL, before today: Date) {
        // Вторая метка (P589): прежний пробный архив был только из текста.
        // Третья метка (P911): архив вдвое длиннее и со снимками каждый день.
        let ready = root.appendingPathComponent(".big-archive-3")
        guard !FileManager.default.fileExists(atPath: ready.path) else { return }
        let cal = Calendar.current
        let words = ["lamp", "river", "train", "garden", "letter", "rain", "market", "violin", "bridge", "kitchen"]
        // Снимки, голос и файлы — как в настоящем дневнике (P589): вложения
        // и весят больше всего, и их больше всего читать. Снимков — дюжина
        // разных картинок, каждый день своими файлами.
        let pictures = SeedPictures.make()
        let voice = Data(repeating: 7, count: 180_000)
        let paper = Data(repeating: 9, count: 60_000)
        func put(_ data: Data, _ kind: Folder, _ name: String, _ year: String) -> String {
            let home = Vault.folder(kind, in: root)
            let url = home.appendingPathComponent(year).appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                Vault.write(data: data, to: url)
            }
            return "../../" + home.lastPathComponent + "/" + year + "/" + name
        }
        // Двадцать лет (P911, автор: «увеличить большой архив»; прежде десять):
        // около 14 600 дней плана и записи и столько же снимков — порядка
        // 30 000 файлов и двух гигабайт. Скорость описи и разделов зависит от
        // числа файлов, а не от их веса, поэтому вес снимков — как прежде.
        for k in 2...7300 {
            guard let day = cal.date(byAdding: .day, value: -k, to: today) else { continue }
            let w = words[k % words.count]
            let stamp = Vault.stamp(day)
            let year = String(stamp.prefix(4))
            let plan = Vault.folder(.planner, in: root).appendingPathComponent(year)
                .appendingPathComponent(stamp + ".md")
            let diary = Vault.folder(.diary, in: root).appendingPathComponent(year)
                .appendingPathComponent(stamp + ".md")
            // Снимки — каждый день, от одного до трёх (P911; прежде в два дня
            // из трёх по одному-два).
            var shots: [String] = []
            do {
                for n in 0..<(1 + k % 3) where !pictures.isEmpty {
                    shots.append(put(pictures[(k + n) % pictures.count], .photos, "\(stamp)_\(n).jpg", year))
                }
            }
            let point = "[Café \(k % 40)](geo:\(String(format: "%.5f", 51.48 + Double(k % 40) * 0.002)),"
                + "\(String(format: "%.5f", -0.15 + Double(k % 37) * 0.003)))"
            if !FileManager.default.fileExists(atPath: plan.path) {
                var text = "---\ndate: \(stamp)\n---\n- [x] 09:00 Morning walk\n"
                // Раз в неделю — снимок под делом, раз в девять дней — точка.
                if k % 7 == 0, let first = shots.first { text += Diary.line(first) + "\n" }
                if k % 9 == 0 { text += point + "\n" }
                text += "- [ ] Buy \(w)\n- [x] Call home\n"
                try? FileManager.default.createDirectory(at: plan.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                Vault.write(text, to: plan)
            }
            if !FileManager.default.fileExists(atPath: diary.path) {
                let line = "Day \(k). The \(w) by the window again, and the light was soft all afternoon. "
                var text = "---\ndate: \(stamp)\ntitle: Notes \(k)\n---\n\n08:30 "
                    + String(repeating: line, count: 4) + "\n"
                // Через день — снимки рядом посреди записи, иначе — в ленте.
                if k % 2 == 0, !shots.isEmpty {
                    text += shots.map(Diary.line).joined(separator: " ") + "\n"
                }
                if k % 4 == 0 { text += point + "\n" }
                text += "\n21:10 " + line + "\n"
                var strip = k % 2 == 0 ? [] : shots
                if k % 10 == 0 { strip.append(put(voice, .audio, "\(stamp) voice.m4a", year)) }
                if k % 30 == 0 { strip.append(put(paper, .documents, "\(stamp) ticket.pdf", year)) }
                if !strip.isEmpty { text += "\n" + strip.map(Diary.line).joined(separator: "\n") + "\n" }
                try? FileManager.default.createDirectory(at: diary.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                Vault.write(text, to: diary)
            }
        }
        FileManager.default.createFile(atPath: ready.path, contents: Data())
    }

    // MARK: - Папка

    /// Предложение завести новую папку. Заполняется, когда в выбранном месте
    /// архива не нашлось.
    ///
    /// Само приложение новую папку не заводит. Однажды оно заводило — и завело
    /// второй архив внутри первого, потому что человек стоял внутри своего же
    /// архива. Записи разъехались по двум папкам молча. Больше так нельзя:
    /// решение завести папку принимает человек, увидев полный путь.
    @Published var proposal: Proposal?

    /// Предложение перенести записи из прежней папки, ход переноса и отчёт.
    @Published var transfer: Transfer.Offer?
    @Published var moving: Transfer.Progress?
    @Published var transferDone: Transfer.Report?

    /// Папка, из которой человек только что ушёл, и сколько в ней записей.
    /// Считается до смены доступа: после неё прежняя папка уже закрыта, и
    /// заглянуть в неё будет нечем.
    private var leaving: (root: URL, records: Int)?

    struct Proposal: Identifiable {
        let id = UUID()
        let granted: URL
        let target: URL

        /// Похоже, что выбрана папка внутри архива.
        var insideArchive: Bool {
            Folder.named(granted.lastPathComponent) != nil
        }

        var path: String { target.path.removingPercentEncoding ?? target.path }
    }

    /// Пользователь выбрал папку в системном окне.
    func adopt(_ url: URL) {
        // Папка самого приложения — не место для записей: iPhone стирает её
        // вместе с приложением (P366). Записи, что уже лежат там, читаются
        // по-прежнему, но заново её не выбрать.
        let own = Vault.phoneFolder.standardizedFileURL.resolvingSymlinksInPath().path
        let picked = url.standardizedFileURL.resolvingSymlinksInPath().path
        if picked == own || picked.hasPrefix(own + "/") {
            problem = T("Это папка самого приложения — \(Device.word) удалит её вместе с ним. Выберите «iCloud Drive» или заведите новую папку в «На \(Device.word)».",
                        "This is the app’s own folder — the \(Device.word) deletes it with the app. Choose “iCloud Drive” or make a new folder in “On My \(Device.word)”.")
            return
        }
        // Прежнюю папку пересчитываем, пока доступ к ней ещё открыт.
        let before = root.map { (root: $0, records: Transfer.records(in: $0)) }
        guard begin(url) else {
            problem = T("\(Device.word) не открыл эту папку — выберите её ещё раз.", "The \(Device.word) didn’t open this folder — please choose it again.")
            return
        }
        leaving = before
        if let found = findVault(from: url) {
            use(granted: url, target: found)
            return
        }
        // Своё место человек выбрал сам — после согласия завести папку
        // запишется, что это его папка, а не наша на телефоне.
        proposal = Proposal(granted: url, target: url.appendingPathComponent(Vault.folderName))
    }

    /// Хранить записи в своей папке приложения на этом iPhone (P223).
    ///
    /// Одно касание, без системного окна: папку заводит само приложение, и
    /// её видно в «Файлах» → «На iPhone» → «Chronotheca». Если записи
    /// лежали в другом месте, приложение предложит их перенести — тем же
    /// переносом «копия, проверка, удаление» (P147).
    func usePhone() {
        let before = root.map { (root: $0, records: Transfer.records(in: $0)) }
        // Записи лежат прямо в папке приложения: в «Файлах» это «На iPhone ›
        // Chronotheca», без второй «Chronotheca» внутри.
        let home = Vault.phoneFolder
        _ = begin(home)
        leaving = before
        use(granted: home, target: home)
    }

    /// Своя папка в iCloud Drive (P452). Где она лежит, iPhone говорит не
    /// сразу — спрашиваем в стороне от экрана. `done(false)` — iCloud Drive
    /// на телефоне выключен или приложению его не дали: тогда остаётся
    /// выбрать папку самому.
    func useCloud(_ done: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let box = FileManager.default.url(forUbiquityContainerIdentifier: Vault.cloudContainer)
            DispatchQueue.main.async { [weak self] in
                guard let self, let box else { return done(false) }
                let home = box.appendingPathComponent("Documents", isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
                } catch {
                    self.problem = error.localizedDescription
                    return done(false)
                }
                let before = self.root.map { (root: $0, records: Transfer.records(in: $0)) }
                _ = self.begin(home)
                self.leaving = before
                self.use(granted: home, target: home, place: "cloud")
                done(self.root != nil)
            }
        }
    }

    /// Можно ли завести свою папку в iCloud Drive одной кнопкой. Ответ —
    /// в стороне от экрана: вопрос к iCloud бывает долгим.
    static func cloudAvailable(_ done: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = FileManager.default.url(forUbiquityContainerIdentifier: Vault.cloudContainer) != nil
            DispatchQueue.main.async { done(ok) }
        }
    }

    /// Пройти первый запуск заново — в пробной папке (P452). Прежний архив
    /// запоминается как «прежнее место», в него ничего не пишется.
    func startTrial() {
        let home = Vault.trialFolder
        try? FileManager.default.removeItem(at: home)
        do {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        } catch {
            problem = error.localizedDescription
            return
        }
        _ = begin(home)
        leaving = nil
        UserDefaults.standard.set(true, forKey: Vault.trialKey)
        use(granted: home, target: home, place: "trial")
    }

    /// Закончить пробу: вернуться к своему архиву, пробную папку стереть.
    func endTrial() {
        guard inTrial else { return }
        UserDefaults.standard.set(false, forKey: Vault.trialKey)
        goBack()
        if root?.standardizedFileURL.path != Vault.trialFolder.standardizedFileURL.path {
            try? FileManager.default.removeItem(at: Vault.trialFolder)
            // «Прежнее место» теперь — стёртая проба; возвращаться туда незачем.
            for key in [Vault.previousBookmarkKey, Vault.previousSubpathKey,
                        Vault.previousPathKey, Vault.previousPlaceKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    /// Человек согласился завести новую папку.
    func acceptProposal() {
        guard let p = proposal else { return }
        proposal = nil
        do {
            try FileManager.default.createDirectory(at: p.target,
                                                    withIntermediateDirectories: true)
            use(granted: p.granted, target: p.target)
        } catch {
            problem = error.localizedDescription
        }
    }

    func declineProposal() {
        proposal = nil
        leaving = nil
    }

    /// Где здесь наш архив.
    ///
    /// Смотрим в самом месте, на уровень ниже — и вверх по родителям. Вверх
    /// важнее всего: человек, ищущий свою папку, легко заходит внутрь неё, и
    /// завести там второй архив — значит разорвать записи надвое.
    private func findVault(from url: URL) -> URL? {
        // Выбрали папку, названную как наша подпапка — «Видео», «Дневник», —
        // а уровнем выше лежит архив: значит, промахнулись на ступеньку.
        // Так 24.09 записи оказались в «Хронотека › Видео» (решение P201).
        if Folder.named(url.lastPathComponent) != nil {
            let parent = url.deletingLastPathComponent()
            if isOurs(parent) { return parent }
        }
        if isOurs(url) { return url }

        let nested = url.appendingPathComponent(Vault.folderName)
        if isOurs(nested) { return nested }

        var parent = url.deletingLastPathComponent()
        for _ in 0..<8 {
            guard parent.path.count > 1 else { break }
            if isOurs(parent) { return parent }
            parent = parent.deletingLastPathComponent()
        }
        return nil
    }

    private func use(granted url: URL, target: URL, place: String? = nil) {
        // Первое место вообще, а не переезд: тогда в пустой архив ложатся
        // образцы дней (P452).
        let first = UserDefaults.standard.data(forKey: Vault.bookmarkKey) == nil
            && UserDefaults.standard.string(forKey: Vault.placeKey) == nil
        do {
            // Прежнее место запоминается целиком: ошибочный выбор должно быть
            // чем отменить, не разыскивая папку заново.
            if let old = UserDefaults.standard.data(forKey: Vault.bookmarkKey) {
                let defaults = UserDefaults.standard
                defaults.set(old, forKey: Vault.previousBookmarkKey)
                defaults.set(defaults.string(forKey: Vault.subpathKey) ?? "",
                             forKey: Vault.previousSubpathKey)
                defaults.set(defaults.string(forKey: Vault.lastPathKey) ?? "",
                             forKey: Vault.previousPathKey)
                defaults.set(defaults.string(forKey: Vault.placeKey) ?? "folder",
                             forKey: Vault.previousPlaceKey)
            }

            let subpath = target.path.hasPrefix(url.path)
                ? String(target.path.dropFirst(url.path.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                : ""

            UserDefaults.standard.set(try url.bookmarkData(), forKey: Vault.bookmarkKey)
            UserDefaults.standard.set(subpath, forKey: Vault.subpathKey)
            UserDefaults.standard.set(target.path, forKey: Vault.lastPathKey)
            UserDefaults.standard.set(place ?? (url == Vault.phoneFolder ? "phone" : "folder"),
                                      forKey: Vault.placeKey)
            if place != "trial" { UserDefaults.standard.set(false, forKey: Vault.trialKey) }

            try makeTree(in: target)
            granted = url
            root = target
            problem = nil
            if first {
                // Новый человек: ничего не спрашивать заранее (P452). Погода
                // (а с ней место) и события Календаря — выключены, пока он
                // сам не включит их в настройках; тогда iPhone и спросит.
                let d = UserDefaults.standard
                if d.object(forKey: Prefs.noWeather) == nil { d.set(true, forKey: Prefs.noWeather) }
                if d.object(forKey: DayEvents.onKey) == nil { d.set(false, forKey: DayEvents.onKey) }
            }
            if (first || place == "trial"), Transfer.records(in: target) == 0 {
                Samples.seed(self)
            }
            offerTransfer(to: target)
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Позвать перенести записи, если человек ушёл из непустой папки.
    ///
    /// Молча оставлять записи позади нельзя: человек сменил место, считая,
    /// что дневник переезжает вместе с ним. Молча переносить — тоже: это его
    /// файлы, и решает он.
    private func offerTransfer(to target: URL) {
        guard let leaving else { return }
        self.leaving = nil
        // Из пробы первого запуска переносить нечего: там только образцы (P452).
        guard !leaving.root.standardizedFileURL.path
                .hasPrefix(Vault.trialFolder.standardizedFileURL.path) else { return }
        guard leaving.records > 0,
              leaving.root.standardizedFileURL != target.standardizedFileURL
        else { return }
        transfer = Transfer.Offer(
            fromPath: leaving.root.path.removingPercentEncoding ?? leaving.root.path,
            toPath: target.path.removingPercentEncoding ?? target.path,
            records: leaving.records)
    }

    func declineTransfer() { transfer = nil }

    /// Перенести записи из прежней папки в нынешнюю.
    ///
    /// Прежняя папка открывается отдельно и на время переноса: доступ к ней
    /// уже снят, а без него из неё нечего и читать.
    func moveRecords() {
        transfer = nil
        guard let to = root else { return }

        let defaults = UserDefaults.standard
        var stale = false
        var found: URL?
        if defaults.string(forKey: Vault.previousPlaceKey) == "phone" {
            found = Vault.phoneFolder
        } else if let data = defaults.data(forKey: Vault.previousBookmarkKey) {
            found = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                             bookmarkDataIsStale: &stale)
        }
        guard let grantedOld = found else {
            problem = T("Прежняя папка сейчас не открывается. Записи в ней целы — укажите её заново: Настройки → «Хранилище».", "The previous folder won’t open right now. The entries in it are safe — point to it again in Settings → Storage.")
            return
        }
        let subpath = defaults.string(forKey: Vault.previousSubpathKey) ?? ""
        let from = subpath.isEmpty ? grantedOld : grantedOld.appendingPathComponent(subpath)

        let opened = grantedOld.startAccessingSecurityScopedResource()
        let files = Transfer.contents(of: from)
        guard !files.isEmpty else {
            if opened { grantedOld.stopAccessingSecurityScopedResource() }
            return
        }
        moving = Transfer.Progress(done: 0, total: files.count)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let report = Transfer.move(files, from: from, to: to) { done in
                DispatchQueue.main.async { self?.moving?.done = done }
            }
            if opened { grantedOld.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                self?.moving = nil
                self?.transferDone = report
            }
        }
    }

    /// Вернуться к прежнему месту. Ошибочный выбор — обычное дело, и он
    /// не должен стоить человеку архива.
    func goBack() {
        if UserDefaults.standard.string(forKey: Vault.previousPlaceKey) == "phone" {
            return usePhone()
        }
        let backTo = UserDefaults.standard.string(forKey: Vault.previousPlaceKey)
        guard let data = UserDefaults.standard.data(forKey: Vault.previousBookmarkKey) else {
            return
        }
        // Записи, сделанные на нынешнем месте, не бросаются: как и при
        // выборе новой папки, человеку предложат взять их с собой (P201).
        let before = root.map { (root: $0, records: Transfer.records(in: $0)) }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: data, options: [],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            guard begin(url) else {
                problem = T("Прежняя папка сейчас не открывается.", "The previous folder won’t open right now.")
                return
            }
            let subpath = UserDefaults.standard.string(forKey: Vault.previousSubpathKey) ?? ""
            let target = subpath.isEmpty ? url : url.appendingPathComponent(subpath)
            leaving = before
            use(granted: url, target: target, place: backTo == "cloud" ? "cloud" : nil)
        } catch {
            problem = error.localizedDescription
        }
    }

    func forget() {
        for key in [Vault.bookmarkKey, Vault.subpathKey, Vault.lastPathKey,
                    Vault.previousBookmarkKey, Vault.previousSubpathKey,
                    Vault.previousPathKey, Vault.placeKey, Vault.previousPlaceKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        proposal = nil
        accessing?.stopAccessingSecurityScopedResource()
        accessing = nil
        root = nil
        granted = nil
    }

    private func restore() {
        // Своя папка на телефоне ищется заново при каждом запуске: путь к
        // песочнице приложения меняется после обновлений, закладка на неё
        // не нужна (P223).
        if onPhone {
            let home = Vault.phoneFolder
            do {
                try makeTree(in: home)
                granted = home
                root = home
                UserDefaults.standard.set(home.path, forKey: Vault.lastPathKey)
            } catch {
                problem = error.localizedDescription
            }
            return
        }
        guard let data = UserDefaults.standard.data(forKey: Vault.bookmarkKey) else { return }
        // Своя папка в iCloud: iPhone просит хоть раз за запуск спросить,
        // где она, — иначе iCloud может не отдавать в неё свежее (P452).
        if inOwnCloud {
            DispatchQueue.global(qos: .utility).async {
                _ = FileManager.default.url(forUbiquityContainerIdentifier: Vault.cloudContainer)
            }
        }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: data,
                              options: [],
                              relativeTo: nil,
                              bookmarkDataIsStale: &stale)
            guard begin(url) else {
                problem = T("Папка, в которую приложение писало, больше недоступна — ", "The folder the app wrote to is no longer available — ")
                        + T("чаще всего это значит, что её перенесли между памятью ", "most often this means it was moved between the phone’s ")
                        + T("телефона и iCloud. Записи целы: они лежат там, куда вы ", "storage and iCloud. The entries are safe: they are where you ")
                        + T("их перенесли. Укажите это место заново, и приложение ", "moved them. Point to that place again, and the app ")
                        + T("узнает свой архив.", "will recognise its archive.")
                return
            }
            let subpath = UserDefaults.standard.string(forKey: Vault.subpathKey) ?? ""
            granted = url
            root = subpath.isEmpty ? url : url.appendingPathComponent(subpath)
            healLevel(in: url)

            if stale {
                // Закладка устарела: папку переименовали или передвинули.
                // Система нашла её по новому месту — обновляем закладку
                // и говорим об этом вслух.
                if let fresh = try? url.bookmarkData() {
                    UserDefaults.standard.set(fresh, forKey: Vault.bookmarkKey)
                }
                let previous = UserDefaults.standard.string(forKey: Vault.lastPathKey)
                if let previous, previous != root?.path {
                    moved = root?.path
                }
            }
            UserDefaults.standard.set(root?.path, forKey: Vault.lastPathKey)
        } catch {
            problem = T("Не удалось открыть прежнюю папку. Записи в ней целы — ", "Could not open the previous folder. The entries in it are safe — ")
                    + T("укажите это место заново.", "point to that place again.")
        }
    }

    /// Записи — на другом уровне, чем помнит приложение (P426).
    ///
    /// Папку перенесли в «Файлах» или выбрали уровнем выше-ниже, чем в
    /// прошлый раз: файлы целы, а приложение смотрит мимо и показывает
    /// пустое. Если на запомненном месте нашего архива нет, а рядом — в своей
    /// подпапке «Chronotheca», или выше по родителям — есть, идём туда и
    /// запоминаем. Пустую папку, в которой архива нет нигде, не трогаем.
    private func healLevel(in url: URL) {
        guard let current = root, !isOurs(current),
              let found = findVault(from: current),
              found.standardizedFileURL != current.standardizedFileURL
        else { return }
        let base = url.standardizedFileURL.path
        let path = found.standardizedFileURL.path
        guard path == base || path.hasPrefix(base + "/") else { return }
        let subpath = String(path.dropFirst(base.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        UserDefaults.standard.set(subpath, forKey: Vault.subpathKey)
        UserDefaults.standard.set(found.path, forKey: Vault.lastPathKey)
        root = found
    }

    private func begin(_ url: URL) -> Bool {
        if accessing == url { return true }
        accessing?.stopAccessingSecurityScopedResource()
        guard url.startAccessingSecurityScopedResource() else {
            accessing = nil
            // Не всякая доступная папка охраняется: своя песочница приложения
            // открыта и без разрешения. Отказ системы — ещё не отказ в доступе,
            // проверяем делом.
            return FileManager.default.isWritableFile(atPath: url.path)
        }
        accessing = url
        return true
    }

    /// Наш ли это архив.
    ///
    /// Главный признак — метка. Запасной: все семь подпапок на месте разом.
    /// Одно совпадение имени архивом не считается, случайных совпадений сразу
    /// по семи именам не бывает, а метку кладём при первой же записи.
    private func isOurs(_ url: URL) -> Bool {
        let fm = FileManager.default
        let marker = Vault.folder(.service, in: url).appendingPathComponent(Vault.markerName)
        if fm.fileExists(atPath: marker.path) {
            return true
        }
        // Метка могла уйти в iCloud или потеряться при копировании. Тогда
        // архив узнаётся по самим записям: в «Дневнике» или «Планировщике»
        // лежат папки по годам (P201).
        for folder in [Folder.diary, .planner] {
            let years = (try? fm.contentsOfDirectory(
                atPath: Vault.folder(folder, in: url).path)) ?? []
            if years.contains(where: { $0.count == 4 && Int($0) != nil }) { return true }
        }
        // «Места» появились позже прочих: старые архивы без них — тоже наши.
        return Folder.allCases.filter { $0 != .places }.allSatisfy {
            fm.fileExists(atPath: Vault.folder($0, in: url).path)
        }
    }

    private func makeTree(in url: URL) throws {
        let fm = FileManager.default
        // Папка под русским именем уже есть — вторая, английская, рядом с
        // ней не заводится (P353).
        for folder in Folder.allCases {
            try fm.createDirectory(at: Vault.folder(folder, in: url),
                                   withIntermediateDirectories: true)
        }

        let service = Vault.folder(.service, in: url)
        let marker = service.appendingPathComponent(Vault.markerName)
        if !fm.fileExists(atPath: marker.path) {
            // Ключи метки — английские (P952).
            let json = ArchiveMark.text(created: Vault.stamp(Date()))
            try Data(json.utf8).write(to: marker, options: .atomic)
        }

        // Записка тому, кто найдёт эту папку через много лет.
        let note = service.appendingPathComponent(Vault.noteName)
        if !fm.fileExists(atPath: note.path) {
            try Data(Vault.noteText.utf8).write(to: note, options: .atomic)
        }
    }

    /// Пометка в имени второй версии дня — одна на всех языках (P917):
    /// имя файла не должно зависеть от языка телефона. Прежние, на языке
    /// телефона («— вторая версия»), остаются лежать как лежали.
    static let asideMark = " — second version "

    static let noteName = "About this folder.txt"

    /// Записка на двух языках: папку может найти кто угодно.
    static let noteText = """
    This is the archive of a diary and a day planner.

    Everything here is plain files. The entries in "Diary" and "Planner" are
    plain text: any text editor on any device opens them, no app needed.
    Photos, videos, audio and documents are kept as they are, in their own
    folders.

    The app that wrote them is called RollingDays. It hides nothing and owns
    nothing: delete it, and all of this stays.

    The folder can be moved, copied and renamed. To let the app find it
    again, point it to the new place.

    ---

    Это архив дневника и планировщика.

    Всё, что здесь лежит, — обычные файлы. Записи в папках «Diary» (дневник)
    и «Planner» (планировщик) — простой текст: их можно открыть любым
    текстовым редактором, на любом устройстве, без всякой программы.
    Фотографии, видео, аудио и документы лежат как есть, в своих папках.

    Приложение, которое их писало, называется RollingDays. Оно ничего
    не прячет и ничем не владеет: удалите его — всё это останется.

    Папку можно переносить, копировать и переименовывать. Чтобы
    приложение снова её нашло, укажите ей это место заново.
    """

    // MARK: - Ушло ли в iCloud (P575)

    /// Папка записей лежит в iCloud Drive — синхронизируется.
    var inCloud: Bool {
        guard let root else { return false }
        return (try? root.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
    }

    /// Записи последних трёх дней изменены давно, а в iCloud так и не
    /// ушли — обычно кончилось место в iCloud или выключен iCloud Drive.
    /// Тогда на других устройствах их нет, а копия у Apple отстаёт.
    /// Читает только свойства файлов, не сами файлы.
    func uploadStuck(now: Date = Date()) -> Bool {
        guard inCloud else { return false }
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey,
                                         .ubiquitousItemUploadingErrorKey, .contentModificationDateKey]
        let cal = Calendar.current
        for back in 0..<3 {
            guard let day = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            for folder in [Folder.diary, .planner] {
                guard let url = file(folder, for: day),
                      let v = try? url.resourceValues(forKeys: keys),
                      v.isUbiquitousItem == true else { continue }
                if v.ubiquitousItemUploadingError != nil { return true }
                if v.ubiquitousItemIsUploaded == false,
                   let changed = v.contentModificationDate,
                   now.timeIntervalSince(changed) > 6 * 3600 { return true }
            }
        }
        return false
    }

    /// Сказать о застрявших записях не чаще раза в день (P575, P482).
    static func mayTellStuck(now: Date = Date()) -> Bool {
        let key = "vault.stuck.told"
        let stamp = Vault.stamp(now)
        guard UserDefaults.standard.string(forKey: key) != stamp else { return false }
        UserDefaults.standard.set(stamp, forKey: key)
        return true
    }

    // MARK: - Файлы

    /// <папка>/<раздел>/<год>/<ГГГГ-ММ-ДД>.md
    func file(_ folder: Folder, for date: Date) -> URL? {
        guard let root else { return nil }
        let stamp = Vault.stamp(date)
        return Vault.folder(folder, in: root)
            .appendingPathComponent(String(stamp.prefix(4)))
            .appendingPathComponent(stamp + ".md")
    }

    /// Что удалось прочитать из файла дня.
    ///
    /// Три ответа, а не два. Раньше «файла нет» и «файл не прочитался»
    /// выглядели одинаково — пустой строкой. А это разные вещи: пустой день
    /// можно писать, а файл, который лежит в iCloud и ещё не скачан на
    /// телефон, — нельзя. Человек видел пустую страницу, писал заново, и
    /// приложение затирало настоящую запись (решение P182).
    enum Reading: Equatable {
        /// Файла нет — день чистый, писать можно.
        case none
        /// Файл прочитан.
        case text(String)
        /// Файл есть, но прочитать его не удалось: он ещё в iCloud или не
        /// читается как текст. Писать поверх нельзя — там может лежать
        /// запись, которую мы просто не видим.
        case away

        var text: String {
            if case .text(let t) = self { return t }
            return ""
        }
    }

    func reading(_ folder: Folder, for date: Date) -> Reading {
        guard let url = file(folder, for: date) else { return .none }
        return Vault.reading(at: url)
    }

    /// Прочитать файл, не приняв недоступный за пустой.
    ///
    /// Порядок важен, и он выучен на ошибке. В сборке 58 приложение сперва
    /// спрашивало у iCloud, скачан ли файл, и только потом читало. На
    /// телефоне с папкой в iCloud Drive этот вопрос не получал внятного
    /// ответа — и все дни разом объявлялись «ещё в облаке»: записи пропали
    /// с экрана, хотя лежали на месте (решение P187).
    ///
    /// Теперь сперва читаем так, как читали всегда, — напрямую; это
    /// проверено на телефоне. Не вышло — через системного посредника, он
    /// умеет дождаться чужой записи. Не вышло и так — файл есть, но не
    /// читается: просим iCloud его скачать и писать поверх не даём.
    ///
    /// `coordinated` — пробовать ли посредника. Для одного дня да; для описи
    /// всего архива дорого.
    static func reading(at url: URL, coordinated: Bool = true) -> Reading {
        let fm = FileManager.default
        // Старый способ iCloud: вместо выгруженного файла лежит невидимая
        // заглушка «.ИМЯ.md.icloud», а самого файла нет.
        let stub = url.deletingLastPathComponent()
            .appendingPathComponent("." + url.lastPathComponent + ".icloud")
        guard fm.fileExists(atPath: url.path) else {
            guard fm.fileExists(atPath: stub.path) else { return .none }
            try? fm.startDownloadingUbiquitousItem(at: url)
            return .away
        }

        if let text = text(of: url) { return .text(text) }

        if coordinated {
            var got: String?
            var trouble: NSError?
            NSFileCoordinator(filePresenter: nil)
                .coordinate(readingItemAt: url, options: [], error: &trouble) { real in
                    got = text(of: real)
                }
            if let got { return .text(got) }
        }

        try? fm.startDownloadingUbiquitousItem(at: url)
        return .away
    }

    private static func text(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Текст файла для показа — там, где писать не будут: соседние
    /// страницы, сверка с диском. Недоступный файл показывается пустым.
    func read(_ folder: Folder, for date: Date) -> String {
        reading(folder, for: date).text
    }

    // MARK: - Две версии одного дня (P570)

    /// Один день правили на двух устройствах без связи — iCloud оставил
    /// одну версию файла главной, а другую спрятал как «конфликтную». Её
    /// не видно, и человек решил бы, что часть записи пропала. Здесь обе
    /// складываются в одну: всё, чего нет в главной, дописывается под
    /// пометкой. Спрятанная версия помечается разобранной, но не стирается.
    /// `true` — запись дополнена.
    @discardableResult
    func mergeConflicts(_ folder: Folder, for date: Date) -> Bool {
        guard let url = file(folder, for: date),
              let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url),
              !versions.isEmpty,
              case .text(let current) = Vault.reading(at: url)
        else { return false }
        var merged = current
        for version in versions {
            guard let other = try? String(contentsOf: version.url, encoding: .utf8) else { continue }
            merged = Vault.merge(merged, with: other, diary: folder == .diary)
        }
        // Не записалось — версии остаются неразобранными: попробуем в
        // следующий раз, ничего не потеряв.
        if merged != current, Vault.write(merged, to: url) != nil { return false }
        for version in versions { version.isResolved = true }
        return merged != current
    }

    /// Сложить две версии файла дня. Шапка: чего нет в главной — берётся
    /// из другой. Текст: строки другой версии, которых нет в главной,
    /// дописываются в конец — в дневнике под пометкой «записано на другом
    /// устройстве», в плане — делами (дело узнаётся по названию, сделано
    /// оно или нет).
    ///
    /// `device` — откуда другая версия, когда это известно («Сверить»,
    /// P1158): в дневнике её строки идут под строкой «(iPad)», в плане
    /// дело получает ту же пометку.
    static func merge(_ current: String, with other: String, diary: Bool, from device: String? = nil) -> String {
        var file = DayFile(text: current)
        let theirs = DayFile(text: other)
        for line in theirs.meta where (file.value(line.key) ?? "").isEmpty && !line.value.isEmpty {
            file.set(line.key, line.value)
        }
        func key(_ line: String) -> String {
            let t = line.trimmingCharacters(in: .whitespaces)
            return diary ? t : t.replacingOccurrences(of: #"^- \[[ xX]\] "#, with: "- ",
                                                      options: .regularExpression)
        }
        let have = Set(file.body.components(separatedBy: .newlines).map(key))
        var extra: [String] = []
        for line in theirs.body.components(separatedBy: .newlines) {
            let k = key(line)
            guard !k.isEmpty, !have.contains(k), !extra.map(key).contains(k) else { continue }
            extra.append(line)
        }
        // Название дня из другой версии (P1270, автор: «при сверке
        // заголовки пропадают — они тоже должны входить в переносимый
        // текст»): в шапке одно название, и при разных названиях другое
        // терялось. Теперь оно идёт первой строкой под пометкой устройства.
        let ownTitle = (file.value("title") ?? "").trimmingCharacters(in: .whitespaces)
        let theirTitle = diary ? (theirs.value("title") ?? "").trimmingCharacters(in: .whitespaces) : ""
        let title: String? = !theirTitle.isEmpty && theirTitle != ownTitle && !have.contains(theirTitle)
            && !extra.map(key).contains(theirTitle) ? theirTitle : nil
        guard !extra.isEmpty || title != nil else { return file.text }
        let body = file.body.trimmingCharacters(in: .newlines)
        if diary {
            let mark = device.map { "(\($0))" }
                ?? "— " + T("записано на другом устройстве", "written on another device") + " —"
            file.body = (body.isEmpty ? "" : body + "\n\n")
                + mark + "\n"
                + (title.map { $0 + "\n" } ?? "")
                + extra.joined(separator: "\n") + (extra.isEmpty ? "" : "\n")
        } else {
            // Пометка — у дела, не у его продолжения под ним (P652).
            let marked = device.map { d in
                extra.map { $0.hasPrefix("- [") ? $0 + " (\(d))" : $0 }
            } ?? extra
            file.body = (body.isEmpty ? "" : body + "\n") + marked.joined(separator: "\n") + "\n"
        }
        return file.text
    }

    func write(_ text: String, to folder: Folder, for date: Date) {
        guard let url = file(folder, for: date) else { return }
        problem = Vault.write(text, to: url)
    }

    /// Записать через системного посредника: iCloud в эту минуту может
    /// сам менять файл, и запись мимо посредника с ним сталкивается.
    /// Возвращает описание беды или `nil`, если всё записалось.
    @discardableResult
    static func write(_ text: String, to url: URL) -> String? {
        write(data: Data(text.utf8), to: url)
    }

    /// Для проверок: с этой причиной не проходит любая запись (P900).
    static var brokenWrites: String?

    /// То же для любого файла — фотографии, голоса, документа.
    @discardableResult
    static func write(data: Data, to url: URL) -> String? {
        // Для проверок: запись не проходит, как при полном диске (P900).
        if let broken = Vault.brokenWrites { return broken }
        // Архив новее приложения — не писать (P953).
        if Vault.newer { return Vault.newerReason }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
        } catch {
            return error.localizedDescription
        }
        var wrote = false
        var failure: Error?
        var trouble: NSError?
        NSFileCoordinator(filePresenter: nil)
            .coordinate(writingItemAt: url, options: .forReplacing, error: &trouble) { real in
                do { try data.write(to: real, options: .atomic); wrote = true }
                catch { failure = error }
            }
        if wrote { return nil }
        if let failure { return failure.localizedDescription }
        // Посредник отказал, не дав даже попробовать, — пишем напрямую, как
        // писали всегда: запись дня важнее вежливости к iCloud (P187).
        do {
            try data.write(to: url, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Положить вторую версию дня рядом с первой.
    ///
    /// Нужна, когда файл изменили в другом месте — на Mac, на втором
    /// устройстве, — пока он был открыт здесь, и правки есть с обеих
    /// сторон. Затирать нельзя ни ту, ни другую: чужая остаётся в файле
    /// дня, своя ложится рядом, под именем, которое видно в «Файлах» и не
    /// путается с самим днём (решение P183).
    ///
    /// Возвращает имя положенного файла.
    func writeAside(_ text: String, folder: Folder, for date: Date) -> String? {
        guard let url = file(folder, for: date) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH.mm.ss"
        let name = Vault.stamp(date) + Vault.asideMark + f.string(from: Date()) + ".md"
        let aside = url.deletingLastPathComponent().appendingPathComponent(name)
        if let trouble = Vault.write(text, to: aside) {
            problem = trouble
            return nil
        }
        return name
    }

    // MARK: - Вложения

    /// Положить фотографию дня в папку «Фотографии» и вернуть ссылку на неё
    /// из записи дня.
    ///
    /// Фотография — отдельный файл, по годам, с датой дня и временем в
    /// имени: `Photos/2026/2026-09-24_08.15.30.heic`. Без пробелов —
    /// тогда ссылку понимает любой редактор разметки. Файл с таким именем
    /// уже есть — к имени прибавляется номер: чужое не затирается никогда
    /// (решение P200).
    func addPhoto(_ data: Data, for date: Date) -> String? {
        guard let photo = Photo.stored(from: data) else {
            problem = T("Эта фотография не открылась — может быть, она ещё в iCloud. Попробуйте чуть позже.", "This photo didn't open — it may still be in iCloud. Try again a little later.")
            return nil
        }
        return addAttachment(photo.data, to: .photos, name: Vault.moment(date) + "." + photo.ext, for: date)
    }

    /// Имя вложения по дню и нынешнему времени: «2026-09-25_21.40.05».
    static func moment(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH.mm.ss"
        return Vault.stamp(date) + "_" + f.string(from: Date())
    }

    /// Положить вложение дня в его папку по годам и вернуть ссылку на него
    /// из файла дня.
    ///
    /// Голос — в «Аудио», документ — в «Документы» под своим именем. Файл с
    /// таким именем уже есть — к имени прибавляется номер: чужое не
    /// затирается никогда (P200, P209).
    func addAttachment(_ data: Data, to kind: Folder, name: String, for date: Date) -> String? {
        guard let root else { return nil }
        let year = String(Vault.stamp(date).prefix(4))
        let home = Vault.folder(kind, in: root)
        let folder = home.appendingPathComponent(year)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        if let trouble = Vault.write(data: data, to: url) {
            problem = trouble
            return nil
        }
        return "../../" + home.lastPathComponent + "/" + year + "/" + url.lastPathComponent
    }

    /// Где лежит вложение, на которое ссылается запись дня.
    ///
    /// Ссылка считается от файла дня — так же, как её поймёт Obsidian или
    /// любой другой редактор, открывший этот файл.
    func mediaURL(_ link: String, for date: Date) -> URL? {
        guard !link.contains("://"), let day = file(.diary, for: date) else { return nil }
        let clean = link.removingPercentEncoding ?? link
        let url = day.deletingLastPathComponent()
            .appendingPathComponent(clean).standardizedFileURL
        guard !FileManager.default.fileExists(atPath: url.path) else { return url }
        // Файл удалили в корзину, а ссылку вернули «шагом назад» — снимок
        // виден из корзины, пока его не вернули или не стёрли (P371).
        if let root, clean.hasPrefix("../../"),
           let trashed = FileTrash.find(String(clean.dropFirst(6)), root: root) {
            return trashed
        }
        return url
    }

    /// Обратно из имени файла в дату. Имя файла — это и есть дата записи:
    /// по нему архив читается даже без приложения.
    static func date(from stamp: String) -> Date? {
        // Ровно ГГГГ-ММ-ДД и ничего сверх: «2026-09-24 — вторая версия»
        // лежит рядом с днём, но днём не является (P183).
        guard stamp.count == 10 else { return nil }
        guard let d = stampFormat.date(from: stamp) else { return nil }
        return Calendar.current.startOfDay(for: d)
    }

    static func stamp(_ date: Date) -> String {
        stampFormat.string(from: date)
    }

    /// «Переводчик» дат — один на поток (P835; прежде, P827, один на всё
    /// приложение). Создавался он заново на каждое число — на странице
    /// «Года» около четырёхсот раз при каждом её появлении, и год дёргался.
    /// Но один общий на всё приложение пропускает к себе по очереди: опись
    /// архива в стороне звала его тысячи раз, и экран календаря ждал своей
    /// очереди секундами (проверка большого архива: 4,35 с). У каждого потока
    /// свой — и быстро, и без очереди. Пояс — всегда нынешний.
    private static var stampFormat: DateFormatter {
        let key = "graphomanus.stampFormat"
        let local = Thread.current.threadDictionary
        if let made = local[key] as? DateFormatter { return made }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .autoupdatingCurrent
        f.calendar = Calendar(identifier: .gregorian)
        local[key] = f
        return f
    }
}
