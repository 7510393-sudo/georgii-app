import SwiftUI
import UIKit

/// Пачка заготовок старой бумаги (P732, по слову автора: «заготовить листы
/// заранее и раскладывать готовые»). Лист рисуется один раз и в стороне от
/// экрана, хранится в памяти и в служебной папке приложения (Caches — не
/// папка с записями, её можно стереть без потерь) и дальше только
/// показывается. Пока листа нет, просящий получает `nil` и показывает просто
/// цвет прошлого; когда лист готов, `stock` растёт, и экраны перерисовываются
/// уже с ним. Так рисование бумаги не держит ни листание, ни клавиатуру.
///
/// Листы рисуются по нескольку сразу и по важности (P1429, автор: «включил
/// старую бумагу, и она загружалась чуть ли не минуту»): прежде — по одному,
/// в самой неспешной очереди, и края страниц ждали за десятками карточек.
final class PaperShop: ObservableObject {
    static let shared = PaperShop()

    /// Кто раньше (P1429): края страниц и листки на экране, потом мелкие
    /// клетки, потом карточки, последними — заготовки впрок.
    enum Turn {
        case front, small, card, ahead

        fileprivate var priority: Operation.QueuePriority {
            switch self {
            case .front: return .veryHigh
            case .small: return .high
            case .card: return .normal
            case .ahead: return .veryLow
            }
        }
    }

    /// Растёт, когда готов очередной край страницы дня (их всего три): на
    /// него подписаны только страницы.
    @Published private(set) var stock = 0

    /// Меняется, когда меняется рисунок бумаги, — старые заготовки не берутся.
    private static let version = "p1430"  // P1430: кромка карточки — по самому рваному краю

