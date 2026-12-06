import SwiftUI

/// Оглавление слева на широком iPad (P1199, шаг 2 из P1192): сверху
/// прошлое, посередине «Сегодня», ниже будущее — карточками картотеки,
/// листается. Нажали карточку — её день раскрывается справа, на «Дне»;
/// справа карта или календарь — возвращается «День» (P1192, ответ «а»).
/// Оглавление не пропадает и не двигается само (P113): к открытому дню
/// оно подъезжает, только когда день сменили не им.
struct DayIndex: View {
    @EnvironmentObject private var archive: Archive
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var vault: Vault

    /// Будущее — до последнего дня с делами, не дальше года (`Search.horizon`).
    private var future: [Archive.Day] {
        let today = DayStore.today()
        let limit = Calendar.current.date(byAdding: .day, value: Search.horizon, to: today) ?? today
        return Array(archive.newestFirst
            .filter { $0.date > today && $0.date <= limit }
            .reversed())
    }

    /// Прошлое — от старого к новому: внизу вчера, над ним дальше в прошлое.
    private var past: [Archive.Day] {
        let today = DayStore.today()
        return Array(archive.newestFirst.filter { $0.date < today }.reversed())
    }

    /// Карточку открыли отсюда — к ней оглавление не едет.
    @State private var tapped: String?
    /// Оглавление уже встало на открытый день (P1205): при появлении опись
    /// ещё не прочитана, и встать было не на что — встаёт, когда дни пришли.
    @State private var placed = false

    var body: some View {
        let todayStamp = Vault.stamp(DayStore.today())
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: -Search.overlap) {
                    ForEach(past) { day in
                        card(day.date, day: day, past: true).id(day.stamp)
                    }
                    card(DayStore.today(), day: archive.day(todayStamp), past: false, today: true)
                        .id(todayStamp)
                    ForEach(future) { day in
                        card(day.date, day: day, past: false).id(day.stamp)
                    }
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.hidden)
            .onAppear { place(proxy) }
            .onChange(of: archive.days.count) { _, _ in
                if !placed { place(proxy) }
            }
            .onChange(of: store.date) { _, now in
                let stamp = Vault.stamp(now)
                defer { tapped = nil }
                guard stamp != tapped else { return }
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(stamp, anchor: .center) }
            }
        }
        .background(Desk().ignoresSafeArea())
    }

    /// Встать на открытый день, без хода.
    private func place(_ proxy: ScrollViewProxy) {
        NextFrame.run {
            proxy.scrollTo(Vault.stamp(store.date), anchor: .center)
            placed = !archive.days.isEmpty
        }
    }

    @ViewBuilder
    private func card(_ date: Date, day: Archive.Day?, past: Bool, today: Bool = false) -> some View {
        let open = Vault.stamp(date) == Vault.stamp(store.date)
        SearchCard(stamp: today ? T("Сегодня", "Today") : Search.stamp(date),
                   weekday: today ? "" : Search.weekday(date),
                   weekend: !past && Calendar.current.isDateInWeekend(date),
                   past: past && Ru.isPast(date), fresh: !past,
                   seed: PageTexture.seed(date), tight: !past) {
            lines(day, past: past)
        }
        // Открытый день — обведён, как дело, над которым несут вложение.
        .overlay {
            Search.card
                .stroke(Look.dateBlue.opacity(open ? 0.55 : 0), lineWidth: 2)
                .padding(.bottom, Search.overlap)
                .animation(.easeInOut(duration: 0.25), value: open)
        }
        .contentShape(Search.card)
        .onTapGesture { show(date) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// Что на карточке: у прошлого — заголовок и начало записи, у будущего —
    /// первые дела.
    @ViewBuilder
    private func lines(_ day: Archive.Day?, past: Bool) -> some View {
      HStack(alignment: .top, spacing: 10) {
        VStack(alignment: .leading, spacing: Search.lineGap) {
            if let day {
                if !day.title.isEmpty {
                    Text(Geo.stripped(day.title))
                        .font(Look.serif(15, weight: .semibold))
                        .foregroundStyle(Look.ink)
                        .lineLimit(1)
                }
                if past && !day.preview.isEmpty {
                    Text(day.preview)
                        .font(Look.serif(13.5))
                        .foregroundStyle(Look.inkSoft)
                        .lineLimit(3)
                } else {
                    Text(day.tasks.filter { $0.isTask }.prefix(4).map { $0.text }.joined(separator: "\n"))
                        .font(Look.sans(12))
                        .foregroundStyle(Look.ink)
                        .lineLimit(4)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: Search.futureBody, alignment: .topLeading)
        // Снимок дня справа, как на карточках картотеки (P1205): у дней
        // без текста на карточке иначе нет ничего, кроме даты.
        if past, let day, let cover = day.cover, Diary.kind(of: cover) == .photo || Diary.kind(of: cover) == .video {
            PhotoThumb(url: vault.mediaURL(cover, for: day.date), video: Diary.kind(of: cover) == .video)
                .frame(width: Self.thumb, height: Self.thumb)
        }
      }
      .padding(.horizontal, 14)
    }

    /// Сторона снимка на карточке оглавления — меньше, чем в картотеке:
    /// оглавление узкое.
    private static let thumb: CGFloat = 64

    /// Раскрыть день справа (как из календаря, `CalendarView.open`).
    private func show(_ date: Date) {
        Feel.light()
        tapped = Vault.stamp(date)
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            // Картотека справа закрывается — день открывается целиком.
            if shell.deck.isLive {
                shell.go(.closeNow)
                shell.ribbon.release()
                shell.ribbon.park()
            }
        }
        if store.date != date { store.go(to: date) }
        shell.asks.landOnDiary = false
        shell.asks.landing += 1
        if shell.screen != .today { shell.screen = .today }
    }
}

/// Раскладка экрана по окну (P1192, P1199): оглавление слева — когда окно
/// шире, чем выше, и не уже 900 точек (iPad лёжа; стоя и в узком окне —
/// как на телефоне).
enum Spread {
    static let indexWidth: CGFloat = 340

    static func wide(_ size: CGSize) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad && size.width > size.height && size.width >= 900
    }
}

/// Следит за размером всего окна у корня (P1199): широкое ли оно — по нему
/// встаёт оглавление слева.
struct WideWatch: ViewModifier {
    @Binding var wide: Bool

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in
                Color.clear
                    .onAppear { wide = Spread.wide(g.size) }
                    .onChange(of: g.size) { _, now in
                        let next = Spread.wide(now)
                        guard next != wide else { return }
                        withAnimation(.easeInOut(duration: 0.3)) { wide = next }
                    }
            }
            .ignoresSafeArea()
        }
    }
}
