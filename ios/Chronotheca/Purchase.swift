import StoreKit
import SwiftUI

/// Покупка (P1132, P1134; прежде M14, P432 — «месяц всё целиком»):
/// бесплатная часть всегда, полная — на пробу 14 дней, дальше разовая
/// покупка.
///
/// Проба по правилам Apple (3.1.1) — бесплатная покупка «14-day Trial»
/// (номер товара прежний, `trial30`): человек сам её «покупает» за 0, и с
/// этой минуты идут две недели. Дата пробы и полная покупка живут у Apple,
/// привязаны к Apple ID и переживают переустановку и новый телефон.
///
/// Проба кончилась, а покупки нет — бесплатная часть (`Plus`, P1306):
/// дневник, три дела в день с «Как прошло?», одно вложение в день, точки на
/// карте; **всё написанное видно всегда**.
/// Импорт бесплатен всегда.
///
/// Никого не запирать по ошибке: если магазин ни разу не ответил (первый
/// запуск без сети, тесты), приложение работает целиком. Дальше без ответа
/// магазина — последнее известное состояние: покупка и проба известны
/// телефону и без сети, а бесплатная часть — по метке `answeredKey` (P1307,
/// дыра режима полёта: прежде без сети открывалось всё).
///
/// Учётная запись App Store из России (P1305): Apple там покупок не отдаёт,
/// магазин не отвечает — бесплатная часть, как у всех, без особых надписей.
/// Страна — по самому магазину (`Storefront`), не по местоположению.
///
/// Подарок — код предложения в App Store (`docs/41`): погашенный код
/// приходит сюда же обычной покупкой.
@MainActor
final class Purchase: ObservableObject {

    static let shared = Purchase()

    static let trialID = "com.kobiashvili.diary.trial30"
    static let fullID = "com.kobiashvili.diary.full"
    static let trialDays = 14
    /// О каком состоянии уже сказали окном: «notStarted» или «expired» (P1134).
    static let offeredKey = "purchase.offered"
    /// Показать бесплатную часть, хотя проба или покупка есть, — переключатель
    /// в «Замерах», только в TestFlight (P1135): автору с начатой пробой
    /// иначе её не увидеть.
    static let pretendFreeKey = "purchase.pretendFree"
    /// Снимок окна покупки для проверки Apple (P1144): в съёмке товаров нет,
    /// окно рисуется как у нового человека, кнопки — не серые.
    static var preview = false
    /// Магазин хоть раз ответил товарами (P1307): дальше без ответа — не
    /// «всё открыто», а последнее известное состояние.
    static let answeredKey = "purchase.answered"
    /// Страна учётной записи App Store, последняя известная (P1305).
    static let countryKey = "purchase.country"

    @Published private(set) var full: Product?
    @Published private(set) var trial: Product?
    @Published private(set) var owned = false
    @Published private(set) var trialStart: Date?
    @Published private(set) var busy = false
    @Published var problem: String?
    /// Показать листок покупки.
    @Published var asking = false

    private var listening: Task<Void, Never>?


    enum State: Equatable {
        case owned
        case trial(daysLeft: Int)
        case notStarted
        case expired
        /// Товаров у Apple нет — всё открыто.
        case unavailable
    }

    var state: State {
        // Как у нового человека — переключатель в «Замерах», только в
        // TestFlight (P1135): и бесплатная часть, и окно покупки как в
        // первый раз.
        // Снимки для App Store (P1217): строка «Полной версии» в настройках
        // — «куплено», а не «покупка пока недоступна» симулятора.
        if !Self.preview, ProcessInfo.processInfo.environment["CHRONOTHECA_APPSTORE"] == "1" { return .owned }
        if Self.preview || (Build.testing && UserDefaults.standard.bool(forKey: Self.pretendFreeKey)) { return .notStarted }
        if owned { return .owned }
        // Тестировщикам — всё (P1324, автор: «конечно открой тестировщикам
        // всё»): тестировщик из России остался после пробы с бесплатной
        // частью, а купить там нечем. Бесплатную часть они видят
        // переключателем выше.
        if Self.testFlight { return .owned }
        // Магазин не ответил (P1305, P1307): впервые и не из России — всё
        // открыто; иначе — как известно телефону (проба или бесплатная часть).
        guard full != nil || Self.known else { return .unavailable }
        guard let trialStart else {
            if full == nil { return .notStarted }
            // Пробный месяц у Apple не нашёлся (нет в этой стране, не
            // одобрен, сеть) — начать его нечем: кнопка «Начать бесплатный
            // месяц» серая. Прежде такой человек был заперт насовсем (P1105,
            // тестировщик по 371: «весь текст не даёт себя редактировать»).
            return trial == nil ? .unavailable : .notStarted
        }
        let passed = Calendar.current.dateComponents([.day], from: trialStart, to: Date()).day ?? 0
        let left = Self.trialDays - passed
        return left > 0 ? .trial(daysLeft: left) : .expired
    }

