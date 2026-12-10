import SwiftUI

// Детали настроек в духе тетради на голубой записке (P367).
//
// Кнопок три вида, и они различаются на глаз:
// — кружки-выбор: видны все варианты, выбранный закрашен синим;
// — кнопка действия в рамке, у всех одна ширина (P979): открывает окно
//   или листок, сама ничего не меняет.
// Нажимается только кнопка — название строки не меняет ничего. Прежде
// касание по строке молча перебирало варианты по кругу, и не было видно,
// что ещё бывает и что сейчас изменится.

/// Заголовок раздела: синим засечным, с чертой до края — как в тетради.
struct NoteSection: View {
    let title: String

    var body: some View {
        // Заголовок раздела — крупнее и без черты до края (P381): разделы
        // отделены воздухом и плашками строк, а не линиями.
        Text(title)
            .font(Look.serif(19, weight: .semibold))
            .foregroundStyle(Look.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }
}

/// Раздел настроек — жёлтый стикер на белом листе, с тенью (P600): строки
/// раздела на одном стикере, между ними тонкие черты, как в меню страницы.
/// Прежде каждая строка была отдельной белой плашкой на жёлтой записке —
/// десятки одинаковых плашек читались как анкета.
struct NoteCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.bottom, 4)
            // Тень — у простой фигуры под стикером, а не у содержимого
            // (P428, P488): так она не пересчитывается на каждом кадре выезда.
            .background(RoundedRectangle(cornerRadius: 8).fill(Look.sticker))
            // Тень — заранее нарисованная картинка (P675).
            .background(PaintedShadow(radius: 4, corner: 8, x: 2, y: 2, opacity: 0.16))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Look.stickerEdge, lineWidth: 0.8))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
    }
}

