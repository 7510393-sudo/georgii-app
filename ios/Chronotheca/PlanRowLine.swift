import EventKit
import SwiftUI
import UIKit
import CoreLocation
import UniformTypeIdentifiers

/// Дело подняли долгим нажатием и ведут пальцем (P362): вверх-вниз —
/// переставить, влево — удалить, вправо — перенести на другой день (P383;
/// прежде вправо было «сделано» — теперь это касание по номеру).
/// Ход пальца — от места, где дело подняли, по экрану.
enum Lift {
    case began
    case moved(CGSize)
    case ended(CGSize)
    case cancelled
}

/// Строка дела.
///
/// Одна и та же вещь рисует и открытую страницу, и соседние: разойдутся хоть
/// на точку — при перелистывании строки прыгнут. Правка включается ключами,
/// вид от этого не меняется.
struct PlanRowLine: View {

    let number: Int
    let row: PlanRow
    var faded = false
    var bellColor: Color = Look.inkFaint
    /// Событие Календаря (P376): полоска цвета его календаря у номера.
    var stripe: Color? = nil

    var text: Binding<String>?
    var typing = false

    var onTime: (() -> Void)?
    var onBell: (() -> Void)?
    /// Касание по номеру — сделано или снова не сделано (P383).
    var onCheck: (() -> Void)?
    /// Правка названия кончилась.
    var onDone: () -> Void = {}
    /// «Ввод» в названии: ввод переходит к делу ниже.

    /// Долгое нажатие на дело — на текст или на номер — поднимает его, и
    /// дальше его ведут пальцем (P362). Отклик — сразу, как нажатие стало
    /// долгим, а не когда палец убрали (P361).
    var onLift: ((Lift) -> Void)?
    /// «⋯» у дела, которое сейчас пишут (P1113, вариант C) — меню дела.
    var onMenu: (() -> Void)? = nil

    /// Дело поднято (P362): контур синий и ярче (P374).
    var lifted = false
    /// Пустая плашка следующего дела (P406): всё бледное, номер — обычной
    /// яркости.
    var ghost = false
    /// Прошедший день (P421): плашка цвета подложки, без кромки и блика —
    /// от неё остаётся только тень.
    var past = false
    /// Дело отвели вбок на столько (P362, P383): под ним открывается
    /// подложка «Удалить» или «На другой день» — той же высоты, что синяя
    /// рамка, на самой записи (P962), а не во всю строку с пустой клеткой.
    var swipe: CGFloat = 0
    /// Подпись подложки слева: у дела — «Удалить», у события — «Убрать».
    var swipeWord = T("Удалить", "Delete")

    /// Высота строки без подробностей. По ней считается перестановка.
    /// Две клетки листа, а не три (P465): четыре дела занимали полэкрана,
    /// дневник уезжал вниз.
    static let height: CGFloat = PageTexture.cell * 2

    // MARK: - Мера строки
    //
    // Ширины головы заданы числами, а не меряются по содержимому: ровно на
    // ширину головы отступает первая строка названия, и разойдись они хоть
    // на точку — название наползёт на колокольчик или отскочит от него.