    private init() {}

    /// Сборка из TestFlight, не из App Store (P1324). Сборки проверок и
    /// снимков (`DEBUG`) — как у покупателей: на них проверяется бесплатная
    /// часть.
    private static let testFlight: Bool = {
        #if DEBUG
        return false
        #else
        return Build.testing
        #endif
    }()

    /// Состояние известно и без ответа магазина: магазин отвечал прежде или
    /// учётная запись из России, где покупок нет (P1305, P1307).
    private static var known: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: answeredKey) || d.string(forKey: countryKey) == "RUS"
    }

    /// При запуске: слушать покупки (и погашенные коды), спросить товары и
    /// то, что уже куплено.
    func start() {
        guard listening == nil, NSClassFromString("XCTestCase") == nil, !Vault.isPreview else { return }
        listening = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let t) = update { await t.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    func load() async {
        do {
            let found = try await Product.products(for: [Self.trialID, Self.fullID])
            full = found.first { $0.id == Self.fullID }
            trial = found.first { $0.id == Self.trialID }
            if full != nil { UserDefaults.standard.set(true, forKey: Self.answeredKey) }
        } catch {
            full = nil
            trial = nil
        }
        // Страна учётной записи (P1305): без сети магазин её не скажет —
        // тогда остаётся последняя известная.
        if let country = await Storefront.current?.countryCode {
            UserDefaults.standard.set(country, forKey: Self.countryKey)
        }
        await refresh()
        // Первый запуск — предложить пробу; проба кончилась — сказать. По
        // разу (P1134): бесплатная часть работает и без окна, оно не
        // приходит при каждом запуске.
        // Не сразу (P1209): при первом запуске в эту секунду идёт
        // мультфильм и выбор папки — окно открывалось под ними или вовсе
        // не открывалось, а «по разу» уже числилось. Теперь — `due`, и окно
        // открывает `offerIfDue`, когда на экране уже записи.
        let now = state == .notStarted ? "notStarted" : state == .expired ? "expired" : ""
        if !now.isEmpty, UserDefaults.standard.string(forKey: Self.offeredKey) != now {
            due = true
        }
    }

    /// Пора предложить окно — ждёт, пока первый запуск кончится.
    @Published private(set) var due = false

    /// Открыть окно, если пора; «по разу» отмечается, только когда оно
    /// действительно открылось.
    func offerIfDue() {
        guard due else { return }
        due = false
        let now = state == .notStarted ? "notStarted" : state == .expired ? "expired" : ""
        guard !now.isEmpty else { return }
        UserDefaults.standard.set(now, forKey: Self.offeredKey)
        if !asking { open() }
    }

    /// Открыть листок покупки. Если прошлое открытие не удалось (на экране
    /// было другое окно), флаг остался поднятым, и новое нажатие ничего бы
    /// не меняло — сначала опустить, потом поднять (P1209).
    func open() {
        guard asking else { return asking = true }
        asking = false
        DispatchQueue.main.async { self.asking = true }
    }

    /// Магазин не ответил: спросить ещё раз (P1209).
    func retry() async {
        busy = true
        defer { busy = false }
        problem = nil
        await load()
        // Окно уже открыто — «по разу» отметить, второй раз не открывать.
        offerIfDue()
    }

    func refresh() async {
        var isOwned = false
        var started: Date?
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let t) = entitlement, t.revocationDate == nil else { continue }
            if t.productID == Self.fullID { isOwned = true }
            if t.productID == Self.trialID { started = t.originalPurchaseDate }
        }
        owned = isOwned
        trialStart = started
        // Бесплатная часть (P1132, вместо запрета писать P908): проба не
        // начата или кончилась. Строка «Здоровья» считается заново.
        let free = state == .expired || state == .notStarted
        let was = !Plus.open
        UserDefaults.standard.set(free, forKey: Plus.key)
        if was != free { HealthDay.changed() }
        objectWillChange.send()
    }

    func buy(_ product: Product?) async {
        guard let product else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let check):
                if case .verified(let t) = check { await t.finish() }
                await refresh()
                if state != .notStarted { asking = false }
            case .userCancelled, .pending: break
            @unknown default: break
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    /// «Восстановить покупки» — обязательная кнопка по правилам Apple.
    func restore() async {
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refresh()
    }

    var priceText: String { full?.displayPrice ?? "£15" }

    /// Оплата через App Store сейчас не проходит (P1329): учётная запись
    /// там, где Apple покупок пока не проводит (Россия, P1305), и магазин
    /// цены не дал. Человеку — не «магазин не ответил, попробуйте ещё»,
    /// а что полная версия ждёт его.
    var paymentPaused: Bool {
        full == nil && UserDefaults.standard.string(forKey: Self.countryKey) == "RUS"
    }

    /// Надпись автора (P1329): без «страны» и «региона».
    static let pausedText = T("Как только оплата через App Store заработает, всё откроется здесь. Мы ждём этого вместе с вами.",
                              "As soon as payment through the App Store works again, everything will open right here. We’re waiting for it together with you.")

    /// Строка для настроек.
    var summary: String {
        if paymentPaused, state == .expired || state == .notStarted {
            return T("бесплатная часть; как только оплата через App Store заработает, всё откроется здесь",
                     "the free part; as soon as payment through the App Store works again, everything will open here")
        }
        switch state {
        case .owned: return T("куплено — навсегда", "purchased — for good")
        case .trial(let n): return T("проба: впереди дней — \(n)", "trial: \(n) days ahead")
        case .notStarted: return T("бесплатная часть: дневник, три дела в день, одно вложение в день, точки на карте",
                                   "free part: the diary, three tasks a day, one attachment a day, places on the map")
        case .expired: return T("проба позади — бесплатная часть; всё написанное видно",
                                "trial over — the free part; everything you wrote stays visible")
        case .unavailable: return T("покупка пока недоступна — всё открыто", "purchase not available yet — everything is open")
        }
    }
}

