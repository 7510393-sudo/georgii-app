import SwiftUI
import UIKit

/// Бумага: рельеф и крапинки страницы, затёртые края и бока, износ
/// карточек картотеки. Вынесено из `DayPager.swift` без правок (P919).

/// Бумага прошедшего дня для мелких мест — клетки календаря, строки списка,
/// панельки месяцев (P684): тот же рельеф и те же крапинки, что у страницы
/// (`PageTexture.paper`), и затёртые края. Листов два на весь календарь
/// (P809, вместо своего износа у каждой клетки, P723): нарисованы один раз,
/// лежат готовыми, клетки чередуют их по номеру. `base` — цвет бумаги под рельефом: он вырезается
/// вместе с ним, и выщербины по краю видны насквозь. Касаний не ловит.
struct OldPaper: View {
    @Environment(\.colorScheme) private var scheme
    /// Ширина затёртой полосы по краю (P722): у клеток — узкая.
    var band: CGFloat = 7
    /// Чей износ — номер дня (`PageTexture.seed`): у соседних клеток разный.
    var seed: Int = 0
    var base: Color? = nil
    /// Старая бумага выключена в настройках (P730): только цвет прошлого.
    @AppStorage(Prefs.plainPast) private var plainPast = false
    /// Готовая клетка приходит следом (P732, P807).
    @State private var cell: PageTexture.CellArt?

