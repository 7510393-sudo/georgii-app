import SwiftUI
import UserNotifications

/// Чужие клавиатуры (P633): по просьбе человека приложение не пускает в свои
/// поля клавиатуры из App Store — «полный доступ» даёт им видеть набранное.
final class KeyboardGate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     shouldAllowExtensionPointIdentifier id: UIApplication.ExtensionPointIdentifier) -> Bool {
        !(id == .keyboard && UserDefaults.standard.bool(forKey: Prefs.ownKeyboardOnly))
    }
}

@main
struct ChronothecaApp: App {
    @UIApplicationDelegateAdaptor(KeyboardGate.self) private var keyboardGate
    @StateObject private var vault: Vault
    @StateObject private var store: DayStore
    @StateObject private var archive: Archive
    @StateObject private var shell = Shell()
    @Environment(\.scenePhase) private var phase
    init() {
        // След перечитывания дня — в «Замеры» (P991).
        DayStore.trace = { StampTrace.note($0) }
        _ = LaunchClock.start
        // Превью заранее читает экран, просит нижний слой (P973).
        Photo.warmer = PhotoWarm.run
        Prefs.settleFont()
        Prefs.settleLook()
        // Напоминания видны и при открытом приложении (P260).
        if NSClassFromString("XCTestCase") == nil {
            UNUserNotificationCenter.current().delegate = BellDelegate.shared
        }
        let vault = Vault()
        _vault = StateObject(wrappedValue: vault)
        _store = StateObject(wrappedValue: DayStore(vault: vault))
        _archive = StateObject(wrappedValue: Archive(vault: vault))
        LaunchClock.step(T("приложение создано", "app created"))
    }

    /// Сегодняшний день — на плане или на дневнике. План и дневник — одна
    /// страница (P408): на дневник её прокручивает «приземление».
    private func openToday(diary: Bool) {
        // Без хода плашки (P583): с виджета — сразу «День».
        if shell.screen != .today { shell.instant = true }
        // Сначала экран и вкладка — они рисуются в тот же миг; день читается
        // следом (P709): прежде приложение сперва читало день, и открытая
        // страница висела ещё около полусекунды, прежде чем смениться на «День»
        // (запись автора 30.10: возврат из фона через виджет).
        shell.tab = diary ? .diary : .plan
        shell.screen = .today
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [store, shell] in
            store.go(to: DayStore.today())
            shell.asks.landOnDiary = diary
            shell.asks.landing += 1
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(vault)
                .environmentObject(store)
                .environmentObject(archive)
                .environmentObject(shell)
                .environmentObject(shell.map)
                .environmentObject(shell.overlays)
                .environmentObject(shell.search)
                .environmentObject(shell.asks)
                // Касание по виджету: chronotheca://today/plan или /diary —
                // открыть сегодняшний день на этой вкладке (P382).
                // Касание по виджету (P711): приложение открывается там, где
                // его оставили сегодня; начались новые сутки — на «Дне»
                // сегодняшнем (это решает возвращение из фона, ниже). Прежде
                // виджет всегда вёл на сегодняшний план или дневник, и
                // прежняя страница на глазах сменялась «Днём».
                .onOpenURL { _ in }
                // Вечернее напоминание — сразу в сегодняшний дневник (P466).
                .onReceive(NotificationCenter.default.publisher(for: BellDelegate.evening)) { _ in
                    openToday(diary: true)
                }
                // Простой полчаса при открытом приложении — на сегодня (P1408):
                // уход в фон это решает ниже, а iPad на подставке не гаснет.
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
                    IdleWatch.install()
                    guard phase == .active, IdleWatch.due(minutes: Shell.awayMinutes) else { return }
                    IdleWatch.settled = true
                    shell.startOver(store)
                    shell.noteToday()
                }
        }
        .onChange(of: phase) { old, now in
            switch now {
            // Уходя с экрана — записать сразу. Запись идёт через полсекунды
            // после последней буквы, и смахнутое приложение этих полсекунд
            // может не дождаться: последние слова пропадали (решение P184).
            case .inactive:
                // Возвращаемся из фона, а сутки сменились — на «День»
                // сегодняшний сразу, до того как приложение станет видно
                // целиком (P711): прежде это делалось позже, и прежняя
                // страница успевала мелькнуть.
                if old == .background, shell.newDaySinceLeft() {
                    shell.startOver(store)
                    shell.noteToday()
                }
                store.save()
            case .background:
                // Уходя в фон — клавиатуру убрать (P794, вместо возврата без
                // въезда P763): после разблокировки iPhone поднимал её сам,
                // и строка над ней с вложениями вставала посреди экрана, а
                // самой клавиатуры не было (снимок автора). Вернувшись,
                // человек видит лист; писать дальше — одно касание.
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                to: nil, from: nil, for: nil)
                store.save()
                shell.rememberLeft(store)
            // Вернувшись — сверить день с диском: пока приложение стояло,
            // запись могли поправить на Mac или на другом устройстве, и
            // старая копия не должна лечь поверх новой (P183).
            case .active:
                // Отсчёт простоя — заново с возвращения (P1408).
                IdleWatch.install()
                IdleWatch.touched()
                let newDay = shell.newDaySinceLeft()
                store.comeBack(newDay: newDay)
                // Вернулись на сегодня — больше не «новый день»: иначе каждый
                // заход в «Пункт управления» снова уводил бы на сегодня (P1232).
                if newDay { shell.noteToday() }
                // Опись папки — в стороне (P565): прежде она читалась
                // целиком до первого кадра, и приложение открывалось долго.
                archive.reloadSoon()
                // Прочее — когда страница уже на экране и отвечает (P565).
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [vault, store, shell] in
                    // Повторяющиеся дела — дописать на год вперёд (P359).
                    Repeats.extendAll(vault: vault, open: store.date)
                    // Пролежавшее в корзине 30 дней — стереть (P371, одна корзина P954).
                    Trash.purgeOld(vault)
                    // Колокольчики есть, а это устройство промолчит — сказать (P1480).
                    store.syncUpcomingReminders {
                        Reminders.trouble { shell.say($0, for: 6) }
                    }
                    store.fetchWeatherIfNeeded()
                    // Записи давно не уходят в iCloud — мягко сказать, раз в день (P575).
                    if vault.uploadStuck(), Vault.mayTellStuck() {
                        shell.say(T("Записи этих дней пока не ушли в iCloud — может быть, в нём нет места. "
                                    + "Подробнее — «Данные в сохранности?» в настройках.",
                                    "Entries from these days have not reached iCloud yet — perhaps it has no space. "
                                    + "More in Settings, “Is my data safe?”."), for: 6)
                    }
                }
                // Наступил новый день — «День» сегодняшний; иначе остаёмся
                // там, где были (P686, отменяет P346).
                if newDay { shell.startOver(store) }
            @unknown default:
                break
            }
        }
    }
}