/// Строка настроек: название (и мелко — пояснение) и кнопки. Помещаются
/// в одну линию — стоят в линию; нет — кнопки уходят под название.
struct NoteRow<Trailing: View>: View {
    let title: String
    var detail: String? = nil
    var detailColor: Color = Look.inkSoft
    /// Кнопка всегда справа, подпись переносится (P485) — для строк, у которых
    /// подпись дополняется уже на открытом листке.
    var pinned = false
    /// Длинное пояснение — в окошке по значку «i», а не строками листка (P687).
    var info: String? = nil
    /// Ссылка в том же окошке (условия Погоды Apple).
    var infoLink: (title: String, url: URL)? = nil
    @ViewBuilder let trailing: () -> Trailing
    @State private var showingInfo = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if pinned, detail != nil {
                // Со второй строкой кнопка стоит справа всегда (P485): через
                // секунду после открытия листка к подписи добавлялся объём
                // памяти, строка переставала помещаться в ряд, и кнопка
                // прыгала влево и вниз. Теперь подпись сама переносится в
                // своём месте, а кнопка не двигается.
                HStack(alignment: .center, spacing: 8) {
                    label.frame(maxWidth: .infinity, alignment: .leading)
                    trailing().fixedSize()
                }
            } else {
                // Кнопки всегда у правого края, на одной вертикали (P600):
                // не помещаются рядом с названием — уходят строкой ниже, но
                // тоже вправо. Прежде они уходили влево, и в одном разделе
                // кнопки стояли то справа, то слева.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        label
                        Spacer(minLength: 4)
                        trailing()
                    }
                    VStack(alignment: .trailing, spacing: 6) {
                        label.frame(maxWidth: .infinity, alignment: .leading)
                        trailing()
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        // Окошко одно на строку: подпись в `ViewThatFits` строится дважды.
        .alert(title, isPresented: $showingInfo) {
            if let infoLink {
                Button(infoLink.title) { openURL(infoLink.url) }
            }
            Button(T("Закрыть", "Close"), role: .cancel) { }
        } message: {
            Text(info ?? "")
        }
        // Строки одного стикера-раздела разделены тонкой чертой (P600).
        .overlay(alignment: .top) {
            Rectangle().fill(Look.stickerEdge).frame(height: 0.8).padding(.horizontal, 12)
        }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Название — засечным, как записи и заголовки (P387).
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(Look.serif(16.5))
                    .foregroundStyle(Look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let info {
                    Button { showingInfo = true } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 15))
                            .foregroundStyle(Look.inkSoft)
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(T("Подробнее", "More"))
                }
            }
            if let detail {
                Text(detail)
                    .font(Look.sans(12.5))
                    .foregroundStyle(detailColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Кружки-выбор: все варианты на виду, выбранный закрашен.
struct Choice<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    /// Свой шрифт надписи варианта (выбор шрифта записи — каждое имя своим
    /// шрифтом, P690); `nil` — как у всех.
    var labelFont: ((Value, Bool) -> Font?)? = nil

    var body: some View {
        // Не помещаются в строку — переходят на следующую, а не уходят за
        // край записки (P383).
        Flow(spacing: 4, trailing: true) {
            ForEach(options.indices, id: \.self) { i in
                let (value, name) = options[i]
                let on = value == selection
                Button {
                    guard !on else { return }
                    Feel.tick()
                    selection = value
                } label: {
                    Text(name)
                        .font(labelFont?(value, on) ?? Look.sans(13.5, weight: on ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .modifier(Tag(look: on ? .chosen : .plain))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Выбор цветовой гаммы (P498, P997): кнопки — словом, без образцов (P647).
/// Три образа целиком, а не «цвет плюс фактура»: «Старая бумага» —
/// абрикосовые цвета и прошлое старой бумагой с износом; «Абрикос» — те же
/// цвета на ровной бумаге; «без цвета» — нейтральные серые, ровные. Под ними
/// — прежние два значения настроек: гамма (`calendarTint`) и «без старой
/// бумаги» (`plainPast`).
struct SchemeChoice: View {
    @Binding var tint: String
    @Binding var plain: Bool
    /// Нажатая гамма видна сразу; смена гаммы пересобирает все страницы и
    /// занимает время — она идёт следом (P687).
    @State private var pending: String?

    private var options: [(String, String)] {
        [("paper", T("Старая бумага", "Old paper")),
         ("distance", T("Абрикос", "Apricot")),
         ("none", T("без цвета", "none"))]
    }

    /// Какой пункт выбран сейчас.
    private var selection: String {
        tint == "none" ? "none" : plain ? "distance" : "paper"
    }

    /// Кнопки — по надписи, как у темы и шрифта, справа от названия; не
    /// помещаются — переходят на вторую строку (P1002, автор по 322: «зачем
    /// такая большая кнопка „Старая бумага“, сделать всё в две строки»;
    /// отменяет кнопку во всю ширину P997).
    var body: some View {
        Flow(spacing: 4, trailing: true) {
            ForEach(options.indices, id: \.self) { button(options[$0]) }
        }
    }

    private func button(_ option: (String, String)) -> some View {
        let (key, name) = option
        let on = key == (pending ?? selection)
        return Button {
            guard !on else { return }
            Feel.tick()
            pending = key
            // Через десятую долю секунды: сперва нарисуется нажатая кнопка,
            // потом начнётся перекраска (P692; сразу следом оба шага
            // попадали в один кадр, и отклика не было видно).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                plain = key != "paper"
                tint = key == "none" ? "none" : "distance"
                pending = nil
            }
        } label: {
            Text(name)
                .font(Look.sans(13.5, weight: on ? .semibold : .regular))
                .lineLimit(1)
                .fixedSize()
                .modifier(Tag(look: on ? .chosen : .plain))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Кнопка действия — ярлычок в рамке. В настройках у всех одна ширина
/// (P979, автор: «не просто слова, на которые нажимают, а кнопки,
/// одинаковые на всей рубрике»; отменяет надпись со стрелкой без рамки
/// P600/P914). Ширина — не меньше общей, а длинная надпись раздвигает
/// кнопку по себе (P982, автор: «чтобы помещались в одну строку с названием,
/// когда это возможно; лишние поля по бокам»; отменяет одну ширину 124 для
/// всех P979). `width: nil` — по надписи (листок переноса дела).
struct NoteButton: View {
    /// Наименьшая ширина кнопок настроек, с полями ярлычка: короткие
    /// «Выбрать ›», «Make ›» одинаковы, длинные — по надписи.
    static let width: CGFloat = 80

    let title: String
    var width: CGFloat? = NoteButton.width
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Look.sans(13.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: width.map { $0 - 22 })
                .modifier(Tag(look: .plain))
        }
        .buttonStyle(.plain)
    }
}

/// Вкл/выкл — рычажком в цветах приложения (P600), а не двумя ярлычками:
/// они занимали полстроки, и строки не помещались.
struct Lever: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("", isOn: Binding(get: { isOn }, set: { now in
            Feel.tick()
            isOn = now
        }))
        .labelsHidden()
        .tint(Look.accent)
    }
}

/// Кнопки в ряд; не помещаются — переходят на следующую строку (P383).
/// Прежде длинные русские варианты («как iPhone», «без сжатия») стояли
/// одной строкой и уходили за край записки.
struct Flow: Layout {
    var spacing: CGFloat = 4
    /// Ряды прижаты к правому краю (P600): в настройках варианты стоят на
    /// одной вертикали с прочими кнопками.
    var trailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let wide = rows.map(\.width).max() ?? 0
        let high = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: wide, height: high)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = trailing ? bounds.maxX - row.width : bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                  proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let need = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty, need > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// Кнопка-ярлычок (P387): выпуклая панелька, как номер, время и
/// колокольчик у дела в плане (P364, P374), — вместо капсул обычного
/// приложения. Главная (или выбранный вариант) — залита синим.
struct Tag: ViewModifier {
    /// Ярлычок бумажный; выбранный — стикер, тронутый чернилами (P600, P670).
    /// Залитой «главной» кнопки больше нет (P914, P979).
    enum Kind { case plain, chosen }
    var look: Kind = .plain

    func body(content: Content) -> some View {
        let fill: Color = look == .chosen ? Look.noteChosen : Look.planBg
        let edge: Color = look == .plain ? Look.inkFaint.opacity(0.7) : Look.accent
        content
            .foregroundStyle(Look.accent)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(fill, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(edge, lineWidth: look == .plain ? 0.8 : 1.2))
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color.black.opacity(look == .plain ? 0.06 : 0.12)).offset(y: 1))
            .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// Кнопка, которую пора нажать (P428): красная — резервная копия давно не
/// делалась. Три мягкие вспышки, когда показалась, и дальше ровный красный
/// (P1281, вместо бесконечного мигания: WCAG 2.2.2 — само не движется
/// дольше 5 секунд; `docs/92-движение-оценка.md`).
struct DueButton: View {
    let title: String
    let action: () -> Void
    @State private var dim = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Look.sans(13.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: NoteButton.width - 22)
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                // Не уже прочих кнопок настроек (P979, P982).
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(dim ? 0.45 : 0.9)))
        }
        .buttonStyle(.plain)
        .task {
            for _ in 0..<3 {
                withAnimation(.easeInOut(duration: 0.6)) { dim = true }
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation(.easeInOut(duration: 0.6)) { dim = false }
                try? await Task.sleep(for: .milliseconds(600))
                if Task.isCancelled { return }
            }
        }
    }
}
