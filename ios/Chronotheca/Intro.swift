import MapKit
import SwiftUI

/// Мультфильм первого запуска (P1057: самым первым, до папки, на языке
/// телефона; **отменяет** курс жестов P1036). С P1065 (автор: «сейчас это
/// неподвижная схема; нужна рамка-телефон, рука делает свайпы, крест
/// под рамкой ездит; экраны — настоящие, узнаваемые, только меньше»):
/// крест из уменьшенных настоящих экранов — над «Сегодня» прошлое, под ним
/// будущее, слева карта, справа календарь; посередине неподвижная
/// прозрачная рамка-телефон; рука смахивает, и крест едет под рамкой:
/// календарь, «Сегодня», прошлое, «Сегодня», будущее, «Сегодня», карта — и
/// на карте встаёт точка. Около 11 с. Касание — пропустить.
///
/// Рисуется самим приложением, а не видеофайлом: по гамме, в ночном виде,
/// на языке телефона. Помнит телефон, а не папка: это не запись человека.
final class Intro: ObservableObject {

    static let shared = Intro()

    private static let seenKey = "intro.seen"

    /// Мультфильм уже видели (или пропустили).
    @Published private(set) var seen: Bool
    /// Запущен вручную — из настроек или пробы первого запуска.
    @Published private(set) var playing = false
    /// Для снимков экрана: собранный крест, без хода.
    @Published private(set) var still = false

    /// Что сделать, когда мультфильм кончился (проба первого запуска).
    private var then: (() -> Void)?

    private init() {
        seen = UserDefaults.standard.bool(forKey: Self.seenKey)
    }

    /// Показывать ли сейчас. Самым первым — пока папки нет и мультфильм не
    /// видели; в проверках и на снимках — только на своём снимке.
    func shown(noFolder: Bool) -> Bool {
        playing || (noFolder && !seen && !Vault.isUITest && !Vault.isPreview)
    }

    /// Из настроек и пробы первого запуска: сначала.
    func play(then: (() -> Void)? = nil) {
        self.then = then
        still = false
        playing = true
    }

    /// Досмотрели или пропустили.
    func finish() {
        guard !still else { return }
        playing = false
        if !seen {
            seen = true
            UserDefaults.standard.set(true, forKey: Self.seenKey)
        }
        let next = then
        then = nil
        next?()
    }

    /// Для снимков экрана: крест собран и стоит.
    func showStillForPreview() {
        still = true
        playing = true
    }

    /// Снимок мультфильма кончился — на других снимках его нет.
    func endPreview() {
        guard still else { return }
        still = false
        playing = false
    }
}

/// Сам мультфильм — поверх всего, во весь экран.
struct IntroFilm: View {

    @ObservedObject private var intro = Intro.shared
    @State private var start = Date()
    /// Мультфильм дошёл до конца (P1094): последний кадр стоит, внизу —
    /// «Повторить» и «Закрыть», как у ролика в конце показа.
    @State private var ended = false
    /// Перед повтором кадр тает, и крест проступает с начала (P893).
    @State private var dimmed = false
    /// Какой раз показывают — с каждым повтором счёт времени заново.
    @State private var round = 0

    /// Длина, с: семь смахиваний и точка на карте.
    static let length: Double = IntroPlan.end
    /// Для снимка CI: середина первого смахивания — видны рука и ход креста.
    static let snapshotMoment: Double = IntroPlan.first + IntroPlan.still + IntroPlan.reach + IntroPlan.swipe / 2

    var body: some View {
        ZStack {
            film
            if ended {
                endButtons.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Motion.big), value: ended)
        .task(id: round) {
            guard !intro.still else { return }
            // Ход — всегда, и при «Уменьшении движения» (P1069): это урок,
            // который человек открыл сам, а не украшение; неподвижный кадр
            // ничего не объяснял.
            try? await Task.sleep(nanoseconds: UInt64(Self.length * 1_000_000_000))
            guard !Task.isCancelled else { return }
            ended = true
        }
    }

