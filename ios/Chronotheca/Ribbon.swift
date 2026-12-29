import SwiftUI
import UIKit

/// Лента картотеки (P777): прошлые карточки, место дня, будущие карточки —
/// одной прокруткой, вплотную, без щелей. Вместо трёх плашек (прошлое,
/// день, будущее) с полями между ними (P771–P776).
///
/// Живой день второй раз не рисуется: в ленте под него оставлено пустое
/// место его высоты, а сам день едет за этим местом. Так легче телефону —
/// одна страница дня, а не её копия в ленте.
///
/// Пока ленту ведёт сама программа (тяга из дня, доезд, возврат), место дня
/// и прокрутка двигаются в одном такте, без отставания на кадр. Когда ленту
/// листает палец, день следует за замером места.
final class Ribbon: ObservableObject {

    /// Что на экране в разделе «День» (P921, `Deck`). Меняет только
    /// `Shell.go(_:)`. Отсюда же читается всё, что прежде держали флажки
    /// (P928): закрывается ли день в карточку и с какой он стороны, скрыта
    /// ли под ним картотека, ведёт ли лист рука.
    @Published var deck: Deck = .day

    /// Лист ведёт рука, а не лента (прежний флажок `frozen`): не сегодняшний
    /// лист тянут или он складывается в карточку (P923), либо лист «Сегодня»
    /// идёт сам от своего края (P926). Замеры места дня его не двигают.
    /// И лист «Сегодня», который держат пальцем за край (P1423).
    var inHand: Bool { deck.isCarried || lifting.running || grip != 0 }

    /// Ключ места дня в ленте.
    static let slotID = "ribbon-day"
    /// Система мер ленты: от верха её экрана.
    static let space = "ribbon"

    /// Где верх места дня — от верха экрана раздела. По нему едет день.
    @Published private(set) var y: CGFloat = 0

    /// Тянут не сегодняшний лист, а его карточки нет на месте (день открыт
    /// не с неё, P923 (4)): лента под листом едет к ней, и картотеку справа
    /// от корешка на это время прячут (P1028). Карточка на месте — лента
    /// стоит, и картотека остаётся видна.
    @Published private(set) var restless = false

    /// iPad повернули, и открытая картотека собирается заново (P1462, видео
    /// автора по 491): новая лента начинается с начала архива и сама едет к
    /// прежнему месту — мелькали 1994 год, потом будущее. Пока едет, над
    /// ней стол; встала — проступает.
    @Published private(set) var turning = false
    private var turns = 0

