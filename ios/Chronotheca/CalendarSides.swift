import SwiftUI

/// Календарь на iPad лёжа (P1213): по бокам от колонки — слева снимки дней,
/// справа ближайшие две недели с делами. Только пока открыт календарь; на
/// «Дне» и карте бока — пустой стол. Нажали снимок или день — он
/// открывается в колонке, как из календаря.
struct CalendarSides: View {
    let column: CGFloat
    @EnvironmentObject private var archive: Archive
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var vault: Vault

    /// Сколько дней вперёд — справа.
    private static let ahead = 14
    /// Сколько дней со снимками — слева (дальше — в картотеке).
    private static let photoDays = 90

    var body: some View {
        GeometryReader { geo in
            let side = max(0, (geo.size.width - column) / 2)
            let shown = shell.screen == .calendar && side >= 120
            HStack(spacing: 0) {
                photos.frame(width: side)
                Spacer(minLength: column)
                future.frame(width: side)
            }
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .animation(.easeInOut(duration: 0.3), value: shown)
        }
    }

    // MARK: - Слева: снимки

    private var photoDaysList: [Archive.Day] {
        let today = DayStore.today()
        return Array(archive.newestFirst.lazy.filter { day in
            guard day.date <= today, let cover = day.cover else { return false }
            let kind = Diary.kind(of: cover)
            return kind == .photo || kind == .video
        }.prefix(Self.photoDays))
    }

    private var photos: some View {
        let days = photoDaysList
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                heading(T("Снимки дней", "Day photos"))
                ForEach(days) { day in
                    if let cover = day.cover {
                        VStack(alignment: .leading, spacing: 4) {
                            PhotoThumb(url: vault.mediaURL(cover, for: day.date),
                                       video: Diary.kind(of: cover) == .video)
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(Search.stamp(day.date))
                                .font(Look.sans(12))
                                .foregroundStyle(Look.inkSoft)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { open(day.date, plan: false) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Справа: дела впереди

    private var aheadList: [Archive.Day] {
        let today = DayStore.today()
        let limit = Calendar.current.date(byAdding: .day, value: Self.ahead, to: today) ?? today
        return archive.newestFirst
            .filter { $0.date >= today && $0.date <= limit && $0.tasks.contains { $0.isTask && !$0.done } }
            .reversed()
    }

    private var future: some View {
        let days = aheadList
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                heading(T("Впереди — дела", "Coming up"))
                if days.isEmpty {
                    Text(T("В ближайшие две недели дел нет.", "No tasks in the next two weeks."))
                        .font(Look.sans(13))
                        .foregroundStyle(Look.inkSoft)
                }
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(when(day.date))
                            .font(Look.sans(13, weight: .semibold))
                            .foregroundStyle(Calendar.current.isDateInWeekend(day.date) ? Ru.weekendColour : Look.dateBlue)
                        ForEach(day.tasks.filter { $0.isTask && !$0.done }.prefix(5)) { task in
                            Text((task.time.map { $0 + "  " } ?? "") + task.text)
                                .font(Look.sans(13))
                                .foregroundStyle(Look.ink)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { open(day.date, plan: true) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
    }

    private func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? T("Сегодня", "Today")
            : Search.weekday(date) + ", " + Search.stamp(date)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(Look.serif(17, weight: .semibold))
            .foregroundStyle(Look.ink)
            .padding(.bottom, 2)
    }

    /// Открыть день в колонке — как из календаря: план или дневник.
    private func open(_ date: Date, plan: Bool) {
        Feel.light()
        if store.date != date { store.go(to: date) }
        shell.tab = plan ? .plan : .diary
        shell.asks.landOnDiary = !plan
        shell.asks.landing += 1
        shell.screen = .today
    }
}
