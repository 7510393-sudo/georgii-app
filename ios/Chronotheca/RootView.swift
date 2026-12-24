import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Оболочка приложения: шапка, вкладки, экран, нижние кнопки.
///
/// Порядок сверху вниз тот же, что в прототипе: имя экрана, день недели и
/// дата, «План / Дневник», сам экран, полоска вложений и три раздела внизу.
struct RootView: View {

    @EnvironmentObject private var vault: Vault
    /// Покупка: месяц пробы и разовая покупка (P432).
    @ObservedObject private var purchase = Purchase.shared
    @ObservedObject private var intro = Intro.shared
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var archive: Archive
    @EnvironmentObject private var shell: Shell
    /// Листки поверх «Дня» (P963): их открытие пересчитывает только эту
    /// оболочку, а не страницу и картотеку.
    @EnvironmentObject private var overlays: Overlays

    /// Карта ещё на плашке, пока та уезжает (P242).
    /// Карта собрана заранее, в стороне, вскоре после запуска (P581): на
    /// большом архиве её сборка по нажатию держала экран секундами.
    @State private var mapReady = false
    /// Какая страница ленты разделов стоит на экране (P799).
    @State private var pageAt: Shell.Screen? = .today
    /// Насколько ленту разделов увели полоской у края карты (P819): лента
    /// едет за пальцем, «Дневник» выезжает справа. Своим предметом (P857):
    /// сдвиг на каждом кадре перерисовывал весь экран — кадры терялись.
    /// `@State`, не `@StateObject` (P1369): иначе весь экран подписан на
    /// сдвиг и пересчитывается на каждом кадре тяги — читает его один
    /// `PullShift`.
    @State private var mapPull = SidePull()

    /// Клавиатура: над ней встаёт полоска вложений (P253).
    @StateObject private var keyboard = KeyboardWatch()
    /// Высота полосы «домой» — меряется раскладкой и запоминается, пока
    /// клавиатуры нет (P450). Прежде её спрашивали у окна прямо во время
    /// рисования экрана: с 103-й весь верхний слой — настройки, меню,
    /// разделы — переставал обновляться.
    @State private var homeBar: CGFloat = 0
    /// Полоса «домой» по окну: читается один раз, не в теле вида (P495).
    @State private var windowBottom: CGFloat = 0
    /// Сменилась мерка «Дня» (iPad: поворот, обмен местами в трёх частях,
    /// P1197, P1254) — страницы собираются заново.
    @State private var windowStamp = 0
    /// Размер картотеки (P1450): на повороте — прежний, пока страница не
    /// соберётся заново.
    @State private var deckSize: CGSize = .zero
    /// Прежний вид листа поверх нового, пока новый не готов (P1453).
    @State private var turnShot: UIView?
    @State private var turnShotT: Double = 0
    @State private var turnShotID = 0
    /// Ждёт, пока размер окна устоится (P1197).
    @State private var pageSettle: Task<Void, Never>?
    /// Три части (P1254, P1259): что сейчас большое, и что растёт на большое
    /// место — откуда и насколько (0 — в прежнем окне, 1 — на месте).
    @State private var shownMain: Shell.Screen = .today
    @State private var growScreen: Shell.Screen?
    @State private var growFrom: CGRect = .zero
    @State private var growT: CGFloat = 1
    /// Снимок ушедшей с большого места части (P1283, автор по 420: «на том
    /// месте, откуда ушёл маленький экран, сразу появлялся тот экран, который
    /// там будет, без промежуточного пустого»; отменяет P1266 — прежде живая
    /// часть стояла на большом месте до конца хода, а её маленькое окно было
    /// пустым). Сама часть сразу встаёт в своё маленькое окно и проступает;
    /// большое место до конца роста держит её неподвижный снимок — большой
    /// экран не выключается (P1266).
    @State private var leftover: UIView?
    @State private var leftoverRect: CGRect = .zero
    /// Снимок маленькой части, что выходит на большое место, — какой она
    /// была (P1332, видео автора по 440: «маленький экран, перед тем как
    /// сделаться большим, скачком становится немножко другим»). Растущая
    /// часть с первого кадра собрана по-большому и сжата в маленькое окно —
    /// календарь с переключателем «Год | Месяц», день с другой шириной
    /// строк. Поверх неё — снимок прежней маленькой, растёт вместе с ней
    /// и тает в начале роста.
    @State private var smallShot: UIView?
    @State private var smallT: Double = 0
    /// Встаёт в маленькое окно — проступает (P893), а не появляется разом.
    @State private var arriveScreen: Shell.Screen?
    @State private var arriveT: Double = 1
    /// Маленькие части и перемычки при повороте в три части (P1309): пока
    /// идёт поворот, на их месте стол; проступают, когда он кончился.
    @State private var sideShown: Double = 1
    /// Номер обмена: поздний конец прежнего хода не трогает новый.
    @State private var swapID = 0
    /// Окно широкое — слева оглавление (iPad лёжа, P1199).
    /// Размер всего окна (P1212): по нему — колонка на широком iPad.
    @State private var windowSize: CGSize = .zero


    // Настройки (P249): замок, скрытие страницы, тема.
    @Environment(\.scenePhase) private var phase
    /// «Уменьшение движения» в настройках iPhone (P1281): разделы и части
    /// не едут, а сменяются мягким растворением.
    @Environment(\.accessibilityReduceMotion) private var calm
    /// Прозрачность разделов во время растворения (P1281).
    @State private var veil: Double = 1
    /// Размер текста iPhone (P465): сменили — страницы собираются заново.
    @Environment(\.dynamicTypeSize) private var systemText
    @AppStorage(Prefs.lock) private var lockOn = false
    @AppStorage(Prefs.theme) private var theme = "system"
    @AppStorage(Prefs.font) private var fontKey = "newyork"
    /// Цветовая гамма (P498): меняется — страницы и строки собираются заново.
    @AppStorage(Prefs.calendarTint) private var palette = "distance"
    @State private var locked = UserDefaults.standard.bool(forKey: Prefs.lock)


    private var scheme: ColorScheme? {
        theme == "light" ? .light : theme == "dark" ? .dark : nil
    }

    private func unlock() {
        LockView.check(reason: T("Открыть записи", "Open your entries")) { ok in
            if ok {
                locked = false
            }
        }
    }


    /// Человек должен увидеть полный путь до того, как что-то создано.
    private static func proposalText(_ p: Vault.Proposal) -> String {
        var out = T("Записей здесь не нашлось. Приложение может завести новую папку:\n\n",
                    "No entries here. The app can make a new folder:\n\n")
        out += p.path
        out += T("\n\nЭто будет отдельный архив — прежние записи останутся там, где лежат.",
                 "\n\nIt will be a separate archive — earlier entries stay where they are.")
        if p.insideArchive {
            out += T("\n\nПохоже, вы зашли внутрь уже существующего архива. "
                     + "Тогда выберите не эту папку, а саму «\(Vault.folderName)» — "
                     + "или место, где она лежит.",
                     "\n\nIt looks like you went inside an existing archive. "
                     + "Choose “\(Vault.folderName)” itself instead — or the place where it lies.")
        }
        return out
    }

    private static func transferText(_ t: Transfer.Offer) -> String {
        var out = T("В прежней папке осталось записей: \(t.records).\n\n",
                    "Entries left in the previous folder: \(t.records).\n\n")
        out += t.fromPath
        out += T("\n\nПеренести их сюда:\n\n", "\n\nMove them here:\n\n")
        out += t.toPath
        out += T("\n\nСначала делается копия, и только потом убирается "
                 + "прежний файл. Прервётся — ничего не пропадёт, перенос можно "
                 + "будет продолжить.",
                 "\n\nEach file is copied first, and only then the old one is removed. "
                 + "If it is interrupted, nothing is lost — you can continue.")
        return out
    }

    /// Снимок, видео, документ — во весь экран; голос — нет, он шторкой
    /// (P360).
    private var coverShown: Binding<Overlays.OpenedPhoto?> {
        Binding(get: { overlays.openedPhoto.flatMap { VoiceShown.isVoice($0, store) ? nil : $0 } },
                set: { overlays.openedPhoto = $0 })
    }

    /// Имя корзины, как его видно в «Файлах»: «Trash» или прежнее
    /// «Корзина» (P353).
    private var trashFolder: String {
        guard let root = vault.root else { return Vault.trashName }
        return Vault.trash(in: root).lastPathComponent
    }

    /// План и дневник — одна страница (P408): в корзину уходит весь день.
    private var trashTitle: String {
        T("Убрать день в корзину? 30 дней его можно вернуть.", "Move the day to the trash? You can bring it back for 30 days.")
    }

    private var trashMessage: String {
        T("План и запись этого дня переедут в папку «", "The plan and the entry of this day will move to the “") + trashFolder
            + T("» на 30 дней. Снимки и голос останутся на месте. Вернуть можно в Настройки → Корзина.",
                "” folder for 30 days. Photos and voice notes stay where they are. You can restore it in Settings → Trash.")
    }

    private static func reportText(_ r: Transfer.Report) -> String {
        var out = T("Перенесено файлов: \(r.moved).", "Files moved: \(r.moved).")
        if r.kept > 0 {
            out += T("\n\nОсталось в прежней папке: \(r.kept). "
                     + "За те же числа здесь уже есть записи, и приложение "
                     + "не стало решать за вас, какая из них важнее. Обе целы.",
                     "\n\nLeft in the previous folder: \(r.kept). "
                     + "There are already entries for those dates here, and the app did not "
                     + "decide for you which one matters more. Both are safe.")
        }
        if r.failed > 0 {
            out += T("\n\nНе удалось перенести: \(r.failed). Эти файлы остались на прежнем месте.",
                     "\n\nCould not move: \(r.failed). These files stayed where they were.")
        }
        if r.kept == 0 && r.failed == 0 {
            out += T(" Прежняя папка осталась на месте, но записей в ней больше нет.",
                     " The previous folder is still there, but it has no entries any more.")
        } else {
            out += T("\n\nПрежняя папка:\n\n", "\n\nPrevious folder:\n\n") + r.fromPath
        }
        return out
    }

    private static var moved: String {
        T("Вы её переименовали или передвинули. Приложение пошло за ней следом "
          + "и пишет теперь сюда:",
          "You renamed or moved it. The app followed it and now writes here:")
    }

    private var offerReady: Bool {
        purchase.due && vault.root != nil && !intro.shown(noFolder: false)
            && !overlays.trialWelcome && !overlays.picking
    }

