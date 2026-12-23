import SwiftUI
import UIKit

/// Край старой бумаги — один на всё (P1434; автор, снимок iPad: «растянуты
/// по краям фактура, а в центре просто ничего нет… сделай полностью заново
/// все кромки гомогенно, без заплаток, без растяжений, без переносов»).
///
/// Прежде край собирался из кусков: верх и бока карточки рвались каждый
/// своей линией, верх листа «Дня» был полосой низа, вырез корешка — размытой
/// обводкой, и куски сходились швами. Теперь правило одно: сколько точек до
/// ближайшего края фигуры, минус насколько бумага здесь вырвана. Вырвано —
/// по неровности, разлитой по всей плоскости ровно (`Grain`), поэтому
/// корешок, вырез, плечо, бока и углы рвутся и темнеют одинаково, и ни
/// шва, ни повтора нет. Рисуется под точный размер и точную плотность
/// экрана — iPhone, iPad, Mac, — ничего не тянется.
extension PageTexture {

    /// Пикселей на точку: столько, сколько у экрана (P1434; прежде всегда
    /// три — на iPad и Mac, где их два, край сжимался и мылился).
    static let px = max(2, min(3, Int(UIScreen.main.scale.rounded())))

    /// Глубина куска бока листа «Дня» и сколько верх и низ листа заходят на
    /// бока: бока едут с записью, верх стоит, и один тает в другом.
    static let sideDepth: CGFloat = 28
    static let sideLength: CGFloat = 1200
    static let joint: CGFloat = 36

    /// Что рисуется: целый листок или часть листа «Дня» — он слишком велик
    /// для одной картинки, а бока у него едут вместе с записью.
    enum EdgePart: String {
        case whole, top, bottom, left, right
        /// У листа вырванное не вырезается, а закрашивается столом: вырезать
        /// страницу со всем, что на ней, — слишком тяжело для листания.
        var gap: Bool { self != .whole }
    }

    /// Неровность на плоскости: случайные высоты в узлах сетки с шагом
    /// `cell` точек, между ними плавно; от 0 до 1. `rows` — через сколько
    /// строк сетка повторяется (кусок бока замкнут сам на себя), 0 — нигде.
    private struct Grain {
        let cell: Float
        let cellY: Float
        let rows: Int32
        let salt: UInt32

        init(_ cell: Float, salt: UInt32, loop: Float) {
            self.cell = cell
            let n = loop > 0 ? max(1, (loop / cell).rounded()) : 0
            rows = Int32(n)
            cellY = n > 0 ? loop / n : cell
            self.salt = salt
        }

        @inline(__always) private func node(_ x: Int32, _ y: Int32) -> Float {
            let row = rows > 0 ? ((y % rows) + rows) % rows : y
            var v = UInt32(bitPattern: x) &* 374_761_393 &+ UInt32(bitPattern: row) &* 668_265_263
                &+ salt &* 2_246_822_519
            v = (v ^ (v >> 13)) &* 1_274_126_177
            v ^= v >> 16
            return Float(v & 0xFF_FFFF) / Float(0xFF_FFFF)
        }

        @inline(__always) func at(_ x: Float, _ y: Float) -> Float {
            let fx = x / cell, fy = y / cellY
            let ix = fx.rounded(.down), iy = fy.rounded(.down)
            var u = fx - ix, v = fy - iy
            u = u * u * (3 - 2 * u)
            v = v * v * (3 - 2 * v)
            let i = Int32(ix), j = Int32(iy)
            let a = node(i, j), b = node(i &+ 1, j)
            let c = node(i, j &+ 1), d = node(i &+ 1, j &+ 1)
            let top = a + (b - a) * u, low = c + (d - c) * u
            return top + (low - top) * v
        }
    }

    /// Контур и расстояние до него, в точках; снаружи — меньше нуля. Те же
    /// обводы, что у `FolderShape(soft: true)`.
    private struct Outline {
        let w: Float
        let h: Float
        var part: EdgePart = .whole
        /// Корешок: высота (0 — нет) и ширина.
        var tab: Float = 0
        var tabW: Float = 0
        /// Скругления: слева сверху, у выреза, у плеча и внизу.
        var left: Float = 0
        var corner: Float = 0
        var body: Float = 0
        /// Низ уходит под соседнюю карточку или продолжается боками.
        var openBottom = false

        /// Расстояние до двух сторон угла со скруглением `r`.
        @inline(__always) private func bend(_ a: Float, _ b: Float, _ r: Float) -> Float {
            guard a < r, b < r else { return min(a, b) }
            return r - ((r - a) * (r - a) + (r - b) * (r - b)).squareRoot()
        }

