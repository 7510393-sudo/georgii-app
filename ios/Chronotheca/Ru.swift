import SwiftUI

/// Цвета дней недели (даты — в `Core/Dates.swift`, P970).
extension Ru {

    // MARK: - Цвета

    /// Цвет названия дня недели.
    ///
    /// Семь цветов на семь дней пестрили (разбор дизайна, P465): будни —
    /// спокойным серым, выходные — одним тёплым красным.
    static func dayColor(_ date: Date) -> Color {
        Calendar.current.isDateInWeekend(date) ? weekendColour : Look.inkSoft
    }

    /// Красный выходных — и у дат будущих карточек картотеки (P844).
    static let weekendColour = Color(light: 0xB0403A, dark: 0xE08B84)

    /// Цвет страницы дня — по тому, прошлое это, сегодня или будущее
    /// (P330; раньше было семь ступеней по удалённости, P245, — решили, что
    /// путают и раздражают, оставили три).
    ///
    /// Сегодня — тёплый абрикосовый. Прошлое — серо-голубое, будущее —
    /// шалфейно-зелёное, оба одним и тем же тоном для любой дальности. Все
    /// цвета светлые: текст читается с контрастом не ниже 12 к 1.
    static func tint(_ date: Date) -> Color {
        let cal = Calendar.current
        let n = cal.dateComponents([.day], from: DayStore.today(),
                                   to: cal.startOfDay(for: date)).day ?? 0
        // Своим цветом — только сегодня; прошлое и будущее — одним (P1175,
        // автор: «сделай будущее одним цветом с прошлым»; отменяет P412 —
        // будущее цвета «сегодня»). «Сегодня» выделяется среди карточек и
        // сверху, и снизу. В абрикосе бумаги поменяны местами (P1177).
        return n == 0 ? todayPaper : pastTint
    }

    /// День уже прошёл (P676).
    static func isPast(_ date: Date) -> Bool {
        let cal = Calendar.current
        return cal.startOfDay(for: date) < DayStore.today()
    }

    /// У страницы этого дня старая бумага с износом (P676). В абрикосе —
    /// у сегодняшнего дня, а не у прошедших (P1177, автор: «в абрикосе
    /// сделай „Сегодня“ таким цветом и фактурой, какие сейчас карточки
    /// прошлого, а будущее и прошлое — таким, какое сейчас „Сегодня“»).
    static func aged(_ date: Date) -> Bool {
        Scheme.current.swapped
            ? Calendar.current.isDate(date, inSameDayAs: DayStore.today())
            : isPast(date)
    }

    /// Износ у прошлого — в гамме без обмена бумаг (P1177).
    static var wornPast: Bool { !Scheme.current.swapped }

    /// Цвет прошедших и будущих дней — им же залиты плашки прошлого плана
    /// (P421, P1175). В абрикосе — светлая бумага (P1177).
    static var pastTint: Color { Scheme.current.swapped ? Scheme.current.today : Scheme.current.past }

    /// Цвет сегодняшнего дня. В абрикосе — бумага прошлого (P1177).
    static var todayPaper: Color { Scheme.current.swapped ? Scheme.current.past : Scheme.current.today }
}

/// Цветовая гамма (P498): цвет прошлого и «сегодня», крафт строк разделов.
/// Абрикосовая (со старой бумагой или без) и «без цвета» — нейтральная
/// (P683); шалфей и лаванда убраны (P997).
struct Scheme {
    let past: Color
    let today: Color
    /// Кромка корешков карточек поиска и уголков (прежде и крафта строки
    /// разделов, убранного P1123).
    let kraftEdge: Color
    /// Тонкая рамка панелек календаря (P824): прежде у всех гамм один
    /// жёлтый (`Look.stickerEdge`), и в «Без цвета» он просвечивал по краям.
    var rim = Color(light: 0xE8DCAE, dark: 0x3D3520)
    /// Бумага записок — разделы настроек, меню страницы, подсказки — и её
    /// кромка (P1030, автор по 339: «в режиме без цвета всё равно жёлтые
    /// листочки в настройках»): прежде у всех гамм одна жёлтая.
    var sticker = Color(light: 0xFBF3D8, dark: 0x2A2517)
    var stickerEdge = Color(light: 0xE8DCAE, dark: 0x3D3520)
    /// Подложки и плашки, прежде общие для всех гамм (P1175, автор: «а
    /// бесцветный режим действительно без цвета?»): в «Без цвета» тёмная
    /// подложка была коричневой, плашки и облачко — тёплыми.
    var chrome = Color(light: 0xF4F4F1, dark: 0x221E19)
    var planBg = Color(light: 0xFDFDFB, dark: 0x1B1814)
    var diaryBg = Color(light: 0xFAF5EC, dark: 0x1B1812)
    var plateLight = Color(light: 0xFFF9E3, dark: 0x3A3426)
    var cloudPaper = Color(light: 0xFFFFFF, dark: 0x2A2517)
    /// Бумаги поменяны местами (P1177): «Сегодня» — цвета и износа
    /// прошлого, прошлое и будущее — ровные цвета `today`. Только абрикос.
    var swapped = false