    var body: some View {
        Group {
            if vault.root == nil { WelcomeView() } else {
                // Широкий iPad (P1212): тот же один экран во всё окно
                // (P1219, вместо колонки посередине). Дела дня календаря —
                // под сеткой, как стоя (P1409, вместо дел справа P1214).
                app
                    // Размер части со страницей (iPad, P1197): рамка — для
                    // всех мерок, номер — для пересборки.
                    .modifier(WindowWatch())
            }
        }
        .modifier(WideWatch(size: $windowSize))
        .onChange(of: Spread.wide(windowSize), initial: true) { was, wide in
            // При повороте — без хода частей (P1278).
            var quiet = Transaction()
            quiet.disablesAnimations = true
            // Одно движение за раз (P1280, P1309; автор по 428: «очень резко
            // появляются перемычки и экраны, когда поворачиваешь из
            // вертикального в горизонтальный»): поворачивается один «День»
            // на столе, маленькие части и перемычки проступают после.
            // Открылись уже лёжа или свёрнуты — это не поворот (P1452): все
            // три части сразу.
            let veil = wide && !was && !Spread.unseen
            DeckTrail.mark("три части: \(wide ? "да" : "нет"), \(veil ? "проступают" : "сразу")")
            withTransaction(quiet) {
                shell.spread = wide
                sideShown = veil ? 0 : 1
            }
            guard veil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.turnTime) {
                guard shell.spread else { return }
                withAnimation(.easeOut(duration: Motion.big)) { sideShown = 1 }
            }
        }
        // Мультфильм первого запуска (P1057) — самым первым, до папки;
        // кончился — тает, под ним выбор папки или день.
        .overlay {
            ZStack {
                if intro.shown(noFolder: vault.root == nil) {
                    IntroFilm().transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: Motion.big), value: intro.shown(noFolder: vault.root == nil))
        }
        // Клавиатура с приставкой (P546) не сдвигает экран: со 140-й,
        // пока её смахивали, весь экран вместе с верхней строкой уезжал
        // вверх на высоту приставки (снимок автора, P548).
        .ignoresSafeArea(.keyboard)
        // Замок и скрытие страницы в переключателе приложений (P249).
        .overlay {
            if lockOn && locked {
                LockView(unlock: unlock)
            // Пункта «прятать страницу» больше нет (P293): прячется только
            // под замком — закрытые записи не видны и в списке приложений.
            } else if lockOn && phase != .active {
                Look.chrome.ignoresSafeArea()
            }
        }
        .onChange(of: phase) { _, now in
            if now == .background && lockOn { locked = true }
        }
        // Записи переехали — «Вернуться к прежней папке», новая папка после
        // «Завести», «На этом iPhone», уровень поправлен при запуске. Страница
        // и опись перечитываются с нового места: прежде после возврата к
        // прежней папке на экране оставался день, прочитанный со старого
        // (P426).
        .onChange(of: vault.root) { _, now in
            guard now != nil else { return }
            store.load()
            archive.reload()
        }
        .preferredColorScheme(scheme)
        // Проба первого запуска из настроек (P452).
        .fullScreenCover(isPresented: $overlays.trialWelcome) {
            WelcomeView(trial: true)
                .environmentObject(vault)
                .environmentObject(shell)
                .environmentObject(store)
                .environmentObject(archive)
        }
        .onAppear {
            purchase.start()
            // Бумага прошедших дней — в стороне, пока запускаемся (P679).
            PageTexture.prepareSoon()
            // Объём папки — заранее, чтобы листок настроек не менялся (P486).
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { SettingsSticker.warm(vault.root) }
        }
        .sheet(isPresented: $purchase.asking) { PurchaseSheet(purchase: purchase) }
        // Окно покупки — когда первый запуск кончился (P1209): папка
        // выбрана, мультфильм и приветствие закрыты; и ещё мгновение, чтобы
        // человек увидел свои записи.
        .onChange(of: offerReady, initial: true) { _, ready in
            guard ready else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if offerReady { purchase.offerIfDue() }
            }
        }
        .fileImporter(isPresented: $overlays.picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                vault.adopt(url)
                store.load()
                archive.reload()
                // Выбрав папку, человек хочет увидеть свои записи, а не тот
                // экран, с которого он ушёл за папкой (решение P170).
                shell.screen = .today
            }
        }
        .alert(T("Завести здесь новую папку?", "Make a new folder here?"),
               isPresented: Binding(get: { vault.proposal != nil },
                                    set: { if !$0 { vault.declineProposal() } }),
               presenting: vault.proposal) { p in
            Button(T("Отмена", "Cancel"), role: .cancel) { vault.declineProposal() }
            Button(T("Завести", "Make")) { vault.acceptProposal() }
        } message: { p in
            Text(Self.proposalText(p))
        }
        .alert(T("Перенести записи?", "Move your entries?"),
               isPresented: Binding(get: { vault.transfer != nil },
                                    set: { if !$0 { vault.declineTransfer() } }),
               presenting: vault.transfer) { _ in
            Button(T("Оставить", "Leave them"), role: .cancel) { vault.declineTransfer() }
            Button(T("Перенести", "Move")) {
                vault.moveRecords()
            }
        } message: { t in
            Text(Self.transferText(t))
        }
        .alert(T("Перенос закончен", "Moving finished"),
               isPresented: Binding(get: { vault.transferDone != nil },
                                    set: { if !$0 { vault.transferDone = nil } }),
               presenting: vault.transferDone) { _ in
            Button(T("Понятно", "OK")) {
                vault.transferDone = nil
                store.load()
                archive.reload()
            }
        } message: { r in
            Text(Self.reportText(r))
        }
        // Пора ли сделать резервную копию (P368) — спросить, но не делать.
        .modifier(BackupReminder())
        // Голосовая запись — небольшой шторкой снизу, а не на весь экран
        // (P360).
        .modifier(VoiceShown())
        .alert(T("Папка переехала", "The folder moved"),
               isPresented: Binding(get: { vault.moved != nil },
                                    set: { if !$0 { vault.moved = nil } })) {
            Button(T("Понятно", "OK")) { vault.moved = nil }
        } message: {
            Text(Self.moved + "\n\n" + (vault.moved ?? ""))
        }
        // Запись поправили в другом месте, пока она была открыта здесь.
        // Ничего не затёрто: чужая правка на экране, своя — рядом в папке.
        // Человек должен знать, где её искать (решение P183).
        .alert(T("Запись изменилась в другом месте", "The entry changed elsewhere"),
               isPresented: Binding(get: { store.conflict != nil },
                                    set: { if !$0 { store.conflict = nil } })) {
            Button(T("Понятно", "OK")) { store.conflict = nil }
        } message: {
            Text(Self.conflictText(store.conflict ?? ""))
        }
    }

    static func conflictText(_ name: String) -> String {
        T("Пока день был открыт здесь, его файл поправили в другом месте — на Mac или на другом устройстве. На экране теперь та версия.\n\nВаша правка не пропала: она лежит рядом, в той же папке, в файле «\(name)». Откройте его в «Файлах» и перенесите нужное.",
          "While the day was open here, its file was changed elsewhere — on a Mac or another device. The screen now shows that version.\n\nYour change is not lost: it is next to it, in the same folder, in the file “\(name)”. Open it in Files and move over what you need.")
    }

    private var app: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                // Верхней строки разделов нет (P613): разделы — в нижней
                // строке, а пока поднята клавиатура — над ней.
                canvas
                    // Лист дня уходит под кальку нижней строки (P1124).
                    .environment(\.barBelow, shell.barTop > 0 ? max(0, AppWindow.bounds.height - shell.barTop) : 0)
                    // Сменили шрифт записи — страницы собираются заново:
                    // поля UIKit помнят свой шрифт (P274). Сменился размер
                    // окна — заново только «День» и календарь, плавно; карта
                    // остаётся (P1253).
                    .id("\(fontKey)|\(systemText)|\(palette)")
                tabbar
            }
            // Нижний отступ (полоса «домой») — свой, постоянный, а не
            // системный (P447): пока открыта клавиатура, система считала
            // низ экрана занятым ею, и нижняя строка опускалась на высоту
            // полосы «домой»; клавиатура уходила — строка прыгала вверх
            // (запись экрана автора). Это и был «скачок нижней строки».
            // Все системные отступы снизу, а не только обычный (P449): со
            // 103-й, пока клавиатура была видна, система всё равно добавляла
            // свой отступ поверх нашего — строка стояла выше и в конце
            // падала вниз (вторая запись автора).
            .ignoresSafeArea(.all, edges: .bottom)
            // Полоса над шапкой (часы, батарея) — всегда цвета стола (P1310,
            // автор: «зачем вообще менять цвет этой полосе»; отменяет цвет
            // листа дня P434 и стол только над календарём и поиском P755):
            // листы лежат на столе, полосе меняться не от чего.
            .background {
                Desk()
                // «Сегодня» у верха — полоса часов его цвета (P1172).
                .overlay {
                    if shell.screen == .search || (shell.screen == .today && !store.isToday) {
                        TodayCrown(ribbon: shell.ribbon, live: shell.deck.isLive,
                                   card: shell.deck.isLanding, todaySheet: store.isToday,
                                   future: store.isFuture)
                    }
                }
                .ignoresSafeArea()
            }

            // Верхней строки больше нет: шестерёнка и три точки нарисованы
            // на уголках бумаги, торчащих сверху слева и справа, а имя дня
            // поднялось между ними (P229).
            corners

            // Лист пера (P1348) — снизу, как клавиатура, во всю ширину окна:
            // поверх нижней строки и маленьких частей.
            if Pen.here {
                PenLayer(desk: hand)
                    .ignoresSafeArea(.all, edges: .bottom)
            }

            // Листки висят от верха экрана под строкой часов; выезжают они
            // из-под неё, поэтому всё, что выше, обрезано.
            // Листок лежит наложением на пустое место во весь экран (P658):
            // выше места он раздвигал весь экран, и тот вставал посередине —
            // страница дёргалась вверх при открытии и ещё раз, когда листок
            // вставал, а шапка «Настройки» заезжала под часы (запись автора
            // к 186; P655 этого не исправил). Наложение размер экрана не
            // меняет; лишнее уходит вниз, под нижнюю строку.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) {
                    ZStack(alignment: .topTrailing) {
                        if let m = overlays.movingTask {
                            MoveDaySticker(task: m)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        if overlays.showingSettings {
                            SettingsSticker().frame(maxWidth: .infinity, alignment: .topTrailing)
                        }
                    }
                }
                .clipped()
            // Листок кончается над нижней строкой (P667): копии строки
            // поверх листка больше нет.
            // Над клавиатурой разделы — частью самой клавиатуры (P613,
            // `KeyboardBar`): у полей дня. На карте и в поиске их там нет.
            // Для проверок движения (P552): какой день открыт — невидимой
            // строкой, только когда приложение запустила проверка.
            if Vault.isUITest {
                Text(Calendar.current.isDate(store.date, inSameDayAs: DayStore.today())
                     ? "today" : String(Int(store.date.timeIntervalSince1970)))
                    .font(.system(size: 2))
                    .opacity(0.02)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("openDay")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // Какой раздел открыт — для замеров большого архива (P567).
                Text("\(shell.screen)")
                    .font(.system(size: 2))
                    .opacity(0.02)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("openScreen")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                // Где стоит лента разделов (P1205: на iPad лёжа раздел —
                // календарь, а на экране «День»).
                Text(pageAt.map { "\($0)" } ?? "nil")
                    .font(.system(size: 2))
                    .opacity(0.02)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("pageAt")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                // Состояние картотеки и где лист «Сегодня» (P921).
                DeckProbe(ribbon: shell.ribbon)
            }
            // Сообщение человеку — своя плашка со своим состоянием (P933).
            Toast(notices: shell.notices, keys: keyboard.height)
            // Перенос между памятью телефона и iCloud идёт минутами. Пока он
            // идёт, трогать записи нельзя: экран закрыт, и на нём видно, что
            // происходит и сколько осталось.
            if let m = vault.moving {
                MovingView(progress: m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

        }
        // Нижние разделы стоят на месте, что бы ни случилось: клавиатура их
        // не поднимает. Иначе значки пляшут по экрану и в них не попасть.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Мерка — во весь экран: внутри безопасной области полоса «домой»
        // читалась бы нулём. Пока видна клавиатура, низ занят ею — тогда
        // прежняя мерка остаётся; полоса «домой» не бывает выше 60 точек.
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { if g.safeAreaInsets.bottom < 60 { homeBar = g.safeAreaInsets.bottom } }
                    // Меряется один раз (P456): полоса «домой» у телефона
                    // всегда одна. Перемеряя её, строка в конце ухода
                    // клавиатуры ловила промежуточный низ и улетала вверх
                    // (запись экрана автора). Поправка — только если первая
                    // мерка пришла пустой.
                    .onChange(of: g.safeAreaInsets.bottom) { _, now in
                        if homeBar == 0, keyboard.height == 0, now > 0, now < 60 { homeBar = now }
                    }
            }
            .ignoresSafeArea()
        }
        .tint(Look.accent)
        .onAppear {
            windowBottom = UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets.bottom ?? 0
            Rate.noteOpened()
        }
        // Дописали запись сегодняшнего дня и убрали клавиатуру — хороший
        // миг попросить оценку, если с первого открытия прошла неделя (P1037).
        .onChange(of: keyboard.height) { old, now in
            if old > 0, now == 0, shell.screen == .today, store.isToday,
               !store.diaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Rate.goodMoment()
            }
        }
        .onChange(of: shell.screen) { old, new in
            LagWatch.note(new)
            follow(from: old, to: new)
            // Карта собирается при первом открытии и дальше остаётся
            // (P814, вместо сборки заранее P581, P582).
            if new == .map { mapReady = true }
        }
        // Снимок во весь экран — один на всё приложение: открывают его и
        // из плана, и из дневника (P203).
        .fullScreenCover(item: coverShown) { opened in
            // Ряд внизу страницы один и лежит в файле дневника (P961).
            let links = store.photos
            let link = opened.link ?? (links.indices.contains(opened.index) ? links[opened.index] : nil)
            let all = store.dayPhotos
            // Снимок — листаются все снимки дня, и из записи, и из ленты, не
            // закрывая открытого (P564; прежде только снимки своей ленты, P278).
            if let link, let start = all.firstIndex(of: link) {
                StripViewer(count: all.count, start: start,
                            url: { store.photoURL(all[$0]) },
                            remove: { i in
                                guard let k = store.photos.firstIndex(of: all[i]), store.canEditStrip
                                else { return nil }
                                return { delete in
                                    overlays.openedPhoto = nil
                                    shell.say(store.removeAttachment(at: k, delete: delete))
                                }
                            },
                            // Снимок из записи — в конец записи (P216, P620).
                            giveBack: { i in
                                let one = all[i]
                                guard store.canEditDiary, !store.photos.contains(one) else { return nil }
                                return {
                                    store.moveToEnd(one)
                                    overlays.openedPhoto = nil
                                }
                            },
                            close: { overlays.openedPhoto = nil })
            // Видео и файл из ленты — листаются по ленте, как прежде (P278).
            } else if opened.url == nil, links.indices.contains(opened.index) {
                StripViewer(count: links.count, start: opened.index,
                            url: { store.photoURL(links[$0]) },
                            remove: { i in
                                guard store.canEditStrip else { return nil }
                                return { delete in
                                    overlays.openedPhoto = nil
                                    shell.say(store.removeAttachment(at: i, delete: delete))
                                }
                            },
                            close: { overlays.openedPhoto = nil })
            } else {
            AttachmentViewer(
                url: opened.url ?? (links.indices.contains(opened.index)
                    ? store.photoURL(links[opened.index]) : nil),
                onRemove: opened.url == nil && store.canEditStrip ? { delete in
                    overlays.openedPhoto = nil
                    shell.say(store.removeAttachment(at: opened.index, delete: delete))
                } : nil,
                // Снимок из текста — в конец записи (P216, P620).
                onReturn: opened.link != nil && store.canEditDiary ? {
                    if let link = opened.link { store.moveToEnd(link) }
                    overlays.openedPhoto = nil
                } : nil,
                close: { overlays.openedPhoto = nil })
            }
        }
        .sheet(isPresented: $overlays.showingFile) { FileSheet() }
        .sheet(isPresented: $overlays.showingWeek) { WeekSheet() }
        .confirmationDialog(trashTitle,
                            isPresented: $overlays.trashAsk, titleVisibility: .visible) {
            Button(T("Убрать в корзину", "Move to trash"), role: .destructive) {
                store.save()
                if Trash.put(store.date, parts: [DayTab.plan.vaultFolder, DayTab.diary.vaultFolder],
                             in: vault) {
                    store.load()
                    archive.reload()
                    store.syncUpcomingReminders()
                    shell.say(T("День в корзине — 30 дней его можно вернуть: Настройки → «Корзина».", "The day is in the trash — you can bring it back for 30 days: Settings → Trash."))
                } else {
                    shell.say(T("Здесь пока пусто — убирать нечего.", "Nothing here yet — nothing to remove."))
                }
            }
        } message: {
            Text(trashMessage)
        }
        .sheet(item: $overlays.roller) { RollerSheet(roller: $0) }
        // Две версии дня сложены в одну (P570) — сказать.
        .onChange(of: store.syncNotice) { _, _ in
            shell.say(T("Запись дополнена тем, что было записано на другом устройстве",
                        "The entry now includes what was written on another device"))
        }
        // Недописанное с прошлого раза дошло до папки (P900) — сказать.
        .onChange(of: store.settledNotice) { _, _ in
            shell.say(T("Запись, не дошедшая до папки в прошлый раз, дописана",
                        "The entry that had not reached your folder is now saved"))
        }
        .onAppear {
            // Просьбы кнопок над клавиатурой — открытой странице (P279).
            KeyboardBar.ask = { [shell] ask in shell.asks.keyboardAsk = ask }
            // Раздел, выбранный над клавиатурой (P613), — сюда, как и с
            // нижней строки.
            // Опись архива нужна не только календарю и поиску: без неё
            // облачко «…помнишь?» не знает, есть ли что вспомнить, и не
            // появляется никогда. Читаем папку сразу при запуске.
            LagWatch.start()
            // В стороне (P565): прежде папка читалась целиком до первого
            // кадра — чем больше дневник, тем дольше открывалось приложение.
            archive.reloadSoon()
            // Свои места — для подписи точек в дневнике (P559), тоже в стороне.
            // И для маленькой карты на iPad (P1293): раздел «Карта» она не
            // открывает, места берёт по этому сигналу.
            Places.loadSoon(vault) { _ in
                NotificationCenter.default.post(name: Places.changed, object: nil)
            }
            // Прежний ряд вложений плана — в конец записи дневника, один раз
            // всем архивом, в стороне (P959).
            StripMove.startSoon(vault: vault, openDay: { [store] in store.date }) { [archive] in
                archive.reloadSoon()
            }
            // Свайп между разделами (P778).
            wireRibbon()
            LaunchClock.step(T("первый экран", "first screen"))
            // Открываемся там, где закрыли, если день тот же (P686).
            shell.tab = .plan
            shell.restoreLeft(store)
            shell.openRequestedScreen(store)
            // Первое открытие: страница сверху (P346, P607).
            shell.asks.freshStart += 1
        }
    }

    /// Область содержимого: шторка «Подробности» живёт только внутри неё.
    private var canvas: some View {
        ZStack(alignment: .trailing) {
            screen
            // Шторки «Подробности» больше нет (P408).
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Обрезано сверху и по бокам; снизу открыто (P744): список поиска
        // заходит под нижнюю строку, она лежит поверх.
        .clipShape(OpenBelow())
    }

    // MARK: - Шапка

    /// Шестерёнка — на уголке бумаги, торчащем сверху слева. Уголка с тремя
    /// точками больше нет (P632): действия дня — по касанию даты в шапке,
    /// карты — в плашке точки и на самой карте, поиска — в строке поиска.
    /// У уголка тень — он лежит поверх страницы (P229); кнопка не
    /// пропадает, что бы ни было открыто (P188).
    private var corners: some View {
        HStack(alignment: .top) {
            // Шестерёнка — справа (P793): слева сверху у «Дня» теперь
            // корешок с его датой, как у карточек.
            Spacer(minLength: 0)
            Button {
                // Открытая клавиатура и строка над ней не должны мешать
                // листку настроек — убираются вниз, как при касании по
                // точке на карте (P309).
                hideKeyboard()
                overlays.pullOut()
            } label: {
                Corner(icon: "gearshape",
                       tint: overlays.showingSettings ? Look.accent : Look.inkSoft)
                    // Пока листок вытянут, его угол — это и есть уголок.
                    .opacity(overlays.showingSettings ? 0 : 1)
            }
            .buttonStyle(.plain)
            // Уголок тянут вниз, и бумажка идёт за пальцем (P233).
            .simultaneousGesture(pull(\.showingSettings, \.settingsPull))
            .accessibilityLabel(T("Настройки", "Settings"))
            .accessibilityIdentifier("corner.settings")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Бумажку вытягивают за уголок: она идёт за пальцем; отпустили,
    /// протянув заметно, — доезжает сама, иначе уезжает обратно (P233).
    private func pull(_ showing: ReferenceWritableKeyPath<Overlays, Bool>,
                      _ amount: ReferenceWritableKeyPath<Overlays, CGFloat?>) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { drag in
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    if !overlays[keyPath: showing] {
                        overlays[keyPath: showing] = true
                        hideKeyboard()
                    }
                    overlays[keyPath: amount] = max(0, 1 - max(0, drag.translation.height) / 420)
                }
            }
            .onEnded { drag in
                if drag.translation.height > 90 || drag.predictedEndTranslation.height > 220 {
                    overlays.pullOut()
                } else {
                    overlays.tuckIn()
                }
            }
    }

    // MARK: - Экран

    /// Разделы — одна лента вбок (P799, вместо плашек, опускавшихся сверху,
    /// P501, и самодельного свайпа P778–P790, который на телефоне не
    /// брался): «Карта», «Дневник», «Календарь» (P805). Листает сам iPhone — он и
    /// отличает ход вбок от прокрутки вверх-вниз. Кнопки внизу ведут ленту к
    /// своей странице. Без круга: от карты — только назад к «Дневнику».
    private var screen: some View {
        GeometryReader { geo in
            // iPad лёжа — три части (P1254): справа большая, слева одна над
            // другой две маленькие. Те же три страницы, что в ленте, — их
            // только расставляют иначе (`Sections`): при повороте и обмене
            // местами ни карта, ни день не собираются заново.
            let trio = shell.spread
            // Что сейчас большое (P1259): в трёх частях — `shownMain`, его
            // меняют вместе с ходом обмена; лентой вбок — открытый раздел.
            let main = trio ? shownMain : current
            let placed = trio ? Self.trio(geo.size, main: main, below: barBelowHere)
                              : Self.strip(geo.size)
            let slots = placed
            let big: (Shell.Screen) -> Bool = { $0 == main }
            // Окно, где проступает ушедшая: под ней стол, а не тёмная
            // подложка (P1266).
            let waiting: CGRect? = (trio ? arriveScreen : nil).map { placed.rect($0) }
            // Снимок ушедшей — на большом месте, пока растёт новая (P1283).
            let shot: UIView? = trio ? leftover : nil
            ScrollView(.horizontal) {
                // Карта слева, календарь справа (P805).
                Sections(rects: [slots.map, slots.day, slots.calendar], content: slots.content) {
                    mapPage(width: slots.map.width, small: trio && !big(.map))
                        .frame(width: slots.map.width, height: slots.map.height)
                        .modifier(small(.map, trio && !big(.map)))
                        .background(Look.chrome)
                        .environment(\.barBelow, trio && !big(.map) ? 0 : barBelowHere)
                        .overlay(alignment: big(.map) ? .leading : .trailing) {
                            if trio { PaneRule(vertical: true) }
                        }
                        // Растёт на большое место — в своих краях до конца
                        // хода (P1397, видео автора: «маленькая карта скачком
                        // вырастает вниз, потом перемещается на большой
                        // экран»): большая карта рисуется и ниже своей рамки,
                        // под нижнюю строку, и без обрезки в первом кадре
                        // этот низ, сжатый вместе с ней, торчал под маленьким
                        // окном.
                        .modifier(ClipIf(on: trio && (!big(.map) || growScreen == .map),
                                    below: under(.map)))
                        .opacity(arriving(.map))
                        .overlay { smallCover(.map) }
                        .modifier(grow(.map, to: slots.map))
                        .id(Shell.Screen.map)
                    // Поворот iPad (P1253, автор по 412: «карта сначала плавно
                    // поворачивается, потом моргает, пропадает и пересобирается»;
                    // «движения дискретные»): прежде после поворота заново
                    // собирался весь экран, с картой, — разом. Теперь заново
                    // только страницы, что меряют окно. Новая встаёт сразу,
                    // под снимком прежней, и снимок тает (P1453): прежде
                    // новая проступала поверх прежней, но та пропадала в тот
                    // же миг, и лист моргал серым.
                    dayPage(slots.day.size)
                        .id(windowStamp)
                        .transition(.identity)
                        .frame(width: slots.day.width, height: slots.day.height)
                        .overlay {
                            if let turnShot {
                                Frozen(view: turnShot).opacity(turnShotT).allowsHitTesting(false)
                                    .transition(.identity)
                            }
                        }
                        .modifier(small(.today, trio && !big(.today)))
                        .environment(\.barBelow, trio && !big(.today) ? 0 : barBelowHere)
                        // Черта между разделами (P818): на ходу видно, где
                        // кончается один и начинается другой.
                        .overlay(alignment: .leading) { if !trio { PageSeam() } }
                        .overlay(alignment: trio && !big(.today) ? .trailing : .leading) {
                            if trio { PaneRule(vertical: true) }
                        }
                        .overlay(alignment: .top) { if trio && !big(.today) { PaneRule(vertical: false) } }
                        // Маленькая часть — в своих краях; во весь экран карточки
                        // ленты заходят под нижнюю строку (P744).
                        // Растёт на большое место — в своих краях до конца
                        // хода, как карта (P1401, P1397; видео автора:
                        // «маленький кадр увеличивается вниз на 10%»):
                        // большой «День» рисуется и под нижней строкой, и этот
                        // низ, сжатый вместе с ним, торчал под маленьким окном.
                        .modifier(ClipIf(on: trio && (!big(.today) || growScreen == .today),
                                    below: under(.today)))
                        .opacity(arriving(.today))
                        .overlay { smallCover(.today) }
                        .modifier(grow(.today, to: slots.day))
                        .id(Shell.Screen.today)
                    // Календарь меряет свою часть сам (P1259) — заново не
                    // собирается: прежде при обмене он мигал и терял месяц.
                    // Уходящий с большого места — большим до конца хода
                    // (P1273, видео автора по 418: «скачет экран» — календарь
                    // на большом месте разом перестраивался в маленький).
                    CalendarView(mode: !trio ? .plain : big(.calendar) ? .wide : .small)
                        .frame(width: slots.calendar.width, height: slots.calendar.height)
                        .modifier(small(.calendar, trio && !big(.calendar)))
                        .environment(\.barBelow, trio && !big(.calendar) ? 0 : barBelowHere)
                        .background(Desk())
                        .overlay(alignment: .leading) { if !trio { PageSeam() } }
                        .overlay(alignment: trio && !big(.calendar) ? .trailing : .leading) {
                            if trio { PaneRule(vertical: true) }
                        }
                        .overlay(alignment: .top) { if trio && !big(.calendar) { PaneRule(vertical: false) } }
                        .modifier(ClipIf(on: trio && (!big(.calendar) || growScreen == .calendar),
                                    below: under(.calendar)))
                        .opacity(arriving(.calendar))
                        .overlay { smallCover(.calendar) }
                        .modifier(grow(.calendar, to: slots.calendar))
                        .id(Shell.Screen.calendar)
                }
                .scrollTargetLayout()
                // Лента разделов — для поворота без перелёта (P1295).
                .background { TurnProbe().allowsHitTesting(false) }
                .modifier(PullShift(pull: mapPull))
                // Перемычки между частями (P1259) — тёмные, как рамка окна.
                // Черта между колонкой и большой частью — до низа экрана,
                // под нижнюю строку, как сама колонка (P1266, автор по 416:
                // «вертикальная полоса не доходит до края экрана внизу»).
                .background(alignment: .topLeading) {
                    if trio {
                        ZStack(alignment: .topLeading) {
                            // Под перемычками — стол: на нём проступают части
                            // после поворота (P1309).
                            if sideShown < 1 {
                                Desk().frame(width: geo.size.width, height: geo.size.height + barBelowHere)
                            }
                            ZStack(alignment: .topLeading) {
                                Self.gutter.frame(width: geo.size.width, height: geo.size.height)
                                Self.gutter.frame(width: Self.gap, height: geo.size.height + barBelowHere)
                                    .offset(x: Self.trioSide(geo.size.width))
                            }
                            .opacity(sideShown)
                            if let waiting {
                                Desk().frame(width: waiting.width, height: waiting.height)
                                    .offset(x: waiting.minX, y: waiting.minY)
                            }
                            if let shot {
                                Frozen(view: shot)
                                    .frame(width: leftoverRect.width, height: leftoverRect.height)
                                    .offset(x: leftoverRect.minX, y: leftoverRect.minY)
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $pageAt)
            // С самого начала — открытый раздел: при запуске это «Дневник»,
            // средняя страница. Сменился размер окна (iPad: поворот,
            // оглавление слева) — страницы собираются заново (P1197), с ними
            // и лента, и прежде она вставала на середину, на «Дневник», а
            // раздел оставался картой или календарём (P1205).
            .modifier(StartAt(page: current))
            .scrollIndicators(.hidden)
            // Карточки ленты заходят под нижнюю строку (P744).
            .scrollClipDisabled()
            .opacity(veil)
            .scrollDisabled(trio || !pagingFree)
            // Толчок — когда страница перевалила за середину; раздел
            // меняется, когда лента встала (P800: прежде менялся на ходу,
            // экран перестраивался посреди хода и дёргался в миг толчка).
            .modifier(PageWatch(at: $pageAt,
                                skip: { $0 == current || shell.spread }, feel: { Feel.thud() },
                                landed: { landed(on: $0) },
                                watch: !trio))
            // Обмен местами (P1259, автор по 414: «перестройка дёрганая,
            // моргания, непредсказуемые движения»; вместо хода всех трёх
            // частей пружиной P1255). Части встают на новые места сразу;
            // двигается одна — та, что выходит на большое место: растёт из
            // своего маленького окна, поверх всего. Ушедшая с большого места
            // уже стоит в освободившемся окне — под ней, без хода.
            // P1266 (автор по 416: «большой экран сворачивается, внизу тёмная
            // подложка, потом наезжает расширяющийся маленький — мелькание»):
            // ушедшая часть до конца хода стоит на большом месте как была, и
            // новая наползает на неё; окно, из которого вышла новая, — стол.
            // Закрытая целиком, ушедшая встаёт в это окно и проступает.
            // Большое — открытый раздел (P1439): меняет его касание маленького
            // экрана, нижняя строка и «Открыть день» с большой карты или
            // большого календаря.
            .onChange(of: current) { _, now in
                guard trio else { shownMain = now; return }
                guard now != shownMain else { return }
                let old = shownMain
                let before = Self.trio(geo.size, main: old, below: barBelowHere)
                let after = Self.trio(geo.size, main: now, below: barBelowHere)
                // «Уменьшение движения» (P1281): части меняются местами
                // растворением, без роста.
                if calm {
                    swapID &+= 1
                    dissolve {
                        growScreen = nil
                        leftover = nil
                        smallShot = nil
                        arriveScreen = nil
                        arriveT = 1
                        shownMain = now
                        rebuildDay(after.day.size)
                    }
                    return
                }
                // Снимок большой части, как она есть сейчас (P1283): лежит на
                // большом месте под растущей, пока та его не закроет.
                let origin = geo.frame(in: .global).origin
                // Вместе с полосой под нижней строкой (P1401, видео автора:
                // «на большом экране внизу неправильная полоса, мелькает и
                // пропадает изображение»): большая часть рисуется и под
                // строкой, а снимок кончался над ней — под строкой на время
                // хода проглядывало уже новое: стол, низ колонки.
                var whole = before.rect(old)
                whole.size.height += barBelowHere
                let frozen = AppWindow.current?.resizableSnapshotView(
                    from: whole.offsetBy(dx: origin.x, dy: origin.y),
                    afterScreenUpdates: false, withCapInsets: .zero)
                let small = AppWindow.current?.resizableSnapshotView(
                    from: before.rect(now).offsetBy(dx: origin.x, dy: origin.y),
                    afterScreenUpdates: false, withCapInsets: .zero)
                swapID &+= 1
                let id = swapID
                let still: Transaction = {
                    var t = Transaction()
                    t.disablesAnimations = true
                    return t
                }()
                withTransaction(still) {
                    growScreen = now
                    growFrom = before.rect(now)
                    growT = 0
                    leftover = frozen
                    leftoverRect = after.rect(now)
                    leftoverRect.size.height += barBelowHere
                    smallShot = small
                    smallT = 1
                    // Ушедшая — сразу в своём маленьком окне, проступает
                    // вместе с ростом новой (P1283, P893).
                    arriveScreen = old
                    arriveT = 0
                    shownMain = now
                    // «День» сменил мерку — собирается сразу по новой, до
                    // первого кадра хода.
                    rebuildDay(after.day.size)
                }
                NextFrame.run {
                    withAnimation(.easeOut(duration: 0.25)) { arriveT = 1 }
                    // Прежний маленький вид тает в начале роста (P1332).
                    withAnimation(.easeIn(duration: 0.18)) { smallT = 0 }
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.92)) {
                        growT = 1
                    } completion: {
                        guard id == swapID else { return }
                        withTransaction(still) {
                            growScreen = nil
                            leftover = nil
                            smallShot = nil
                            arriveScreen = nil
                            arriveT = 1
                        }
                    }
                }
            }
            // Повторы убраны или поправлены в других днях (P1340) — опись
            // перечитать: иначе картотека и календарь показывали прежнее.
            .onReceive(NotificationCenter.default.publisher(for: Repeats.changed)) { _ in
                archive.reloadSoon()
            }
            // Повернули iPad — что открыто, то и большое.
            .onChange(of: trio, initial: true) { _, _ in
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) {
                    swapID &+= 1
                    leftover = nil
                    smallShot = nil
                    arriveScreen = nil
                    arriveT = 1
                    shownMain = current
                }
            }
            // После паузы и в новых сутках — большим «Сегодня» (P1408, автор
            // по 465: «после получасовой паузы должен открываться экран
            // сегодня, даже если закрыт был на другом экране»): сразу, без
            // обмена частей — на экран ещё не смотрят.
            .onChange(of: shell.homeAsk) { _, _ in
                guard trio else { return }
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) {
                    swapID &+= 1
                    growScreen = nil
                    leftover = nil
                    smallShot = nil
                    arriveScreen = nil
                    arriveT = 1
                    shownMain = .today
                }
            }
            // Кнопок у маленького «Дня» нет (P1439).
            .onChange(of: trio && shownMain != .today, initial: true) { _, now in
                if shell.daySmall != now { shell.daySmall = now }
            }
            // Мерка «Дня» — для всего, что на его странице меряет ширину
            // (P1254, `AppWindow.page`). Окно меняется (поворот, окно рядом
            // с другим) — страница собирается заново, когда размер устоялся.
            .onChange(of: slots.day.size, initial: true) { old, now in
                pageSettle?.cancel()
                if old == now {
                    // Первый замер — до первого кадра, без хода.
                    if AppWindow.notePage(now) { windowStamp &+= 1 }
                    deckSize = now
                    return
                }
                // Картотеку на повороте не перекладывать (P1450): через миг
                // её сменит новая. Перекладка стояла три секунды, а изредка
                // не кончалась вовсе — приложение зависало. Сменилась одна
                // высота — страница та же, и картотека меняется сразу.
                if now.width == deckSize.width { deckSize = now }
                shell.ribbon.height = now.height
                // Меняется расположение, а не место (P1446): картотека и
                // запись дня потом встанут, где стояли.
                keepPlace()
                // Приложение открывается (P1452, видео автора: «моргает экран,
                // когда открываешь заново приложение»): лист собирается по
                // верной мерке сразу, до первого кадра. Прежде он гас и
                // проступал заново через полсекунды.
                if Spread.opening {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) {
                        rebuildDay(now)
                        deckSize = now
                    }
                    DeckTrail.mark("лист: собран сразу")
                    return
                }
                // Повернули ещё раз, пока снимок таял, — он уже не того размера.
                turnShotID &+= 1
                turnShot = nil
                pageSettle = Task { @MainActor in
                    // Поворот iPad кончился — потом лист (P1280).
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    guard AppWindow.notePage(now) else { deckSize = now; return }
                    let seen = !Spread.unseen && (trio || current == .today)
                    let origin = geo.frame(in: .global).origin
                    let place = trio ? slots.rect(.today) : CGRect(origin: .zero, size: now)
                    settleDay(now, over: seen ? place.offsetBy(dx: origin.x, dy: origin.y) : nil)
                }
            }
        }
    }

    /// Лист собирается по новой мерке после поворота (P1453, автор: «моргает,
    /// когда перестраивается из горизонтального в вертикальное и обратно»):
    /// прежний вид лежит сверху целым, пока новый не нарисован, и тает.
    private func settleDay(_ size: CGSize, over place: CGRect?) {
        var shot: UIView?
        // Поверх открыт чужой лист или снимок — он попал бы в вид страницы.
        if let place, let window = AppWindow.current,
           window.rootViewController?.presentedViewController == nil {
            shot = window.resizableSnapshotView(from: place, afterScreenUpdates: false, withCapInsets: .zero)
        }
        DeckTrail.mark("лист: собран заново, \(shot == nil ? "сразу" : "проступает")")
        turnShotID &+= 1
        let id = turnShotID
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            turnShot = shot
            turnShotT = 1
            deckSize = size
            windowStamp &+= 1
        }
        guard shot != nil else { return }
        // Поля и бумага новой страницы доходят на кадр-другой позже её самой.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard id == turnShotID else { return }
            withAnimation(.easeInOut(duration: Motion.big)) { turnShotT = 0 } completion: {
                guard id == turnShotID else { return }
                turnShot = nil
            }
        }
    }

    /// «День» сменил мерку при обмене — собирается по новой; картотека
    /// возвращается к той карточке, на которой её оставили (P1439).
    private func rebuildDay(_ size: CGSize) {
        guard AppWindow.notePage(size) else { return }
        keepPlace()
        deckSize = size
        windowStamp &+= 1
    }

    /// Страница «Дня» сейчас соберётся заново — запомнить, где она стояла.
    private func keepPlace() {
        shell.ribbon.hold()
        SheetPlace.hold()
    }

    /// Маленькая часть трёх частей (P1439): касание в любом месте делает её
    /// большой, внутри ничего не нажимается.
    private func small(_ screen: Shell.Screen, _ on: Bool) -> SmallPane {
        SmallPane(on: on, screen: screen) { tapSection(screen) }
    }

    /// Рост части, что выходит на большое место (P1259): из прежнего окна
    /// в своё новое, поверх остальных. Остальные — на месте.
    private func grow(_ screen: Shell.Screen, to rect: CGRect) -> GrowFrom {
        let on = growScreen == screen
        return GrowFrom(t: on ? growT : 1, from: on ? growFrom : rect, to: rect, lifted: on)
    }

    /// Насколько растущая часть видна под нижней строкой (P1421, видео
    /// автора по 475: «нижняя выскакивающая полоса» — пока часть росла,
    /// её рамка кончалась над строкой, под строкой оставался снимок прежней,
    /// а в конце хода рамка снималась, и полоса под строкой менялась
    /// разом). Теперь рамка опускается под строку тем же ходом, что и рост:
    /// в начале — ничего не торчит из маленького окна (P1401), в конце —
    /// вся полоса уже своя.
    private func under(_ screen: Shell.Screen) -> CGFloat {
        growScreen == screen ? barBelowHere * growT : 0
    }

    /// Прежний вид маленькой части поверх растущей (P1332).
    @ViewBuilder private func smallCover(_ screen: Shell.Screen) -> some View {
        if growScreen == screen, let smallShot {
            Frozen(view: smallShot)
                .opacity(smallT)
                .allowsHitTesting(false)
        }
    }

    /// Проступает ли часть в своём маленьком окне (P1266).
    private func arriving(_ screen: Shell.Screen) -> Double {
        let side = shell.spread && screen != shownMain ? sideShown : 1
        return (arriveScreen == screen ? arriveT : 1) * side
    }

    /// Сколько идёт поворот iPad — после него проступают маленькие части
    /// (P1309).
    static let turnTime: Double = 0.45


    /// Цвет перемычек между частями (P1259).
    static let gutter = Color(light: 0x3A342C, dark: 0x0E0D0B)

    /// Сколько нижняя строка закрывает снизу у страницы (P1124).
    private var barBelowHere: CGFloat {
        shell.barTop > 0 ? max(0, AppWindow.bounds.height - shell.barTop) : 0
    }

    /// Где стоят карта, «День» и календарь.
    struct Slots {
        var map: CGRect
        var day: CGRect
        var calendar: CGRect
        var content: CGSize

        func rect(_ s: Shell.Screen) -> CGRect {
            switch s {
            case .map: return map
            case .calendar: return calendar
            default: return day
            }
        }
    }

    /// Лента вбок (P799): три страницы во всю ширину, рядом.
    static func strip(_ size: CGSize) -> Slots {
        let w = size.width, h = size.height
        return Slots(map: CGRect(x: 0, y: 0, width: w, height: h),
                     day: CGRect(x: w, y: 0, width: w, height: h),
                     calendar: CGRect(x: 2 * w, y: 0, width: w, height: h),
                     content: CGSize(width: 3 * w, height: h))
    }

    /// Ширина левой колонки «трёх частей» (P1254): около трети окна.
    /// Как iPhone в руке (P1259, автор: «левые части на 7 мм уже — ровно
    /// такими, как iPhone»; прежде треть окна, 378 точек на iPad 11″): точка
    /// iPad крупнее точки iPhone примерно на шестую, и 340 точек iPad — это
    /// ширина iPhone, 393 точки.
    static func trioSide(_ width: CGFloat) -> CGFloat {
        min(340, width * 0.4).rounded()
    }

    /// Ширина нижней строки на iPad (P1296): 0,8 прежней строки лёжа
    /// (половина длинной стороны экрана, P1222) — стоя та же; не шире окна.
    /// На телефоне — во всю ширину, как была.
    static var barWidth: CGFloat? {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return nil }
        let screen = UIScreen.main.bounds.size
        let long = max(screen.width, screen.height)
        let wide = (long - 2 * Vellum.side) / 2 + 2 * Vellum.side
        return min(AppWindow.bounds.width, (wide * 0.8).rounded())
    }

    /// Ширина перемычки между частями (P1259).
    static let gap: CGFloat = 6

    /// Три части (P1254): открытый раздел — справа, большой; два других —
    /// слева, по порядку «карта, день, календарь»: сверху карта, снизу
    /// календарь; ушедший с большого места встаёт на освободившееся
    /// (автор: «день будет сворачиваться вверх»). Колонка слева — до низа
    /// окна, под нижней строкой (`below`): строка лежит только под большой
    /// частью. Клавиатура закрывает нижнюю — календарь, в нём не печатают.
    static func trio(_ size: CGSize, main: Shell.Screen, below: CGFloat) -> Slots {
        let side = trioSide(size.width)
        let column = size.height + below
        // Календарю внизу — ровно по клеткам телефонного размера (P1260,
        // автор: «клетки не должны быть меньше телефонных»; вместо 43% колонки
        // P1259), карте — всё остальное (P1259: «лучше дать место карте» —
        // клавиатура лёжа закрывает календарь почти целиком).
        let top = max(column * 0.4, column - CalendarView.smallHeight(width: side) - gap).rounded()
        let big = CGRect(x: side + gap, y: 0, width: size.width - side - gap, height: size.height)
        let up = CGRect(x: 0, y: 0, width: side, height: top)
        let down = CGRect(x: 0, y: top + gap, width: side, height: column - top - gap)
        let order: [Shell.Screen] = [.map, .today, .calendar].filter { $0 != main }
        func rect(_ s: Shell.Screen) -> CGRect {
            s == main ? big : (order.first == s ? up : down)
        }
        return Slots(map: rect(.map), day: rect(.today), calendar: rect(.calendar), content: size)
    }

    /// Страница «Дневника»: лист дня, под ним — лента картотеки (P777).
    private func dayPage(_ size: CGSize) -> some View {
        // Прежняя картотека стоит у своего края «Сегодня» (P1450).
        let deck = deckSize == .zero ? size : deckSize
        var past = false
        if case .file(.past) = shell.deck { past = true }
        return ZStack {
            // Стол — под всей страницей, не под лентой (P831): лист «Дня»
            // уходит под картотеку будущего, и стол ленты закрыл бы его.
            SearchView(height: deck.height)
                .frame(width: deck.width, height: deck.height)
                .frame(width: size.width, height: size.height, alignment: past ? .bottom : .top)
                // Лупа — на картотеке, под листом «Сегодня» (P1354): лист
                // со своим «＋» накрывает её, а не сменяет.
                .overlay(alignment: .bottomTrailing) { SearchLoupe().opacity(shell.daySmall ? 0 : 1) }
                // Картотека проступает плавно, по мере того как лист уходит
                // (P858): прежде появлялась разом с первым движением.
                .modifier(RibbonFade(ribbon: shell.ribbon, unfold: shell.ribbon.unfold,
                                     live: shell.deck.isLive,
                                     card: shell.deck.isLanding,
                                     quiet: shell.deck.isPulled && !store.isToday,
                                     beside: !store.isToday && (shell.screen == .today || shell.deck.isLanding)))
                // Пока карточка садится, картотеку не листают (P923, `docs/71`
                // §3: чего нет в таблице переходов — не происходит).
                .allowsHitTesting(shell.screen == .search && !shell.deck.isLanding)
                .accessibilityHidden(!shell.deck.isLive)
                .zIndex(0)
            // Пока открыта лента, день пропускает касания к ней: ленту
            // листают и по месту дня (P777). Справа от корешка — стол (P797).
            // Своего стола у дня нет (P842): стол — под всей страницей; справа
            // от корешка листа ничего не закрашено (P849) — видно то, что под
            // листом: в покое стол, при тяге — картотека.
            // Будущий день — под низом листа «Сегодня» (P896, вместо кольца
            // P876): лист начинается на 8 точек под полоской и заходит под неё.
            // Схема карточки, в которую складывается закрытый день (P886).
            // Место дня на экране — для раскрытия карточки (P1011).
            UnfoldGhost(unfold: shell.ribbon.unfold, size: size)
            FoldGhost(ribbon: shell.ribbon, landing: shell.ribbon.landing, fold: shell.ribbon.fold, size: size)
                .zIndex(0.5)
            DayPages()
                .frame(width: size.width,
                       // Будущий лист ниже на полоску «Сегодня» — и пока
                       // закрывается, он той же высоты (P913): прежде в миг
                       // щелчка он вырастал вверх на полоску и «прыгал на
                       // прежнее место» (видео автора к 286).
                       height: size.height - (store.isFuture ? FollowRibbon.futureTop : 0))
                .frame(width: size.width, height: size.height, alignment: .bottom)
                .modifier(FollowRibbon(ribbon: shell.ribbon, fold: shell.ribbon.fold, live: shell.deck.isLive))
                // Лист «Сегодня» внизу картотеки прошлого — под клавиатурой
                // поиска, над ней не едет (P1288).
                .modifier(SpineHeld(shell: shell))
                // У края остаётся только лист сегодняшнего дня (P863).
                .onChange(of: store.isToday, initial: true) { _, today in shell.ribbon.stick = today }
                // День закрыт в карточку (P834) — листа нет: место дня из
                // ленты ушло, и лист повисал бы где придётся (снимок проверки:
                // полэкрана листа, под ним пустой стол).
                // Тает, а не пропадает разом (P859): низ поднятого листа,
                // что торчал у верха экрана, исчезал рывком. Обратно — сразу.
                // Сворачивается вверх шторкой и уходит, когда в гнездо
                // полетела его полоса (P1015; вместо таяния листа над схемой
                // P886).
                // Пока поверх поднимается «Сегодня», лист под ним не трогают
                // (P1447).
                .allowsHitTesting(todayRise == 0 && shell.screen == .today)
                .modifier(UnfoldVeil(unfold: shell.ribbon.unfold, flight: shell.ribbon.unfold.flight))
                .modifier(FoldVeil(fold: shell.ribbon.fold, landing: shell.deck.isLanding))
        }
        // Лист «Сегодня» с экрана не уходит (P860): касание по корешку внизу
        // или по полоске низа листа вверху — назад в день. Прошедший день
        // закрыт в карточку (P834) — внизу корешок «Сегодня» сам по себе.
        // Открыт не сегодняшний день — корешок «Сегодня» торчит внизу поверх
        // него всегда (P862).
        .overlay(alignment: .topLeading) {
            TodayPeek(ribbon: shell.ribbon, live: shell.deck.isLive,
                      open: shell.screen == .search && shell.deck.isOpen,
                      card: shell.deck.isLanding, todaySheet: store.isToday,
                      future: store.isFuture, rise: todayRise, move: shell.ribbon.rise, size: size,
                      onLow: { now in if shell.todayLow != now { shell.todayLow = now } },
                      carry: { carryToday($0) }) { riseToday() }
                .modifier(SpineHeld(shell: shell))
        }
        // Клавиатура поиска в картотеке прошлого (P931): страница поднимается
        // над ней целиком — находки стоят у низа экрана и были бы под
        // клавиатурой. Стол остаётся на месте. Открыли найденную карточку —
        // день встаёт сразу на своё место, без хода вниз. Ход — пружина
        // клавиатуры (P1286): страница едет вместе с ней, а не обгоняет.
        .animation(shell.screen == .search ? SearchBar.keysMove : nil) {
            $0.offset(y: shell.screen == .search && shell.deck.isFile ? -shell.searchLift : 0)
        }
        // Строка поиска — поверх всей страницы, и листа «Сегодня» тоже
        // (P969): в картотеке прошлого она стоит под корешком «Сегодня».
        // После сдвига страницы — сама над клавиатурой, со страницей не едет.
        .overlay(alignment: .bottom) { SearchBar().opacity(shell.daySmall ? 0 : 1) }
        // Стол — и под нижней строкой (P1303, видео автора по 425): карточки
        // ленты заходят под строку (P744), а стол кончался над ней, и пока
        // картотека подъезжала, по бокам под строкой желтела подложка дня.
        .background(alignment: .top) {
            Desk().frame(height: size.height + barBelowHere).allowsHitTesting(false)
        }
    }

    /// Страница карты. Палец двигает карту, поэтому лента на ней не листается
    /// — к «Дневнику» ведёт полоска у правого края: ведёшь по ней влево
    /// (P805; карта слева от «Дневника»).
    /// Карта собирается при первом открытии и дальше остаётся (P814).
    /// Лента едет за пальцем (P819; прежде стояла и по отпусканию прыгала):
    /// отпустили дальше четверти экрана или взмахом — доезжает до «Дневника»,
    /// иначе мягко возвращается.
    private func mapPage(width: CGFloat, small: Bool) -> some View {
        ZStack(alignment: .trailing) {
            // В трёх частях (P1254) карта видна всегда — собрана сразу.
            if mapReady || shell.screen == .map || shell.spread {
                MapScreen(pane: shell.spread ? width : nil, small: small)
            } else { Color.clear }
            // Полоска — ниже кнопок карты справа сверху (P1103, автор: «очень
            // плохо нажимаются кнопки спутника и режима»): с P1016 кнопки
            // стоят у самого края, и полоска шириной 18 лежала поверх их
            // правой трети — касание там уходило полоске, а не кнопке.
            // В трёх частях (P1254) ленты вбок нет — нет и полоски.
            if !shell.spread {
                Color.clear
                    .frame(width: 18)
                    .contentShape(Rectangle())
                    .padding(.top, MapSide.column + 70)
                    .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                        .onChanged { drag in
                            if mapPull.x == 0 { Feel.warm() }
                            mapPull.x = min(0, drag.translation.width)
                        }
                        .onEnded { drag in
                            let go = drag.translation.width < -width / 4
                                || drag.predictedEndTranslation.width < -width / 2
                            guard go else {
                                withAnimation(.glide) { mapPull.x = 0 }
                                return
                            }
                            // Скорость и ширина — для хода одним движением (P857, `follow`).
                            mapPull.speed = drag.velocity.width
                            mapPull.width = width
                            // Замер (P1019): здесь на видео «Дневник» прыгал.
                            FrameWatch.shared.start("с карты полоской, отпустили")
                            // Взмах не листает ленту дальше «Дневника» (P1024).
                            mapSettling = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                mapSettling = false
                                // След (P1028): где лента и сдвиг, когда её отперли.
                                DeckTrail.mark(String(format: "полоска карты: лента снова листается, раздел %@, сдвиг %.0f",
                                                      "\(pageAt.map { "\($0)" } ?? "?")", mapPull.x))
                            }
                            // Сперва раздел (P840): на карте лента разделов
                            // заперта — палец двигает карту, — и ход ленты,
                            // заказанный до смены раздела, не шёл (P829: карта
                            // возвращалась, потом мелькал календарь). Раздел
                            // меняется — лента отпирается, и `follow` ведёт её к
                            // «Дневнику» тем же ходом, каким уходит сдвиг за
                            // пальцем: одно движение с места, где отпустили.
                            tapSection(.today)
                        })
            }
        }
        .accessibilityHidden(!shell.spread && shell.screen != .map)
    }

    /// Ленту разделов можно листать пальцем: не на карте, не пока тянут
    /// картотеку или несут дело, не под листком и не во время переезда.
    /// С картотеки ушли на карту или календарь — вернёмся в неё же (P907).
    @State private var ribbonAway = false
    /// Лист пера (P1348). Не наблюдается здесь: всё окно перерисовывалось
    /// бы на каждый штрих — лист следит за собой сам (`PenLayer`).
    private var hand: HandDesk { .shared }
    /// Лист «Сегодня» поднимается с открытого дня (P924): 1 — снизу,
    /// −1 — сверху, 0 — нет.
    @State private var todayRise = 0
    /// Полоску карты только что отпустили (P1024): лента разделов полсекунды
    /// не листается — иначе она подхватывала взмах и проезжала «Дневник»
    /// до календаря (автор по 335).
    @State private var mapSettling = false

    private var pagingFree: Bool {
        !shell.deck.isPulled && !shell.holding && !overlays.showingSettings && overlays.settingsPull == nil
            && overlays.movingTask == nil && shell.screen != .map
            && vault.moving == nil && !mapSettling && !shell.penWriting
    }

    /// Открытый раздел; лента картотеки — продолжение «Дневника».
    private var current: Shell.Screen {
        shell.screen == .search ? .today : shell.screen
    }

    /// Лента встала на страницу. Если её пролистали пальцем — раздел
    /// меняется, как по касанию внизу; если её повела кнопка — уже сменился.
    private func landed(on page: Shell.Screen) {
        // В трёх частях (P1254) лента не листается — раздел меняют кнопки.
        guard page != current, !shell.spread else { return }
        // Раздел меняется, когда лента встала (P1019): замер — что после.
        FrameWatch.shared.start("встала на \(page), раздел меняется")
        // С картотеки на карту или календарь — картотека остаётся как была,
        // и возвращаемся в неё же (P907, автор: «должен возвращаться туда,
        // где был»). Прежде картотека закрывалась, и возврат вёл на «Сегодня».
        if shell.deck.isOpen {
            if shell.screen == .search && page != .today { ribbonAway = true }
            else if !(ribbonAway && page == .today) { closeRibbonNow() }
        }
        store.prune()
        LaunchClock.opened("\(page)", since: Date())
        open(page)
        if page != .today { archive.reloadSoon() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.save() }
    }

    // MARK: - Разделы

    private var tabbar: some View {
        HStack(spacing: 0) {
            // Календарь, день, карта (P773; прежде и поиск, P239): картотеку
            // вытягивают из «Дня». Глобус нарисован автором (P248).
            // Как лента вбок: карта, дневник, календарь (P805).
            section("карта", T("Карта", "Map"), .map)
            section("сегодня", T("Дневник", "Diary"), .today)
            section("календарь", T("Календарь", "Calendar"), .calendar)
        }
        // Значки — на кальке, не во всю ширину (P1123).
        .padding(.horizontal, Vellum.side + 6)
        // Тоньше на пару миллиметров (P613; прежде 55 — P506): та же
        // строка встаёт над клавиатурой и не должна занимать там много.
        .padding(.vertical, 1)
        .frame(height: SectionsRow.height)
        // Над значками — полоса под край кальки (P746, P1123).
        .padding(.top, Vellum.lip)
        // Над полосой «домой» — её высота у самого окна, она не меняется
        // от клавиатуры (P447), меряется раскладкой (P450).
        .padding(.bottom, homeLift)
        // Калька (P1123, P1124; вместо кожаного переплёта P745 и крафта P751).
        .background(alignment: .top) {
            BarCover()
                .ignoresSafeArea(edges: .bottom)
        }
        // iPad (P1296, автор по 423: «лёжа поуже на 20%, и такого же размера
        // стоя»; уточняет P1222 — вдвое уже окна лёжа): одна ширина в обоих
        // положениях, посередине; по бокам видна страница.
        .frame(width: Self.barWidth)
        // В трёх частях (P1254) — посередине большой части, справа; слева
        // под ней колонка карты и календаря идёт до низа окна. Стоя —
        // посередине окна.
        .frame(width: shell.spread ? AppWindow.bounds.width - Self.trioSide(AppWindow.bounds.width) - Self.gap
                                   : Self.barWidth == nil ? nil : AppWindow.bounds.width)
        // Страница «Сегодня» по бокам от кальки и под ней (P1291, автор по
        // 422: «нажимаю левее и правее фиксированной строки — никакой
        // реакции»): полоска ловит касания только над строкой — вид дня
        // кончается у её верха, ниже касание до полоски не доходит. Ловит
        // сама строка, под значками и калькой: они нажимаются как прежде.
        .background {
            if shell.todayLow && keyboard.height == 0 && (!shell.spread || current == .today) {
                TodayGrip(up: true, whole: true) { riseToday() }
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        // Где верх строки — по нему листок настроек кончается над значками
        // и рамкой открытого раздела (P424).
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { shell.barTop = g.frame(in: .global).minY }
                    .onChange(of: g.frame(in: .global).minY) { _, y in shell.barTop = y }
            }
        }
    }

    /// Отступ под полосой «домой» и ещё немного вверх (P491): названия под
    /// значками стояли на самой нижней линии. Берётся и высота полосы у
    /// окна — мерка раскладкой иногда приходит нулём (P469).
    /// Выше прежнего на 10 точек (P686): кнопки лежали над самой полосой, и
    /// смах «домой» задевал их. Ещё на 8 выше (P761: «чтобы пальцем не
    /// захватывать нижнюю кнопку айфона») — кожа под значками шире.
    private var homeLift: CGFloat {
        // Калька — ниже, как строка разделов Телеграма (P1125, автор: «по
        // габаритам ориентироваться на Телеграм»): низ кальки — около 20
        // точек над краем экрана; отменяет подъём P686, P761.
        let bar = max(homeBar, windowBottom)
        // На iPad строка лежала на полосе «домой» (P1242, автор по снимку
        // 410: «наезжает на системную полосу внизу»): у iPad полоса ниже и
        // шире телефонной, а отступ под ней — всего 20 точек. Строка — на
        // 16 точек выше, над полосой.
        if UIDevice.current.userInterfaceIdiom == .pad { return bar > 0 ? bar + 6 : 30 }
        return bar > 0 ? bar - 10 : 14
    }

    /// Порог у дня в открытой картотеке (P779) и «несут пальцем» (P799).
    private func wireRibbon() {
        Hold.report = { [shell] now in
            if shell.holding != now { shell.holding = now }
        }
        shell.ribbon.walls = { [shell] in
            // У прошедшего дня, закрытого в карточку, места дня в ленте нет —
            // нет и стены (P834).
            shell.screen == .search && shell.deck.isFile
        }
        // Карточки дошли до конца, и дальше тянули один лист (P1443): он
        // уже лёг в день сам — картотека под ним закрывается без хода.
        shell.ribbon.wantDay = { [shell] in
            guard shell.screen == .search else { return shell.ribbon.refresh() }
            todayLanded()
        }
    }

    /// Касание по разделу — внизу экрана или в строке над клавиатурой
    /// (P423): одно и то же.
    private func tapSection(_ target: Shell.Screen) {
        // Открыты настройки — касание по нижней строке только убирает их
        // (P656, P659); раздел открывает уже следующее касание.
        if overlays.showingSettings {
            overlays.tuckIn()
            return
        }
        store.prune()
        // «Дневник» из картотеки, когда открыт прошедший день, — на сегодня
        // (P850): прежде лента доезжала к открытому дню, и кнопка вела в
        // прошлое. Сразу, без хода, как касание карточки (P796).
        if target == .today && (shell.screen == .search || (shell.screen == .today && !store.isToday)) {
            riseToday()
            return
        }
        // Раздел меняется сразу, а запись дня и перечитывание папки идут
        // следом, в следующем такте (P472): раньше они шли до смены экрана
        // и держали палец — перечитывание читает каждый файл папки, чем
        // больше дневник (и iCloud), тем дольше кнопка «думала». Только
        // уход на другой день пишет прежний день сразу — иначе запись
        // легла бы не в тот день.
        let again = shell.screen == target
        DeckTrail.mark("кнопка раздела \(target)\(again ? ", повторно" : "")")
        if !again { LaunchClock.opened("\(target)", since: Date()) }
        // Замер (P1019); с полоски карты он уже идёт.
        if !again, mapPull.x == 0 { FrameWatch.shared.start("кнопка \(shell.screen) → \(target)") }
        let changesDay = target == .today && again && !store.isToday
        if changesDay { store.save() }
        // Каждый раздел помнит, где его оставили (P576): ушли с прошлого дня,
        // месяца или находки на карту — по нажатию возвращаемся туда же.
        // Второе нажатие по открытому разделу — в исходное состояние:
        // «День» — на сегодня, календарь — на этот месяц, поиск — пустой,
        // карта — туда, где человек сейчас (P577). Прежде второе нажатие
        // убирало плашку (P501) — отменено.
        if again {
            switch target {
            case .today:
                if !store.isToday {
                    // Без загиба листа (P779; прежде дорога домой
                    // листалась, P164).
                    shell.say(T("Вернулись на сегодня", "Back to today"))
                    shell.asks.goHome = true
                }
                return
            case .calendar:
                shell.calendarHome = true
                return
            case .search:
                // Кнопки «Поиск» больше нет (P773).
                return
            case .map:
                shell.map.home += 1
                return
            }
        }
        open(target)
        if target != .today {
            // Опись читается в стороне, запись дня — после того, как раздел
            // уже поехал (P483): ничто не стоит между касанием и ходом.
            archive.reloadSoon()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.save() }
    }

    private func section(_ icon: String, _ name: String, _ target: Shell.Screen,
                         system: Bool = false) -> some View {
        // Картотека — часть «Дневника» (P893): кнопка горит и в ней, а не
        // вспыхивает, когда лист «Сегодня» встал на место.
        let on = current == target
        let k = SectionsRow.scale
        let act = { tapSection(target) }
        // Срабатывает в миг касания (P565), а не когда палец отпустили, как
        // обычная кнопка iPhone; само касание кнопки — только если касания
        // не было (VoiceOver).
        return Button { if TouchDown.takeRelease() { act() } } label: {
            VStack(spacing: 3) {
                // Значки нарисованы автором от руки и обведены в вектор:
                // ежедневник, раскрытый в начале, посередине и в конце.
                Group {
                    if system {
                        Image(systemName: icon).resizable().scaledToFit().padding(4)
                    } else {
                        Image(icon).renderingMode(.template).resizable().scaledToFit()
                    }
                }
                // Книжка на 10%, микроскоп на 5% крупнее прочих (P227).
                .frame(width: 35 * k * SectionsRow.grow(target), height: 35 * k * SectionsRow.grow(target))
                // Того же размера, что в строке разделов над клавиатурой
                // (P425, P613).
                Text(name).font(Look.sans(SectionsRow.font, weight: on ? .medium : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    // Не сжимать по высоте (P510): в тесной нижней полосе
                    // надпись ужималась на 8%, и выходило мельче, чем вверху.
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Открытый раздел — на светлой подушке. Подушка выходит за
            // значок наружу и не меняет высоты полосы (P218).
            // Окантовка открытого раздела (P414) — тонкая рамка его цвета.
            // На кальке (P1123): прочие — карандашом, открытый — чернилами,
            // на светлой подушке с окантовкой.
            // Подушка — полукругом, как калька под ней (P1125), и у всех
            // разделов одна (P1149, автор: «обведены овалом не одинаково,
            // зазор между краем строки и обводкой карты»): во всю ячейку
            // раздела, не по ширине надписи; от края кальки — 5 точек со
            // всех сторон, скругление кальки и подушки — одно на двоих.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Capsule(style: .continuous)
                    .fill(on ? BarInk.pad : .clear)
                    .overlay(Capsule(style: .continuous)
                        .strokeBorder(on ? BarInk.frame : .clear, lineWidth: 1))
                    .padding(.horizontal, -1)
                    .padding(.top, -2))
            .foregroundStyle(on ? BarInk.lit : BarInk.ink)
        }
        .buttonStyle(TouchDownStyle(action: act))
        .accessibilityIdentifier("bottom.\(target)")
        // Долгого нажатия у кнопок нет (P492): действия дня — в меню на трёх
        // точках; системное меню задерживало и обычное касание.
    }

    /// Открыть раздел: плашка надвигается на книгу, книга остаётся на месте.
    ///
    /// Ход тяжёлый: долгое торможение без отскока. Так ведёт себя предмет с
    /// весом — его не бросают, он доезжает сам и гасит скорость о воздух.
    /// Быстрый ход читался бы как смена экрана, а не как движение вещи.
    private func open(_ target: Shell.Screen) {
        var target = target
        // «Дневник» с карты или календаря — в картотеку, если ушли из неё (P907).
        if target == .today, ribbonAway, shell.deck.isOpen, shell.screen != .search, shell.screen != .today {
            target = .search
        }
        if target != shell.screen { hideKeyboard() }
        shell.screen = target
    }

    /// Лента разделов — к открытому разделу (P799). Касание внизу ведёт её
    /// ходом, с виджета, из напоминания, после паузы — сразу (P583).
    private func follow(from old: Shell.Screen, to new: Shell.Screen) {
        // Лента картотеки (P777) — не раздел, а продолжение дня.
        if new == .search, pageAt == .today || !ribbonAway {
            shell.instant = false
            shell.go(.place(open: true))
            ribbonAway = false
            return
        }
        // Возврат в картотеку с карты или календаря (P907): страницу
        // «Дневника» — на место, картотека на ней как была.
        let back = new == .search
        if back { ribbonAway = false }
        let page: Shell.Screen = back ? .today : new
        let instant = shell.instant
        shell.instant = false
        if shell.deck.isOpen, !back {
            // С картотеки на карту или календарь — она остаётся (P907).
            if old == .search && page != .today {
                ribbonAway = true
            } else
            // Из ленты в день: лента доезжает до места дня (P777).
            if old == .search && page == .today && !instant {
                Feel.thud()
                backToDay()
                return
            } else {
                closeRibbonNow()
            }
        }
        guard pageAt != page else { return }
        // С карты за пальцем — одним движением (P857): ведёт только сдвиг,
        // лента разделов стоит на карте, пока он не дошёл до «Дневника», и
        // встаёт на него, когда всё уже стоит, — без хода (P1031, видео
        // автора к 339: при быстром взмахе лента в миг отпускания вставала
        // на календарь, а раздел был «Дневник»; медленный взмах шёл верно).
        // Прежде лента вставала на «Дневник» в миг отпускания, а сдвиг
        // пересчитывался на ширину страницы — так и прыгала лишняя страница.
        if old == .map, page == .today, !instant, mapPull.x < 0, mapPull.width > 0 {
            Feel.thud()
            let width = mapPull.width
            let rest = width + mapPull.x
            let speed = rest > 1 ? min(20, max(0, -mapPull.speed / rest)) : 0
            // Ход — со следующего кадра (P1020, замер автора на 334: смена
            // раздела держит телефон 0,05–0,09 с, и ход, начатый в тот же
            // такт, показывал первый кадр уже на трети пути).
            NextFrame.run {
                withAnimation(.interpolatingSpring(duration: Motion.glide, bounce: 0, initialVelocity: speed)) {
                    mapPull.x = -width
                } completion: {
                    // Лента отперта кадром раньше: встаёт сама, а не пока
                    // заперта (P1031).
                    mapSettling = false
                    NextFrame.run {
                        var still = Transaction()
                        still.disablesAnimations = true
                        withTransaction(still) {
                            pageAt = page
                            mapPull.x = 0
                        }
                        DeckTrail.mark("полоска карты: лента встала на «Дневник»")
                    }
                }
            }
            return
        }
        if instant {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { pageAt = page }
        } else if calm {
            // «Уменьшение движения» (P1281): раздел сменяется растворением.
            Feel.thud()
            dissolve {
                pageAt = page
                mapPull.x = 0
            }
        } else {
            // Толчок — вместе с нажатием (P268).
            Feel.thud()
            // С карты за пальцем (P840): сдвиг уходит тем же ходом, что
            // лента, — вместе одно движение. Со следующего кадра (P1020):
            // раздел уже сменился, экран перестроен, ход — с начала.
            NextFrame.run {
                withAnimation(.glide) {
                    pageAt = page
                    mapPull.x = 0
                }
            }
        }
    }

    /// Мягкая смена без хода (P1281, «Уменьшение движения»; Apple HIG:
    /// вместо полёта — растворение): разделы бледнеют, меняются и
    /// проступают снова, всего около четверти секунды.
    private func dissolve(_ change: @escaping () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withAnimation(.easeOut(duration: Motion.tap)) { veil = 0.35 } completion: {
            withTransaction(still) { change() }
            NextFrame.run {
                withAnimation(.easeIn(duration: Motion.tap)) { veil = 1 }
            }
        }
    }

    /// Лента доезжает местом дня на экран, и день снова живой (P777).
    private func backToDay() {
        let ribbon = shell.ribbon
        // Карточка ещё садится — досадить разом (P923).
        ribbon.landing.hurry?()
        let finish = { [shell, archive] in
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { shell.go(.backInDay) }
            // Опись — когда лента уже закрыта (P797).
            archive.reloadSoon()
        }
        if ribbon.seen {
            ribbon.glide(to: 0, then: finish)
        } else {
            // Место дня далеко в ленте: сперва лента встаёт у дня (день за
            // краем, с той стороны, где он был), затем доезжает до него.
            ribbon.settle(ribbon.y < 0 ? -1 : 1) {
                ribbon.glide(to: 0, then: finish)
            }
        }
    }

    /// «Сегодня» из картотеки — касанием корешка или кнопкой «Дневник»
    /// (P878: плавно и равномерно, одним путём). Лист выходит оттуда, где
    /// он торчит (P896, вместо кольца): со стороны прошлого — корешком
    /// снизу и поднимается; со стороны будущего — низом листа сверху и
    /// опускается (прежде, по кольцу, всегда снизу).
    private func riseToday() {
        let ribbon = shell.ribbon
        // Карточка ещё садится — досадить разом (P923).
        ribbon.landing.hurry?()
        guard shell.screen == .search || (shell.screen == .today && !store.isToday),
              !ribbon.busy, todayRise == 0 else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        let still = quiet
        // Открыт прошедший или будущий день (P924; отменяет P879 — «сперва
        // он складывается в свою карточку, потом поднимается „Сегодня“»):
        // сегодняшний лист сразу ложится поверх него. Карточка открытого дня
        // не садится вовсе — лента под листом стоит, где её оставили.
        if shell.screen == .today {
            guard shell.go(.today) else { return }
            hideKeyboard()
            Feel.thud()
            store.save()
            let rise = ribbon.rise
            rise.p = 0
            withTransaction(still) { todayRise = store.isFuture ? -1 : 1 }
            // Ход — по кадрам экрана (P926): день под листом меняется на
            // сегодня ровно тогда, когда лист лёг.
            rise.glide.run(Motion.big, step: { rise.p = $0 }) {
                withTransaction(still) {
                    ribbon.reset()
                    store.go(to: DayStore.today())
                    todayRise = 0
                }
                rise.p = 0
                archive.reloadSoon()
            }
            return
        }
        guard case .file = shell.deck else { return }
        Feel.thud()
        // Со стороны будущего «Сегодня» сверху (P896).
        liftToday(top: ribbon.y < 0)
    }

    /// «Сегодня» из открытой картотеки (P926, автор по 291: «сначала
    /// появляется картотека будущего, потом скачком снова прошлого, и
    /// наконец она закрывается экраном сегодня»). Лист «Сегодня» идёт сам —
    /// оттуда, где торчит: корешком снизу вверх или полоской сверху вниз
    /// (P896), — а картотека под ним стоит, где была, и тает. Прежде лента
    /// сперва ехала к месту сегодняшнего дня (`Ribbon.settle`): далеко от
    /// сегодня это были два её прыжка на глазах.
    private func liftToday(top: Bool) {
        let ribbon = shell.ribbon
        guard !ribbon.inHand else { return }
        let from = ribbon.hold(top ? -1 : 1)
        ribbon.lifting.run(Motion.big, step: { p in ribbon.carry(from * (1 - p)) }) { todayLanded() }
    }

    /// Лист «Сегодня» лёг в день (касание края P926 или тяга за край P1423):
    /// картотека закрывается без хода — она под листом.
    private func todayLanded() {
        let ribbon = shell.ribbon
        var still = Transaction()
        still.disablesAnimations = true
        let on: Bool = withTransaction(still) {
            guard shell.go(.backInDay) else { return false }
            shell.screen = .today
            return true
        }
        guard on else {
            ribbon.refresh()
            return
        }
        // Картотека закрыта — место дня под день, опись перечитать.
        ribbon.park()
        archive.reloadSoon()
    }

    /// Край «Сегодня» в открытой картотеке тянут пальцем (P1423, автор
    /// 22.12: «всё должно быть точно так же», как открытие P1422): движется
    /// только лист, карточки под ним стоят. За порогом — лист доезжает в
    /// день, не дотянули — назад к краю. Тянут за карточки, а они дошли до
    /// конца, — та же хватка, её берёт сама лента (P1443).
    private func carryToday(_ move: TodayGrip.Carry) {
        let ribbon = shell.ribbon
        switch move {
        case .began:
            guard shell.screen == .search, shell.deck.isFile else { return }
            _ = ribbon.gripBegin()
        case .moved(let dy):
            ribbon.gripMove(dy)
        case .ended(let dy, let speed):
            ribbon.gripEnd(dy, speed: speed) { todayLanded() }
        case .lost:
            ribbon.gripEnd(nil, speed: 0) { todayLanded() }
        }
    }

    /// Закрыть ленту без хода — она под другой плашкой, её не видно.
    private func closeRibbonNow() {
        guard shell.deck.isLive else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { shell.go(.closeNow) }
        ribbonAway = false
        shell.ribbon.release()
        shell.ribbon.park()
        archive.reloadSoon()
    }
}

/// Где лента разделов встаёт, когда собирается (P1205): на открытом
/// разделе — карта слева, «Дневник» посередине, календарь справа. Только при
/// сборке; дальше её ведут кнопки и палец.
private struct StartAt: ViewModifier {
    let page: Shell.Screen

    private var anchor: UnitPoint {
        switch page {
        case .map: return .leading
        case .calendar: return .trailing
        default: return .center
        }
    }

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            // При смене ширины (поворот iPad, P1253) лента держит открытый
            // раздел на месте: прежде смещение оставалось в прежних точках,
            // и на ходу поворота был виден кусок соседнего раздела.
            content.defaultScrollAnchor(anchor, for: .initialOffset)
                .defaultScrollAnchor(anchor, for: .sizeChanges)
        } else {
            content.defaultScrollAnchor(anchor)
        }
    }
}