        @inline(__always) func distance(_ x: Float, _ y: Float) -> Float {
            let right = w - x
            switch part {
            case .left: return x
            case .right: return right
            case .bottom: return min(bend(x, h - y, body), bend(right, h - y, body))
            case .whole, .top: break
            }
            var d = min(x, right)
            if !openBottom { d = min(d, h - y) }
            guard tab > 0 else { return min(d, y) }
            if x <= tabW {
                d = min(d, bend(x, y, left))
                if y <= tab - corner { d = min(d, bend(tabW - x, y, corner)) }
            } else if x > tabW + corner {
                return min(d, bend(right, y - tab, body))
            } else if y < tab - corner {
                return tabW - x
            }
            // Вырез: дуга от корешка к плечу.
            if x <= tabW + corner, y >= tab - corner {
                let cx = x - tabW - corner, cy = y - tab + corner
                d = min(d, (cx * cx + cy * cy).squareRoot() - corner)
            }
            return d
        }

        /// До низа карточки, лежащего под соседней: углы скруглены.
        @inline(__always) func foot(_ x: Float, _ y: Float) -> Float {
            min(bend(x, h - y, 10), bend(w - x, h - y, 10))
        }
    }

    /// Нарисовать край заказа (`AgedOrder`).
    static func draw(_ order: AgedOrder) -> AgedArt {
        let W = Int((order.w * CGFloat(px)).rounded()), H = Int((order.h * CGFloat(px)).rounded())
        var line = Outline(w: Float(order.w), h: Float(order.h), part: order.part)
        line.openBottom = order.openBottom || order.part == .top
        if order.tab > 0 {
            let radii = FolderShape.softRadii(tabHeight: order.tab)
            line.tab = Float(order.tab)
            line.tabW = Float(order.tabWidth)
            line.left = Float(radii.left)
            line.corner = Float(radii.corner)
            line.body = Float(radii.body)
        } else if order.part == .bottom {
            line.body = Float(FolderShape.softRadii(tabHeight: 100).body)
        }
        // Мелкому листку — и край мельче; чуть тронутому (`light`) — слабее.
        let small = min(order.w, order.h) < 60 && order.part == .whole
        let deep: Float = (small ? 0.45 : 1) * (order.light ? 0.45 : 1)
        let reach = Float(min(order.band, small ? min(order.w, order.h) * 0.18 : order.band)) / 1.85
        let peak: Float = 0.42 * (order.light ? 0.3 : 1)
        let rim: Float = order.tab > 0 || order.part.gap ? 0.8 : 0.4
        // Дальше бумага чистая — не считается.
        let limit = max(14, reach * 4)

        let salt = UInt32(truncatingIfNeeded: order.variant &* 97 &+ 11)
        let loop: Float = order.part == .left || order.part == .right ? Float(order.h) : 0
        func grain(_ cell: Float, _ n: UInt32) -> Grain { Grain(cell, salt: salt &+ n &* 7919, loop: loop) }
        // Вырвано: волна крупная, средняя и мелкая, зерно и выщербины.
        let wide = grain(38, 1), mid = grain(10, 2), fine = grain(3.4, 3), grit = grain(1.3, 4)
        let bite = grain(17, 5), ragged = grain(3.2, 6)
        // Потемнение: глубина, сила и пятна тона.
        let far = grain(26, 7), tone = grain(48, 8), spots = grain(13, 9), dots = grain(4, 10)

        var frame = [UInt8](repeating: 0, count: W * H * 4)
        var cut = [UInt8](repeating: 0, count: W * H * 4)
        let gap = order.part.gap
        // Низ карточки лежит под соседней: рвётся и скругляется, как всё, —
        // иначе сбоку торчит ровно обрезанный уголок, — но не темнеет:
        // тень над краем соседней читалась бы вторым краем (P1430).
        let tucked = order.part == .whole && order.openBottom
        if !gap { for i in 0..<W * H { cut[i * 4 + 3] = 255 } }

        func paint(_ X: Int, _ Y: Int) {
            let x = (Float(X) + 0.5) / Float(px), y = (Float(Y) + 0.5) / Float(px)
            let side = line.distance(x, y)
            let d = tucked ? min(side, line.foot(x, y)) : side
            guard d < limit else { return }
            let i = (Y * W + X) * 4
            guard d > -1 else {
                if !gap { cut[i + 3] = 0 }
                return
            }
            var e = d
            if d < 14 {
                var b = min(1, max(0, (bite.at(x, y) - 0.62) / 0.33))
                b = b * b * (3 - 2 * b) * (0.5 + ragged.at(x, y))
                let torn = 0.7 * wide.at(x, y) + 0.8 * mid.at(x, y) + 0.6 * fine.at(x, y)
                    + 0.3 * grit.at(x, y) + 2.6 * b
                e -= deep * torn * (1 - max(0, d) / 14)
            }
            let paper = max(0, min(1, e * Float(px) + 0.5))
            cut[i + 3] = UInt8((gap ? 1 - paper : paper) * 255)
            guard paper > 0 else { return }
            let from = max(0, e + side - d)
            let strength = 0.75 + 0.5 * tone.at(x, y)
            var worn = peak * strength * exp(-from / (reach * (0.7 + 0.6 * far.at(x, y))))
            // К границе счёта — ровно ноль, без ступеньки.
            let q = min(1, max(0, (limit - from) / (limit * 0.5)))
            worn *= q * q * (3 - 2 * q)
            let mottle = (spots.at(x, y) - 0.5) * 1.8 + (dots.at(x, y) - 0.5) * 1.5
            paintAged(&frame, i, worn: worn, distance: max(0, e), mottle: mottle, line: rim)
            // У листа край лежит поверх стола, а не вырезается: на границе
            // он прозрачен ровно настолько, насколько здесь бумаги, — иначе
            // край идёт зубчиками.
            if gap, paper < 1 {
                for k in i..<(i + 4) { frame[k] = UInt8(Float(frame[k]) * paper) }
            }
        }

        // Середина листа чистая: строки, где край только по бокам, считаются
        // только у боков.
        let edge = Int(limit * Float(px)) + 1
        let roof = order.part == .bottom || order.part == .left || order.part == .right
            ? -1 : Int((line.tab + limit) * Float(px)) + 1
        let floor = order.part == .bottom || order.part == .whole ? H - edge : H
        for Y in 0..<H {
            if Y < roof || Y >= floor || W <= edge * 2 {
                for X in 0..<W { paint(X, Y) }
            } else {
                for X in 0..<edge { paint(X, Y) }
                for X in (W - edge)..<W { paint(X, Y) }
            }
        }
        return AgedArt(frame: picture(frame, width: W, height: H, scale: CGFloat(px)),
                       cut: picture(cut, width: W, height: H, scale: CGFloat(px)))
    }