/// Листок покупки: что бесплатно, что даёт проба, что будет после, сколько стоит —
/// всё сказано до начала пробы, как требует Apple.
struct PurchaseSheet: View {
    @ObservedObject var purchase: Purchase
    @Environment(\.dismiss) private var dismiss
    @State private var redeeming = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(headline)
                        .font(Look.serif(22, weight: .semibold))
                        .foregroundStyle(Look.ink)
                    // Тон — на одной стороне с человеком (P1112, `docs/91`).
                    if purchase.state == .expired {
                        Text(T("Надеемся, они были хорошими. Всё написанное — ваше и видно как прежде, дневник и три дела в день пишутся и дальше. Дела и вложения без счёта и остальное — одна покупка, навсегда.",
                               "We hope they were good ones. Everything you wrote is yours and stays visible, and the diary and three tasks a day keep going. Unlimited tasks and attachments and the rest — one purchase, for good."))
                    } else if purchase.state != .owned {
                        // Что бесплатно и что в полной версии (P1306).
                        Text(T("Дневник, три дела в день с «Как прошло?», одно вложение в день и точки на карте — бесплатно, всегда. Дела и вложения без счёта, повтор дел, погода, шаги и «Здоровье», навигатор и описание мест, «Сверить» с другим устройством — в полной версии.",
                               "The diary, three tasks a day with “How did it go?”, one attachment a day and places on the map are free, always. Unlimited tasks and attachments, repeating tasks, weather, steps and Health, directions and notes on places, Sync with another device — in the full version."))
                        if !purchase.paymentPaused {
                        Text(T("Попробуйте полную версию две недели, без урезаний. Понравится — одна покупка за \(purchase.priceText), навсегда и без подписки.",
                               "Try the full version for two weeks, nothing held back. If you like it — one purchase of \(purchase.priceText), for good, no subscription."))
                        }
                        Text(T("Решите не покупать — ничего не потеряете: всё написанное остаётся вашим, в вашей папке, и видно всегда.",
                               "Decide not to buy and you lose nothing: everything you wrote stays yours, in your folder, and always visible."))
                            .foregroundStyle(Look.inkSoft)
                    }
                    // Оплата не проходит (P1329) — кнопок, которые не сработают, нет.
                    if purchase.state == .notStarted && !purchase.paymentPaused {
                        Text(T("Начать пробу можно в любой день — она ни к чему не обязывает.",
                               "You can start the trial any day — it commits you to nothing."))
                            .font(Look.sans(15, weight: .semibold))
                            .foregroundStyle(Look.ink)
                        Button {
                            Task { await purchase.buy(purchase.trial) }
                        } label: {
                            Text(T("Дайте попробовать — две недели бесплатно", "Let me try — two weeks free")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(purchase.busy || (purchase.trial == nil && !Purchase.preview))
                    }
                    // Магазин не ответил (P1209): сказать и дать спросить
                    // ещё раз — прежде кнопки молча серели.
                    if purchase.paymentPaused && !Purchase.preview {
                        Text(Purchase.pausedText)
                            .font(Look.sans(15, weight: .semibold))
                            .foregroundStyle(Look.ink)
                    } else if purchase.full == nil && !Purchase.preview {
                        Text(T("Магазин App Store пока не ответил. Проверьте связь и попробуйте ещё раз.",
                               "The App Store hasn’t answered yet. Check the connection and try again."))
                            .foregroundStyle(Look.inkSoft)
                        Button {
                            Task { await purchase.retry() }
                        } label: {
                            Text(T("Попробовать ещё раз", "Try again")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(purchase.busy)
                    }
                    if purchase.state != .owned && !purchase.paymentPaused {
                        Button {
                            Task { await purchase.buy(purchase.full) }
                        } label: {
                            Text(purchase.state == .expired
                                 ? T("Остаюсь — \(purchase.priceText) навсегда", "I'm staying — \(purchase.priceText) for good")
                                 : T("Сразу навсегда — \(purchase.priceText)", "For good right away — \(purchase.priceText)"))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(purchase.busy || (purchase.full == nil && !Purchase.preview))
                    }
                    HStack {
                        Button(T("Восстановить покупки", "Restore purchases")) {
                            Task { await purchase.restore() }
                        }
                        Spacer()
                        Button(T("Ввести код", "Redeem a code")) { redeeming = true }
                    }
                    .font(Look.sans(14))
                    .disabled(purchase.busy)
                    if purchase.busy { ProgressView() }
                    if let problem = purchase.problem {
                        Text(problem).font(Look.sans(13)).foregroundStyle(.red)
                    }
                }
                .font(Look.sans(15))
                .padding(20)
            }
            .navigationTitle(T("RollingDays", "RollingDays"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(closeTitle) { dismiss() }
                }
            }
            .offerCodeRedemption(isPresented: $redeeming) { _ in
                Task { await purchase.refresh() }
            }
        }
    }

    private var closeTitle: String {
        switch purchase.state {
        case .expired: return T("Пока бесплатно", "Free for now")
        case .notStarted: return T("Не сейчас", "Not now")
        default: return T("Закрыть", "Close")
        }
    }

    private var headline: String {
        switch purchase.state {
        case .owned: return T("RollingDays — ваш навсегда.", "RollingDays is yours for good.")
        case .expired: return T("Две недели пролетели", "Two weeks flew by")
        case .trial(let n): return T("Проба: впереди дней — \(n)", "Trial: \(n) days ahead")
        default: return T("Две недели — в подарок", "Two weeks on us")
        }
    }
}
