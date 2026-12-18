import Foundation

// Нижний слой (P970): без экрана, только Foundation.

/// Настройки, которые меняют раз и надолго (P249). Хранятся в самом
/// телефоне, не в папке записей: это привычки человека, а не его записи.
enum Prefs {
    static let lock = "prefs.lock"
    static let theme = "prefs.theme"            // "system", "light", "dark"
    static let font = "prefs.font"              // "newyork", "system"
    // P290: погода, «Как прошло?», цвет календаря. Градусы, неделя, часы, сжатие,
    // размер текста, шелест и навигатор — как в iPhone (P633).
    static let noWeather = "prefs.noWeather"    // true — погоды нет
    static let noAsk = "prefs.noAsk"            // true — без «Как прошло?»
    static let ownKeyboardOnly = "prefs.ownKeyboardOnly" // true — только клавиатура iPhone (P633)
    static let calendarTint = "prefs.calendarTint" // "distance", "weekday", "none"
    /// true — прошедшие дни без старой бумаги: просто цвет прошлого (P730).
    static let plainPast = "prefs.plainPast"
    /// Бумага под пером на iPad (P1336): "lines", "grid", "plain".
    static let penPaper = "prefs.penPaper"
    /// true — рукопись расшифровывает Google ML Kit (P1366).
    static let inkGoogle = "prefs.inkGoogle"
    /// Толщина пера — ступень 0…2 (2, 3, 5) и вид пера (P1371).
    static let penNib = "prefs.penNib"
    static let penKind = "prefs.penKind"
    /// Цвет чернил: 0 — чёрные, 1 — синие, 2 — красные (P1400).
    static let penInk = "prefs.penInk"
    static let stackHintAt = "prefs.stackHintAt"  // когда сама пришла подсказка раскрыть стопку пустых дней (P989)

    static var weatherOn: Bool { !UserDefaults.standard.bool(forKey: noWeather) }
    static var askOn: Bool { !UserDefaults.standard.bool(forKey: noAsk) }
    /// Первый день недели — как в iPhone (Основные → Язык и регион): с
    /// воскресенья или с понедельника; календарь знает только эти два (P633).
    static var firstWeekday: Int { Calendar.current.firstWeekday == 1 ? 1 : 2 }
}