    private var film: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: intro.still || ended)) { line in
                IntroFrame(t: time(at: line.date), size: geo.size)
            }
        }
        .opacity(dimmed ? 0 : 1)
        .background(Desk())
        .overlay(alignment: .bottom) {
            Text(T("Пропустить", "Skip"))
                .font(Look.sans(14))
                .foregroundStyle(Look.inkSoft)
                .padding(.bottom, 30)
                // В ролике для App Store (P1163) подсказки нет.
                .opacity(ended || Shell.appStoreShots ? 0 : 1)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        // Пока идёт — касание пропускает; в конце — только кнопки.
        .onTapGesture { if !ended { intro.finish() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(T("Как устроено: вверху прошлое, внизу будущее, слева карта, справа календарь. Коснитесь, чтобы начать.",
                              "How it works: the past is above, the future below, the map on the left, the calendar on the right. Tap to begin."))
        .accessibilityAddTraits(.isButton)
        .accessibilityHidden(ended)
        .onAppear {
            start = Date()
            // Первый кадр креста строится долго (карта, бумага): отсчёт —
            // заново, когда он уже на экране, иначе начало пролетало
            // незамеченным (ролик для App Store, P1168).
            DispatchQueue.main.async { start = Date() }
        }
    }

    /// Конец показа (P1094): так кончаются ролики и обучающие показы —
    /// последний кадр остаётся, внизу «Повторить» и главная «Закрыть».
    private var endButtons: some View {
        VStack {
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                Button(action: replay) {
                    Label(T("Повторить", "Watch again"), systemImage: "arrow.counterclockwise")
                        .font(Look.sans(16, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .modifier(Tag())
                }
                Button { intro.finish() } label: {
                    Text(T("Закрыть", "Close"))
                        .font(Look.sans(16, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .modifier(Tag(look: .chosen))
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 360)
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
        }
    }

    /// Сначала: кадр тает, счёт времени заново — крест проступает, как в
    /// первый раз.
    private func replay() {
        withAnimation(.easeIn(duration: Motion.change)) { dimmed = true }
        ended = false
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.change) {
            start = Date()
            dimmed = false
            round += 1
        }
    }

    private func time(at date: Date) -> Double {
        if intro.still { return Self.snapshotMoment }
        return min(Self.length, max(0, date.timeIntervalSince(start)))
    }
}

/// Раскадровка (P1065, P1163): где крест в каждый миг и что делает рука.
/// Всё считается от времени — ход ровный, ничего не появляется разом (P893).
enum IntroPlan {

    /// Место экрана в кресте, в экранах: x вправо, y вниз.
    typealias Spot = CGPoint

    static let today = Spot(x: 0, y: 0)
    static let calendar = Spot(x: 1, y: 0)
    static let map = Spot(x: -1, y: 0)
    static let past = Spot(x: 0, y: -1)
    static let future = Spot(x: 0, y: 1)

    /// Что происходит: рамка едет к экрану, рука раскрывает карточку дня,
    /// на карту падает точка, в дневнике пишут «Привет».
    enum Beat {
        case swipe(Spot)
        case open(Spot)
        case pin
        case write
    }

    /// Влево — календарь, вправо — обратно; вниз — прошлое, там раскрывается
    /// вчерашняя карточка; вверх — «Сегодня», ещё вверх — будущее, там
    /// раскрывается завтрашняя; вниз — «Сегодня»; вправо — карта, точка;
    /// влево — «Сегодня», и в дневнике пишут «Привет» (P1163).
    static let beats: [Beat] = [
        .swipe(calendar), .swipe(today), .swipe(past), .open(past),
        .swipe(today), .swipe(future), .open(future), .swipe(today),
        .swipe(map), .pin, .swipe(today), .write,
    ]

    /// Крест проступает, с.
    static let first: Double = 0.8
    /// Потом секунду стоит «Сегодня» — зритель успевает его рассмотреть
    /// (P1168).
    static let still: Double = 1.0
    /// Рука подходит к экрану, с.
    static let reach: Double = 0.3
    /// Само смахивание, с.
    static let swipe: Double = 0.6
    /// Рука уходит, экран стоит, с.
    static let rest: Double = 0.55
    static var step: Double { reach + swipe + rest }

    /// Касание карточки или строки, с.
    static let press: Double = 0.18
    /// Карточка раскрывается в лист, стоит открытой, собирается обратно.
    static let unfold: Double = 0.7
    static let opened: Double = 1.3
    static let fold: Double = 0.55
    /// Точка падает и ложится.
    static let pinFall: Double = 0.6
    static let pinRest: Double = 0.5
    /// Слово в дневнике — по букве; дописали — кадр стоит.
    static var word: String { T("Привет", "Hello") }
    static let letter: Double = 0.17
    static let written: Double = 1.6

    static func length(_ beat: Beat) -> Double {
        switch beat {
        case .swipe: return step
        case .open: return reach + press + unfold + opened + fold + 0.3
        case .pin: return pinFall + pinRest
        case .write: return reach + press + Double(word.count) * letter + written
        }
    }

    /// Начало каждого такта.
    static let starts: [Double] = {
        var t = first + still
        return beats.map { beat in
            defer { t += length(beat) }
            return t
        }
    }()

    /// Конец: «Привет» написан, кадр стоит, появляются кнопки (P1094).
    static var end: Double { (starts.last ?? first + still) + (beats.last.map(length) ?? 0) }

    /// Где рамка в миг `t`.
    static func camera(_ t: Double) -> Spot {
        var from = today
        for (i, beat) in beats.enumerated() {
            guard case .swipe(let to) = beat else { continue }
            let s = starts[i] + reach
            if t < s { return from }
            if t < s + swipe {
                let p = ease((t - s) / swipe)
                return Spot(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p)
            }
            from = to
        }
        return from
    }

    /// Рука: смахивает (место — доля от рамки, от середины) или касается
    /// места `spot` на экране креста.
    enum Hand {
        case swipe(at: CGPoint, shown: CGFloat, pressed: CGFloat)
        case tap(spot: String, shown: CGFloat, pressed: CGFloat, approach: CGFloat)
    }

    static func hand(_ t: Double) -> Hand? {
        var from = today
        for (i, beat) in beats.enumerated() {
            let s = starts[i]
            let inside = t >= s && t < s + length(beat)
            switch beat {
            case .swipe(let to):
                defer { from = to }
                guard inside else { continue }
                // Смахивают туда, откуда приходит новый экран: крест едет
                // против движения рамки.
                let dir = CGPoint(x: -(to.x - from.x), y: -(to.y - from.y))
                let local = t - s
                let travel = local < reach ? 0 : min(1, (local - reach) / swipe)
                let p = ease(travel)
                let span: CGFloat = 0.28
                let at = CGPoint(x: dir.x * span * (2 * p - 1), y: dir.y * span * (2 * p - 1))
                let shown = ease(local / reach) * (1 - ease((local - reach - swipe) / 0.25))
                let pressed = local < reach ? ease(local / reach) : (1 - ease((local - reach - swipe) / 0.15))
                return .swipe(at: at, shown: shown, pressed: pressed)
            case .open(let spot):
                guard inside else { continue }
                return tap(spot == past ? "past" : "future", t - s)
            case .write:
                guard inside else { continue }
                return tap("write", t - s)
            case .pin:
                continue
            }
        }
        return nil
    }

    /// Касание: рука подходит, прижимает, уходит.
    private static func tap(_ spot: String, _ local: Double) -> Hand {
        let away = local - reach - press
        let shown = ease(local / reach) * (1 - ease(away / 0.3))
        let pressed = ease((local - reach * 0.6) / (reach * 0.4)) * (1 - ease(away / 0.15))
        return .tap(spot: spot, shown: shown, pressed: pressed, approach: 1 - ease(local / reach))
    }

    /// Насколько раскрыта карточка дня `spot`: 0 — в картотеке, 1 — лист.
    static func open(_ t: Double, _ spot: Spot) -> CGFloat {
        for (i, beat) in beats.enumerated() {
            guard case .open(let at) = beat, at == spot else { continue }
            let a = starts[i] + reach + press
            if t < a || t > a + unfold + opened + fold { continue }
            if t < a + unfold { return ease((t - a) / unfold) }
            if t < a + unfold + opened { return 1 }
            return 1 - ease((t - a - unfold - opened) / fold)
        }
        return 0
    }

    /// Точка на карте: от 0 до 1.
    static func pin(_ t: Double) -> CGFloat {
        guard let i = beats.firstIndex(where: { if case .pin = $0 { return true }; return false }) else { return 0 }
        return ease(t, starts[i], starts[i] + pinFall)
    }

    /// Сколько букв «Привет» уже написано и виден ли курсор.
    static func written(_ t: Double) -> (letters: Int, caret: Bool) {
        guard let i = beats.firstIndex(where: { if case .write = $0 { return true }; return false }) else { return (0, false) }
        let a = starts[i] + reach + press
        let caret = t >= starts[i] + reach
        guard t >= a else { return (0, caret) }
        return (min(word.count, Int((t - a) / letter) + 1), caret)
    }

    /// Плавно от 0 до 1, без рывка в начале и в конце.
    static func ease(_ x: Double) -> CGFloat {
        let x = min(1, max(0, x))
        return CGFloat(x * x * (3 - 2 * x))
    }

    static func ease(_ t: Double, _ a: Double, _ b: Double) -> CGFloat {
        ease((t - a) / (b - a))
    }
}

/// Места на экранах креста, которых касается рука (P1163): вчерашняя и
/// завтрашняя карточки, строка дневника.
private struct IntroSpots: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Рамка карточки в её экране — для раскрытия в лист.
private struct IntroCardBox: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// Один кадр мультфильма в миг `t`.
private struct IntroFrame: View {
    let t: Double
    let size: CGSize

    /// Мультфильм на iPad — про iPad (P1239, автор: «мультик для iPad
    /// переделать под iPad»): экраны креста — в пропорциях iPad, рамка
    /// крупнее и с углами iPad. Прежде и на iPad крутился крест телефонов
    /// шириной 185 точек посреди пустого стола.
    static let pad = UIDevice.current.userInterfaceIdiom == .pad
    /// Настоящий экран, который уменьшается: ширина iPhone (или iPad,
    /// стоя, 3 : 4) в точках.
    static let screenW: CGFloat = pad ? 600 : 390
    static let screenH: CGFloat = 800
    /// Скругление углов экрана и рамки — в точках экрана.
    static let radius: CGFloat = pad ? 30 : 46
    /// Промежуток между экранами креста.
    static let gap: CGFloat = 26

    var body: some View {
        let W = Self.screenW, H = Self.screenH
        // На десятую мельче (P1094): было 48 % ширины, не больше 205.
        // На iPad — крупно, но так, чтобы под рамкой осталось место для
        // подписи и кнопок, в том числе лёжа (P1239).
        let frameW = Self.pad
            ? min(size.width * 0.44, size.height * 0.56 * W / H, 480)
            : min(size.width * 0.432, 185)
        let k = frameW / W
        let frameH = H * k
        let cam = IntroPlan.camera(t)
        let born = IntroPlan.ease(t, 0, IntroPlan.first)
        let pin = IntroPlan.pin(t)
        let words = IntroPlan.written(t)
        let stepX = W + Self.gap, stepY = H + Self.gap
        let corner = Self.radius * k
        // Рамка чуть выше середины: под ней подпись и «Пропустить».
        let lift = -size.height * 0.03

        ZStack {
            // Крест — настоящие экраны в натуральную величину, уменьшенные
            // разом: так они узнаются, а шрифты и бумага те же, что в деле.
            ZStack {
                IntroScreen.place(MiniPast(open: IntroPlan.open(t, IntroPlan.past)), IntroPlan.past, stepX, stepY)
                IntroScreen.place(MiniFuture(open: IntroPlan.open(t, IntroPlan.future)), IntroPlan.future, stepX, stepY)
                IntroScreen.place(MiniMap(pin: pin), IntroPlan.map, stepX, stepY)
                IntroScreen.place(MiniCalendar(), IntroPlan.calendar, stepX, stepY)
                IntroScreen.place(MiniToday(letters: words.letters, caret: words.caret), IntroPlan.today, stepX, stepY)
            }
            .frame(width: W, height: H)
            .offset(x: -cam.x * stepX, y: -cam.y * stepY)
            .scaleEffect(k)
            .frame(width: frameW, height: frameH)

            // Вне рамки крест притушен: видно, где он лежит, а смотреть —
            // в рамку. Слабее, чем было (P1094: 32 % вместо 50 %) — экраны
            // за рамкой читаются, а не сливаются с фоном.
            Veil(hole: CGSize(width: frameW, height: frameH), corner: corner)
                .fill(Look.chrome.opacity(0.32), style: FillStyle(eoFill: true))
                .frame(width: size.width * 3, height: size.height * 3)
                .allowsHitTesting(false)

            // Тонкий контур каждого экрана креста — поверх покрывала (P1094):
            // края экранов не тонут в столе.
            ZStack {
                ForEach(Array([IntroPlan.past, IntroPlan.future, IntroPlan.map,
                               IntroPlan.calendar, IntroPlan.today].enumerated()), id: \.offset) { _, spot in
                    RoundedRectangle(cornerRadius: IntroFrame.radius, style: .continuous)
                        .strokeBorder(Look.ink.opacity(0.5), lineWidth: 1 / k)
                        .frame(width: W, height: H)
                        .offset(x: spot.x * stepX, y: spot.y * stepY)
                }
            }
            .frame(width: W, height: H)
            .offset(x: -cam.x * stepX, y: -cam.y * stepY)
            .scaleEffect(k)
            .frame(width: frameW, height: frameH)
            .allowsHitTesting(false)

            // Неподвижное в телефоне: нижняя строка разделов и уголок с
            // шестерёнкой — как в приложении, крест едет под ними.
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    IntroGear()
                }
                Spacer(minLength: 0)
                IntroBar(at: cam.x)
            }
            .frame(width: W, height: H)
            .scaleEffect(k)
            .frame(width: frameW, height: frameH)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))

            // Сама рамка — прозрачная, с ободком телефона.
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Look.ink.opacity(0.8), lineWidth: 3.5)
                .frame(width: frameW + 7, height: frameH + 7)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)

            if case .swipe(let at, let shown, let pressed) = IntroPlan.hand(t) {
                IntroHand(pressed: pressed)
                    .offset(x: at.x * frameW, y: at.y * frameH)
                    .opacity(Double(shown))
            }

            // Имя того, что в рамке, — на языке телефона, под рамкой.
            ZStack {
                caption(T("Сегодня", "Today"), IntroPlan.today, cam)
                caption(T("Календарь", "Calendar"), IntroPlan.calendar, cam)
                caption(T("Карта", "Map"), IntroPlan.map, cam)
                caption(T("Прошлое", "Past"), IntroPlan.past, cam)
                caption(T("Будущее", "Future"), IntroPlan.future, cam)
            }
            // Ниже корешка экрана под рамкой и на подложке цвета стола
            // (P1168): прежде надпись ложилась на его «Сегодня» — «Today Today».
            .offset(y: frameH / 2 + 27 + 92 * k)
        }
        // Рука касается карточки или строки дневника — там, где они на
        // экране (P1163).
        .overlayPreferenceValue(IntroSpots.self) { spots in
            if case .tap(let spot, let shown, let pressed, let approach) = IntroPlan.hand(t),
               let anchor = spots[spot] {
                GeometryReader { g in
                    let r = g[anchor]
                    IntroHand(pressed: pressed)
                        .position(x: r.minX + min(r.width * 0.3, 60) + 26 * approach,
                                  y: r.midY + 34 * approach)
                        .opacity(Double(shown))
                }
                .allowsHitTesting(false)
            }
        }
        .offset(y: lift)
        .opacity(Double(born))
        .scaleEffect(0.96 + 0.04 * born)
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// Подпись проступает, пока рамка подъезжает к своему экрану.
    private func caption(_ text: String, _ spot: CGPoint, _ cam: CGPoint) -> some View {
        let d = Double(hypot(cam.x - spot.x, cam.y - spot.y))
        return Text(text)
            .font(Look.sans(15.5, weight: .medium))
            .foregroundStyle(Look.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(Capsule().fill(Look.chrome.opacity(0.92)))
            .opacity(max(0, 1 - d * 2.5))
    }
}