    /// Квадратики головы — в клетку листа (P797): на точку внутри клетки с
    /// каждой стороны.
    /// С плашкой по линиям (P1119, автор: «верхняя граница времени — по
    /// верхнему контуру плашки») — ровно в клетку: верх и низ квадратиков
    /// на краях плашки.
    /// Клетки головы — ровно по клеткам листа (P1171): номер — одна
    /// клетка, время — три. Верх и низ панелек — на контуре плашки дела
    /// (P1173, автор по 396: «контур времени и номера не совпадает с
    /// контуром дела»); по бокам — отступ `boxInset`
    /// с каждой стороны. Прежде время было 64 точки после промежутка 8
    /// и ложилось поперёк вертикалей.
    static let badgeWidth: CGFloat = PageTexture.cell
    static let timeWidth: CGFloat = PageTexture.cell * 3
    static let boxInset: CGFloat = 1.5
    /// Низ клетки головы — на столько выше черты письма (P1171): квадратики
    /// стоят в клетке, буквы названия — ниже их (P1162 опустил буквы на 2,
    /// а с ними съехали и квадратики).
    static let boxAbove: CGFloat = PlanTitle.above + 2
    /// Место за временем (P874): полторы клетки. В первой — колокольчик,
    /// если напоминание есть; нет — клетка пустая. Своего квадратика у
    /// колокольчика больше нет.
    static let bellWidth: CGFloat = PageTexture.cell * 1.5
    /// Отступ плашки от краёв листа (P1159; было 10): плашка — целое
    /// число клеток, и оба её края стоят на вертикалях клетки, которая
    /// сдвинута как раз на этот отступ (`PageTexture.gridX`). Прежде клетка
    /// шла от края листа, а плашка — с отступа 10, и 22 не делило ширину
    /// экрана: края плашки ложились между линиями. Строки плана во всю
    /// ширину листа, лист — во всю ширину экрана.
    static let side: CGFloat = inset(width: UIScreen.main.bounds.width)
    /// Сколько клеток помещается при отступе не меньше 8, остаток —
    /// поровну на оба края (8–19 точек на разных iPhone).
    static func inset(width: CGFloat) -> CGFloat {
        let cells = ((width - 16) / PageTexture.cell).rounded(.down)
        return (width - cells * PageTexture.cell) / 2
    }

    /// Насколько плашка поднятого дела выходит над записью и под неё (P957).
    static let plateRoom: CGFloat = 9
    /// Высота площадки для пальца у номера и времени (P465).
    static let reach: CGFloat = 44

    /// Голова строки: номер, время.
    static let headWidth = badgeWidth + timeWidth

    /// Отступ первой строки названия: через полторы клетки за временем (P874).
    static let indent = headWidth + bellWidth

    /// Откуда идут строки ниже первой: из-под времени, правее номера
    /// (P1115). Номера остаются столбиком — за них дело берут.
    static let wrap = badgeWidth + boxInset + 2

    /// Дело сейчас держат за номер. Сбрасывается и тогда, когда жест
    /// оборвался сам, — тогда дело опускается на место.
    @GestureState private var holding = false
    /// Подъём уже объявлен — второй раз не объявлять.
    @State private var told = false

