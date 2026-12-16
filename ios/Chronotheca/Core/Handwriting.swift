import Foundation

// Нижний слой (P970): без экрана, только Foundation.

/// Рукопись дня, написанная пером на iPad (P1193, P1328, P1363) — «формат».
///
/// С P1346 по P1362 рукопись была черновиком у приложения; с P1363 она
/// снова вложение дня: лист пера пишет в эту пару файлов, когда его убирают.
///
/// Рукопись — вложение дня, как снимок: строка `![](../../Handwriting/2026/
/// 2026-12-14_10.56.00.png)` в ряду вложений записи. Рядом с картинкой —
/// файл штрихов с тем же именем (`….drawing`, PencilKit): по нему iPad даёт
/// дописывать дальше. Картинку видно везде — на iPhone, в «Файлах», в
/// Obsidian и на Android, квадратиком вложения; штрихи читает только iPad.
/// Набранный текст и расшифровка — в самой записи, рукопись от них не
/// меняется (P1193).
enum Handwriting {
    static let pictureExt = "png"
    static let strokesExt = "drawing"

    /// Ссылка из записи дня — рукопись: картинка в папке рукописей.
    static func isLink(_ link: String) -> Bool {
        let clean = link.removingPercentEncoding ?? link
        return clean.contains("/" + Vault.Folder.handwriting.rawValue + "/")
            && (clean as NSString).pathExtension.lowercased() == pictureExt
    }

    /// Рукопись дня среди его вложений — первая.
    static func link(in links: [String]) -> String? { links.first(where: isLink) }

    /// Где лежит файл по ссылке из записи дня (`../../Папка/год/имя`).
    static func url(of link: String, root: URL) -> URL? {
        let clean = link.removingPercentEncoding ?? link
        guard clean.hasPrefix("../../") else { return nil }
        // Только внутри папки записей: ссылка с путём наружу не читается и
        // не пишется (`docs/50`, «подложенный файл»).
        let url = root.appendingPathComponent(String(clean.dropFirst(6))).standardizedFileURL
        guard url.path.hasPrefix(root.standardizedFileURL.path + "/") else { return nil }
        return url
    }

    /// Файл штрихов рядом с картинкой: то же имя, другое расширение.
    static func strokes(of picture: URL) -> URL {
        picture.deletingPathExtension().appendingPathExtension(strokesExt)
    }

    /// Что прочитано с диска: по метке времени видно, не правили ли рукопись
    /// с тех пор в другом месте (P182–P184).
    struct Read: Equatable {
        let link: String
        let stamp: Date?
    }

    enum Outcome: Equatable {
        case saved(Read)
        case failed(String)
    }

    /// Штрихи рукописи по ссылке — и метка прочтения.
    static func load(_ link: String, root: URL) -> (strokes: Data, read: Read)? {
        guard let picture = url(of: link, root: root),
              let data = try? Data(contentsOf: strokes(of: picture)) else { return nil }
        return (data, Read(link: link, stamp: stamp(strokes(of: picture))))
    }

    /// Положить рукопись дня. `over` — прочитанная рукопись этого дня: её
    /// файлы переписываются, только если с прочтения их никто не трогал;
    /// иначе — новая пара рядом, чужое не затирается (P182, P200).
    static func save(picture: Data, strokes: Data, over: Read?, date: Date, root: URL) -> Outcome {
        let year = String(Vault.stamp(date).prefix(4))
        let home = Vault.folder(.handwriting, in: root).appendingPathComponent(year)
        let target: URL
        if let over, let old = url(of: over.link, root: root), over.stamp != nil,
           stamp(Self.strokes(of: old)) == over.stamp {
            target = old
        } else {
            target = free(Vault.moment(date), in: home)
        }
        if let trouble = Vault.write(data: strokes, to: Self.strokes(of: target)) { return .failed(trouble) }
        if let trouble = Vault.write(data: picture, to: target) { return .failed(trouble) }
        let link = "../../" + Vault.Folder.handwriting.rawValue + "/" + year + "/" + target.lastPathComponent
        return .saved(Read(link: link, stamp: stamp(Self.strokes(of: target))))
    }

    /// Имя, под которым нет ни картинки, ни штрихов: занято — « 2», « 3»…
    private static func free(_ base: String, in folder: URL) -> URL {
        let fm = FileManager.default
        var name = base
        var n = 2
        while true {
            let picture = folder.appendingPathComponent(name).appendingPathExtension(pictureExt)
            if !fm.fileExists(atPath: picture.path), !fm.fileExists(atPath: strokes(of: picture).path) {
                return picture
            }
            name = "\(base) \(n)"
            n += 1
        }
    }

    /// Файл штрихов, который ходит вместе с картинкой рукописи — в корзину
    /// и обратно (P1363). У остальных вложений спутника нет.
    static func companion(of file: URL) -> URL? {
        guard file.pathExtension.lowercased() == pictureExt,
              file.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
                == Vault.Folder.handwriting.rawValue
        else { return nil }
        let strokes = Self.strokes(of: file)
        return FileManager.default.fileExists(atPath: strokes.path) ? strokes : nil
    }

    private static func stamp(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