    func turn() {
        guard deck.isFile else { return }
        turns += 1
        turning = true
        let mine = turns
        // Предохранитель: картотека не остаётся под столом, что бы ни было.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.turns == mine else { return }
            self.turned()
        }
    }

    func turned() {
        if turning { turning = false }
    }

    /// Прокрутка ленты.
    let box = SheetScroller()

    /// На листе сегодняшний день (P863): только его лист остаётся у края
    /// экрана. Прошедший уходит за край целиком — он закроется в карточку,
    /// и полоска его листа рядом со своей же карточкой мелькала (видео
    /// автора к 260).
    var stick = true

    // MARK: - Лист в своё гнездо (P883)

    /// Где на экране карточки ленты (только видимые) — по ним лента
    /// возвращается туда, где была до открытия дня (P893).
    var frames: [String: CGRect] = [:]
    /// С какой карточки открыли день и где она стояла.
    var openedFrom: (id: String, top: CGFloat)?

    /// Замер рамки карточки ленты (`frame` — пусто: карточку разобрала
    /// ленивая стопка). В проверке с медленной лентой доходит позже, с
    /// поправкой на то, сколько лента прошла с мига замера (P921).
    /// Замер несёт метку (P923): сколько раз лента к мигу замера двигала
    /// себя сама. Снятый до последнего сдвига решений не принимает — по
    /// таким лента прежде поправляла себя дважды и уезжала мимо.
    func saw(_ id: String, _ frame: CGRect?, list: Int) {
        guard owns(list) else { return }
        let at = box.view?.contentOffset.y ?? 0
        let mark = moves
        Slow.late(Slow.card) { [weak self] in
            guard let self, self.owns(list) else { return }
            var frame = frame
            if Slow.on, let was = frame, let now = self.box.view?.contentOffset.y {
                frame = was.offsetBy(dx: 0, dy: at - now)
            }
            self.frames[id] = frame
            guard frame != nil, id == self.seatWant?.id, mark == self.moves else { return }
            self.seatIdle = 0
            // Не из самого замера: сдвиг ленты меняет то, что сейчас мерится.
            DispatchQueue.main.async { [weak self] in self?.seatStep() }
        }
    }

    /// Сколько раз карточка сейчас собрана в ленте. Новая её ячейка появляется
    /// раньше, чем уходит прежняя, и уход прежней стирал свежий замер (P1468):
    /// карточка стояла на экране, а лента о ней не знала — день открывался
    /// без раскрытия, а закрытая карточка вставала на другое место (видео
    /// автора 29.12, «Суббота»). То же, что счёт места дня (P913).
    private var cells: [String: Int] = [:]

    func came(_ id: String, list: Int) {
        guard owns(list) else { return }
        cells[id, default: 0] += 1
    }

    func left(_ id: String, list: Int) {
        guard owns(list) else { return }
        let rest = max(0, (cells[id] ?? 1) - 1)
        cells[id] = rest
        guard rest == 0 else { return }
        cells[id] = nil
        saw(id, nil, list: list)
    }

    // MARK: - Карточка на экране (P1468)

    /// Сама карточка в рамке своей строки: у будущей над ней может лежать
    /// стопка пустых дней (P990) — карточка в нижней части рамки.
    func own(_ row: CGRect, future: Bool) -> CGRect {
        let tall = Search.tabHeight + 4 + Search.futureBody + Search.overlap + 2
        guard future, row.height > tall + 6 else { return row }
        return CGRect(x: row.minX, y: row.maxY - tall, width: row.width, height: tall)
    }

    /// Где начинается карточка под ней (P1026): у края «Сегодня» карточки
    /// сближены, и следующая закрывает больше, чем нахлёст.
    func below(_ own: CGRect) -> CGFloat? {
        frames.values.map(\.minY).filter { $0 > own.minY + 1 }.min()
    }

    /// Снять карточку, какой она стоит в ленте сейчас: если после открытия
    /// день правили, садится уже новая.
    func snap(_ id: String, future: Bool) {
        guard nest(for: id, side: future ? -1 : 1).inPlace, let row = frames[id] else { return }
        let card = own(row, future: future)
        _ = unfold.take(id, card, below: below(card), from: box.view)
    }

    /// Лист начали тянуть (P1468): снимки листа и карточки готовятся сейчас,
    /// по одному за кадр, — в миг отпускания карточка летит сразу, без
    /// заминки на съёмку.
    func prepare(_ id: String, future: Bool) {
        fold.forget()
        NextFrame.run { [weak self] in
            guard let self, self.deck.isPulled else { return }
            self.fold.sheet = FoldUp.page()
            NextFrame.run { [weak self] in
                guard let self, self.deck.isPulled, self.fold.sheet != nil else { return }
                self.snap(id, future: future)
                self.fold.snapped = id
            }
        }
    }

    /// Чья лента сейчас на экране: у каждой собранной заново номер больше.
    private var owner = 0

    /// Чьей прокруткой пользовалась лента при последнем замере.
    private var scrollBy = 0
    /// Замер места дня, снятый раньше, чем нашлась прокрутка новой ленты.
    private var pending: CGFloat?

    /// iPad повернули — новая лента проступает поверх прежней, а та ещё
    /// отдаёт свои замеры, а уходя, стирает их. Верим только новой (P1446,
    /// P1449): по рамке карточки из прежней ленты новая считала, что уже
    /// встала, и оставалась в самом начале архива.
    private func owns(_ list: Int) -> Bool {
        if list > owner {
            owner = list
            frames = [:]
            cells = [:]
            slots = 0
            seen = false
            slotWindow = nil
            pending = nil
            // Прокрутка в коробке — ещё прежней ленты: отпустить её и ждать
            // свою. Иначе новая «вставала на место», двигая прежнюю, а сама
            // оставалась в начале архива (след робота, P1449).
            if box.by == scrollBy { box.drop() }
            box.changed = { [weak self] in
                guard let self, let value = self.pending else { return }
                self.pending = nil
                self.measured(value, list: self.owner)
            }
        }
        return list == owner
    }

    private static var lists = 0
    static func nextList() -> Int {
        lists += 1
        return lists
    }

    /// Какие карточки есть в ленте (ставит картотека при каждой сборке).
    var ids: Set<String> = []
    /// Сколько стоила последняя сборка списка ленты — для заметок посадки
    /// (P929): ищем, на чём экран замирает в миг закрытия карточки.
    var built: (time: Double, cards: Int) = (0, 0)

    /// Лист «Сегодня» — не выше своего места у края (P893): закрытая
    /// карточка рядом с сегодня, и лента вставала так, что лист торчал на
    /// полэкрана. Сдвигает ленту, только если место дня собрано.
    func keepToday(_ side: Int) {
        guard let scroll = box.view, seen, known, height > 0 else { return }
        let raw = slotTop - scroll.contentOffset.y
        var step: CGFloat = 0
        if side > 0, raw < restY(1, stick: true) { step = raw - restY(1, stick: true) }
        if side < 0, raw > restY(-1, stick: true) { step = raw - restY(-1, stick: true) }
        let most = max(0, scroll.contentSize.height - scroll.bounds.height)
        step = min(most, max(0, scroll.contentOffset.y + step)) - scroll.contentOffset.y
        guard abs(step) > 0.5 else { return }
        Trace.note(String(format: "лента: «Сегодня» на своё место — сдвиг %.0f", step))
        nudge(by: step)
    }

    // MARK: - Наведение на карточку (P923)

    /// Перейти к карточке: верхом на столько от верха экрана. Ставит
    /// картотека — у неё ключ к прокрутке.
    var jump: ((String, CGFloat) -> Void)?

    private struct Seat {
        let id: String
        let top: CGFloat
        /// Сколько ещё раз можно перейти или поправить.
        var tries: Int
        /// Сколько кадров подряд карточка стоит на месте; пусто — не стоит.
        var calm: Int?
        let then: (CGRect?) -> Void
    }
    private var seatWant: Seat?
    private var seatLink: CADisplayLink?
    /// Кадров без свежего замера карточки.
    private var seatIdle = 0
    /// Сколько раз лента двигала себя сама — метка замеров.
    private var moves = 0

    /// Рост карточки, пока её рамка не замерена.
    static var cardHeight: CGFloat { Search.tabHeight + 8 + Search.body + Search.overlap + 6 }

    /// Где встать карточке закрываемого дня — верх её рамки от верха
    /// экрана: где стоит, если на виду («картотека открыта ровно там, где
    /// была», P893); иначе — где была, когда с неё открыли день; иначе — у
    /// края «Сегодня» (прошедшая — над корешком внизу, будущая — под
    /// полоской вверху).
    func nest(for id: String, side: Int) -> (top: CGFloat, inPlace: Bool) {
        let full = frames[id]?.height ?? Ribbon.cardHeight
        let low: CGFloat = side < 0 ? FollowRibbon.peekTop + FollowRibbon.futureGap : 8
        let high = max(low, height - FollowRibbon.peekBottom - (full - Search.overlap))
        // На виду хоть частью — стоит, где стояла (P926): карточку, открытую
        // из-под полоски «Сегодня», лента подтягивала на 36 точек, и
        // картотека оказывалась не там, где её оставили (проверка 3 с
        // медленной лентой).
        if let frame = frames[id], frame.maxY > low, frame.minY < height - FollowRibbon.peekBottom {
            return (frame.minY, true)
        }
        if let from = openedFrom, from.id == id { return (min(high, max(low, from.top)), false) }
        return (side > 0 ? high : low, false)
    }

    /// Навести ленту: карточка `id` — верхом на `top` от верха экрана.
    /// Без шагов по времени (P923, вместо `align` P894 с его повторами через
    /// 0,03 и 0,05 с): решение — по замеру самой карточки, снятому после
    /// последнего сдвига ленты; «встала» — когда замер совпал с местом и два
    /// кадра ничто его не оспорило. Карточки нет на экране — переход к ней,
    /// и ещё раз, если за восемь кадров она не появилась (ленивая стопка
    /// ставит дальнюю карточку не с первого раза, P906). `then` получает
    /// рамку карточки или пусто, если её так и не нашлось.
    func seat(_ id: String, top: CGFloat, then: @escaping (CGRect?) -> Void) {
        unseat()
        seatWant = Seat(id: id, top: top, tries: 6, calm: nil, then: then)
        seatIdle = 0
        let made = CADisplayLink(target: self, selector: #selector(seatTick))
        made.add(to: .main, forMode: .common)
        seatLink = made
        seatStep()
    }

    /// Место, на котором картотеку оставили (P1439, P1446): карточка у края
    /// «Сегодня» — в прошлом нижняя, в будущем верхняя — и сколько от неё до
    /// этого края. Высота экрана при повороте другая, а у края всё то же.
    private struct Stand {
        let side: Deck.Side
        let id: String
        let gap: CGFloat
    }
    /// Место снимается, когда лента встала, а не в миг поворота: тогда экран
    /// уже другого размера, и рамки карточек — тоже. Пусто — у «Сегодня».
    private var stand: Stand?
    private var held = TurnPlace<Stand>()
    private var stirred: CFTimeInterval = 0
    private var standWaits = false

    /// Лента сдвинулась: встанет — снять место.
    private func stir() {
        stirred = CACurrentMediaTime()
        guard !standWaits else { return }
        standWaits = true
        standSoon()
    }

    private func standSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            // Лента ещё встаёт после поворота — помнить прежнее место.
            let busy = self.driving || self.inHand || self.restWant != nil || self.seatWant != nil
                || self.fresh || self.held.fresh(CACurrentMediaTime())
            if busy || CACurrentMediaTime() - self.stirred < 0.14 { return self.standSoon() }
            self.standWaits = false
            self.takeStand()
        }
    }

    private func takeStand() {
        stand = nil
        guard case .file(let side) = deck, let scroll = box.view, height > 0 else { return }
        // Место дня в этой ленте мерили — хватит и того, что оно за краем.
        if known, slotWindow === scroll,
           abs(slotTop - scroll.contentOffset.y - restY(side.rawValue)) < 2 { return }
        // Карточки только своей стороны от «Сегодня».
        let today = Vault.stamp(DayStore.today())
        let seen = frames.filter {
            ids.contains($0.key) && Vault.date(from: $0.key) != nil
                && (side == .past ? $0.key < today : $0.key > today)
        }
        if side == .past {
            let low = height - FollowRibbon.peekBottom - 20
            guard let card = seen.filter({ $0.value.minY < low && $0.value.maxY > 0 })
                .max(by: { $0.value.minY < $1.value.minY }) else { return }
            stand = Stand(side: side, id: card.key, gap: height - card.value.minY)
        } else {
            guard let card = seen.filter({ $0.value.minY >= FollowRibbon.peekTop - 20 && $0.value.minY < height })
                .min(by: { $0.value.minY < $1.value.minY }) else { return }
            stand = Stand(side: side, id: card.key, gap: card.value.minY)
        }
    }

    /// Экран сейчас сменит размер: запомнить место. Размер меняется и в
    /// несколько шагов — верно место до первого из них.
    func hold() {
        guard held.keep(stand, now: CACurrentMediaTime()) else { return }
        Trace.note("лента: место до смены размера — \(stand.map { "\($0.id), до края \(Int($0.gap))" } ?? "у «Сегодня»")")
    }

    /// Куда вернуть ленту после поворота. Высота экрана доходит в несколько
    /// шагов, и лента встаёт заново на каждом: место помнится, пока она
    /// встаёт или пока её не тронули пальцем (P1449).
    func heldPlace(_ side: Deck.Side) -> (id: String, top: CGFloat)? {
        guard let place = held.place(CACurrentMediaTime()),
              place.side == side, ids.contains(place.id) else { return nil }
        return (place.id, side == .past ? height - place.gap : place.gap)
    }

    /// Картотеку открыли заново, ищут или листают — прежнего места нет.
    func forgetHeld(stand gone: Bool = false) {
        held.forget()
        if gone { stand = nil }
    }

    /// Наведение больше не нужно.
    func unseat() {
        seatLink?.invalidate()
        seatLink = nil
        seatWant = nil
    }

    /// Тягу не сегодняшнего листа начали (P923): лента под ним невидима и
    /// листом не движется — заранее встаёт на его карточку, чтобы к порогу
    /// картотека была готова.
    func aim(_ id: String, side: Int) {
        let spot = ids.contains(id) ? nest(for: id, side: side) : nil
        // Лента поедет к карточке — справа от корешка её прячут (P1028).
        restless = spot.map { !$0.inPlace } ?? false
        guard let spot, seatWant?.id != id, !spot.inPlace else { return }
        seat(id, top: spot.top) { [weak self] frame in
            if frame != nil { self?.keepToday(side) }
        }
    }

    @objc private func seatTick() {
        guard var want = seatWant else {
            unseat()
            return
        }
        if let calm = want.calm {
            if calm >= 1 {
                seated(frames[want.id])
            } else {
                want.calm = calm + 1
                seatWant = want
            }
            return
        }
        seatIdle += 1
        if seatIdle >= 8 {
            seatIdle = 0
            seatStep()
        }
    }

    private func seatStep() {
        guard var want = seatWant, let scroll = box.view else { return }
        guard let frame = frames[want.id] else {
            want.calm = nil
            guard want.tries > 0 else {
                seatWant = want
                seated(nil)
                return
            }
            want.tries -= 1
            seatWant = want
            Trace.note("лента: карточки \(want.id) нет на экране — переход")
            jump?(want.id, want.top)
            return
        }
        let miss = frame.minY - want.top
        let most = max(0, scroll.contentSize.height - scroll.bounds.height)
        let step = min(most, max(0, scroll.contentOffset.y + miss)) - scroll.contentOffset.y
        // На месте — или дальше ленте ехать некуда.
        if abs(miss) <= 0.5 || abs(step) <= 0.5 || want.tries <= 0 {
            if want.calm == nil {
                want.calm = 0
                seatWant = want
            }
            return
        }
        want.tries -= 1
        want.calm = nil
        seatWant = want
        Trace.note(String(format: "лента: карточка %@ мимо места на %.0f — поправка", want.id, miss))
        nudge(by: step)
    }

    private func seated(_ frame: CGRect?) {
        guard let want = seatWant else { return }
        unseat()
        want.then(frame)
    }

    /// Лента двигает себя сама: известные рамки карточек едут вместе с ней,
    /// а метка замеров растёт — снятые до сдвига больше ничего не решают.
    private func nudge(by step: CGFloat) {
        guard let scroll = box.view else { return }
        moves += 1
        fixing = true
        scroll.contentOffset.y += step
        fixing = false
        for (id, frame) in frames { frames[id] = frame.offsetBy(dx: 0, dy: -step) }
    }

    /// Места дня в ленте нет — с какой оно стороны (P899): 1 — ниже экрана
    /// (картотека прошлого), −1 — выше (будущего), 0 — место собрано, верим
    /// замеру. Прежде лист «Сегодня» вставал по старому замеру посреди
    /// картотеки прошлого и «прилипал» (автор по 279).
    private var farSide = 0

    /// Место дня переезжает к «Сегодня» (P1313, автор по видео 428 на iPad:
    /// «корешок сегодняшнего дня перескакивает то вниз, то вверх»): карточка
    /// села, на листе снова «Сегодня», но замер места ещё прежний — где
    /// отпустили закрытый день. По следу робота лист «Сегодня» стоял на
    /// кадр-два там (у верха, y 128) и прыгал вниз (909). До нового замера
    /// лист — у своего края: 1 — внизу (прошлое), −1 — вверху (будущее).
    private var movingSide = 0

    func slotMoves(to side: Int) {
        movingSide = side
        // Прямо, а не через `follow`: лента ещё считает лист в руке
        // (посадка), и `follow` молчал — по второму следу робота лист
        // всё равно кадр стоял у верха.
        let far = CGFloat(side) * (2 * height + 1)
        if abs(far - y) > 0.25 { y = far }
        // Замер не пришёл (место не сдвинулось) — верить прежнему.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.movingSide == side else { return }
            self.movingSide = 0
            if let scroll = self.box.view { self.follow(scroll.contentOffset.y) }
        }
    }

    // MARK: - Не сегодняшний лист несут рукой (P923)

    /// Тягу не сегодняшнего листа начали: лист идёт прямо за пальцем, а
    /// лента под ним стоит. Прежде и он ехал через прокрутку ленты — та
    /// пересобиралась вокруг его дня и пересобиралась обратно, когда он
    /// закрывался; отсюда пустой экран и мелькание (`docs/71` §8).
    func lift() {
        interrupt()
        driving = false
        if y != 0 { y = 0 }
    }

    /// Лист несут: его верх — на `amount` от своего места.
    func carry(_ amount: CGFloat) {
        guard inHand else { return }
        if abs(amount - y) > 0.25 || amount == 0 { y = amount }
    }

    /// Лист «Сегодня» берут с его места у края (P926): дальше он идёт сам,
    /// лента под ним стоит. Отвечает, где лист стоял: 1 — корешком внизу,
    /// −1 — полоской вверху. Сразу за этим — ход `lifting`: пока он идёт,
    /// лист в руке.
    func hold(_ dir: Int) -> CGFloat {
        interrupt()
        driving = false
        let from = dir > 0 ? height - FollowRibbon.peekBottom : restY(-1, stick: true)
        y = from
        return from
    }

    // MARK: - «Сегодня» берут пальцем за край (P1423)

    /// Лист «Сегодня» держат пальцем за край открытой картотеки: 1 — за
    /// корешок внизу, −1 — за полоску вверху, 0 — не держат. Автор 22.12:
    /// «всё должно быть точно так же», как открытие (P1422): лист идёт за
    /// пальцем, карточки под ним стоят. Прежде лист ехал сам, когда палец
    /// уже отпустили (P926), а за карточками рядом с краем ехала вся лента.
    @Published private(set) var grip = 0
    /// Где лист стоял у края, когда его взяли.
    private var gripFrom: CGFloat = 0
    /// Порог пройден — толчок в руку уже был.
    private var gripArmed = false

    /// Взяли за край. Нет — если лист уже в ходу.
    func gripBegin(_ at: Int? = nil) -> Bool {
        guard grip == 0, !inHand, !driving, link == nil else { return false }
        let side = at ?? (y < 0 ? -1 : 1)
        gripFrom = hold(side)
        gripArmed = false
        grip = side
        Trace.note("край «Сегодня»: взяли \(side > 0 ? "корешок снизу" : "полоску сверху"), лента \(Int(box.view?.contentOffset.y ?? 0))")
        return true
    }

    /// Палец сдвинулся на `dy` от места касания: лист — вровень с ним, к
    /// дню и не дальше дня. На пороге — толчок, как у тяги из дня. Так же
    /// и когда тянут за карточки, дошедшие до конца (P1445).
    func gripMove(_ dy: CGFloat) {
        guard grip != 0 else { return }
        let pulled = min(abs(gripFrom), max(0, -dy * CGFloat(grip)))
        let on = pulled >= EdgePull.threshold
        if on && !gripArmed { Feel.light() }
        gripArmed = on
        carry(gripFrom - CGFloat(grip) * pulled)
    }

    /// Хватку бросили без хода: палец вернулся к месту, где взял лист, или
    /// лента собрана заново. Лист — у своего края.
    private func gripDrop() {
        guard grip != 0 else { return }
        carry(gripFrom)
        grip = 0
        gripArmed = false
        refresh()
    }

    /// Отпустили (`dy` пусто — касание сорвалось): в день или назад к
    /// краю. За порогом или с разгоном за него — в день (как `EdgePull`):
    /// лист доезжает до дня ходом с быстрым началом — палец только что вёл
    /// его, — и тогда `home`. Не дотянули — мягко назад к краю.
    func gripEnd(_ dy: CGFloat?, speed: CGFloat, home: @escaping () -> Void) {
        guard grip != 0 else { return }
        let side = CGFloat(grip)
        let pulled = dy.map { min(abs(gripFrom), max(0, -$0 * side)) } ?? 0
        var day = dy != nil && pulled >= EdgePull.threshold
        if !day, dy != nil, pulled >= EdgePull.flickReach,
           pulled + EdgePull.projected(-speed * side) >= EdgePull.threshold {
            if !gripArmed { Feel.light() }
            day = true
        }
        Trace.note("край «Сегодня»: отпустили — \(day ? "в день" : "назад к краю") (протянули \(Int(pulled)), лист прошёл \(Int(abs(gripFrom - y)))), лента \(Int(box.view?.contentOffset.y ?? 0))")
        let from = y
        let edge = gripFrom
        // Ход — в том же такте, что «отпустили», и до того, как руку
        // разжали: лист из руки не выпадает ни на кадр.
        if day {
            lifting.run(Motion.big, brisk: true, step: { [weak self] p in self?.carry(from * (1 - p)) }, then: home)
        } else {
            lifting.run(Motion.change, step: { [weak self] p in self?.carry(from + (edge - from) * p) }) { [weak self] in
                self?.pinned = nil
                self?.refresh()
            }
        }
        grip = 0
        gripArmed = false
    }

    /// Ход схемы карточки к гнезду и ступени её посадки (P926).
    let flight = Glide()
    /// Ход листа, который несут: назад на место или «Сегодня» с края.
    let lifting = Glide()
    /// Ход листа «Сегодня» поверх открытого дня (P924, P926).
    let rise = RiseMove()
    /// Карточка подскакивает и раскрывается в лист (P1165).
    let unfold = Unfold()
    /// Лист закрывается в карточку одним ходом (P1015, P1468).
    let fold = FoldUp()
    /// Синий контур: карточку нажали или она встала на место (P1468).
    let glow = CardGlow()

    /// Лента уже не «только что открыта» (P898): закрытая карточка села, и
    /// перечитанная опись больше не ставит ленту в покой у дня. Прежде,
    /// если опись догоняла в первые полторы секунды (после карты — почти
    /// всегда), лента сама уезжала к вчера (автор по 279: «будущее → карта
    /// → убрал лист — прошлая картотека»).
    func settledHere() { openedAt = 0 }

    /// Посадка закрытой карточки в своё гнездо (P895).
    let landing = Landing()

    /// Последняя прокрутка, которую видели (для следа, P894).
    private var lastSeen: CGFloat = 0

    /// Высота места дня — высота экрана раздела.
    var height: CGFloat = 0
    /// Место дня собрано в ленте и его замер верен.
    var seen = false
    /// Поставить место дня на верх экрана (ставит сама лента, без хода).
    var home: (() -> Void)?
    /// Ленту ведёт программа — замеры не перебивают её.
    private var driving = false
    /// Где верх места дня в самой ленте (в её содержимом). Положение дня на
    /// экране всегда считается от него и от настоящей прокрутки — день не
    /// может разойтись с местом, кто бы ни сдвинул ленту: палец, программа
    /// или сама лента, доводя переход к карточке (снимки CI к P777).
    private var slotTop: CGFloat = 0
    private var watch: NSKeyValueObservation?
    private weak var watched: UIScrollView?
    /// В каком окне прокрутки снят замер места дня (P1437).
    private weak var slotWindow: UIScrollView?
    /// Замеру места дня можно верить: место собрано, и мерили его в той
    /// ленте, что на экране. iPad повернули — страница собирается заново
    /// (P1197), лента новая, а прежний замер снят при другой ширине: по нему
    /// открытая картотека улетала в конец будущего и дальше него (P1437).
    private var trusted: Bool {
        guard seen, known, let slotWindow else { return false }
        return slotWindow === box.view
    }

    /// Лента собрана заново: прежний замер места дня — не её.
    func rebuilt(list: Int) {
        guard owns(list) else { return }
        slotWindow = nil
        pinned = nil
        if anchor != nil {
            anchor = nil
            gripDrop()
        }
    }

    /// Сколько раз окно прокрутки ленты собиралось (для следа, P975).
    private var windows = 0

    private var link: CADisplayLink?
    private var startOffset: CGFloat = 0
    private var shift: CGFloat = 0
    private var startTime: CFTimeInterval = 0
    /// Сколько хода показано и когда был прошлый кадр (P1181): ход идёт по
    /// кадрам, а не по часам — замерший кадр не становится прыжком листа.
    private var glideShown: CFTimeInterval = 0
    private var glideLast: CFTimeInterval = 0
    private var length: CFTimeInterval = 0.3
    /// С какой скоростью лента шла в миг начала хода (точек в секунду, в
    /// мерах прокрутки) — ход подхватывает её (P820).
    private var startSpeed: CGFloat = 0
    /// Жёсткость пружины хода (P1303): 18 — отклик около 0,35 с, как у
    /// окон Apple; ход виден ~0,4 с, конец — до 0,6 с.
    private var omega: CGFloat = 18
    private var done: (() -> Void)?

    /// Скорость дня на экране по последним сдвигам — чтобы ход после
    /// отпускания продолжал движение пальца, а не срывался с места.
    private var lastY: CGFloat = 0
    private var lastTime: CFTimeInterval = 0
    private var speed: CGFloat = 0

    /// Когда ленту открыли — первые полторы секунды она ещё встаёт в покой,
    /// пока догоняют высота экрана и опись.
    private var openedAt: CFTimeInterval = 0
    func opened() { openedAt = CACurrentMediaTime() }
    var fresh: Bool { CACurrentMediaTime() - openedAt < 1.5 }

    /// Где место дня стоит в покое: 1 — прошлое (вчера над нижней строкой,
    /// день за нижним краем), -1 — будущее (завтра под строкой поиска).
    func restY(_ dir: Int, stick: Bool? = nil) -> CGFloat {
        // Будущее (P797): завтрашняя — у самого верха, день — над ним, за
        // верхним краем; строка поиска теперь внизу.
        // В прошлом лист «Сегодня» стоит корешком внизу (P860): вчерашняя
        // карточка встаёт над ним и уходит под него, как под следующую. В
        // будущем у верха остаётся низ листа с именем, датой и днём недели
        // (P896, вместо кольца P876): завтрашняя карточка — сразу под ним,
        // дальние уходят под него.
        guard stick ?? self.stick else { return dir > 0 ? height : -height }
        return TodaySpot.slotRest(dir, height: height)
    }

    /// Ленту сейчас ведёт программа.
    var busy: Bool { driving }

    /// Замер места дня лентой: узнаём, где оно в содержимом.
    func measured(_ value: CGFloat, list: Int) {
        guard owns(list) else { return }
        guard let scroll = box.view else {
            pending = value
            return
        }
        pending = nil
        scrollBy = box.by
        watchScroll(scroll)
        // Место в содержимом ленты — по прокрутке в миг замера: в проверке
        // с медленной лентой замер доходит позже (P921).
        let top = value + scroll.contentOffset.y
        Slow.late(Slow.slot) { [weak self] in
            guard let self, self.owns(list) else { return }
            self.took(top)
        }
    }

    private func took(_ top: CGFloat) {
        guard let scroll = box.view else { return }
        // Пока ведёт программа, содержимое не меняется, а замер может
        // отставать на кадр от прокрутки — не верим ему.
        guard !driving else { return }
        slotTop = top
        slotWindow = scroll
        known = true
        slotFresh = true
        farSide = 0
        movingSide = 0
        // Замер пришёл — значит, место собрано (P894): отметку «собрано»
        // иногда снимал уход прежнего места при пересборке ленты уже после
        // появления нового, и тяга листа отказывала (автор по 278: «после
        // пометок не закрыть свайпом»).
        seen = true
        follow(scroll.contentOffset.y)
    }

    /// Следить за прокруткой ленты: каждый её сдвиг — сразу сдвиг дня.
    private func watchScroll(_ scroll: UIScrollView) {
        guard watched !== scroll else { return }
        // Окно прокрутки ленты собрано заново (P975): новое начинается с
        // верха, и лента едет к дню через весь архив.
        windows += 1
        if windows > 1 { Trace.note("лента: новое окно прокрутки, \(windows)-е") }
        watched = scroll
        watch = scroll.observe(\.contentOffset, options: [.new]) { [weak self] view, _ in
            // Прежняя лента, пока гаснет, ничего не решает (P1449).
            guard let self, self.box.view === view else { return }
            self.scrolled(view)
            self.stir()
        }
        scroll.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
    }

    // MARK: - Порог у дня (P779)

    /// Держать ли сейчас стену у дня: лента открыта, её не тянут из дня.
    var walls: () -> Bool = { false }
    /// Дотянули до дня за порог и отпустили — в день.
    var wantDay: (() -> Void)?
    /// С какой стороны дня лента: 1 — прошлое (день ниже), -1 — будущее.
    /// Считается заново при каждом сдвиге (P785).
    private var wallSide = 1
    /// Где был палец, когда лента упёрлась в стену.
    private var anchor: CGFloat?
    /// Палец отпустили за стеной (P1294, P1443): пока лист доезжает — в день
    /// или назад к краю, — лента стоит, где стояла. Пусто — не держать.
    private var pinned: CGFloat?
    /// Лента ставится своей рукой — свой сдвиг не разбирать.
    private var fixing = false
    /// Место дня хоть раз измерено. Стена держится и тогда, когда место
    /// за краем и лента его не собирает (`seen` — нет): иначе лента
    /// подъезжала к дню свободно, и порог начинал считаться поздно
    /// (проверка движения к P779).
    private var known = false

    /// Открытую ленту листают к дню — у неё есть конец (P779, P1443, автор
    /// 23.12: «картотека имеет финальную точку… дальше тянется только лист
    /// „Сегодня“»): завтрашняя карточка под полоской или вчерашняя над
    /// корешком. Дальше лента стоит, а палец ведёт один лист — той же
    /// хваткой, что за край (P1423): на пороге толчок в руку, отпустили за
    /// ним — день, нет — лист назад к краю. Разгон пальца останавливается
    /// у стены. Прежде за стеной лента ехала вместе с листом.
    private func scrolled(_ scroll: UIScrollView) {
        // Контур стоит там, где была карточка: ленту повели — его нет (P1468).
        if scroll.isTracking { glow.clear() }
        guard !fixing else { return }
        // Для проверок движения: лента сдвинулась сама — без пальца, без
        // разгона и не своим ходом (P894).
        let moved = scroll.contentOffset.y - lastSeen
        lastSeen = scroll.contentOffset.y
        if abs(moved) > 20, !scroll.isTracking, !scroll.isDecelerating, !driving {
            Trace.note(String(format: "лента: сама на %.0f (стена %@)", moved, walls() ? "да" : "нет"))
        }
        // Стена — только по месту дня, замеренному в этой же ленте (P1449):
        // iPad повернули, и по замеру прежней новую, пока она подходила к
        // «Сегодня», отбрасывало к чужой стене — в прошлое.
        guard walls(), !driving, link == nil, known, slotWindow === scroll, height > 0 else {
            if scroll.isTracking {
                Trace.note("лента: стены нет — открыта \(walls()) ведёт \(driving) ход \(link != nil) "
                    + "мерена \(known) высота \(Int(height))")
            }
            anchor = nil
            follow(scroll.contentOffset.y)
            return
        }
        // Отпустили за стеной — лента стоит, пока лист доезжает (P1294).
        if let hold = pinned, !scroll.isTracking {
            if abs(scroll.contentOffset.y - hold) > 0.25 {
                fixing = true
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: hold), animated: false)
                fixing = false
            }
            return
        }
        let raw = slotTop - scroll.contentOffset.y
        let high = restY(1), low = restY(-1)
        // Сторона — по тому, где место дня сейчас, а не по памяти (P785):
        // прежде сторона по умолчанию была «прошлое», и открытое будущее,
        // вставшее на долю точки мимо места, лента уводила в прошлое.
        // Лист уже в руке — сторона та, с которой его взяли.
        if anchor == nil { wallSide = raw >= (high + low) / 2 ? 1 : -1 }
        let wall = wallSide > 0 ? high : low
        let inside = wallSide > 0 ? raw < wall : raw > wall
        var target: CGFloat?
        Trace.note(String(format: "лента: день %.0f стена %.0f сторона %ld за стеной %@ палец ведёт %@",
                          raw, wall, wallSide, inside ? "да" : "нет", scroll.isTracking ? "да" : "нет"))
        if scroll.isTracking {
            pinned = nil
            // Где палец, а не сколько прошла тяга прокрутки: прокрутка сама
            // обнуляет свой ход по шагам, и порог не набирался (P783).
            let t = scroll.panGestureRecognizer.location(in: scroll.window ?? scroll).y
            if let a = anchor {
                // Прошлое: день снизу, палец идёт вверх; будущее — вниз.
                // Ровно ноль — палец только что упёрся: хватку не бросать
                // (P788).
                let over = CGFloat(wallSide) * (a - t)
                if over < 0 {
                    anchor = nil
                    gripDrop()
                    if inside { target = wall }
                } else {
                    target = wall
                    gripMove(t - a)
                }
            } else if inside {
                target = wall
                // Лист ещё доезжает с прошлого раза — взять его со
                // следующего движения.
                if gripBegin(wallSide) { anchor = t }
            }
        } else if inside {
            target = wall
            Trace.note(String(format: "лента: без пальца к стене — день %.0f стена %.0f", raw, wall))
        }
        if let target {
            fixing = true
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: slotTop - target),
                                    animated: false)
            fixing = false
        }
        follow(scroll.contentOffset.y)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        // Листают сами — прежнее место больше не нужно.
        if pan.state == .began { forgetHeld() }
        guard pan.state == .ended || pan.state == .cancelled || pan.state == .failed else { return }
        if let a = anchor, let view = box.view {
            anchor = nil
            let place = view.window ?? view
            let dy = pan.state == .ended ? pan.location(in: place).y - a : nil
            pinned = view.contentOffset.y
            gripEnd(dy, speed: pan.velocity(in: place).y) { [weak self] in
                self?.pinned = nil
                self?.wantDay?()
            }
            // Разгон пальца ленте не нужен: она у своего конца.
            view.setContentOffset(view.contentOffset, animated: false)
            return
        }
        // После того как прокрутка сама решит про разгон.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.walls(), !self.driving, !self.inHand else { return }
            let wall = self.restY(self.wallSide)
            let inside = self.wallSide > 0 ? self.y < wall - 0.5 : self.y > wall + 0.5
            if inside { self.glide(to: wall) }
        }
    }

    private func follow(_ offset: CGFloat) {
        // Открытая картотека встаёт в покой (P1437): лист «Сегодня» ждёт у
        // своего края, а не мелькает через экран вместе с местом дня, к
        // которому лента подходит за замером.
        if restWant != nil, case .file = deck { return }
        guard !inHand else { return }
        // Место дня не замерено после пересборки — лист у своего края
        // (P899), а не по старому замеру.
        let far = movingSide != 0 ? movingSide : (!known || !seen) ? farSide : 0
        let now = far != 0 ? CGFloat(far) * (2 * height + 1) : slotTop - offset
        let t = CACurrentMediaTime()
        let dt = t - lastTime
        if dt > 0.12 {
            speed = 0
        } else if dt > 0.001 {
            speed = speed * 0.4 + (now - lastY) / CGFloat(dt) * 0.6
        }
        lastY = now
        lastTime = t
        if abs(now - y) > 0.25 { y = now }
    }

    /// Место дня ушло из ленты далеко за край (её стопка его разобрала).
    /// Сколько мест дня сейчас собрано в ленте (P913). Лента пересобирается
    /// вокруг другого дня — новое место появляется раньше, чем уходит
    /// прежнее; прежде уход прежнего снимал отметку «место собрано» уже
    /// после появления нового, и тяга листа отказывала до следующего
    /// замера (автор по 286: «открыл завтрашний день из картотеки будущего —
    /// лист не закрывается свайпом»; та же беда — замечание 91).
    private var slots = 0

    func appeared(list: Int) {
        guard owns(list) else { return }
        Slow.late(Slow.slot) { [weak self] in
            guard let self, self.owns(list) else { return }
            self.slots += 1
            self.seen = true
        }
    }

    /// С какой стороны «Сегодня» от собранных карточек (P1269): 1 — их
    /// больше в прошлом, -1 — в будущем; пусто — дней среди них нет.
    static func side<S: Sequence>(of ids: S, today: String) -> Int? where S.Element == String {
        var past = 0, ahead = 0
        for id in ids where Vault.date(from: id) != nil {
            if id < today { past += 1 } else if id > today { ahead += 1 }
        }
        guard past + ahead > 0 else { return nil }
        return past >= ahead ? 1 : -1
    }

    func lost(list: Int) {
        guard owns(list) else { return }
        Slow.late(Slow.slot) { [weak self] in
            guard let self, self.owns(list) else { return }
            self.gone()
        }
    }

    private func gone() {
        slots = max(0, slots - 1)
        guard slots == 0 else { return }
        seen = false
        // Места дня в ленте сейчас нет — лист у своего края, а не там, где
        // его место видели в последний раз (P906). С какой стороны — по
        // последнему замеру места и нынешней прокрутке (P923): лента всегда
        // собрана вокруг сегодня, место дня в ней не переезжает. Прежние
        // подсказки «с какой стороны сегодня» (P906, P907) убраны.
        // Сторона — прежде всего по самим карточкам, что собраны в ленте
        // (P1269, автор по 416 на iPad: «то сверху, то снизу» — при
        // карточках прошлого «Сегодня» стоял полоской вверху): лента
        // меняет ширину вместе с частью, карточки переносят строки, и
        // прежний замер места уже не годится. Прошлые дни — «Сегодня» снизу,
        // будущие — сверху. Нет карточек — по замеру, как прежде.
        if farSide == 0 {
            if let side = Self.side(of: frames.keys, today: Vault.stamp(DayStore.today())) {
                farSide = side
            } else {
                let offset = box.view?.contentOffset.y ?? 0
                farSide = (known ? slotTop - offset : y) >= 0 ? 1 : -1
            }
        }
        if let scroll = box.view { follow(scroll.contentOffset.y) }
    }

    /// Начало тяги из дня: место дня должно быть собрано и измерено. Если
    /// нет — ставим его и ждём следующего движения пальца.
    func begin() -> Bool {
        guard box.view != nil, seen else {
            Trace.note("тяга: место дня не собрано — ставим (\(box.view != nil ? "лента есть" : "ленты нет"))")
            home?()
            return false
        }
        interrupt()
        driving = true
        return true
    }

    /// Довести место дня до `target` (от верха экрана) мягким ходом —
    /// пружиной без отскока, со скоростью пальца в начале (P1303).
    func glide(to target: CGFloat, duration: CFTimeInterval? = nil,
               then: (() -> Void)? = nil) {
        guard let scroll = box.view, seen || driving else {
            then?()
            return
        }
        interrupt()
        // Погасить разгон пальца: иначе прокрутка поехала бы своим ходом.
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        driving = true
        startOffset = scroll.contentOffset.y
        shift = (slotTop - target) - startOffset
        startTime = CACurrentMediaTime()
        glideShown = 0
        glideLast = startTime
        // Ход — пружина без отскока (P1303, автор: «динамику к стандартам
        // Apple»; отменяет кривую Эрмита P820 и наименьшую скорость начала
        // P1185): трогается со скоростью пальца — стоял палец, лист
        // разгоняется за два-три кадра, а не срывается с места на полной
        // скорости (видео автора по 425: 40 точек в первом же кадре).
        length = duration ?? 0.6
        omega = duration.map { 10 / CGFloat($0) } ?? 18
        // Скорость в мерах прокрутки: день вниз — прокрутка назад. Только
        // свежая и в ту же сторону, куда ехать; не больше, чем даёт ход без
        // проскока за цель.
        var v = startTime - lastTime < 0.12 ? -speed : 0
        if v * shift <= 0 { v = 0 }
        let most = omega * abs(shift)
        startSpeed = max(-most, min(most, v))
        done = then
        let made = CADisplayLink(target: self, selector: #selector(tick))
        made.add(to: .main, forMode: .common)
        link = made
    }

    @objc private func tick() {
        guard let scroll = box.view else { finish(); return }
        // За кадр — не больше 1/40 с хода (P1181, автор по видео 398:
        // «дёргается страничка „Сегодня“, когда её закрываешь»; по кадрам —
        // в начале хода экран замирал на кадр, и лист догонял прыжком).
        let now = CACurrentMediaTime()
        glideShown += min(1.0 / 40, max(0, now - glideLast))
        glideLast = now
        // Пружина без отскока: x(τ) = s − (s + (ωs − v₀)τ)·e^(−ωτ) —
        // в начале скорость пальца, в конце мягкая остановка.
        let tau = CGFloat(glideShown)
        let x = shift - (shift + (omega * shift - startSpeed) * tau) * exp(-omega * tau)
        if glideShown >= length || (tau > 0.1 && abs(shift - x) < 0.5) {
            scroll.contentOffset.y = startOffset + shift
            finish()
            return
        }
        scroll.contentOffset.y = startOffset + x
    }

    /// Поставить место дня на `target` без хода.
    func place(_ target: CGFloat) {
        guard let scroll = box.view, seen, !driving else { return }
        scroll.contentOffset.y = slotTop - target
    }

    // MARK: - Покой у «Сегодня» по замеру места дня (P928)

    private struct Rest {
        var dir: Int
        /// Сколько ещё раз можно перейти к месту дня.
        var tries: Int
        /// Сколько ещё раз можно поправить ленту по свежему замеру.
        var fixes = 6
        /// Сколько кадров подряд место дня стоит в покое; пусто — не стоит.
        var calm: Int?
        /// Сколько кадров уже ждём — предохранитель: дольше десяти секунд
        /// кадровый счёт не живёт.
        var ticks = 0
        var then: [() -> Void]
    }
    private var restWant: Rest?
    private var restLink: CADisplayLink?
    /// Кадров без места дня.
    private var restIdle = 0
    /// Место дня замерено после последнего перехода к нему.
    private var slotFresh = true

    /// Лента в покой без хода. Место дня собрано — ставится сразу. Нет —
    /// лента сперва подводит его своим переходом, и дальше — по событиям
    /// (P928; вместо двух шагов по 0,35 с): пришёл свежий замер места дня —
    /// лента ставится в покой; два кадра ничто его не оспорило — встала.
    /// Места нет восемь кадров — переход ещё раз (ленивая стопка ставит
    /// дальнее со второго раза, P906). Не нашлось вовсе — `then` всё равно
    /// выполняется: ждать его дольше некому.
    func settle(_ dir: Int, then: (() -> Void)? = nil) {
        if trusted, !driving, restWant == nil {
            place(restY(dir))
            then?()
            return
        }
        // Прежняя просьба ещё в пути — её «потом» не теряется.
        var want = restWant ?? Rest(dir: dir, tries: 6, then: [])
        want.dir = dir
        want.tries = 6
        want.fixes = 6
        want.calm = nil
        if let then { want.then.append(then) }
        restWant = want
        restIdle = 0
        if !trusted {
            slotFresh = false
            home?()
        }
        guard restLink == nil else { return }
        let made = CADisplayLink(target: self, selector: #selector(restTick))
        made.add(to: .main, forMode: .common)
        restLink = made
    }

    @objc private func restTick() {
        guard var want = restWant else {
            rested()
            return
        }
        want.ticks += 1
        guard want.ticks < 600 else {
            Trace.note("лента: покоя не дождались — по последнему замеру")
            giveUp(want.dir)
            return
        }
        // Места дня ещё нет, его замер старый или ленту ведёт ход — ждём.
        // Пока ведёт ход, попытки не тратятся: он кончится сам.
        guard let scroll = box.view, trusted, slotFresh, !driving else {
            want.calm = nil
            if !driving { restIdle += 1 }
            if restIdle >= 8 {
                restIdle = 0
                guard want.tries > 0 else {
                    Trace.note("лента: место дня так и не собралось — по последнему замеру")
                    giveUp(want.dir)
                    return
                }
                want.tries -= 1
                if !trusted || !slotFresh {
                    Trace.note("лента: места дня нет на экране — переход")
                    // Короткая лента могла и так стоять у дня: переход её не
                    // сдвинет, и замера не будет. На точку в сторону — и он
                    // придёт (P1437).
                    if want.tries < 4, let scroll = box.view { scroll.contentOffset.y += 1 }
                    home?()
                }
            }
            restWant = want
            return
        }
        let goal = restY(want.dir)
        let miss = (slotTop - scroll.contentOffset.y) - goal
        if abs(miss) > 0.5, want.fixes > 0 {
            want.fixes -= 1
            want.calm = nil
            restWant = want
            place(goal)
            return
        }
        let calm = (want.calm ?? -1) + 1
        want.calm = calm
        restWant = want
        if calm >= 1 { rested() }
    }

    /// Событий не дождались: лента встаёт по тому замеру, какой есть (если
    /// место дня собрано), и «потом» выполняется.
    private func giveUp(_ dir: Int) {
        if trusted { place(restY(dir)) }
        rested()
    }

    private func rested() {
        restLink?.invalidate()
        restLink = nil
        let then = restWant?.then ?? []
        restWant = nil
        slotFresh = true
        refresh()
        for act in then { act() }
    }

    /// День — заново по месту в ленте (P878): после замороженного хода.
    func refresh() {
        guard let scroll = box.view else { return }
        follow(scroll.contentOffset.y)
    }

    /// Лист «Сегодня» взяли за край (P1422, автор: «карточки прошлого уже
    /// стоят под сегодняшним днём, и день просто встаёт на своё место
    /// внизу… не тянет за собой подвижные карточки будущего»): лента разом
    /// встаёт так, как будет стоять открытой, — пока лист закрывает весь
    /// экран, этого не видно; дальше движется только лист.
    func stand(_ dir: Int) {
        place(restY(dir))
        Trace.note("тяга: картотека встала под листом, \(dir > 0 ? "прошлое" : "будущее")")
    }

    /// Место дня — на верх экрана, под день, без хода.
    func park() {
        if trusted, !driving { place(0) } else { home?() }
    }

    private func finish() {
        stop()
        driving = false
        let then = done
        done = nil
        then?()
    }

    /// Прерванный ход всё же договаривает своё: открыта лента или нет,
    /// тянут или нет — иначе это осталось бы висеть.
    func interrupt() {
        guard link != nil else { return }
        stop()
        driving = false
        let then = done
        done = nil
        then?()
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    /// Погасить разгон пальца (P892, автор: «хорошая функция»): картотека
    /// открылась, а палец ещё ведёт — прежде лента подхватывала остаток
    /// движения с разгоном и уезжала на недели вперёд (след проверки: до
    /// декабря). Текущее касание ленты обрывается, ход по инерции — тоже;
    /// листать дальше — новым движением.
    func quench() {
        guard let scroll = box.view else { return }
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        let pan = scroll.panGestureRecognizer
        if pan.state == .began || pan.state == .changed {
            pan.isEnabled = false
            pan.isEnabled = true
        }
    }

    /// Лента — в чистое состояние (P888): открыли день с карточки. Прежде
    /// после складывания лента иногда оставалась «замороженной» или в ходу,
    /// и открытую карточку было не закрыть ни вверх, ни вниз (видео автора).
    func reset() {
        // Карточка ещё садится — сперва досадить (P1447): `clear` ниже гасит
        // и шаги посадки, и её предохранитель, и картотека навсегда
        // оставалась «садится» — экран не отвечал на касания.
        landing.hurry?()
        stop()
        driving = false
        landing.clear()
        done = nil
        unseat()
        flight.stop()
    }

    /// Тяга кончилась или ход прерван: замеры снова ведут день.
    func release() {
        guard link == nil else { return }
        driving = false
    }
}

/// Ход по кадрам экрана (P926): от нуля до единицы за заданное время,
/// плавно в начале и в конце; последний шаг — ровно единица, и только за
/// ним — «кончил». Схема карточки и лист «Сегодня» едут им, а не ходом
/// SwiftUI с ответом «ход окончен»: на телефоне тот ответ приходил, когда
/// схема была ещё в пути, и карточка появлялась раньше неё — прыжок в
/// конце посадки (видео автора к 291). По следу автора ответ приходил
/// вовремя по часам, а на экране ход начинался позже: в миг закрытия экран
/// замирал на 0,15–0,2 с, пока проступала картотека. Поэтому время здесь
/// считается по показанным кадрам: замерший кадр хода не съедает, после
/// замирания схема продолжает с того же места, а не перескакивает.
final class Glide {
    private var link: CADisplayLink?
    /// Сколько хода уже показано и когда был прошлый кадр.
    private var shown: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var length: CFTimeInterval = 0.3
    private var step: ((CGFloat) -> Void)?
    private var done: (() -> Void)?

    var running: Bool { link != nil }

    /// Ход с быстрым началом и мягким концом (P1034): карточка выходит из
    /// гнезда энергично; иначе — плавное начало и конец.
    private var brisk = false
    /// Отдавать само время, от нуля до единицы: ход считает тот, кто едет
    /// (P1468), и первый кадр уже в счёт — движение не ждёт лишнего кадра.
    private var raw = false

    func run(_ length: CFTimeInterval, brisk: Bool = false, raw: Bool = false, step: ((CGFloat) -> Void)? = nil,
             then: @escaping () -> Void) {
        stop()
        self.brisk = brisk
        self.raw = raw
        self.length = max(0.01, length)
        self.step = step
        done = then
        shown = 0
        last = raw ? CACurrentMediaTime() : 0
        let made = CADisplayLink(target: self, selector: #selector(tick))
        made.add(to: .main, forMode: .common)
        link = made
    }

    func stop() {
        link?.invalidate()
        link = nil
        step = nil
        done = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        // За один кадр — не больше двух обычных: замирание хода не съедает.
        if last > 0 { shown += min(1.0 / 30, now - last) }
        last = now
        let t = CGFloat(min(1, shown / length))
        step?(raw ? t : brisk ? 1 - pow(1 - t, 3) : t * t * (3 - 2 * t))
        guard t >= 1 else { return }
        let then = done
        stop()
        then?()
    }
}

/// Карточка подскакивает и раскрывается (P1165, автор 3.12: «убрать
/// путешествие карточки к верхнему краю — пусть подскакивает вверх на
/// высоту корешка передней карточки, а потом с этого места раскрывается
/// вверх и вниз одновременно; так быстрее, и понятно, что происходит»;
/// отменяет полёт к верху и шторку вниз P1011, P1034). Как в P995, но
/// растёт не пустая схема (P1004), а сам лист: день открывается в миг
/// касания и стоит под карточкой окном с неё (`flight` от 0 до 1: первая
/// четверть — подскок на корешок, дальше окно растёт вверх и вниз до
/// целого листа). Контур `MorphFolder` переходит от карточки к листу,
/// снимок карточки на нём тает, и проступает верх дня.
final class Unfold: ObservableObject {
    /// Рамка карточки, с которой раскрывают (без полей ленты); `nil` —
    /// ничего не раскрывается. Пока раскрывается, картотеку под ней не
    /// трогают (P998).
    @Published private(set) var from: CGRect?
    /// Чья карточка уехала из гнезда: гнездо пустует, пока она в пути.
    @Published private(set) var hole: String?
    /// Снимок карточки, пока она летит; `nil` — не летит.
    @Published private(set) var card: UIImage?
    /// Во сколько раз лист шире карточки.
    private(set) var grow: CGFloat = 1
    /// Где верх листа: у будущего — под полоской «Сегодня» (P913).
    private(set) var top: CGFloat = 0
    /// Высота карточки, увеличенной до ширины листа.
    private(set) var height: CGFloat = 0
    /// Где на экране место дня — по нему рамка карточки переводится в окно.
    var area: CGRect = .zero
    /// Ход раскрытия: карточка в гнезде (0) — подскочила (`hop`) — лист (1).
    let flight = RiseMove()
    /// Снимки карточек, которые открывали (P1034): закрытый день садится
    /// обратно той же карточкой, а не другой картинкой.
    private(set) var pictures: [String: UIImage] = [:]
    /// Высота выреза под корешок следующей карточки внизу слева снимка
    /// (P1049): по ней вырезан и контур полёта.
    private(set) var notches: [String: CGFloat] = [:]
    /// Вырез летящей сейчас карточки.
    private(set) var notch: CGFloat = 0
    /// Карточку нажали, раскрытие — следующим кадром (P1468).
    var waiting = false

    /// Всё раскрытие, с; из него подскок — первая четверть хода.
    static let fly: Double = 0.42 * Motion.stretch
    static let hop: CGFloat = 0.25

    /// Раскрыть: день открывается сразу, карточка подскакивает на корешок
    /// и растёт вверх и вниз до листа, на ней проступает его верх. `open`
    /// вернул `false` — открыть нельзя (картотеку уже сменили): всё
    /// убирается. Нет окна или снимка — день открывается сразу.
    func start(from frame: CGRect, below: CGFloat? = nil, id: String, top: CGFloat, scroll: UIScrollView?,
               open: @escaping () -> Bool) {
        stop()
        guard area.width > 0, frame.width > 2 * Search.cardInset else { _ = open(); return }
        guard let shot = take(id, frame, below: below, from: scroll) else { _ = open(); return }
        let (picture, seen) = shot
        notch = notches[id] ?? 0
        self.top = top
        grow = area.width / seen.width
        height = seen.height * grow
        flight.p = 0
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            self.card = picture
            from = seen
            // Гнездо пустеет сразу; полосу под подскочившей карточкой
            // закрывает само окно — его низ не выше низа гнезда (P1233).
            hole = id
        }
        Trace.note(String(format: "карточка раскрывается с %.0f", seen.minY))
        let opened = CACurrentMediaTime()
        guard open() else { return stop() }
        // Сторож (P1220, автор по 406 на iPad: «зависший экран, не
        // реагирует ни на касание, ни на свайп» — лист застыл
        // недораскрытым): пока карточка летит, картотека под ней не берёт
        // касаний. Ход не дошёл до конца за двойное время — лист
        // раскрывается разом, экран снова слушается.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fly * 2 + 0.5) { [weak self] in
            guard let self, self.card === picture else { return }
            Trace.note("карточка не долетела — раскрыта разом")
            self.stop()
        }
        // Ход — со следующего кадра, когда день уже построен (P1020).
        NextFrame.run { [weak self] in
            guard let self, self.card === picture else { return }
            DeckTrail.mark(String(format: "день под карточкой построен за %.2f с", CACurrentMediaTime() - opened))
            let began = CACurrentMediaTime()
            self.flight.glide.run(Self.fly, step: { [weak self] p in
                guard let self else { return }
                self.flight.p = p
            }, then: { [weak self] in
                guard let self, self.card === picture else { return }
                DeckTrail.mark(String(format: "карточка раскрылась за %.2f с", CACurrentMediaTime() - began))
                self.stop()
                Trace.note("карточка раскрылась")
            })
        }
    }

    /// Что видно от карточки: рамка без полей ленты по бокам (P1034: в снимок
    /// попадал стол) и где внутри неё начинается корешок следующей.
    ///
    /// Сколько карточки видно — до верха следующей, какой она стоит на экране
    /// (P1044, автор по 346: «должна вылезать из гнезда ровно такой, какая
    /// есть»). Следующая закрывает карточку только корешком слева, а справа
    /// от него карточка видна ещё на высоту корешка (P1047): видимое — до
    /// верха тела следующей, а её корешок вырезается. Следующей нет — вся.
    static func visible(_ frame: CGRect, below: CGFloat?) -> (seen: CGRect, next: CGFloat?) {
        let card = frame.insetBy(dx: Search.cardInset, dy: 0)
        var visible = card.height
        var next: CGFloat?
        if let below {
            let lip = max(below - card.minY, Search.tabHeight + 8)
            visible = min(visible, lip + Search.tabHeight)
            if lip < visible { next = lip }
        }
        return (CGRect(x: card.minX, y: card.minY, width: card.width,
                       height: max(Search.tabHeight + 8, visible)), next)
    }

    /// Снять карточку — только из самой ленты (P1468): «Сегодня», лупа и
    /// шестерёнка лежат над лентой и на снимок не попадают. Прежде снимали
    /// кусок экрана, и они летели вместе с карточкой (видео автора 29.12).
    func take(_ id: String, _ frame: CGRect, below: CGFloat?, from scroll: UIScrollView?) -> (UIImage, CGRect)? {
        let (seen, next) = Self.visible(frame, below: below)
        guard seen.width > 0, let scroll, let window = scroll.window else { return nil }
        let rect = scroll.convert(seen.offsetBy(dx: area.minX, dy: area.minY), from: window)
        guard let raw = FoldUp.picture(rect, of: scroll) else { return nil }
        let picture = Self.cut(raw, next: next)
        pictures[id] = picture
        notches[id] = next.map { max(0, seen.height - $0) } ?? 0
        return (picture, seen)
    }

    /// Снимок карточки — по её контуру: вокруг корешка и по бокам ничего.
    /// `next` — где в снимке начинается корешок следующей карточки: он
    /// вырезается, видимое справа от него остаётся (P1047).
    static func cut(_ image: UIImage, next: CGFloat? = nil) -> UIImage {
        let size = image.size
        let shape = Search.card
        let outline = shape.path(in: CGRect(origin: .zero, size: size))
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.addPath(outline.cgPath)
            if let next {
                // Чёт-нечет: где следующая лежит поверх — вырезано.
                let lower = shape.path(in: CGRect(x: 0, y: next, width: size.width,
                                                  height: size.height + Search.tabHeight))
                context.cgContext.addPath(lower.cgPath)
                context.cgContext.clip(using: .evenOdd)
            } else {
                context.cgContext.clip()
            }
            image.draw(at: .zero)
        }
    }

    /// Прервать или закончить: лист целиком, снимка нет, гнездо на месте.
    func stop() {
        flight.glide.stop()
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            if card != nil { card = nil }
            if from != nil { from = nil }
            if hole != nil { hole = nil }
        }
    }
}