    var body: some View {
        if plainPast {
            if let base { base }
        } else {
            GeometryReader { geo in
                // Два листа на весь календарь (P809, по слову автора):
                // нарисованы один раз, лежат готовыми, клетки их чередуют.
                let order = PageTexture.agedOrder(size: geo.size, band: band, seed: seed, kinds: 2)
                let dark = scheme == .dark
                let name = PageTexture.cellName(order, dark: dark)
                Group {
                    if let ready = PaperShop.shared.readyCell(name) ?? cell {
                        worn(ready, geo.size)
                    } else if let base {
                        base
                    }
                }
                .task(id: name) {
                    // Размер меняется на ходу — рисуется тот, на котором встали.
                    if cell != nil { try? await Task.sleep(for: .milliseconds(150)) }
                    guard !Task.isCancelled else { return }
                    cell = await PageTexture.agedCell(order, dark: dark)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Клетка — три готовые картинки (P807): тень рваного края, лист цвета
    /// дня по форме рваного края и бумага с износом поверх. Прежде слои
    /// складывались на ходу с маской и тенью — у каждой из сотни клеток
    /// свой отдельный проход рисования: календарь открывался секундами.
    private func worn(_ ready: PageTexture.CellArt, _ size: CGSize) -> some View {
        ZStack {
            // Под рваным листком — целый лист того же цвета (P728, по
            // образцу автора: под повреждением не пустота, а следующий лист).
            if let base {
                base.overlay(Color.black.opacity(scheme == .dark ? 0.12 : 0.06))
            }
            // Рваный край отбрасывает тонкую тень на лист под ним.
            Image(uiImage: ready.shadow).resizable()
            if let base {
                Image(uiImage: ready.shape).renderingMode(.template).resizable().foregroundStyle(base)
            }
            Image(uiImage: ready.sheet).resizable()
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension PageTexture {

    /// Готовая клетка старой бумаги (P807): что прежде складывалось на ходу
    /// — рельеф, износ, маска рваного края и тень — сложено заранее, в
    /// стороне от экрана.
    final class CellArt: NSObject {
        let shadow: UIImage
        /// Форма рваного листа — красится цветом дня.
        let shape: UIImage
        /// Рельеф и износ, уже обрезанные по рваному краю.
        let sheet: UIImage
        init(shadow: UIImage, shape: UIImage, sheet: UIImage) {
            self.shadow = shadow; self.shape = shape; self.sheet = sheet
        }
    }

    static func cellName(_ order: AgedOrder, dark: Bool) -> String {
        "\(order.key)\(dark ? "d" : "")-cell"
    }

    /// Клетка — когда будет готова (в стороне от экрана). Рисуется один раз
    /// и лежит в служебной папке (P809): следующие запуски берут готовую.
    static func agedCell(_ order: AgedOrder, dark: Bool) async -> CellArt {
        let art = await aged(order)
        return await PaperShop.shared.cell(cellName(order, dark: dark), shape: art.cut) {
            makeCell(art, size: CGSize(width: order.w, height: order.h), seed: order.variant + 1, dark: dark)
        }
    }

    /// Те же слои, что прежде складывались на экране: под рельефом цвет дня,
    /// рельеф сдвинут по номеру дня, износ поверх, всё обрезано рваным
    /// краем; тень — по рваному краю, без самого листа.
    fileprivate static func makeCell(_ art: AgedArt, size: CGSize, seed: Int, dark: Bool) -> CellArt {
        let format = UIGraphicsImageRendererFormat()
        format.scale = CGFloat(px)
        format.opaque = false
        let rect = CGRect(origin: .zero, size: size)
        let tile = paper.size
        let dx = CGFloat(abs(seed &* 97) % max(1, Int(tile.width)))
        let dy = CGFloat(abs(seed &* 61) % max(1, Int(tile.height)))
        let shape = art.cut.withTintColor(.black, renderingMode: .alwaysOriginal)
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            var y = -dy
            while y < size.height {
                var x = -dx
                while x < size.width {
                    paper.draw(in: CGRect(x: x, y: y, width: tile.width, height: tile.height),
                               blendMode: .normal, alpha: dark ? 0.15 : 0.25)
                    x += tile.width
                }
                y += tile.height
            }
            art.frame.draw(in: rect, blendMode: .normal, alpha: dark ? 0.35 : 1)
            art.cut.draw(in: rect, blendMode: .destinationIn, alpha: 1)
        }
        let shadow = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let scale = CGFloat(px)
            // Сдвиг и размытие тени — в пикселях, и вверх там плюс.
            ctx.cgContext.setShadow(offset: CGSize(width: 0.4 * scale, height: -0.6 * scale),
                                    blur: 1.6 * scale,
                                    color: UIColor.black.withAlphaComponent(0.28).cgColor)
            shape.draw(in: rect)
            ctx.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
            shape.draw(in: rect, blendMode: .destinationOut, alpha: 1)
        }
        return CellArt(shadow: shadow, shape: art.cut, sheet: sheet)
    }
}

/// Бумага будущего в календаре (P1406, автор: «фактуру оставить, а износ
/// краёв — только на старых квадратиках, на новых края ровные»): при
/// «Старой бумаге» — та же бумага и цвет, что у прошлого, без рваного края;
/// в ровных гаммах («Абрикос», «без цвета») — светлый пустой листок в
/// тонкой рамке: прошлое залито, будущее ещё чистое.
struct FreshPaper: View {
    @Environment(\.colorScheme) private var scheme
    var base: Color
    var corner: CGFloat = 8
    @AppStorage(Prefs.plainPast) private var plainPast = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        if plainPast {
            shape.fill(Scheme.current.planBg)
                .overlay(shape.strokeBorder(Scheme.current.rim, lineWidth: 1))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            base
                .overlay {
                    Image(uiImage: PageTexture.paper)
                        .resizable(resizingMode: .tile)
                        .opacity(scheme == .dark ? 0.15 : 0.25)
                }
                .clipShape(shape)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Фактура страницы: у плана — бледная клетка, как в тетради; у дневника —
/// волокно бумаги (P245). Рисуется один раз и кладётся плиткой.
struct PageTexture: View {
    let tab: DayTab
    /// Кусок сдвинут при рисовании (открытая вкладка опущена на точку) —
    /// узор сдвигается обратно, чтобы клетка не разошлась.
    var shift: CGFloat = 0
    /// От чего отсчитывается узор. На листе дня — от самого листа, который
    /// едет при прокрутке: клетка идёт вместе с текстом (P412).
    var space: String = PageTexture.space
    /// Прошедший день: поверх обычной фактуры — старая бумага (P676).
    var aged = false
    // Затёртый низ и следы рук — не у страницы, а у самого листа
    // (`PageSides`, P857): низ страницы стоял выше низа листа.
    @Environment(\.colorScheme) private var scheme
    /// Старая бумага выключена в настройках (P730).
    @AppStorage(Prefs.plainPast) private var plainPast = false
    private var dark: Bool { scheme == .dark }

    /// Общая точка отсчёта фактуры — вся страница дня.
    static let space = "страница"

    var body: some View {
        ZStack {
            if tab == .plan {
                tiled(PageTexture.grid, x0: PageTexture.gridX)
            } else {
                tiled(PageTexture.grain)
            }
            if aged && !plainPast {
                ZStack {
                    // Бумага почти гладкая, как у образца (P727): рельеф слабее.
                    tiled(PageTexture.paper).opacity(0.4)
                }
                .opacity(dark ? 0.45 : 1)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `x0` — где проходит вертикаль узора, считая от края листа.
    private func tiled(_ picture: UIImage, x0: CGFloat = 0) -> some View {
        let tile = picture.size
        return GeometryReader { geo in
            // Узор сдвигается так, будто он нарисован на всей странице
            // разом, а этот кусок — окно в него.
            let at = geo.frame(in: .named(space)).origin
            let dx = (at.x - x0).truncatingRemainder(dividingBy: tile.width)
            let dy = (at.y + shift).truncatingRemainder(dividingBy: tile.height)
            Image(uiImage: picture)
                .resizable(resizingMode: .tile)
                .frame(width: geo.size.width + tile.width * 2,
                       height: geo.size.height + tile.height * 2)
                .offset(x: -dx - tile.width, y: -dy - tile.height)
        }
    }

    /// Сторона клетки — по ней же строки плана (P413). 22 точки — ровно
    /// строчка названия дела: каждая строчка сидит на линии клетки, как в
    /// тетради (P795; прежде 18, и строчки в 22 расходились с клеткой).
    static let cell: CGFloat = 22
    /// Вертикали клетки идут по краям плашек дел (P1159): от края листа —
    /// на отступ плашки, а не от самого края.
    static var gridX: CGFloat { PlanRowLine.side }

    /// Клетка — как в школьной тетради, но еле видная.
    static let grid: UIImage = {
        let side: CGFloat = cell
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
            // Заметнее прежнего (P680: было 0,09 и 0,6): клетка видна между
            // плашками и по полям — под плашками её нет (P415).
            UIColor(Look.accent).withAlphaComponent(0.17).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: 0.7))
            ctx.fill(CGRect(x: 0, y: 0, width: 0.7, height: side))
        }
    }()

    /// Волокно бумаги: мелкие крапинки и короткие волоски, светлые и
    /// тёмные вперемешку. Узор один и тот же при каждом запуске — иначе
    /// соседние страницы различались бы на снимках (P114).
    static let grain: UIImage = {
        let side: CGFloat = 160
        var seed: UInt64 = 0x5EED_2026
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 33) / CGFloat(UInt64(1) << 31)
        }
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
            for _ in 0..<700 {
                let x = next() * side, y = next() * side
                let r = 0.3 + next() * 0.7
                let dark = next() < 0.6
                (dark ? UIColor(Look.ink).withAlphaComponent(0.035 + next() * 0.03)
                      : UIColor.white.withAlphaComponent(0.25 + next() * 0.2)).setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
            }
            for _ in 0..<40 {
                let x = next() * side, y = next() * side
                let angle = next() * .pi
                let length = 3 + next() * 6
                let fibre = UIBezierPath()
                fibre.move(to: CGPoint(x: x, y: y))
                fibre.addQuadCurve(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length),
                                   controlPoint: CGPoint(x: x + cos(angle + 0.6) * length / 2,
                                                         y: y + sin(angle + 0.6) * length / 2))
                fibre.lineWidth = 0.4
                UIColor(Look.ink).withAlphaComponent(0.05).setStroke()
                fibre.stroke()
            }
        }
    }()

    /// След руки (P680): мягкое бурое пятно. Рисует его низ листа
    /// (`PageSides`, P857).
    static func thumbSmudge(radius: CGFloat, opacity: Double) -> some View {
        let strength: Double = opacity * Double(PageTexture.wearStrength)
        return RadialGradient(colors: [PageTexture.smudge.opacity(strength), .clear],
                       center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }

    /// Густота износа (облака, края, крапинки): 1 — средняя (второй вариант
    /// эскиза `docs/paper/износ-по-образцу.png`); 1,7 — сильнее.
    static let wearStrength = CGFloat(1.05)

    private typealias Tone = (r: Float, g: Float, b: Float)
    // Износ — только тёплый (P1429): «без цвета» всегда без старой бумаги
    // (P997), серые заготовки P825 никто не показывал.
    private static let amber: Tone = (r: 0.753, g: 0.518, b: 0.251)
    /// Подпалина у самого края (P722) — темнее и рыжее охры.
    private static let burnt: Tone = (r: 0.431, g: 0.227, b: 0.086)
    /// Те же охра и подпалина — у летящей схемы карточки (`FoldSchema`).
    static var wearAmber: Color { Color(red: Double(amber.r), green: Double(amber.g), blue: Double(amber.b)) }
    static var wearBurnt: Color { Color(red: Double(burnt.r), green: Double(burnt.g), blue: Double(burnt.b)) }
    private static let smudge = Color(red: 0.42, green: 0.30, blue: 0.16)

    /// Круговое размытие: края плитки сходятся. Бегущей суммой — работа не
    /// растёт с радиусом (P679: прежнее перебирание окна заново для каждой
    /// точки считалось секундами на главном потоке при первом показе
    /// прошедшего дня).
    private static func wrapBlur(_ a: [Float], side n: Int, radius r: Int, passes: Int) -> [Float] {
        var src = a, dst = a
        let w = Float(2 * r + 1)
        for _ in 0..<passes {
            for y in 0..<n {
                let row = y * n
                var sum: Float = 0
                for k in -r...r { sum += src[row + (k + n) % n] }
                for x in 0..<n {
                    dst[row + x] = sum / w
                    sum += src[row + (x + r + 1) % n] - src[row + (x - r + n) % n]
                }
            }
            for x in 0..<n {
                var sum: Float = 0
                for k in -r...r { sum += dst[((k + n) % n) * n + x] }
                for y in 0..<n {
                    src[y * n + x] = sum / w
                    sum += dst[((y + r + 1) % n) * n + x] - dst[((y - r + n) % n) * n + x]
                }
            }
        }
        return src
    }

    /// Всю бумагу — заранее, в стороне, пока приложение запускается (P679):
    /// первый показ прошедшего дня не должен ждать, пока она нарисуется.
    static func prepareSoon() {
        DispatchQueue.global(qos: .utility).async {
            _ = paper
        }
        // Края страницы — в пачку заготовок: нарисуются в стороне или
        // достанутся из служебной памяти (P732).
        DispatchQueue.main.async {
            let width = AppWindow.page.width
            let orders = [sheetTop(width: width, seed: seed(DayStore.today())),
                          sheetBottom(width: width, seed: seed(DayStore.today())),
                          sheetSide(right: false), sheetSide(right: true)]
            for order in orders { Task { _ = await aged(order, turn: .front) } }
        }
    }

    private static func normalised(_ a: [Float]) -> [Float] {
        let mean = a.reduce(0, +) / Float(a.count)
        let sd = (a.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(a.count)).squareRoot()
        return a.map { ($0 - mean) / max(sd, 0.0001) }
    }

    static func picture(_ bytes: [UInt8], width: Int, height: Int, scale: CGFloat) -> UIImage {
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true,
                            intent: .defaultIntent)!
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }

    /// Облака тона (P676): крупные мягкие пятна, где светлее и теплее, где
    /// темнее. Плитка 576 точек, замкнута сама на себя.
    /// Бумага одним слоем (P679): рельеф и редкие бледные крапинки с
    /// волосками. Плитка 384 точки — рельеф (128) повторён три на три,
    /// поверх разбросаны крапинки, которых на ней около полусотни, так что
    /// повтор не бросается в глаза. Слоёв на странице стало меньше —
    /// страница, которую листают, легче.
    static let paper: UIImage = {
        var seed: UInt64 = 0x5BECC5
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 33) / CGFloat(UInt64(1) << 31)
        }
        let side: CGFloat = 384
        let k = wearStrength
        let format = UIGraphicsImageRendererFormat(); format.scale = 2
        let tile = relief
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { ctx in
            let cg = ctx.cgContext
            for row in 0..<3 {
                for column in 0..<3 {
                    tile.draw(at: CGPoint(x: CGFloat(column) * 128, y: CGFloat(row) * 128))
                }
            }
            for _ in 0..<Int(48 * k) {
                let d = 0.9 + next() * 1.5
                UIColor(red: 0.42, green: 0.32, blue: 0.18, alpha: 0.10 + next() * 0.12).setFill()
                cg.fillEllipse(in: CGRect(x: next() * side, y: next() * side, width: d, height: d))
            }
            for _ in 0..<Int(12 * k) {
                let x = next() * side, y = next() * side
                let angle = next() * .pi, length = 4 + next() * 7
                let hair = UIBezierPath()
                hair.move(to: CGPoint(x: x, y: y))
                hair.addLine(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length))
                hair.lineWidth = 0.5
                UIColor(red: 0.45, green: 0.36, blue: 0.22, alpha: 0.22).setStroke()
                hair.stroke()
            }
        }
    }()