/// Вырез под рамку в покрывале.
private struct Veil: Shape {
    let hole: CGSize
    let corner: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path(r)
        p.addRoundedRect(in: CGRect(x: r.midX - hole.width / 2, y: r.midY - hole.height / 2,
                                    width: hole.width, height: hole.height),
                         cornerSize: CGSize(width: corner, height: corner), style: .continuous)
        return p
    }
}

private enum IntroScreen {
    /// Экран — на своё место в кресте.
    static func place<V: View>(_ v: V, _ spot: CGPoint, _ stepX: CGFloat, _ stepY: CGFloat) -> some View {
        v.frame(width: IntroFrame.screenW, height: IntroFrame.screenH)
            // Углы — как у телефона и контура (P1094).
            .clipShape(RoundedRectangle(cornerRadius: IntroFrame.radius, style: .continuous))
            .offset(x: spot.x * stepX, y: spot.y * stepY)
    }
}

/// Условная рука: палец и след касания под ним.
private struct IntroHand: View {
    let pressed: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(Look.accent.opacity(0.32 * Double(pressed)))
                .frame(width: 40, height: 40)
                .offset(x: -20, y: -20)
            // Крупнее (P1070): на пёстром кресте рука не теряется — тёмная,
            // с белой обводкой.
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 58))
                .foregroundStyle(Look.ink)
                .shadow(color: .white, radius: 0, x: 1.5, y: 1.5)
                .shadow(color: .white, radius: 0, x: -1.5, y: -1.5)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                // Кончик пальца — в точке касания.
                .offset(x: -6, y: -4)
                .scaleEffect(1 - 0.08 * pressed, anchor: .topLeading)
        }
        .frame(width: 0, height: 0, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// Нижняя строка разделов: калька (P1123) и три значка, открытый — на подушке.
private struct IntroBar: View {
    /// Где рамка по горизонтали: −1 карта, 0 дневник, 1 календарь.
    let at: CGFloat

    var body: some View {
        GeometryReader { geo in
            let third = geo.size.width / 3
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.28))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(BarInk.frame, lineWidth: 1))
                    .frame(width: third * 0.62, height: 62)
                    .position(x: third * (1.5 + at), y: 44)
                HStack(spacing: 0) {
                    item("карта", T("Карта", "Map"))
                    item("сегодня", T("Дневник", "Diary"))
                    item("календарь", T("Календарь", "Calendar"))
                }
                .frame(height: 88, alignment: .top)
                .padding(.top, 14)
            }
        }
        .frame(height: 96)
        .background { Vellum().padding(.horizontal, 6).padding(.vertical, 4) }
    }

    private func item(_ icon: String, _ name: String) -> some View {
        VStack(spacing: 3) {
            Image(icon).renderingMode(.template).resizable().scaledToFit()
                .frame(width: 28, height: 28)
            Text(name).font(Look.sans(13)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(BarInk.ink)
        .frame(maxWidth: .infinity)
    }
}

/// Уголок с шестерёнкой сверху справа.
private struct IntroGear: View {
    var body: some View {
        OldPaper(seed: 7, base: Scheme.current.past)
            .frame(width: 50, height: 46)
            .overlay(Image(systemName: "gearshape").font(.system(size: 20)).foregroundStyle(Look.inkSoft))
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 8))
            .shadow(color: .black.opacity(0.18), radius: 3, x: -1, y: 2)
            .padding(.top, 8)
    }
}