    var body: some View {
        // Строка — целое число клеток листа (плашка поднятого дела — на
        // самой записи, P957); строки ложатся на линии клетки (P413).
        GridSnap(top: true) {
        VStack(alignment: .leading, spacing: 2) {
            // Голова стоит поверх отступа первой строки названия (P177);
            // остальные строки — из-под времени (P1115).
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                ZStack(alignment: Alignment(horizontal: .leading,
                                            vertical: .firstTextBaseline)) {
                    title.opacity(ghost ? 0 : 1)
                    head
                }
                // Место под «⋯» — без высоты: кнопка выше строки письма и
                // в ряду сдвигала всё дело с линий клетки (P1117; так было
                // в 377).
                Color.clear.frame(width: Self.menuSize, height: 1)
            }
        }
        // «⋯» — всегда в правом нижнем углу плашки (P1120): в клетке
        // последней строки, у правого края.
        .overlay {
            GeometryReader { g in
                menuButton.position(
                    x: g.size.width - Self.menuSize / 2 + 3,
                    y: Self.lines(g.size.height) * PageTexture.cell
                        - PlanTitle.lead - PageTexture.cell / 2)
            }
        }
        // Корешка «Детали» справа нет — название идёт до контура (P408).
        // Плашка уже с боков — и содержимое отступает вместе с ней (P413).
        .padding(.trailing, Self.side + 4)
        // Левый край номера — на левом крае плашки (P1119; было 18).
        .padding(.leading, Self.side)
        // Плашка — только у поднятого дела (P793), и ложится на саму
        // запись, поровну над ней и под ней (P957): прежде она шла во всю
        // высоту строки, где нижняя клетка — пустой просвет, и запись
        // оказывалась прижата к верху рамки.
        .background { contour }
        .background { plate }
        .background { swipePlate }
        // Строчка письма — на линии клетки (P795): сверху ровно столько,
        // чтобы низ букв лёг на первую линию; строка в одну строчку — две
        // клетки, вторая — просвет до следующего дела.
        .padding(.top, PlanTitle.lead)
        // Снизу — на столько больше, на сколько строчка поднята над линией
        // (P1118): дело остаётся в две клетки, пустая — между делами.
        .padding(.bottom, 2 + PlanTitle.above - 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Сделанное дело (P383): текст и кнопки бледнеют, а номер остаётся
    /// ярким и перечёркнут косой чертой — по нему видно, что отмечено и
    /// куда нажать, чтобы снять отметку.
    // Пустая плашка — ярче прежнего (P465: на 0,3 подсказка не читалась).
    private var dim: Double { ghost ? 0.55 : (row.done ? 0.42 : 1) }

    /// Дело пишется прямо по клетке листа, без жёлтой плашки (P793, вместо
    /// плашек P374, P413, P415, P421, P678): лист дня не похож на стопку
    /// карточек над и под ним. Плашка появляется, только пока дело подняли
    /// и несут (P362), — синей рамкой, чтобы было видно, что в руке.
    @ViewBuilder private var contour: some View {
        if lifted {
            let shape = RoundedRectangle(cornerRadius: 9)
            shape
                .fill(past ? Ru.pastTint : Look.plateLight)
                .overlay(shape.strokeBorder(Look.glow, lineWidth: 3.25))
                .shadow(color: Look.glow.opacity(0.9), radius: 5)
                .padding(.horizontal, Self.side)
                .padding(.vertical, -Self.plateRoom)
                .allowsHitTesting(false)
        }
    }

    /// «⋯» — у каждого дела всегда (P1116), в правом нижнем углу (P1120; автор:
    /// «ничто не должно менять размер и место; три точки — всегда, в
    /// неактивном состоянии полупрозрачные»; вместо «⋯» строкой ниже у
    /// одного правимого дела P1113). Место под неё есть и у пустой строки
    /// следующего дела — ширина названия одна у всех строк и страниц (P114).
    private var menuButton: some View {
        Button { onMenu?() } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Look.inkSoft)
                .frame(width: Self.menuSize, height: Self.menuSize)
                .background(Circle().fill(Look.inkFaint.opacity(0.18)))
                // Кружок в клетку, а палец ловится шире (P1118).
                .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
        // Только у дела, которое пишут (P1141, автор: «⋯ у каждого дела —
        // перегружено»; отменяет «⋯ всегда, полупрозрачная» P1116): место
        // под неё держится всегда, проступает и тает без скачка.
        .opacity(!ghost && typing && onMenu != nil ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: typing)
        .allowsHitTesting(!ghost && typing && onMenu != nil)
        .accessibilityLabel(T("Действия дела", "Task actions"))
    }

    /// В клетку, как номер и время (P1118): плашка теперь высотой в клетку.
    static let menuSize: CGFloat = PageTexture.cell - 2
    /// «⋯» — серединой на середине букв первой строки, а не на её верху.
    /// Сколько клеток занял текст дела: по ним — плашка и место «⋯».
    static func lines(_ height: CGFloat) -> CGFloat {
        max(1, ((height + PlanTitle.lead) / PageTexture.cell).rounded())
    }

    /// Плашка дела (P1113, вариант C; автор: «человек не понимает, что
    /// запись в плане — одна общая плашка»; частично отменяет «дело — прямо
    /// по клетке, без плашки» P793): лёгкая заливка светлее бумаги
    /// (P1117; прежде темнее), растёт с текстом. Кромка — у всех (P1116); дело, которое пишут, —
    /// только другого цвета, без тени и без перемены размера.
    /// Поднятое — синей рамкой, как прежде (`contour`).
    @ViewBuilder private var plate: some View {
        if !lifted && !ghost {
            // Края — по линиям клетки (P1118, автор: «линии плашек должны
            // соответствовать горизонтальным линиям разлиновки»): от линии
            // над первой строкой до линии под последней. Пустая клетка
            // между делами остаётся бумагой. Строк столько, сколько клеток
            // занял текст; верх записи — на `PlanTitle.lead` ниже линии.
            GeometryReader { g in
                let lines = Self.lines(g.size.height)
                let shape = RoundedRectangle(cornerRadius: 6)
                shape
                    .fill(Look.planPlate(typing ? 1 : (row.done ? 0.35 : 0.6)))
                    .overlay(shape.strokeBorder(Look.inkFaint.opacity(typing ? 0.9 : 0.65), lineWidth: 0.75))
                    .frame(width: max(0, g.size.width - Self.side * 2), height: lines * PageTexture.cell)
                    .offset(x: Self.side, y: -PlanTitle.lead)
            }
            .animation(.easeOut(duration: 0.2), value: typing)
            .allowsHitTesting(false)
        }
    }

    /// Подложка под отведённым вбок делом (P962). Строка едет за пальцем
    /// вместе со своим фоном, а подложка должна стоять — поэтому она
    /// сдвинута обратно на тот же ход.
    @ViewBuilder private var swipePlate: some View {
        if swipe != 0 {
            PlanView.swipeBack(swipe, left: swipeWord)
                .padding(.vertical, -Self.plateRoom)
                .offset(x: -swipe)
        }
    }

    /// Номер: коснуться — сделано (P383), подержать — поднять дело и вести
    /// (P362). Один простой жест, который сам отличает касание от долгого
    /// нажатия по времени и ходу пальца (P410). Прежде это были два жеста,
    /// один «исключительно перед» другим (P394); на общей странице плана и
    /// дневника касание до номера перестало доходить.
    private var handle: some Gesture {
        // Ход пальца меряется по экрану, а не по самому номеру: номер едет
        // вместе с делом, и мерка от него дёргала бы дело взад-вперёд
        // (решение P195).
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($holding) { _, state, _ in state = true }
            .onChanged { value in
                if pressStart == nil {
                    pressStart = Date()
                    let wait = DispatchWorkItem {
                        guard !told else { return }
                        told = true
                        onLift?(.began)
                    }
                    pressTimer = wait
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdTime, execute: wait)
                }
                if told {
                    onLift?(.moved(value.translation))
                } else if hypot(value.translation.width, value.translation.height) > 10 {
                    // Повели, не подержав, — ни касания, ни подъёма.
                    pressTimer?.cancel()
                }
            }
            .onEnded { value in
                pressTimer?.cancel()
                pressTimer = nil
                let quick = Date().timeIntervalSince(pressStart ?? .distantPast) < Self.holdTime
                pressStart = nil
                if told {
                    told = false
                    onLift?(.ended(value.translation))
                } else if quick, hypot(value.translation.width, value.translation.height) <= 10 {
                    onCheck?()
                }
            }
    }