    /// Цвет старой бумаги в точке (P727, по образцу автора): к краю — из
    /// бежевого в тёплую охру, у самого края — тёмная опалённая кромка; тон
    /// чуть неровный (`mottle`), без бугорков и бликов.
    /// `line` — сила тонкой кромки у самого края (P1430): она заменяет
    /// ровный контур.
    static func paintAged(_ bytes: inout [UInt8], _ i: Int, worn: Float, distance: Float, mottle: Float,
                          line: Float) {
        let rim = max(0.55 * exp(-distance / 1.4), line * exp(-distance * distance / 0.5))
        let alpha = min(1 - (1 - max(0, worn * (1 + 0.3 * mottle))) * (1 - rim), 0.9)
        guard alpha > 0.003 else { return }
        let t = min(1, rim / 0.4 + max(0, worn - 0.3) * 0.8)
        let c = (amber.r + (burnt.r - amber.r) * t,
                 amber.g + (burnt.g - amber.g) * t,
                 amber.b + (burnt.b - amber.b) * t)
        write(&bytes, i, c, alpha)
    }

    private static func write(_ bytes: inout [UInt8], _ i: Int, _ c: (Float, Float, Float), _ alpha: Float) {
        bytes[i] = UInt8(min(c.0 * alpha, 1) * 255)
        bytes[i + 1] = UInt8(min(c.1 * alpha, 1) * 255)
        bytes[i + 2] = UInt8(min(c.2 * alpha, 1) * 255)
        bytes[i + 3] = UInt8(min(alpha, 1) * 255)
    }