/// Расстановка разделов (P1254): лентой вбок — рядом во всю ширину; в трёх
/// частях — по местам. Те же три страницы, своими местами: смена расстановки
/// идёт ходом, а не сборкой заново.
private struct Sections: Layout {
    let rects: [CGRect]
    let content: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        content
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, view) in subviews.enumerated() where i < rects.count {
            let r = rects[i]
            view.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(r.size))
        }
    }
}

/// Тонкая черта между частями (P1254).
private struct PaneRule: View {
    let vertical: Bool

    var body: some View {
        Rectangle()
            .fill(Look.rule)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
            .allowsHitTesting(false)
    }
}

/// Маленький экран iPad лёжа (P1439, автор: «маленькие экраны являются
/// дополнительным шагом к большому, как бы буфером намерения человека»):
/// показывает, что связано с большим, а касание в любом месте делает его
/// самого большим. Кнопок на нём нет — по этому и видно, что здесь смотрят.
private struct SmallPane: ViewModifier {
    let on: Bool
    let screen: Shell.Screen
    let open: () -> Void

    private var name: String {
        switch screen {
        case .map: return T("Карта", "Map")
        case .calendar: return T("Календарь", "Calendar")
        default: return T("Дневник", "Diary")
        }
    }

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!on)
            .accessibilityHidden(on)
            .overlay {
                if on {
                    Button {
                        Feel.light()
                        open()
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(PaneTouch())
                    .accessibilityLabel(name)
                    .accessibilityIdentifier("pane.\(screen)")
                }
            }
    }
}

