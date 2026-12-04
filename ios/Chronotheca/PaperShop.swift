import SwiftUI
import UIKit

/// Пачка заготовок старой бумаги (P732, по слову автора: «заготовить листы
/// заранее и раскладывать готовые»). Лист рисуется один раз и в стороне от
/// экрана, хранится в памяти и в служебной папке приложения (Caches — не
/// папка с записями, её можно стереть без потерь) и дальше только
/// показывается. Пока листа нет, просящий получает `nil` и показывает просто
/// цвет прошлого; когда лист готов, `stock` растёт, и экраны перерисовываются
/// уже с ним. Так рисование бумаги не держит ни листание, ни клавиатуру.
final class PaperShop: ObservableObject {
    static let shared = PaperShop()

    /// Растёт, когда готов очередной край страницы дня (их всего три): на
    /// него подписаны только страницы.
    @Published private(set) var stock = 0

    /// Меняется, когда меняется рисунок бумаги, — старые заготовки не берутся.
    private static let version = "p848"  // P848: серый износ мягче, верх карточек мельче — старые листы не годятся

    private let queue = DispatchQueue(label: "graphomanus.paper", qos: .utility)
    /// Мелкая бумага — клетки календаря, строки (P808): своя очередь, не за
    /// большими карточками ленты. На большом архиве клетки ждали за
    /// десятками карточек, бумага приходила по капле секундами, и
    /// календарь всё это время не успокаивался.
    private let quick = DispatchQueue(label: "graphomanus.paper.quick", qos: .userInitiated)
    private let lock = NSLock()
    private var waiting: Set<String> = []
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
    private var announce = false

    private lazy var folder: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("OldPaper", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Готовый лист из памяти — сразу, без ожидания; нет — `nil`.
    func readyArt(_ plainKey: String) -> PageTexture.AgedArt? {
        arts.object(forKey: Self.toned(plainKey) as NSString)
    }

    /// Лист износа (края и маска рваного края) по ключу: из памяти, из
    /// служебной папки или нарисованный — всегда в стороне от экрана.
    /// Отдаётся только тому, кто просил (P732: прежде о каждом готовом листе
    /// узнавали все экраны и перерисовывались — на большом архиве карта
    /// стояла по полминуты).
    func art(_ key: String, small: Bool = false,
             build: @escaping () -> PageTexture.AgedArt) async -> PageTexture.AgedArt {
        let key = Self.toned(key)
        if let made = arts.object(forKey: key as NSString) { return made }
        return await withCheckedContinuation { done in
            (small ? quick : queue).async { [weak self] in
                guard let self else { return done.resume(returning: build()) }
                if let made = self.arts.object(forKey: key as NSString) { return done.resume(returning: made) }
                let art: PageTexture.AgedArt
                if let frame = self.load(key + "-f"), let cut = self.load(key + "-c") {
                    art = PageTexture.AgedArt(frame: frame, cut: cut)
                } else {
                    art = build()
                    self.save(art.frame, key + "-f")
                    self.save(art.cut, key + "-c")
                }
                self.arts.setObject(art, forKey: key as NSString)
                done.resume(returning: art)
            }
        }
    }

    /// Готовые клетки календаря (P807): в памяти и в служебной папке (P809)
    /// — рисуются один раз.
    private let cells: NSCache<NSString, PageTexture.CellArt> = {
        let cache = NSCache<NSString, PageTexture.CellArt>()
        cache.countLimit = 200
        return cache
    }()

    func readyCell(_ plainName: String) -> PageTexture.CellArt? {
        cells.object(forKey: Self.toned(plainName) as NSString)
    }

    /// Клетка по имени — из памяти, из служебной папки или сложенная в
    /// стороне от экрана. `shape` — форма рваного листа (маска листа износа).
    func cell(_ name: String, shape: UIImage,
              build: @escaping () -> PageTexture.CellArt) async -> PageTexture.CellArt {
        let name = Self.toned(name)
        if let made = cells.object(forKey: name as NSString) { return made }
        return await withCheckedContinuation { done in
            quick.async { [weak self] in
                guard let self else { return done.resume(returning: build()) }
                if let made = self.cells.object(forKey: name as NSString) { return done.resume(returning: made) }
                let made: PageTexture.CellArt
                if let shadow = self.load(name + "-s"), let sheet = self.load(name + "-h") {
                    made = PageTexture.CellArt(shadow: shadow, shape: shape, sheet: sheet)
                } else {
                    made = build()
                    self.save(made.shadow, name + "-s")
                    self.save(made.sheet, name + "-h")
                }
                self.cells.setObject(made, forKey: name as NSString)
                done.resume(returning: made)
            }
        }
    }

    /// Одна картинка (края страницы дня) по имени.
    func picture(_ name: String, build: @escaping () -> UIImage) -> UIImage? {
        let name = Self.toned(name)
        lock.lock()
        let made = pictures[name]
        lock.unlock()
        if let made { return made }
        order(name) { [weak self] in
            guard let self else { return }
            let image: UIImage
            if let saved = self.load(name) {
                image = saved
            } else {
                image = build()
                self.save(image, name)
            }
            self.lock.lock()
            self.pictures[name] = image
            self.lock.unlock()
        }
        return nil
    }

    /// Ставит работу в очередь один раз на ключ; по готовности — сообщает
    /// экранам. Сообщения о многих готовых листах сливаются в одно.
    private func order(_ key: String, _ work: @escaping () -> Void) {
        lock.lock()
        let fresh = waiting.insert(key).inserted
        lock.unlock()
        guard fresh else { return }
        queue.async { [weak self] in
            work()
            guard let self else { return }
            self.lock.lock()
            self.waiting.remove(key)
            let first = !self.announce
            self.announce = true
            self.lock.unlock()
            guard first else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.lock.lock(); self.announce = false; self.lock.unlock()
                self.stock += 1
            }
        }
    }

    /// Серая бумага гаммы «Без цвета» (P825) — свои заготовки, в памяти и
    /// в папке рядом с тёплыми, не вместо них.
    private static func toned(_ key: String) -> String {
        PageTexture.grey ? "g-" + key : key
    }

    private func file(_ name: String) -> URL? {
        folder?.appendingPathComponent("\(Self.version)-\(name).png")
    }

    private func load(_ name: String) -> UIImage? {
        guard let url = file(name), let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data, scale: 3)
    }

    private func save(_ image: UIImage, _ name: String) {
        guard let url = file(name), let data = image.pngData() else { return }
        try? data.write(to: url, options: .atomic)
    }
}