    /// Номер дня для износа мелкой бумаги: у каждого дня свой.
    static func seed(_ date: Date) -> Int {
        Int((date.timeIntervalSinceReferenceDate / 86400).rounded(.down))
    }

    /// Износ мелкой бумаги: края и маска рваного края.
    final class AgedArt: NSObject {
        let frame: UIImage
        let cut: UIImage
        init(frame: UIImage, cut: UIImage) { self.frame = frame; self.cut = cut }
    }

    /// Готовый лист из пачки заготовок (P732, по слову автора «заготовить
    /// листы заранее и раскладывать готовые»): листов немного — 16 клеток и
    /// строк, 6 карточек на размер, — день берёт свой по номеру; рисуются
    /// в стороне, хранятся в служебной памяти (`PaperShop`). Пока лист не
    /// готов — `nil`: показывается просто цвет прошлого, бумага проступает
    /// следом. Размер — точный (P1434; прежде округлялся, и лист тянулся).
    struct AgedOrder: Hashable {
        let key: String, w: CGFloat, h: CGFloat, band: CGFloat, variant: Int, openBottom: Bool, light: Bool
        /// Карточка с корешком (P859): высота корешка и его доля ширины; 0 — без корешка.
        var tab: CGFloat = 0
        var share: CGFloat = 1.0 / 3
        /// Целый листок или часть листа «Дня» (P1434).
        var part: EdgePart = .whole
        var tabWidth: CGFloat { FolderShape.tabWidth(w, share: share) }
    }