/// Закрытие — пара раскрытию, одним ходом (P1468, автор: «сделай одним ходом
/// без вставки в гнездо»; отменяет остановку над гнездом P1167): лист
/// продолжает движение пальца, сходится сверху и снизу к карточке и мягко
/// останавливается сразу на её месте. Запись растворяется в начале пути, на
/// чистой бумаге проступает карточка. Летит снимок самого листа (`band`),
/// без того, что лежит поверх; пока он летит, лист скрыт (`gone`).
final class FoldUp: ObservableObject {
    /// Где верх листа, пока он сворачивается; `nil` — лист идёт за лентой.
    @Published var at: CGFloat?
    /// Снимок полосы — летит вместо схемы.
    @Published var band: UIImage?
    /// Где сейчас летящая карточка и какая доля пути пройдена. Здесь, а не у
    /// ленты: за каждым кадром полёта следит только сам полёт.
    struct Move: Equatable {
        var rect: CGRect
        var p: CGFloat
    }
    @Published var move: Move?
    /// Снимок листа, готовый к полёту, — с начала тяги (P1468).
    var sheet: UIImage?
    /// Чья карточка уже снята за эту тягу.
    var snapped: String?

    /// Лист скрыт: летит полоса.
    @Published var gone = false
    /// Полоса долетела — её сменила сама карточка (P1018, P1034).
    @Published var fading = false
    /// Снимок карточки этого дня (P1034): проступает на полосе в полёте,
    /// и в гнездо садится та же карточка; `nil` — день открыт не с карточки.
    var card: UIImage?
    /// Ширина карточки в ленте: к ней полоса сужается.
    var cardWidth: CGFloat = 0
    /// Вырез под корешок следующей у снимка карточки (P1049).
    var notch: CGFloat = 0