    // MARK: - Лист «Дня»

    /// Верх листа: корешок, вырез, плечо и начало боков.
    static func sheetTop(width: CGFloat, seed: Int) -> AgedOrder {
        let folder = DayPage.folder
        return agedOrder(size: CGSize(width: width, height: folder.tabHeight + 24 + joint), band: 10, seed: seed,
                         kinds: 3, tab: folder.tabHeight, share: folder.tabShare, part: .top)
    }

    static func sheetBottom(width: CGFloat, seed: Int) -> AgedOrder {
        agedOrder(size: CGSize(width: width, height: 28 + joint), band: 10, seed: seed, kinds: 3, part: .bottom)
    }

    static func sheetSide(right: Bool) -> AgedOrder {
        agedOrder(size: CGSize(width: sideDepth, height: sideLength), band: 10, seed: 0, kinds: 1,
                  part: right ? .right : .left)
    }
}

/// Кусок края листа «Дня»: износ и вырванное, закрашенное столом.
private struct EdgePiece: View {
    let order: PageTexture.AgedOrder
    @State private var art: PageTexture.AgedArt?

    var body: some View {
        // Свой размер важнее прежнего: лист меняет ширину — старый кусок
        // стоит, только пока не готов новый.
        let ready = PageTexture.agedReady(order) ?? art
        ZStack {
            if let ready {
                // Цвет стола (`Desk`), без тени: рядом стол без неё, и у
                // выреза корешка была видна полоска.
                Image(uiImage: ready.cut).renderingMode(.template).resizable()
                    .foregroundStyle(Scheme.current.today)
                Image(uiImage: ready.frame).resizable()
            }
        }
        .frame(width: order.w, height: order.h)
        .task(id: order.key) {
            // Окно тянут — ширина меняется каждый кадр: рисуется та, на
            // которой остановились.
            if art != nil { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            art = await PageTexture.aged(order, turn: .front)
        }
    }
}

/// Затёртый край листа «Дня» (P735, заново P1434): верх с корешком, бока и
/// низ — одним рисунком. Бока едут вместе с записью (P737: «страница и текст
/// — единое целое»), сдвиг берётся из `PageScroll`; к верху и низу листа они
/// тают, уступая им.
struct PageSides: View {
    let aged: Bool
    /// Номер дня (P736): у соседних дней края разные.
    let seed: Int
    @ObservedObject var scroll: PageScroll
    /// Сколько листа ниже страницы (P1352): под нижней строкой с запасом
    /// (`DayPage.reach`) или, у тронутого вверх, до низа поля (`under`).
    var below: CGFloat = DayPage.reach
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.plainPast) private var plainPast = false