    /// Разных листов карточки (P1429; прежде 24): у соседних дней края
    /// разные, а готовить — вчетверо меньше, и памяти столько же меньше.
    static let cardKinds = 6

    static func agedOrder(size: CGSize, band: CGFloat, seed number: Int, openBottom: Bool = false,
                          light: Bool = false, kinds: Int? = nil,
                          tab: CGFloat = 0, share: CGFloat = 1.0 / 3, part: EdgePart = .whole) -> AgedOrder {
        // Точный размер, до пикселя (P1434): лист не тянется.
        func exact(_ v: CGFloat) -> CGFloat { max(4, (v * CGFloat(px)).rounded() / CGFloat(px)) }
        let w = exact(size.width), h = exact(size.height)
        let small = min(size.width, size.height) < 60
        let variant = abs(number) % (kinds ?? (small ? 16 : cardKinds))
        func pixels(_ v: CGFloat) -> Int { Int((v * CGFloat(px)).rounded()) }
        var key = "\(part.rawValue)\(pixels(w))x\(pixels(h))b\(Int(band * 10))v\(variant)\(openBottom ? "o" : "")\(light ? "l" : "")"
        // Ширина корешка — тоже в имени (P1434): на iPad корешок стал уже
        // (P1296), а картинка в запасе осталась с прежним, и посреди плеча
        // износа не было вовсе.
        if tab > 0 { key += "t\(pixels(tab))w\(pixels(FolderShape.tabWidth(w, share: share)))" }
        return AgedOrder(key: key, w: w, h: h, band: band, variant: variant, openBottom: openBottom, light: light,
                         tab: tab, share: share, part: part)
    }

