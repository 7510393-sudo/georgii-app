import SwiftUI

/// Плашка «Сверить» (P1196, P1198, P1207): что сделать на другом
/// устройстве, код из шести цифр, ход и итог, знакомые устройства.
/// Пока плашка открыта, устройство ищет другое в сети; закрыли — ушло.
struct SyncSheet: View {

    @EnvironmentObject private var vault: Vault
    @EnvironmentObject private var store: DayStore
    @EnvironmentObject private var archive: Archive
    @Environment(\.dismiss) private var dismiss
    @StateObject private var link = SyncLink()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(T("На другом устройстве откройте RollingDays: «Настройки» → «Сверить». Оба — в одной сети Wi-Fi или через точку доступа iPhone.",
                           "On the other device, open RollingDays: Settings → Sync. Both on the same Wi-Fi, or through an iPhone’s hotspot."))
                    Text(T("Свои и чужие правки одного дня складываются: чужие строки — с названием устройства. Удалённое на одном уходит в корзину на другом, насовсем ничего не стирается.",
                           "Edits to the same day on both are put together: the other device’s lines carry its name. What was deleted on one goes to the bin on the other; nothing is erased for good."))
                        .foregroundStyle(Look.inkSoft)
                    stage
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Look.chrome, in: RoundedRectangle(cornerRadius: 10))
                        .animation(.easeInOut(duration: 0.25), value: link.phase)
                    Text(T("Дома или через точку доступа своего iPhone; в общественных сетях устройства часто не видят друг друга.",
                           "At home or through your own iPhone’s hotspot; on public networks devices often can’t see each other."))
                        .font(Look.sans(13)).foregroundStyle(Look.inkSoft)
                    if !link.known.isEmpty { knownPart }
                }
                .font(Look.sans(15))
                .foregroundStyle(Look.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(20)
            }
            .navigationTitle(T("Сверить", "Sync"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(T("Готово", "Done")) { dismiss() }
                }
            }
        }
        .onAppear(perform: start)
        .onDisappear { link.stop() }
        // Ушли из приложения — из сети тоже (P1198).
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            link.pause()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            if link.phase == .idle { start() }
        }
    }

    private func start() {
        // Несохранённое — в файл до сверки, иначе сверится прежнее.
        store.save()
        link.start(vault: vault) {
            store.load()
            archive.reload()
        }
    }

    @ViewBuilder private var stage: some View {
        switch link.phase {
        case .idle, .searching:
            HStack(spacing: 10) {
                ProgressView()
                Text(T("Ищу другое устройство…", "Looking for the other device…"))
            }
        case .connecting:
            HStack(spacing: 10) {
                ProgressView()
                Text(T("Нашлось, соединяю…", "Found it, connecting…"))
            }
        case .code(let code, let confirmed):
            VStack(alignment: .leading, spacing: 12) {
                Text(T("Такой же код на другом устройстве?", "Is the same code on the other device?"))
                Text(code)
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .accessibilityIdentifier("sync.code")
                if confirmed {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(T("Жду «Совпадает» на другом…", "Waiting for “Matches” on the other…"))
                    }
                    .foregroundStyle(Look.inkSoft)
                } else {
                    HStack(spacing: 12) {
                        Button(T("Совпадает", "Matches")) { link.confirm() }
                            .buttonStyle(.borderedProminent)
                        Button(T("Не совпадает", "Doesn’t match")) { link.reject() }
                            .buttonStyle(.bordered)
                    }
                }
            }
        case .syncing(let done, let total):
            VStack(alignment: .leading, spacing: 8) {
                Text(T("Сверяю…", "Syncing…"))
                if total > 0 {
                    ProgressView(value: Double(done), total: Double(total))
                    Text("\(done) / \(total)").font(Look.sans(13)).foregroundStyle(Look.inkSoft)
                } else {
                    ProgressView()
                }
            }
        case .finished(let report):
            VStack(alignment: .leading, spacing: 8) {
                Text(report.total == 0 && report.skipped == 0
                     ? T("Сверено: всё уже одинаковое.", "Synced: everything was already the same.")
                     : T("Сверено.", "Synced."))
                    .font(Look.sans(15, weight: .semibold))
                if report.total > 0 {
                    Text(summary(report)).foregroundStyle(Look.inkSoft)
                }
                if report.skipped > 0 {
                    Text(T("Не сверено файлов: \(report.skipped) — их меняли во время сверки или они ещё в облаке. Сверьте ещё раз позже.",
                           "Files not synced: \(report.skipped) — they changed during the sync or are still in the cloud. Try again later."))
                        .foregroundStyle(.orange)
                }
                again
            }
        case .mismatch:
            VStack(alignment: .leading, spacing: 8) {
                Text(T("Коды разные — связь закрыта, ничего не сверено. Возможно, рядом чужое устройство; лучше сверяться дома или через точку доступа своего iPhone.",
                       "The codes differ — the connection is closed, nothing was synced. Perhaps another device is nearby; it is better to sync at home or through your own iPhone’s hotspot."))
                again
            }
        case .failed(let why):
            VStack(alignment: .leading, spacing: 8) {
                Text(T("Не вышло: \(why).", "It didn’t work: \(why)."))
                Text(T("Сверенное до этого осталось; остальное сверится в следующий раз.",
                       "What was synced so far stays; the rest will sync next time."))
                    .foregroundStyle(Look.inkSoft)
                again
            }
        }
    }

    private var again: some View {
        Button(T("Сверить ещё раз", "Sync again"), action: start)
            .buttonStyle(.bordered)
    }

    private func summary(_ r: SyncLink.Report) -> String {
        var parts: [String] = []
        if r.received > 0 { parts.append(T("получено \(r.received)", "received \(r.received)")) }
        if r.sent > 0 { parts.append(T("отправлено \(r.sent)", "sent \(r.sent)")) }
        if r.merged > 0 { parts.append(T("сложено \(r.merged)", "put together \(r.merged)")) }
        if r.trashed > 0 { parts.append(T("в корзину \(r.trashed)", "to the bin \(r.trashed)")) }
        return T("Файлов: ", "Files: ") + parts.joined(separator: ", ")
    }

    private var knownPart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("Знакомые устройства — сверяются без кода", "Known devices — sync without a code"))
                .font(Look.sans(13, weight: .semibold))
            ForEach(link.known) { peer in
                HStack {
                    Text(peer.device)
                    Text(peer.added.formatted(date: .abbreviated, time: .omitted))
                        .font(Look.sans(13)).foregroundStyle(Look.inkSoft)
                    Spacer()
                    Button(T("Забыть", "Forget")) { link.forget(peer) }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}