    /// Виден ли рваный край: тогда ровной линии по контуру нет (`SheetLine`).
    static func shown(aged: Bool, plain: Bool, scheme: ColorScheme) -> Bool {
        aged && !plain && scheme != .dark
    }

    var body: some View {
        if Self.shown(aged: aged, plain: plainPast, scheme: scheme) {
            GeometryReader { geo in
                let top = PageTexture.sheetTop(width: geo.size.width, seed: seed)
                let foot = PageTexture.sheetBottom(width: geo.size.width, seed: seed)
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        strip(PageTexture.sheetSide(right: false), from: seed &* 389)
                        Spacer(minLength: 0)
                        strip(PageTexture.sheetSide(right: true), from: seed &* 577 &+ 211)
                    }
                    .mask {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: top.h - PageTexture.joint)
                            Self.melt(.top)
                            Rectangle()
                            Self.melt(.bottom)
                            Color.clear.frame(height: foot.h - PageTexture.joint)
                        }
                    }
                    EdgePiece(order: top)
                        .mask {
                            VStack(spacing: 0) {
                                Rectangle()
                                Self.melt(.bottom)
                            }
                        }
                    EdgePiece(order: foot)
                        .mask {
                            VStack(spacing: 0) {
                                Self.melt(.top)
                                Rectangle()
                            }
                        }
                        .offset(y: geo.size.height - foot.h)
                    smudges(geo.size)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Полоса, в которой край тает к `edge`.
    private static func melt(_ edge: UnitPoint) -> some View {
        LinearGradient(colors: [.clear, .black], startPoint: edge, endPoint: edge == .top ? .bottom : .top)
            .frame(height: PageTexture.joint)
    }

    /// Следы рук (P680): нижний внешний угол, нижний левый, правый край.
    /// У конца страницы — на том же месте, какой бы длины ни был лист
    /// (P1352): у тронутого вверх он короче.
    private func smudges(_ size: CGSize) -> some View {
        ZStack {
            PageTexture.thumbSmudge(radius: 95, opacity: 0.20)
                .position(x: size.width, y: size.height - below)
            PageTexture.thumbSmudge(radius: 70, opacity: 0.11)
                .position(x: 0, y: size.height - below - 6)
            PageTexture.thumbSmudge(radius: 60, opacity: 0.09)
                .position(x: size.width + 4, y: (size.height - below + DayPage.reach) * 0.62)
            // Нижние углы самого листа (P1190).
            PageTexture.thumbSmudge(radius: 40, opacity: 0.14)
                .position(x: size.width, y: size.height)
            PageTexture.thumbSmudge(radius: 32, opacity: 0.09)
                .position(x: 0, y: size.height)
        }
    }

    /// Бок — с места `from` (кусок замкнут сам на себя, шва нет), сдвинутый
    /// вместе с листом.
    private func strip(_ order: PageTexture.AgedOrder, from: Int) -> some View {
        let length = order.h
        let start = CGFloat(abs(from) % max(1, Int(length)))
        let dy = (scroll.y - start).truncatingRemainder(dividingBy: length)
        return GeometryReader { geo in
            // Кусок повторяется столбиком: на любой сдвиг хватает.
            VStack(spacing: 0) {
                ForEach(0..<Int((geo.size.height / length).rounded(.up)) + 2, id: \.self) { _ in
                    EdgePiece(order: order)
                }
            }
            .offset(y: dy - length)
        }
        .frame(width: order.w)
        .clipped()
    }
}

/// Ровная линия по контуру листа «Дня» (P802) — только там, где нет рваного
/// края (P1434): вместе они давали два края, как у карточек (P1430).
struct SheetLine: View {
    let aged: Bool
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.plainPast) private var plainPast = false

    var body: some View {
        if !PageSides.shown(aged: aged, plain: plainPast, scheme: scheme) {
            DayPage.folder.stroke(DayPage.edge, lineWidth: 1)
        }
    }
}