    static let apricot = Scheme(
        // Прошлое — одна выцветшая сливочная бумага во всех гаммах, жёлтее и
        // темнее сегодняшнего цвета (P682, по образцу автора; прежде серая —
        // P653, P648 было светлее — у «Абрикоса» и «Шалфея» почти сливалось;
        // P635 — было серо-голубое).
        past: Color(light: 0xECDDBB, dark: 0x221D15),
        // Бледнее на 15% (P330).
        today: Color(light: 0xF9E6D7, dark: 0x2F2620),
        kraftEdge: Color(light: 0x96805F, dark: 0x1E1912),
        swapped: true)

    /// «Без цвета» (P683): нейтральные серые страницы и картон без желтизны и
    /// розовости. Прежде эта кнопка красила только календарь, а страницы и
    /// картон оставались абрикосовыми — выглядела как «Абрикос».
    /// Серые — ровно серые, без тёплого оттенка (P1175); синее и красное
    /// (даты, выходные, кнопки) остаются — по ним глаз находит нужное.
    static let plain = Scheme(
        past: Color(light: 0xDBDBDB, dark: 0x1B1B1B),
        today: Color(light: 0xF4F4F4, dark: 0x262626),
        kraftEdge: Color(light: 0x838383, dark: 0x181818),
        rim: Color(light: 0xD2D2D2, dark: 0x3A3A3A),
        sticker: Color(light: 0xF7F7F7, dark: 0x2A2A2A),
        stickerEdge: Color(light: 0xD2D2D2, dark: 0x3A3A3A),
        chrome: Color(light: 0xF4F4F4, dark: 0x1F1F1F),
        planBg: Color(light: 0xFDFDFD, dark: 0x1A1A1A),
        diaryBg: Color(light: 0xFAFAFA, dark: 0x1A1A1A),
        plateLight: Color(light: 0xFCFCFC, dark: 0x363636),
        cloudPaper: Color(light: 0xFFFFFF, dark: 0x2A2A2A))

    /// Выбранная в настройках; «distance» — ключ абрикосовой; прежние
    /// «weekday», «sage», «lavender» читаются как абрикосовая (P997).
    static var current: Scheme { named(UserDefaults.standard.string(forKey: Prefs.calendarTint)) }

    static func named(_ key: String?) -> Scheme {
        switch key {
        case "none": return plain
        default: return apricot
        }
    }
}