    /// Готовый лист, если он уже в памяти, — сразу.
    static func agedReady(_ order: AgedOrder) -> AgedArt? {
        PaperShop.shared.readyArt(order.key)
    }

    /// Лист — когда будет готов (в стороне от экрана).
    static func aged(_ order: AgedOrder, turn: PaperShop.Turn? = nil) async -> AgedArt {
        await PaperShop.shared.art(order.key, turn: turn ?? (min(order.w, order.h) < 60 ? .small : .card)) {
            draw(order)
        }
    }

    /// Лист впрок, пока старая бумага выключена (P1429).
    static func stockUp(_ order: AgedOrder) async {
        await PaperShop.shared.stockUp(order.key) { draw(order) }
    }

    /// Рельеф шершавой бумаги (P676, отменяет пятна и волоски): впадинки и
    /// бугорки, освещённые слева сверху, как все тени (P670). Складывается
    /// из двух слоёв случайных высот — мелкого и крупного; каждая точка
    /// светлеет или темнеет по тому, куда наклонена. Плитка 128 точек
    /// замкнута сама на себя — шва нет. Рисуется один раз.
    static let relief: UIImage = {
        let n = 256                                  // пикселей, плитка 128 точек при масштабе 2
        var seed: UInt64 = 0x0E11EF
        func next() -> Float {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float(seed >> 40) / Float(1 << 24) - 0.5
        }
        let noise1 = (0..<n * n).map { _ in next() }
        let noise2 = (0..<n * n).map { _ in next() }
        let fine = normalised(wrapBlur(noise1, side: n, radius: 1, passes: 2))
        let coarse = normalised(wrapBlur(noise2, side: n, radius: 2, passes: 4))
        let height = zip(fine, coarse).map { $0 + $1 * 1.6 }
        // Наклон: свет слева сверху — склон, смотрящий на свет, светлый.
        var lit = [Float](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let h = height[y * n + x]
                let dx = height[y * n + (x + 1) % n] - h
                let dy = height[((y + 1) % n) * n + x] - h
                lit[y * n + x] = -(dx + dy)
            }
        }
        lit = normalised(lit)
        // Светлое — белым, тёмное — чёрным, густота по наклону.
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<n * n {
            let v = lit[i] * Float(PageTexture.reliefStrength)
            let white = v > 0
            let alpha = min(abs(v) * (white ? 0.11 : 0.021), 0.5)
            let c: Float = white ? 1 : 0
            bytes[i * 4] = UInt8(c * alpha * 255)
            bytes[i * 4 + 1] = UInt8(c * alpha * 255)
            bytes[i * 4 + 2] = UInt8(c * alpha * 255)
            bytes[i * 4 + 3] = UInt8(alpha * 255)
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false,
                            intent: .defaultIntent)!
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }()

    /// Густота рельефа: 1 — средняя (в эскизе `docs/paper/рельеф.png` — второй
    /// вариант); 0,55 — тихая, 1,55 — резкая.
    static let reliefStrength = CGFloat(1.3)
}