    /// Весь полёт — от листа до места (P1468).
    static let flight: Double = 0.42 * Motion.stretch

    /// Ход без остановок: `t` — доля времени, `slope` — с какой скоростью
    /// начать (0 — с места, 1 — с средней скоростью пути, меньше нуля — палец
    /// вёл в другую сторону: чуть проехать туда и плавно повернуть). К концу
    /// — всегда мягкая остановка.
    static func course(_ t: CGFloat, slope: CGFloat) -> CGFloat {
        let t = min(1, max(0, t))
        return slope * t * (1 - t) * (1 - t) + t * t * (3 - 2 * t)
    }

    /// С какой скоростью начать путь `way`, если палец отпустил лист на
    /// `push` точках в секунду. Не больше 2,6 — дальше ход перелетел бы.
    static func slope(push: CGFloat, way: CGFloat, time: Double) -> CGFloat {
        guard abs(way) > 1 else { return 0 }
        return min(2.6, max(-0.25, push * CGFloat(time) / way))
    }

    /// Снимки прошлой тяги больше не нужны.
    func forget() {
        sheet = nil
        snapped = nil
    }

    func clear() {
        if at != nil { at = nil }
        if band != nil { band = nil }
        if gone { gone = false }
        if fading { fading = false }
        if move != nil { move = nil }
        forget()
        card = nil
        cardWidth = 0
        notch = 0
    }