// MARK: - Образцы — те же, что ложатся в новый архив (P1035)

private enum IntroSample {

    struct Task { let time: String?; let title: String; let done: Bool }

    /// Дела из образца плана: «- [ ] 09:00 Название», продолжения — мимо.
    static func tasks(_ plan: String) -> [Task] {
        plan.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- ["), line.count > 6 else { return nil }
            let done = line.hasPrefix("- [x]")
            var rest = String(line.dropFirst(6))
            var time: String?
            if rest.count >= 5, rest.prefix(5).allSatisfy({ $0.isNumber || $0 == ":" }), rest.dropFirst(2).first == ":" {
                time = String(rest.prefix(5))
                rest = String(rest.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            }
            if let r = rest.range(of: " (remind") { rest = String(rest[..<r.lowerBound]) }
            return Task(time: time, title: rest, done: done)
        }
    }

    /// Строки записи без заголовков, списков и ссылок — то, что видно на
    /// карточке.
    static func prose(_ text: String) -> String {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("-") && !$0.hasPrefix("[") && !$0.hasPrefix("!") }
            .joined(separator: "\n")
    }

    static func day(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: n, to: DayStore.today()) ?? DayStore.today()
    }
}

// MARK: - Уменьшаемые экраны

/// Бумага листа «Сегодня» с фактурой.
private struct TodayPaper: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Ru.todayPaper
            Image(uiImage: PageTexture.paper)
                .resizable(resizingMode: .tile)
                .opacity(scheme == .dark ? 0.2 : 0.3)
        }
    }
}