    private let desk: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "graphomanus.paper"
        // Не все ядра: экран в это время живёт своей жизнью.
        queue.maxConcurrentOperationCount = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))
        return queue
    }()
    /// Запись на диск — после того, как лист отдан: сжатие картинки долгое,
    /// и ждать его экрану незачем (P1429).
    private let saver = DispatchQueue(label: "graphomanus.paper.save", qos: .utility)

    /// Лист, который сейчас рисуется или ждёт очереди, и все, кто его просил.
    private final class Job {
        let work: BlockOperation
        var waiting: [CheckedContinuation<AnyObject, Never>] = []
        init(_ work: BlockOperation) { self.work = work }
    }

    private let lock = NSLock()
    private var jobs: [String: Job] = [:]
    /// Для «Замеров» (P1429): сколько листов в этой пачке и с какого мига.
    private var batch: (since: Date, count: Int)?

    private let arts: NSCache<NSString, PageTexture.AgedArt> = {
        let cache = NSCache<NSString, PageTexture.AgedArt>()
        cache.countLimit = 400
        return cache
    }()
    /// Края страницы дня — всегда в памяти (P1189, автор: «после мульта в
    /// настройках пропала фактура краёв страниц, вернулась только после
    /// перезагрузки»): их три, они небольшие, а из запаса, который система
    /// чистит при нехватке памяти (мультфильм тяжёлый), они пропадали.
    private var pictures: [String: UIImage] = [:]

    private let folder: URL?

    private init() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            folder = nil
            return
        }
        let dir = caches.appendingPathComponent("OldPaper", isDirectory: true)
        // Проверка скорости (P1429) — с пустой пачкой, как в первый раз.
        if Vault.isUITest, ProcessInfo.processInfo.environment["CHRONOTHECA_NO_PAPER"] != nil {
            try? FileManager.default.removeItem(at: dir)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        folder = dir
        // Заготовки прежнего рисунка больше не нужны — место не занимать.
        saver.async {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for file in files where !file.lastPathComponent.hasPrefix(Self.version + "-") {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: - Листы

    /// Готовый лист из памяти — сразу, без ожидания; нет — `nil`.
    func readyArt(_ key: String) -> PageTexture.AgedArt? {
        arts.object(forKey: key as NSString)
    }

    /// Лист износа (края и маска рваного края) по ключу: из памяти, из
    /// служебной папки или нарисованный — всегда в стороне от экрана.
    /// Отдаётся только тому, кто просил (P732: прежде о каждом готовом листе
    /// узнавали все экраны и перерисовывались — на большом архиве карта
    /// стояла по полминуты).
    func art(_ key: String, turn: Turn,
             build: @escaping () -> PageTexture.AgedArt) async -> PageTexture.AgedArt {
        await made(key, turn: turn, ready: { self.readyArt(key) }) {
            let art: PageTexture.AgedArt
            if let frame = self.load(key + "-f"), let cut = self.load(key + "-c") {
                art = PageTexture.AgedArt(frame: frame, cut: cut)
            } else {
                art = build()
                self.save([(art.frame, key + "-f"), (art.cut, key + "-c")])
            }
            self.arts.setObject(art, forKey: key as NSString)
            return art
        }
    }

    /// Лист впрок — только на диск (P1429): пока старая бумага выключена,
    /// держать её в памяти незачем, а включат — листы уже нарисованы.
    func stockUp(_ key: String, build: @escaping () -> PageTexture.AgedArt) async {
        guard !saved(key + "-f") || !saved(key + "-c") else { return }
        _ = await made(key + "-ahead", turn: .ahead, ready: { nil as PageTexture.AgedArt? }) {
            let art = build()
            self.save([(art.frame, key + "-f"), (art.cut, key + "-c")])
            return art
        }
    }

    /// Готовые клетки календаря (P807): в памяти и в служебной папке (P809)
    /// — рисуются один раз.
    private let cells: NSCache<NSString, PageTexture.CellArt> = {
        let cache = NSCache<NSString, PageTexture.CellArt>()
        cache.countLimit = 200
        return cache
    }()

    func readyCell(_ name: String) -> PageTexture.CellArt? {
        cells.object(forKey: name as NSString)
    }

    /// Клетка по имени — из памяти, из служебной папки или сложенная в
    /// стороне от экрана. `shape` — форма рваного листа (маска листа износа).
    func cell(_ name: String, shape: UIImage,
              build: @escaping () -> PageTexture.CellArt) async -> PageTexture.CellArt {
        await made(name, turn: .small, ready: { self.readyCell(name) }) {
            let made: PageTexture.CellArt
            if let shadow = self.load(name + "-s"), let sheet = self.load(name + "-h") {
                made = PageTexture.CellArt(shadow: shadow, shape: shape, sheet: sheet)
            } else {
                made = build()
                self.save([(made.shadow, name + "-s"), (made.sheet, name + "-h")])
            }
            self.cells.setObject(made, forKey: name as NSString)
            return made
        }
    }

    /// Одна картинка (края страницы дня) по имени.
    func picture(_ name: String, build: @escaping () -> UIImage) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        if let made = pictures[name] { return made }
        guard jobs[name] == nil else { return nil }
        start(name, turn: .front) {
            let image: UIImage
            if let saved = self.load(name) {
                image = saved
            } else {
                image = build()
                self.save([(image, name)])
            }
            self.lock.lock()
            self.pictures[name] = image
            self.lock.unlock()
            DispatchQueue.main.async { self.stock += 1 }
            return image
        }
        return nil
    }

    // MARK: - Очередь

    /// Лист рисуется один раз, сколько бы карточек его ни просило: кто
    /// пришёл, пока он рисуется, ждёт тот же лист. Попросили важнее, чем
    /// было, — лист переходит вперёд.
    private func made<Sheet: AnyObject>(_ key: String, turn: Turn, ready: @escaping () -> Sheet?,
                                        _ draw: @escaping () -> Sheet) async -> Sheet {
        if let sheet = ready() { return sheet }
        let sheet = await withCheckedContinuation { (done: CheckedContinuation<AnyObject, Never>) in
            lock.lock()
            // Пока сюда шли, лист мог стать готовым.
            if let sheet = ready() {
                lock.unlock()
                return done.resume(returning: sheet)
            }
            let job = jobs[key] ?? start(key, turn: turn) { draw() }
            job.waiting.append(done)
            if turn.priority.rawValue > job.work.queuePriority.rawValue {
                job.work.queuePriority = turn.priority
                job.work.qualityOfService = .userInitiated
            }
            lock.unlock()
        }
        return sheet as! Sheet
    }

    /// Поставить лист в очередь. Замок уже закрыт.
    @discardableResult
    private func start(_ key: String, turn: Turn, _ draw: @escaping () -> AnyObject) -> Job {
        let work = BlockOperation()
        work.queuePriority = turn.priority
        work.qualityOfService = turn == .ahead ? .utility : .userInitiated
        let job = Job(work)
        jobs[key] = job
        batch = (batch?.since ?? Date(), (batch?.count ?? 0) + 1)
        work.addExecutionBlock { [self] in
            let sheet = autoreleasepool { draw() }
            lock.lock()
            let waiting = jobs.removeValue(forKey: key)?.waiting ?? []
            let over = jobs.isEmpty ? batch : nil
            if over != nil { batch = nil }
            lock.unlock()
            waiting.forEach { $0.resume(returning: sheet) }
            if let over {
                let line = "бумага, листов \(over.count)"
                DispatchQueue.main.async { LaunchClock.opened(line, since: over.since) }
            }
        }
        desk.addOperation(work)
        return job
    }

    // MARK: - Служебная папка

    private func file(_ name: String) -> URL? {
        folder?.appendingPathComponent("\(Self.version)-\(name).png")
    }

    private func saved(_ name: String) -> Bool {
        file(name).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Картинка с диска — сразу разобранная (P1429): иначе её разбирает
    /// экран, в миг первого показа.
    private func load(_ name: String) -> UIImage? {
        guard let url = file(name), let data = try? Data(contentsOf: url),
              let image = UIImage(data: data, scale: 3) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    private func save(_ images: [(UIImage, String)]) {
        saver.async {
            for (image, name) in images {
                guard let url = self.file(name), let data = image.pngData() else { continue }
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