    /// Снимок листа дня целиком — только его самого (P1468), без «Сегодня»,
    /// шестерёнки и картотеки вокруг.
    static func page() -> UIImage? {
        guard let view = EdgePull.page else { return nil }
        var whole = view.bounds
        // Вместе с бумагой под нижней строкой: у листа, утянутого вверх, она
        // видна.
        whole.size.height += DayPage.under
        return picture(whole, of: view)
    }

    /// Снимок части вида; `rect` — в его собственных точках.
    static func picture(_ rect: CGRect, of view: UIView) -> UIImage? {
        guard let window = view.window, rect.width > 0, rect.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.opaque = false
        var drawn = false
        let image = UIGraphicsImageRenderer(bounds: rect, format: format).image { _ in
            drawn = view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        return drawn ? image : nil
    }
}

/// Насколько лист «Сегодня» лёг поверх открытого дня: от нуля до единицы.
/// Смотрит на него только сам этот лист — экран целиком не перерисовывается.
final class RiseMove: ObservableObject {
    @Published var p: CGFloat = 0
    let glide = Glide()
}

/// Посадка закрытой карточки: пока она летит, её место пустует (`away`),
/// долетела — на нём сама карточка (`done`). Ступени «над гнездом» и
/// «опускается» (P895, P1167) убраны: ход один (P1468).
final class Landing: ObservableObject {
    /// `lost` — карточки в ленте не нашлось: летящая тает у края (P928).
    enum Stage { case none, away, done, lost }
    @Published var id: String?
    @Published var stage: Stage = .none

