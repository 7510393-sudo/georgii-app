import StoreKit
import SwiftUI

/// Покупка (M14, P432): месяц всё целиком, дальше — разовая покупка.
///
/// Проба по правилам Apple (3.1.1) — бесплатная покупка «30-day Trial»:
/// человек сам её «покупает» за 0, и с этой минуты идёт месяц. Дата пробы
/// и полная покупка живут у Apple, привязаны к Apple ID и переживают
/// переустановку и новый телефон.
///
/// Месяц кончился, а покупки нет — **написанное читается всегда**, нельзя
/// только писать новое (M14). Импорт бесплатен всегда.
///
/// Никого не запирать по ошибке: если товары у Apple не нашлись (их ещё не
/// завели, нет сети, тесты), приложение работает целиком. Запирается только
/// тот, кому покупка действительно доступна.
///
/// Подарок — код предложения в App Store (`docs/41`): погашенный код
/// приходит сюда же обычной покупкой.
@MainActor
final class Purchase: ObservableObject {

    static let shared = Purchase()

    static let trialID = "com.kobiashvili.diary.trial30"
    static let fullID = "com.kobiashvili.diary.full"
    static let trialDays = 30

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
        if owned { return .owned }
        guard full != nil else { return .unavailable }
        guard let trialStart else {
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
        } catch {
            full = nil
            trial = nil
        }
        await refresh()
        // Первый запуск — предложить начать месяц; месяц кончился — сказать.
        if state == .notStarted || state == .expired { asking = true }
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

    /// Строка для настроек.
    var summary: String {
        switch state {
        case .owned: return T("куплено — навсегда", "purchased — for good")
        case .trial(let n): return T("пробный месяц: впереди дней — \(n)", "trial month: \(n) days ahead")
        case .notStarted: return T("пробный месяц не начат", "trial month not started")
        case .expired: return T("месяц позади — всё читается, писать дальше — после покупки",
                                "the month is over — everything reads; writing on needs the purchase")
        case .unavailable: return T("покупка пока недоступна — всё открыто", "purchase not available yet — everything is open")
        }
    }
}

/// Листок покупки: что даёт месяц, что будет после, сколько стоит —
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
                        Text(T("Надеемся, он был хорошим. Всё написанное — ваше и читается как прежде. Чтобы писать дальше — одна покупка, навсегда.",
                               "We hope it was a good one. Everything you wrote is yours and reads as before. To keep writing — one purchase, for good."))
                    } else {
                        Text(T("Попробуйте всё целиком, месяц, без урезаний. Понравится — одна покупка за \(purchase.priceText), навсегда и без подписки.",
                               "Try the whole app for a month, nothing held back. If you like it — one purchase of \(purchase.priceText), for good, no subscription."))
                        Text(T("Решите не покупать — ничего не потеряете: всё написанное остаётся вашим, в вашей папке, и читается всегда.",
                               "Decide not to buy and you lose nothing: everything you wrote stays yours, in your folder, readable forever."))
                            .foregroundStyle(Look.inkSoft)
                    }
                    if purchase.state == .notStarted {
                        // P1108 (тестировщик закрыл окно на первом запуске и
                        // не понял, почему не пишется).
                        Text(T("Чтобы писать, начните месяц — он ни к чему не обязывает. Читать можно и без него.",
                               "To write, start the month — it commits you to nothing. Reading works without it."))
                            .font(Look.sans(15, weight: .semibold))
                            .foregroundStyle(Look.ink)
                        Button {
                            Task { await purchase.buy(purchase.trial) }
                        } label: {
                            Text(T("Дайте попробовать — месяц бесплатно", "Let me try — a month free")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(purchase.busy || purchase.trial == nil)
                    }
                    if purchase.state != .owned {
                        Button {
                            Task { await purchase.buy(purchase.full) }
                        } label: {
                            Text(purchase.state == .expired
                                 ? T("Остаюсь — \(purchase.priceText) навсегда", "I'm staying — \(purchase.priceText) for good")
                                 : T("Сразу навсегда — \(purchase.priceText)", "For good right away — \(purchase.priceText)"))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(purchase.busy || purchase.full == nil)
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
        case .expired: return T("Пока только читать", "Just reading for now")
        case .notStarted: return T("Не сейчас", "Not now")
        default: return T("Закрыть", "Close")
        }
    }

    private var headline: String {
        switch purchase.state {
        case .owned: return T("RollingDays — ваш навсегда. Спасибо.", "RollingDays is yours for good. Thank you.")
        case .expired: return T("Месяц пролетел", "The month flew by")
        case .trial(let n): return T("Пробный месяц: впереди дней — \(n)", "Trial month: \(n) days ahead")
        default: return T("Месяц — в подарок", "A month on us")
        }
    }
}