/// Шапка листа «Сегодня»: имя дня и дата на корешке.
private struct TodayHead: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(T("Сегодня", "Today"))
                .font(Look.sans(30, weight: .semibold))
                .foregroundStyle(Look.ink)
            Text(Ru.dayLine(DayStore.today()))
                .font(Look.sans(15))
                .foregroundStyle(Look.inkSoft)
                .lineLimit(1)
        }
        .padding(.leading, 22)
        .padding(.top, 14)
    }
}

/// «Сегодня»: план на клетчатой бумаге, под ним дневник.
private struct MiniToday: View {
    /// Сколько букв «Привет» написано и виден ли курсор (P1163).
    let letters: Int
    let caret: Bool

    var body: some View {
        let tab: CGFloat = 92
        let shape = FolderShape(tabHeight: tab, tabShare: Search.tabShare, roundBottom: true, soft: true)
        ZStack(alignment: .topLeading) {
            Desk()
            TodayPaper()
                .clipShape(shape)
                .overlay(shape.stroke(Look.kraftEdge.opacity(0.4), lineWidth: 1))
                .padding(.top, 8)
            TodayHead().padding(.top, 8)
            // Клетка — под планом, до дневника.
            GridPaper()
                .frame(height: 300)
                .padding(.top, tab + 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(T("План", "Plan").uppercased())
                    .font(Look.sans(26, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(Look.inkSoft)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 14)
                ForEach(Array(IntroSample.tasks(Samples.todayPlan).enumerated()), id: \.offset) { i, task in
                    IntroTaskRow(number: i + 1, task: task)
                        .padding(.bottom, 16)
                }
                IntroTaskRow(number: IntroSample.tasks(Samples.todayPlan).count + 1,
                             task: .init(time: nil, title: "", done: false))
                    .opacity(0.6)
                Text(T("Дневник", "Diary").uppercased())
                    .font(Look.sans(26, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(Look.inkSoft)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
                    .padding(.bottom, 12)
                // Строка, в которой в конце пишут «Привет»: место под неё
                // есть всегда — ничего не сдвигается, когда появляются буквы.
                HStack(spacing: 2) {
                    Text(String(IntroPlan.word.prefix(letters)))
                        .font(Look.serif(24, weight: .semibold))
                        .foregroundStyle(Look.ink)
                    Rectangle()
                        .fill(Look.accent)
                        .frame(width: 2.5, height: 26)
                        .opacity(caret ? 1 : 0)
                }
                .frame(height: 34, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .anchorPreference(key: IntroSpots.self, value: .bounds) { ["write": $0] }
                // Дневник сегодня пуст (P1169): «Hello» — первое слово в нём.
            }
            .padding(.horizontal, 20)
            .padding(.top, tab + 26)
        }
    }
}

/// Клетка плана.
private struct GridPaper: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            let step: CGFloat = 25
            var x: CGFloat = 0
            while x <= size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)); x += step }
            var y: CGFloat = 0
            while y <= size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += step }
            ctx.stroke(p, with: .color(Look.rule.opacity(0.9)), lineWidth: 0.7)
        }
    }
}