    /// Номер посадки (P923): шаги прежней, прерванной посадки по нему
    /// узнают, что они уже не к месту.
    private(set) var run = 0
    /// Досадить разом — человек не стал ждать (нажал «Сегодня» или
    /// «Дневник», пока карточка садится).
    var hurry: (() -> Void)?

    func begin() -> Int {
        run += 1
        return run
    }

    func clear() {
        run += 1
        hurry = nil
        if id != nil { id = nil }
        if stage != .none { stage = .none }
    }
}

/// День едет за своим местом в ленте (P777). Смотрит только на ленту:
/// при её прокрутке пересчитывается один сдвиг, а не весь экран.
/// Лист «Сегодня» с экрана не уходит (P860, автор по 259): внизу остаётся
/// корешок с именем дня и датой, вверху — низ листа с тем же именем, датой
/// и днём недели (P896, вместо кольца P876). Касание или тяга — в день.
struct FollowRibbon: ViewModifier {
    @ObservedObject var ribbon: Ribbon
    /// Лист сворачивается вверх (P1015) — стоит, где его отпустили.
    @ObservedObject var fold: FoldUp
    let live: Bool

    func body(content: Content) -> some View {
        let off = Self.off(ribbon, fold: fold, live: live)
        content
            // Ниже своей бумаги лист ничего не показывает (P1124, P1131).
            // Низ листа — его собственный (P1352): тронутый вверх лист сам
            // короче (`SheetLift`) — та же бумага, бока до скруглённых углов
            // и затёртый низ. Прежде его обрезали ровной чертой на
            // скругление выше низа бумаги (P1184), и у «Сегодня» под ней
            // рисовалась отдельная полоска с краем (P1238, P1344, P1347) —
            // «низ из нескольких слоёв», а у прошлого и будущего — голый срез.
            // Широкая — чтобы не обрезать то, что выходит за бока листа.
            .mask(alignment: .top) {
                Rectangle().frame(width: 10_000,
                                  height: max(0, Self.paper(off, height: ribbon.height)))
            }
            .onChange(of: off < 0, initial: true) { _, now in SheetLift.shared.set(now) }
            .onChange(of: Self.cover(off, ribbon: ribbon), initial: true) { _, now in SheetVeil.shared.set(now) }
            .offset(y: off)
            // Лист всегда поверх картотеки (P860, вместо ухода под неё за
            // верхней четвертью P831): карточки будущего выходят из-под его
            // низа, а он остаётся у верха.
            .zIndex(1)
    }