/// Отклик маленького экрана (P1439): под пальцем он чуть темнеет.
private struct PaneTouch: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(Color.black.opacity(configuration.isPressed ? 0.08 : 0).allowsHitTesting(false))
            .animation(.easeOut(duration: Motion.tap), value: configuration.isPressed)
    }
}

/// Обрезать по краям — только маленькую часть (P1254). Одной формой,
/// без ветвей: страница при обмене местами остаётся той же.
private struct ClipIf: ViewModifier {
    let on: Bool
    /// Насколько рамка заходит вниз под нижнюю строку (P1421).
    var below: CGFloat = 0

    /// Только iPad: на телефоне частей нет, и страница не обрезается вовсе.
    private static let pad = UIDevice.current.userInterfaceIdiom == .pad

    func body(content: Content) -> some View {
        if Self.pad { content.clipShape(PaneClip(open: !on, below: below)) } else { content }
    }
}

private struct PaneClip: Shape {
    let open: Bool
    var below: CGFloat = 0

    /// Рамка растёт вниз ходом роста части (P1421).
    var animatableData: CGFloat {
        get { below }
        set { below = newValue }
    }

    func path(in r: CGRect) -> Path {
        var frame = r
        frame.size.height += below
        return Path(open ? r.insetBy(dx: -3000, dy: -3000) : frame)
    }
}