    /// Сколько держать номер, чтобы дело поднялось.
    private static let holdTime: TimeInterval = 0.35

    /// Когда палец лёг на номер и отложенный подъём дела.
    @State private var pressStart: Date?
    @State private var pressTimer: DispatchWorkItem?

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            badge
            // Пустая строка следующего дела — только бледный номер (P797):
            // время и подсказка появляются, когда по ней коснулись и дело
            // завелось.
            time.opacity(ghost ? 0 : 1).allowsHitTesting(!ghost)
            bell.opacity(ghost ? 0 : 1).allowsHitTesting(!ghost)
        }
        // Клетки головы — ровно в клетку листа (P1171): по снимку CI они
        // стояли на 2 точки ниже. Поднять их через линию письма нельзя —
        // квадратики стали бы выше названия и раздвинули строку вниз;
        // сдвиг рисунка места в строке не меняет.
        .offset(y: -Self.headRaise)
    }

    /// На сколько голова поднята над своим местом в строке (P1171).
    static let headRaise: CGFloat = 2

    // MARK: - Части строки

    /// Номер в выпуклом квадратике: за него, как и за текст, дело берут
    /// долгим нажатием (P362).
    private var badge: some View {
        face
        // Номер — рукоять, а не текст: касание по нему не ставит курсор
        // в строку (решение P167), а отмечает дело сделанным (P383).
        // Попасть можно и чуть мимо квадратика: площадка для пальца — 44
        // в высоту, как советует Apple (P465); рисунок прежний.
        .contentShape(Rectangle().size(width: PlanRowLine.badgeWidth,
                                       height: PlanRowLine.reach)
                                 .offset(y: -(PlanRowLine.reach - PlanRowLine.badgeWidth) / 2))
        .accessibilityAction { onCheck?() }
        .accessibilityLabel(row.done ? T("Дело \(number): сделано", "Task \(number): done")
                                     : T("Дело \(number)", "Task \(number)"))
        .accessibilityAddTraits(onCheck != nil ? .isButton : [])
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - PlanRowLine.boxAbove }
        .highPriorityGesture(onLift != nil || onCheck != nil ? handle : nil)
        // Жест оборвался сам (палец увела прокрутка) — дело опускается.
        .onChange(of: holding) { _, now in
            guard !now else { return }
            DispatchQueue.main.async {
                pressTimer?.cancel()
                pressTimer = nil
                pressStart = nil
                guard told else { return }
                told = false
                onLift?(.cancelled)
            }
        }
    }

    private var face: some View {
        Text("\(number)")
            .font(Look.mono(14))
            .foregroundStyle(Look.inkSoft)
            .frame(width: PlanRowLine.badgeWidth - PlanRowLine.boxInset * 2,
                   height: PlanRowLine.badgeWidth)
            .modifier(Panel())
            // Событие Календаря — подчёркнуто снизу цветом своего
            // календаря (P381; прежде — полоской слева).
            .overlay(alignment: .bottom) {
                if let stripe {
                    Capsule().fill(stripe).frame(width: 16, height: 3).padding(.bottom, 3)
                }
            }
            .overlay {
                if row.done { Strike().stroke(Look.ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round)) }
            }
            // У пустой плашки следующего дела и номер бледный (P417; прежде
            // — обычной яркости, P406).
            .opacity(ghost ? 0.55 : 1)
            .padding(.horizontal, PlanRowLine.boxInset)
    }

    private var time: some View {
        Button { onTime?() } label: {
            // 12 или 24 часа — как выбрано (P602); в файле — «21:30».
            Text(row.time.map(Clock.show) ?? "--:--")
                // «9:00 AM» на два знака длиннее «09:00» — мельче, чтобы
                // плашка не росла (по ней отсчитан отступ названия).
                .font(Look.mono(row.time != nil && Clock.twelve ? 12.5 : 16))
                .tracking(row.time == nil ? 0.6 : 0)
                // Время — всегда одна строка. «--:--» с разрядкой не
                // умещалось в отведённую ширину и переносилось надвое:
                // на странице оставался висеть один прочерк.
                .lineLimit(1)
                .minimumScaleFactor(Clock.twelve ? 0.6 : 0.8)
                .foregroundStyle(row.time == nil || faded ? Look.inkFaint : Look.inkSoft)
                // Время — на такой же панельке, как номер (P374), вместо
                // прежней пунктирной черты. Ширина задана числом: по ней
                // считается отступ названия, и она не должна зависеть от
                // того, назначено время или нет.
                .frame(width: PlanRowLine.timeWidth - PlanRowLine.boxInset * 2,
                       height: PlanRowLine.badgeWidth)
                .modifier(Panel())
                .padding(.horizontal, PlanRowLine.boxInset)
                // Площадка для пальца — 44 в высоту (P465).
                .contentShape(Rectangle().size(width: PlanRowLine.timeWidth,
                                               height: PlanRowLine.reach)
                                         .offset(y: -(PlanRowLine.reach - PlanRowLine.badgeWidth) / 2))
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - PlanRowLine.boxAbove }
        }
        // Окошко времени есть у каждого дела, и пустое — с бледным «--:--»
        // (P1171, отменяет P1141: автор — «окошечко должно быть даже пустое»).
        .opacity(dim)
        .buttonStyle(.plain)
        // Не .disabled: система рисует выключенную кнопку бледнее, и время
        // на соседней странице выцветало, а после поворота «загоралось».
        // Вид не должен зависеть от того, можно ли нажать (P130).
        .allowsHitTesting(onTime != nil)
    }

    /// Колокольчик — в клетке за временем, только если напоминание есть
    /// (P874); дело из серии — значок повтора там же (P359). Без них клетка
    /// пустая. Касание — то же окно «Время».
    private var bell: some View {
        Button { onBell?() } label: {
            ZStack {
                if row.bell != nil {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(bellColor)
                }
                if row.repeats != nil {
                    Image(systemName: "arrow.2.circlepath")
                        .font(.system(size: row.bell == nil ? 12 : 8, weight: .bold))
                        .foregroundStyle(Look.accent)
                        .offset(x: row.bell == nil ? 0 : 7, y: row.bell == nil ? 0 : 6)
                }
            }
            .frame(width: PageTexture.cell, height: PlanRowLine.badgeWidth)
            .frame(width: PlanRowLine.bellWidth, height: PlanRowLine.badgeWidth, alignment: .leading)
            .contentShape(Rectangle().size(width: PageTexture.cell,
                                           height: PlanRowLine.reach)
                                     .offset(y: -(PlanRowLine.reach - PlanRowLine.badgeWidth) / 2))
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - PlanRowLine.boxAbove }
        }
        .buttonStyle(.plain)
        .opacity(dim)
        .allowsHitTesting(onBell != nil)
        .accessibilityLabel(row.bell.map { T("Напомнить в \($0)", "Remind at \($0)") }
                                ?? T("Напоминание не назначено", "No reminder"))
    }

    /// Название — одно и то же поле и на открытой странице, и на соседних:
    /// соседняя лишь не правится. Строчка письма задана числом, одним и тем
    /// же, что бы ни было внутри (решение P171).
    private var title: some View {
        // Строки подробностей — продолжение названия тем же шрифтом (P652;
        // прежде — бледными строками под делом, P408).
        PlanTitle(text: text ?? .constant(row.fullTitle),
                  indent: Self.indent,
                  wrap: Self.wrap,
                  faded: faded,
                  editable: text != nil && typing,
                  typing: typing,
                  onDone: onDone,
                  onLift: onLift)
            .opacity(dim)
            .alignmentGuide(.firstTextBaseline) { _ in PlanTitle.baseline }
    }

}

/// Косая черта через номер сделанного дела (P383): снизу слева вверх
/// направо, с отступом от краёв панельки.
struct Strike: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let inset: CGFloat = 5
        p.move(to: CGPoint(x: r.minX + inset, y: r.maxY - inset))
        p.addLine(to: CGPoint(x: r.maxX - inset, y: r.minY + inset))
        return p
    }
}

/// Выпуклая панелька номера, времени и колокольчика (P364, P374). Контур —
/// заметной чертой, как у вкладок и корешка «Детали»: прежний, цвета
/// линовки, на бумаге было не разглядеть.
struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Look.chrome, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Look.inkFaint, lineWidth: 1))
            .shadow(color: .black.opacity(0.06), radius: 1, x: 1, y: 1)
    }
}