    /// Где лист сейчас. Отпущенный лист складывается с того места, где его
    /// отпустили (P1015): с первого же кадра, ещё до того, как посадка его
    /// запомнит.
    static func off(_ ribbon: Ribbon, fold: FoldUp, live: Bool) -> CGFloat {
        let y = live || ribbon.deck.isLanding ? ribbon.y : 0
        return fold.at ?? shown(y, height: ribbon.height, stick: ribbon.stick)
    }

    /// Сколько бумаги листа видно сверху вниз (P1131): в покое — с запасом
    /// под калькой (`reach`), стоит листу тронуться вверх — ровно до низа
    /// полоски «Сегодня» (`under`), и низ у листа один — эта полоска с
    /// затёртым краем (P1238, автор по видео 408: «нижняя кромка производит
    /// странные манипуляции, слои один заменяют другого»; отменяет уход
    /// запаса по ходу P1179). Прежде запас уходил за первые 90 точек, а
    /// полоска проступала поверх ровного среза — на старой бумаге было
    /// видно, как ровный край сменяется затёртым и под ним торчит бумага.
    /// Срез в миг трогания — за низом экрана: под нижней строкой.
    static func paper(_ off: CGFloat, height: CGFloat) -> CGFloat {
        guard height > 0 else { return 100_000 }
        return height + (off < 0 ? DayPage.under : DayPage.reach)
    }