extension Color {
    /// Цвет, у которого есть и дневной, и ночной вид.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { trait in
            UIColor(rgb: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red:   CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >>  8) & 0xFF) / 255,
                  blue:  CGFloat( rgb        & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Внешний вид: цвета и шрифты прототипа, числами из его же таблицы стилей.
///
/// Вынесено сюда, чтобы «как в прототипе» проверялось сравнением чисел,
/// а не на глаз. План набирается обычным шрифтом с моноширинными цифрами,
/// дневник — засечным на тёплой бумаге: это разные занятия, и рука должна
/// чувствовать разницу, не читая заголовка вкладки.
enum Look {

    static let ink       = Color(light: 0x1C2128, dark: 0xE8EBEE)
    static let inkSoft   = Color(light: 0x56606D, dark: 0xA3ACB7)
    static let inkFaint  = Color(light: 0xA2AAB4, dark: 0x69717C)
    /// Подсказки в пустых местах (P465): «Заголовок дня», пустая плашка,
    /// названия дел в «Итогах дня». Цветом `inkFaint` они на абрикосовой
    /// бумаге читались хуже, чем 2 к 1 — на улице днём не видно. Этот —
    /// около 4 к 1: всё ещё подсказка, но читается.
    static let hint      = Color(light: 0x636B76, dark: 0x8C949E)
    static let rule      = Color(light: 0xE4E5E1, dark: 0x2A3037)
    static let accent    = Color(light: 0x2F4A6B, dark: 0x8FB3E8)
    // Тёмные — тёплые, как тёмные страницы гамм (P757); прежде сине-серые.
    // В «Без цвета» — серые (P1175).
    static var chrome: Color { Scheme.current.chrome }
    static var planBg: Color { Scheme.current.planBg }
    /// Подложка строки поиска на тёплом столе (P757): полупрозрачная светлая,
    /// а не холодная серая.
    static let fieldBg = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.25)
                                          : UIColor.white.withAlphaComponent(0.55)
    })
    /// Контур взятого — дела, снимка, точки (P203, P374). Синими чернилами
    /// перьевой ручки, а не синим цветом iPhone (P670): бумага спорила с
    /// технологичным синим.
    static let glow      = Color(light: 0x24478F, dark: 0x8AA9E6)
    /// Булавка точки на карте в тексте — заметная, красная, как булавка
    /// на картах (P358).
    static let pin       = Color(light: 0xD8433A, dark: 0xFF7A6E)


    static var diaryBg: Color { Scheme.current.diaryBg }

    /// Бумага приклеенных записок. Жёлтая — меню страницы, голубая —
    /// настройки. Разный цвет, одна порода: канцелярские бумажки,
    /// приклеенные к верхнему краю.
    static var sticker: Color { Scheme.current.sticker }
    /// Плашка дела (P413): желтоватая, как стикер, светлее у левого
    /// верхнего угла — свет падает оттуда.
    static var plateLight: Color { Scheme.current.plateLight }
    /// Плашка дела в плане (P1117, автор: «тон плашек не темнее, а светлее
    /// страницы»): белая дымка поверх бумаги — клетка сквозь неё видна.
    /// Сильнее — у дела, которое пишут; слабее — у сделанного.
    static func planPlate(_ strength: Double) -> Color {
        Color(uiColor: UIColor { trait in
            UIColor.white.withAlphaComponent(trait.userInterfaceStyle == .dark
                ? strength * 0.14 : strength * 0.6)
        })
    }
    static var stickerEdge: Color { Scheme.current.stickerEdge }
    /// Выбранный вариант в настройках (P600) — чуть тронут чернилами, а не
    /// голубой цвет iPhone (P670).
    static let noteChosen  = Color(light: 0xDDE2EC, dark: 0x2A3850)

    /// Кромка корешков и уголков, по гамме (P498).
    static var kraftEdge: Color { Scheme.current.kraftEdge }
    /// Бумага облачка «…а помнишь?» — белая (P298).
    static var cloudPaper: Color { Scheme.current.cloudPaper }

}

/// Стол под календарём и поиском (P755): цвет «сегодня» гаммы, чуть
/// темнее (как у поиска с P696). Прежде календарь лежал на почти белом
/// `planBg`, а поиск — на тёплом: два раздела разного цвета.
struct Desk: View {
    // periphery:ignore - не читается, но перерисовывает вид при смене гаммы
    @AppStorage(Prefs.calendarTint) private var palette = "distance"
    var body: some View { Scheme.current.today.overlay(Color.black.opacity(0.05)) }
}

extension Look {

    /// Засечный шрифт дневника. Literata в iOS нет, Georgia есть везде.
    /// Шрифт записи можно сменить в настройках (P274).
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch Prefs.fontKey {
        case "system":  return .system(size: size, weight: weight)
        case "comfortaa":
            return .custom([Font.Weight.semibold, .bold, .heavy, .black].contains(weight) ? "Comfortaa-Bold" : "Comfortaa-Regular",
                           size: size * Prefs.comfortaaScale)
        default:        return .system(size: size, weight: weight, design: .serif)
        }
    }

    /// Моноширинный — для цифр: часы и номера должны стоять столбиком.
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: step(size) * grow, weight: weight, design: .monospaced)
    }

    /// Насыщенный синий дат в поиске (P282).
    static let dateBlue = Color(light: 0x24478F, dark: 0x8AA9E6)

    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: step(size) * grow, weight: weight)
    }

    /// Шкала размеров надписей (P465, разбор дизайна 10.10): было около
    /// тридцати размеров с шагом в полпункта — разница не читалась как
    /// «главное / второстепенное», а мельче 11 Apple не советует. Теперь
    /// каждая надпись встаёт на ближайшую ступень, ничего мельче 11.
    /// Засечный шрифт записи сюда не входит — у него своя настройка.
    static func step(_ size: CGFloat) -> CGFloat {
        switch size {
        case ..<12:   return 11
        case ..<14:   return 13
        case ..<16:   return 15
        case ..<18.5: return 17
        case ..<21:   return 20
        case ..<25:   return 22
        case ..<31:   return 28
        default:      return size
        }
    }

    /// Во сколько раз крупнее текст в настройках iPhone (P465): человек
    /// увеличил шрифт для всех приложений — растут и наши надписи. Не
    /// мельче обычного и не больше чем на треть: дальше плашки и строки
    /// перестают помещаться.
    static var grow: CGFloat {
        let scale = UIFontMetrics.default.scaledValue(for: 17) / 17
        return min(max(scale, 1), 1.3)
    }
}