/// Часть растёт из прежнего окна на своё место (P1259): та же страница,
/// уже собранная по новой мерке, сжата в прежнее окно и разжимается —
/// без перекладки на каждом кадре. Пока растёт — поверх остальных.
struct GrowFrom: ViewModifier {
    let t: CGFloat
    let from: CGRect
    let to: CGRect
    let lifted: Bool

    func body(content: Content) -> some View {
        content
            .modifier(GrowEffect(t: t, from: from, to: to))
            .zIndex(lifted ? 1 : 0)
    }
}

private struct GrowEffect: GeometryEffect {
    var t: CGFloat
    let from: CGRect
    let to: CGRect

    var animatableData: CGFloat {
        get { t }
        set { t = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard t < 1, to.width > 0, to.height > 0 else { return ProjectionTransform() }
        let sx = (from.width + (to.width - from.width) * t) / to.width
        let sy = (from.height + (to.height - from.height) * t) / to.height
        let x = (from.minX - to.minX) * (1 - t)
        let y = (from.minY - to.minY) * (1 - t)
        return ProjectionTransform(CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: x, ty: y))
    }
}

/// Неподвижный снимок части (P1283): держит большое место, пока на него
/// растёт новая. Снимок делает сам iPhone — с картой и снимками как есть.
private struct Frozen: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.isUserInteractionEnabled = false
        box.clipsToBounds = true
        put(view, in: box)
        return box
    }

    func updateUIView(_ box: UIView, context: Context) {
        if view.superview !== box { put(view, in: box) }
    }

    private func put(_ shot: UIView, in box: UIView) {
        box.subviews.forEach { $0.removeFromSuperview() }
        shot.frame = box.bounds
        shot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(shot)
    }
}


/// Лист и корешок «Сегодня» остаются внизу, пока страница картотеки прошлого
/// поднята над клавиатурой поиска (P1288, автор: «корешок поднимать над
/// клавиатурой не нужно, пусть клавиатура его закрывает»): тот же ход, что
/// у страницы, в обратную сторону — они стоят.
struct SpineHeld: ViewModifier {
    @ObservedObject var shell: Shell

    func body(content: Content) -> some View {
        content.animation(shell.screen == .search ? SearchBar.keysMove : nil) {
            $0.offset(y: shell.screen == .search && shell.deck.isFile ? shell.searchSpine : 0)
        }
    }
}