    /// Насколько закрыто нижнее поле листа «Сегодня» (P1352): у верха
    /// экрана на нём надпись, и запись под ней скрыта. Закрывается за
    /// последние `SheetVeil.span` точек пути к верху; у не сегодняшнего
    /// листа — никогда.
    static func cover(_ off: CGFloat, ribbon: Ribbon) -> CGFloat {
        guard off < 0, ribbon.stick, ribbon.height > 0 else { return 0 }
        let left = off - TodaySpot.sheetHigh(ribbon.height)
        let shut = min(1, max(0, 1 - left / SheetVeil.span))
        return (shut * 50).rounded() / 50
    }

    /// Сколько листа видно внизу: корешок с именем дня и датой (P860).
    /// Край листа справа от корешка — вровень с верхом нижней строки
    /// (P1296, автор по 423: «лист возвышается ступенькой над строкой —
    /// меньше шума»): прежде над строкой стояла полоса листа в 9 точек.
    static var peekBottom: CGFloat { DayPage.folder.tabHeight - 5 }
    /// Сколько низа листа видно вверху (P896; крупнее прежних 44 точек P860):
    /// помещаются «Сегодня», дата и день недели.
    static let peekTop: CGFloat = 56
    /// Где начинается лист будущего дня: встык к низу полоски «Сегодня»
    /// (P1107, автор: «карточка будущего на полмиллиметра-миллиметр заходит
    /// под „Сегодня“ — будет мешать нажимать на три точки»; прежде заходила
    /// под неё на 8 точек, P896).
    static let futureTop: CGFloat = peekTop
    /// Зазор между полоской «Сегодня» и первой карточкой будущего в
    /// картотеке (P1317, снимок автора по 434: дата завтрашней карточки
    /// наполовину под полоской). Только в ленте: место дня, покой листа и
    /// закрытие будущего дня считаются, как прежде (через них сломалась
    /// первая попытка P1311). Встык (P1367, снимок автора по 453: «между
    /// „Сегодня“ и завтрашней карточкой большая щель»): 8 точек давали
    /// на телефоне видимую щель стола.
    static let futureGap: CGFloat = 0

    /// Где лист «Дня», когда его место в ленте на `y`. Вниз (прошлое) —
    /// вместе с местом, пока над нижним краем не останется один корешок
    /// (P860). Вверх (будущее): лист чуть обгоняет место — завтрашняя
    /// карточка выходит из-под него (P831), — пока у верха не останется
    /// полоска его низа (P896, вместо ухода за верх по кольцу P876).
    /// Не сегодняшний лист (`stick` — нет) у края не останавливается (P863).
    static func shown(_ y: CGFloat, height: CGFloat, stick: Bool = true) -> CGFloat {
        guard height > 0 else { return y }
        if y >= 0 { return stick ? min(y, TodaySpot.sheetLow(height)) : y }
        let swap = -0.75 * height
        let ahead = y >= swap ? y - Search.overlap * (y / swap) : y - Search.overlap
        guard stick else { return ahead }
        // Лист длиннее вниз на поле под надпись «Сегодня» (P907) — и на
        // столько же должен уйти выше, чтобы у верха осталась только эта
        // полоска (P912; в 285 лист торчал на сто точек, показывал шаги и
        // закрывал завтрашнюю карточку). Добавка набирается по ходу листа.
        // Добавка — до самой полоски (P1318): прежде она была меньше на
        // разницу поля и захода карточки (40 − 32), и в покое лист висел на
        // 8 точек ниже полоски сам по себе — открыли карточку, и «Сегодня»
        // подскакивало на миллиметр (видео автора по 434), а низ листа
        // закрывал дату завтрашней карточки.
        let rest = peekTop - height
        let extra = (DayPage.under - Search.overlap) * min(1, max(0, y / rest))
        return max(ahead - extra, TodaySpot.sheetHigh(height))
    }
}

/// Синий контур вокруг карточки (P1468, автор: «когда нажимается на закрытую
/// карточку, пусть мягко вспыхивает синий контур… потом гаснет, а карточка
/// раскрывается; не в ущерб скорости; когда закрывается — так же, чтобы глазу
/// было видно, куда встала»). Гаснет силами системы, а не приложения: пока
/// день под карточкой строится, вспышка не замирает.
final class CardGlow: ObservableObject {
    enum Kind { case tap, landed }
    struct Spot: Equatable {
        let id: Int
        /// Видимая часть карточки на экране раздела.
        let rect: CGRect
        /// Вырез под корешок следующей карточки.
        let notch: CGFloat
        let kind: Kind
    }
    @Published private(set) var spot: Spot?
    private var count = 0

    /// Тонкая линия и два мягких ореола вокруг неё: ширина и плотность
    /// (на десятую плотнее прежнего, P1469).
    static let strokes: [(width: CGFloat, alpha: Double)] = [(11, 0.132), (6, 0.22), (1.8, 0.825)]

    /// Верхняя и боковые кромки карточки (P1469, автор по 495: «нижняя
    /// кромка — это кромка следующей карточки»): бока кончаются там, где
    /// начинается следующая, — слева у её корешка, справа у плеча.
    static func rim(_ rect: CGRect, notch: CGFloat) -> Path {
        Search.card.crest(in: rect, foot: rect.maxY - notch)
    }

    func show(_ rect: CGRect, notch: CGFloat, _ kind: Kind) {
        count += 1
        spot = Spot(id: count, rect: rect, notch: notch, kind: kind)
        Trace.note(String(format: "контур: %@ на %.0f", kind == .tap ? "нажали" : "встала", rect.minY))
    }

    func clear() {
        if spot != nil { spot = nil }
    }
}

/// Место до поворота iPad (P1470). Экран меняет размер в несколько шагов, и
/// на занятом iPad они растягиваются на секунды: верно место до первого из
/// них. Прежде новый поворот отличали по часам — 0,6 с, — и медленный
/// запоминал место второй раз, уже с новой раскладки: картотека вставала на
/// другую карточку. Теперь оно держится, пока ленту не тронули.
struct TurnPlace<Place> {
    private var spot: Place?
    private var at: CFTimeInterval = -.infinity
    private var kept = false

    /// Запомнить место. `false` — тот же поворот, прежнее место в силе.
    mutating func keep(_ place: Place?, now: CFTimeInterval) -> Bool {
        if kept, now - at < 5 {
            at = now
            return false
        }
        guard !fresh(now) else { return false }
        at = now
        spot = place
        kept = true
        return true
    }

    /// Размер сменился только что — лента ещё встаёт.
    func fresh(_ now: CFTimeInterval) -> Bool { now - at < 0.6 }

    /// Куда вернуться; прошло пять секунд — уже никуда.
    func place(_ now: CFTimeInterval) -> Place? { now - at < 5 ? spot : nil }

    /// Ленту листают, открыли заново или ищут — места больше нет.
    mutating func forget() {
        spot = nil
        kept = false
    }
}