/// Строка дела: номер, время, название — как в плане.
private struct IntroTaskRow: View {
    let number: Int
    let task: IntroSample.Task

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(task.done ? "✓" : "\(number)")
                .font(Look.mono(16))
                .foregroundStyle(Look.inkSoft)
                .frame(width: 26, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Look.inkFaint, lineWidth: 1.2))
            Text(task.time ?? "--:--")
                .font(Look.mono(15))
                .foregroundStyle(task.time == nil ? Look.inkFaint : Look.ink)
                .frame(width: 64, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Look.inkFaint, lineWidth: 1.2))
            Text(task.title)
                .font(Look.sans(18))
                .foregroundStyle(task.done ? Look.inkSoft : Look.ink)
                .lineLimit(3)
                .padding(.top, 2)
            Spacer(minLength: 0)
        }
    }
}

/// Карточка картотеки: корешок с датой, бумага прошлого или будущего.
private struct IntroCard<Content: View>: View {
    let date: Date
    let past: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        let tab: CGFloat = 34
        let shape = FolderShape(tabHeight: tab, tabShare: Search.tabShare)
        let weekend = Ru.dayColor(date) == Ru.weekendColour
        VStack(alignment: .leading, spacing: 0) {
            (Text(Search.stamp(date)).foregroundColor(Look.dateBlue)
             + Text(" " + Search.weekday(date)).foregroundColor(!past && weekend ? Ru.weekendColour : Look.dateBlue))
                .font(Look.mono(15, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .frame(height: tab)
            content()
                .padding(.horizontal, 26)
                .padding(.top, 6)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background {
            ZStack {
                if past {
                    OldPaper(seed: Calendar.current.component(.day, from: date), base: Ru.pastTint)
                } else {
                    // Будущее — той же бумагой в абрикосе (P1178).
                    if Scheme.current.swapped {
                        OldPaper(seed: Calendar.current.component(.day, from: date), base: Ru.pastTint)
                    } else {
                        Ru.pastTint
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.stroke(Look.kraftEdge.opacity(past ? 0.55 : 0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 4, x: 2, y: 3)
        }
        .padding(.horizontal, 22)
    }
}

/// Карточка раскрывается в лист (P1163, как просил автор для картотеки):
/// подскакивает на высоту корешка, затем растёт вверх и вниз разом до
/// целого листа; собирается тем же путём назад. Текст карточки всё время на
/// месте — растёт бумага, а не пустая рамка (P1004).
private struct IntroUnfold<Content: View>: View {
    let from: CGRect
    let into: CGSize
    let open: CGFloat
    let date: Date
    let past: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        // Видимая карточка — без полей по бокам (у `IntroCard` по 22).
        let card = from.insetBy(dx: 22, dy: 0)
        let tab: CGFloat = 34
        let hop = IntroPlan.ease(Double(open) / 0.3)
        let grow = IntroPlan.ease((Double(open) - 0.3) / 0.7)
        let lifted = card.offsetBy(dx: 0, dy: -tab * hop)
        let full = CGRect(x: 0, y: 8, width: into.width, height: into.height - 8)
        let r = CGRect(x: lifted.minX + (full.minX - lifted.minX) * grow,
                       y: lifted.minY + (full.minY - lifted.minY) * grow,
                       width: lifted.width + (full.width - lifted.width) * grow,
                       height: lifted.height + (full.height - lifted.height) * grow)
        let shape = FolderShape(tabHeight: tab, tabShare: Search.tabShare)
        let weekend = Ru.dayColor(date) == Ru.weekendColour
        VStack(alignment: .leading, spacing: 0) {
            (Text(Search.stamp(date)).foregroundColor(Look.dateBlue)
             + Text(" " + Search.weekday(date)).foregroundColor(!past && weekend ? Ru.weekendColour : Look.dateBlue))
                .font(Look.mono(15, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: tab)
            content()
                .padding(.horizontal, 26)
                .padding(.top, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(width: r.width, height: r.height, alignment: .top)
        .clipped()
        .background {
            ZStack {
                if past {
                    OldPaper(seed: Calendar.current.component(.day, from: date), base: Ru.pastTint)
                } else {
                    // Будущее — той же бумагой в абрикосе (P1178).
                    if Scheme.current.swapped {
                        OldPaper(seed: Calendar.current.component(.day, from: date), base: Ru.pastTint)
                    } else {
                        Ru.pastTint
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.stroke(Look.kraftEdge.opacity(past ? 0.55 : 0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.12 + 0.1 * Double(hop)), radius: 4 + 6 * hop, x: 2, y: 3)
        }
        .position(x: r.midX, y: r.midY)
        .allowsHitTesting(false)
    }
}

/// Прошлое: карточки прожитых дней, внизу — корешок «Сегодня».
private struct MiniPast: View {
    /// Насколько раскрыта вчерашняя карточка (P1163).
    let open: CGFloat

    var body: some View {
        let walkLines = IntroSample.prose(Samples.walk)
        ZStack(alignment: .bottom) {
            Desk()
            VStack(spacing: -14) {
                Spacer(minLength: 0)
                // Образец прошлого — один, вчера (P1140).
                ForEach([-6, -5, -4, -3, -2], id: \.self) { n in
                    IntroCard(date: IntroSample.day(n), past: true) { Color.clear.frame(height: 18) }
                }
                IntroCard(date: IntroSample.day(-1), past: true) {
                    entry(Samples.walkTitle, walkLines, lines: 3)
                }
                .anchorPreference(key: IntroCardBox.self, value: .bounds) { $0 }
                .anchorPreference(key: IntroSpots.self, value: .bounds) { ["past": $0] }
                // Пока раскрыта — гнездо пустует.
                .opacity(open > 0 ? 0 : 1)
            }
            .padding(.bottom, 150)
            // Корешок листа «Сегодня» — у нижнего края, как в картотеке.
            ZStack(alignment: .topLeading) {
                let shape = FolderShape(tabHeight: 92, tabShare: Search.tabShare, roundBottom: true, soft: true)
                TodayPaper().clipShape(shape)
                    .overlay(shape.stroke(Look.kraftEdge.opacity(0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: -2)
                TodayHead()
            }
            .frame(height: 200)
            .offset(y: 50)
        }
        .overlayPreferenceValue(IntroCardBox.self) { box in
            if open > 0, let box {
                GeometryReader { g in
                    IntroUnfold(from: g[box], into: g.size, open: open,
                                date: IntroSample.day(-1), past: true) {
                        entry(Samples.walkTitle, walkLines, lines: nil)
                    }
                }
            }
        }
    }

    private func entry(_ title: String, _ text: String, lines: Int?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Look.serif(19, weight: .bold)).foregroundStyle(Look.ink)
            Text(text).font(Look.serif(16)).foregroundStyle(Look.ink).lineLimit(lines)
        }
    }
}

/// Будущее: сверху шапка «Сегодня», под ней карточки дней с делами.
private struct MiniFuture: View {
    /// Насколько раскрыта завтрашняя карточка (P1163).
    let open: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Desk()
            VStack(spacing: -14) {
                IntroCard(date: IntroSample.day(1), past: false) { tasks(Samples.tomorrowPlan) }
                    .anchorPreference(key: IntroCardBox.self, value: .bounds) { $0 }
                    .anchorPreference(key: IntroSpots.self, value: .bounds) { ["future": $0] }
                    .opacity(open > 0 ? 0 : 1)
                // Образец будущего — один, завтра (P1140).
                ForEach(2...7, id: \.self) { n in
                    IntroCard(date: IntroSample.day(n), past: false) { Color.clear.frame(height: 18) }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 100)
            ZStack(alignment: .topLeading) {
                let shape = FolderShape(tabHeight: 92, tabShare: Search.tabShare, roundBottom: true, soft: true)
                TodayPaper().clipShape(shape)
                    .overlay(shape.stroke(Look.kraftEdge.opacity(0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                TodayHead()
            }
            .frame(height: 104)
            .padding(.top, 8)
        }
        .overlayPreferenceValue(IntroCardBox.self) { box in
            if open > 0, let box {
                GeometryReader { g in
                    IntroUnfold(from: g[box], into: g.size, open: open,
                                date: IntroSample.day(1), past: false) {
                        tasks(Samples.tomorrowPlan)
                    }
                }
            }
        }
    }

    private func tasks(_ plan: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(IntroSample.tasks(plan).enumerated()), id: \.offset) { _, task in
                HStack(alignment: .top, spacing: 10) {
                    Text(task.time ?? "")
                        .font(Look.sans(16))
                        .foregroundStyle(Look.ink)
                        .frame(width: 52, alignment: .leading)
                    Text(task.title)
                        .font(Look.sans(16))
                        .foregroundStyle(Look.ink)
                        .lineLimit(2)
                }
            }
        }
    }
}

/// Календарь: шапка с месяцем, «Год / Месяц», сетка нынешнего месяца, дела
/// сегодняшнего дня.
private struct MiniCalendar: View {
    var body: some View {
        let cal = Prefs.calendar
        let today = DayStore.today()
        let cells = MonthGrid.cells(of: today, calendar: cal, firstWeekday: cal.firstWeekday)
        let header = cal.firstWeekday == 1 ? [Ru.weekHeader.last ?? ""] + Array(Ru.weekHeader.dropLast()) : Ru.weekHeader
        ZStack(alignment: .top) {
            Desk()
            VStack(spacing: 0) {
                HStack {
                    Text("‹").font(Look.sans(26)).foregroundStyle(Look.inkFaint)
                    Spacer()
                    Text(Ru.monthTitle(today))
                        .font(Look.sans(20, weight: .semibold))
                        .foregroundStyle(Look.ink)
                    Spacer()
                    Text("›").font(Look.sans(26)).foregroundStyle(Look.inkFaint)
                }
                .padding(.horizontal, 70)
                .padding(.top, 20)
                HStack(spacing: 6) {
                    kind(T("Год", "Year"), on: false)
                    kind(T("Месяц", "Month"), on: true)
                }
                .padding(.horizontal, 12)
                .padding(.top, 18)
                .padding(.bottom, 14)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 7), spacing: 1) {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, name in
                        Text(name.uppercased())
                            .font(Look.sans(12, weight: .semibold))
                            .foregroundStyle(Look.inkSoft)
                            .padding(.bottom, 4)
                    }
                    ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                        if let day { cell(day, today: today, cal: cal) } else { Color.clear.aspectRatio(1, contentMode: .fit) }
                    }
                }
                .padding(.horizontal, 3)
                Rectangle().fill(Look.rule).frame(height: 1).padding(.vertical, 12)
                VStack(alignment: .leading, spacing: 10) {
                    Text(Ru.dayLine(today))
                        .font(Look.sans(17))
                        .foregroundStyle(Look.ink)
                    ForEach(Array(IntroSample.tasks(Samples.todayPlan).enumerated()), id: \.offset) { _, task in
                        HStack(alignment: .top, spacing: 10) {
                            Text(task.time ?? "--:--").font(Look.mono(15)).foregroundStyle(Look.inkFaint)
                            Text(task.title).font(Look.sans(17)).foregroundStyle(Look.ink).lineLimit(2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                Spacer(minLength: 0)
            }
        }
    }

    private func kind(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(Look.sans(15))
            .foregroundStyle(on ? Look.planBg : Look.inkSoft)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(on ? Look.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Look.accent : Look.rule))
    }

    private func cell(_ date: Date, today: Date, cal: Calendar) -> some View {
        let isToday = cal.isDate(date, inSameDayAs: today)
        let past = !isToday && Ru.isPast(date)
        let n = cal.component(.day, from: date)
        return Text("\(n)")
            .font(Look.sans(isToday ? 17 : 15, weight: isToday ? .bold : .medium))
            .foregroundStyle(isToday ? Color.white : Look.ink)
            .padding(.trailing, 6)
            .padding(.bottom, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .aspectRatio(1, contentMode: .fit)
            .background {
                if past || (!isToday && Ru.aged(date)) {
                    OldPaper(seed: n, base: Ru.tint(date))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(isToday ? Look.accent : Ru.tint(date))
                }
            }
    }
}

/// Карта — настоящая карта iPhone; в конце на неё падает точка.
private struct MiniMap: View {
    let pin: CGFloat

    var body: some View {
        ZStack {
            IntroMapView()
            // Точка падает сверху и чуть подпрыгивает; круг расходится.
            let drop = IntroPlan.ease(Double(pin) / 0.7)
            let settle = IntroPlan.ease((Double(pin) - 0.7) / 0.3)
            Circle()
                .stroke(Look.pin.opacity(0.5 * sin(Double.pi * Double(settle))), lineWidth: 3)
                .frame(width: 30 + 70 * settle, height: 30 + 70 * settle)
            Circle()
                .fill(Look.pin)
                .overlay(Circle().stroke(Color.white, lineWidth: 3))
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                .offset(y: -220 * (1 - drop) - 10 * CGFloat(sin(Double.pi * Double(settle))))
                .opacity(Double(min(1, pin * 4)))
        }
    }
}

/// Карта iPhone без касаний — над Гайд-парком из образцов дня (P1035).
private struct IntroMapView: UIViewRepresentable {
    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isUserInteractionEnabled = false
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll
        map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.50731, longitude: -0.16573),
                                         latitudinalMeters: 2200, longitudinalMeters: 1100),
                      animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {}
}
