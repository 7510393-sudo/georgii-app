import SwiftUI
import UIKit
import ImageIO
import AVFoundation
import UniformTypeIdentifiers

extension Photo {
    /// Сторона, по которой читается снимок для страницы (P1245, автор по 411
    /// на iPad: «на странице снимки карты и записи размыты, а открытые —
    /// резкие»). Клетка снимка — четверть ширины окна: на iPhone 84 точки, на
    /// iPad лёжа 284. Читалось по `thumbSide` (130 точек × 3 = 390 точек
    /// картинки) — для iPad вдвое меньше нужного, и снимки экрана с мелким
    /// текстом расплывались (фото это прощают). Теперь — по клетке и
    /// плотности экрана; на iPhone — как прежде.
    static var pageSide: CGFloat {
        max(thumbSide, (DiaryEditor.photoSize.width * UIScreen.main.scale / 3).rounded(.up))
    }
}

/// Уменьшенный снимок в клетке.
///
/// Клетка всегда одного размера, пока снимок читается, — место под него
/// уже отведено, и ничего не сдвигается, когда он приходит (P113).
struct PhotoThumb: View {

    let url: URL?
    /// Видео: вместо снимка — его первый кадр и знак «играть» (P214).
    var video = false
    @State private var image: UIImage?
    /// Чья картинка сейчас показана (P555): на том же месте ряда может
    /// оказаться другой снимок — тогда прежняя картинка не годится.
    @State private var shown: URL?

    init(url: URL?, video: Bool = false) {
        self.url = url
        self.video = video
        _image = State(initialValue: url.flatMap { Photo.cache.object(forKey: $0.path as NSString) })
    }

    var body: some View {
        Rectangle()
            .fill(Look.chrome)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: video ? "video" : "photo")
                        .font(.system(size: 16))
                        .foregroundStyle(Look.inkFaint)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Look.rule))
            .task(id: url) { await load() }
    }

    private func load() async {
        if shown != url {
            shown = url
            image = url.flatMap { Photo.cache.object(forKey: $0.path as NSString) }
        }
        guard image == nil, let url else { return }
        let got: UIImage?
        if video {
            got = await Photo.poster(url, side: 160)
        } else {
            got = await Task.detached(priority: .userInitiated) {
                Photo.load(url, side: Photo.pageSide)
            }.value
        }
        guard let got else { return }
        Photo.cache.setObject(got, forKey: url.path as NSString)
        image = got
    }
}

/// Прежние вложения дня — конец страницы, рядами по четыре (P546, P618):
/// снимки, видео, голос, файлы и точки. Превью берут долгим
/// нажатием своим жестом (P380, P541) — несут в текст, в план или на другое
/// место в ленте; подержали и не повели — крестик (P432).
struct PhotoStrip: View {

    let photos: [URL?]
    /// Точки на карте в ленте (P588) — по местам ряда; у файла — `nil`.
    var points: [GeoPoint?] = []
    var onOpen: ((Int) -> Void)?
    /// Своё перенесение превью (дневник, P380): долгое нажатие и ход
    /// пальца по экрану — вместо системного перетаскивания, у которого
    /// не было ни синей рамки, ни раздвигания строк.
    var onCarry: ((Int, Lift, CGPoint) -> Void)? = nil
    /// Превью, которое сейчас несут, — на своём месте оно бледное.
    var carried: Int? = nil
    /// Крестик (P432): подержали превью и не повели — у него крестик, как у
    /// точки в тексте; повели — крестик уходит, превью несут.
    var onRemove: ((Int) -> Void)? = nil
    /// Сторона превью: над клавиатурой они мельче (P541).
    var size: CGFloat = PhotoStrip.side
    /// Где превью в окне — по нему крестик встаёт на угол (`Cross`, P713).
    @State private var places: [Int: CGRect] = [:]

    /// Как снимок в тексте — в пять строк дневника (P383; прежде 60,
    /// P275), с промежутком, как между снимками в тексте (P557).
    static var side: CGFloat { DiaryEditor.photoSize.width }
    /// Промежуток тот же, что между снимками в тексте (P557).
    private let gap: CGFloat = DiaryEditor.photoGap

    var body: some View {
        // Рядами по четыре, как вложения в записи (P618): ленты, что
        // листалась вбок, больше нет.
        VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(stride(from: 0, to: photos.count, by: 4)), id: \.self) { start in
                HStack(spacing: gap) {
                    ForEach(start..<min(start + 4, photos.count), id: \.self) { i in
                        cell(i)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func kind(_ i: Int) -> Diary.Kind {
        photos[i].map { Diary.kind(of: $0.lastPathComponent) } ?? .photo
    }

    /// Снимок — уменьшенной картинкой; голос и документ — плиткой с
    /// значком и расширением (P209).
    private func point(_ i: Int) -> GeoPoint? { points.indices.contains(i) ? points[i] : nil }

    @ViewBuilder private func face(_ i: Int) -> some View {
        if let point = point(i) {
            // Точка — тем же квадратом, что в записи и в плане (P588).
            PointSquare(point: point)
        } else {
            fileFace(i)
        }
    }

    @ViewBuilder private func fileFace(_ i: Int) -> some View {
        switch kind(i) {
        case .photo:
            PhotoThumb(url: photos[i])
        case .video:
            PhotoThumb(url: photos[i], video: true)
        case .audio:
            FileTile(icon: "waveform", label: T("голос", "voice"))
        case .file:
            FileTile(icon: "doc.text",
                     label: photos[i].map { $0.pathExtension.lowercased() } ?? T("файл", "file"))
        }
    }

    /// Касание по превью — открыть его. Крестик убирает касание мимо него —
    /// по покрывалу `Cross` (P713).
    private func tapped(_ i: Int) {
        onOpen?(i)
    }

    /// Подержали — крестик, как везде (P713, P720).
    private func arm(_ i: Int) {
        guard let onRemove, let frame = places[i] else { return }
        let label = point(i) != nil ? T("Удалить точку", "Delete place")
            : kind(i) == .photo ? T("Удалить снимок", "Delete photo") : T("Удалить файл", "Delete file")
        Cross.show(at: frame, label: label, onCross: { onRemove(i) })
    }

    private func cell(_ i: Int) -> some View {
        face(i)
            .frame(width: size, height: size)
            // Название — у самого превью, а не у всей клетки (P571): прежде
            // оно накрывало и крестик, и тот был не виден ни VoiceOver, ни
            // проверкам.
            .accessibilityElement()
            .accessibilityLabel(point(i) != nil ? T("Точка на карте", "Place on the map")
                                : kind(i) == .photo ? T("Фотография \(i + 1)", "Photo \(i + 1)")
                                : kind(i) == .video ? T("Видео", "Video")
                                : kind(i) == .audio ? T("Голосовая запись", "Voice note") : T("Файл", "File"))
            // Для проверок движения: вложение с нижней строки (P962).
            .accessibilityIdentifier("strip.item")
            .contentShape(Rectangle())
            .onTapGesture { tapped(i) }
            // Долгое нажатие и касание — жестами iPhone поверх превью (P541):
            // быстро провели — ряд едет, подержали — превью взято, и ряд
            // уже не едет. Крестик ложится выше — его касание своё.
            .modifier(ThumbCarry(report: onCarry.map { f -> (Lift, CGPoint) -> Void in
                { phase, spot in f(i, phase, spot) }
            }, stayed: onRemove == nil ? nil : { arm(i) }, together: true, tap: { tapped(i) }))
            .opacity(carried == i ? 0.3 : 1)
            // Где превью на экране — чтобы, отпустив над полоской, поставить
            // взятое на место соседа (P380), и для крестика на углу (P713).
            .background(GeometryReader { geo in
                let frame = geo.frame(in: .global)
                Color.clear
                    .onAppear {
                        places[i] = frame
                        if onCarry != nil { StripZones.cells[i] = frame }
                    }
                    .onChange(of: frame) { _, now in
                        places[i] = now
                        if onCarry != nil { StripZones.cells[i] = now }
                    }
            })
    }
}

/// Плитка голоса или документа в полоске.
struct FileTile: View {
    let icon: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 18))
            Text(label).font(Look.sans(9.5)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Look.inkSoft)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.chrome, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Look.rule))
    }
}

/// Строка-ссылка снимка, которую принёс палец, — из системного переноса.
enum PhotoDrop {
    /// Прочитать первую ссылку на снимок и отдать её. `false` — нечего.
    static func read(_ providers: [NSItemProvider], _ take: @escaping (String) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) })
        else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { item, _ in
            guard let text = (item as? NSString).map({ $0 as String }),
                  let link = Diary.anywhere(in: text).first?.link
            else { return }
            DispatchQueue.main.async {
                Feel.light()
                take(link)
            }
        }
        return true
    }
}

/// Вложения под делом в плане — сеткой по четыре вровень с плашкой (P654). В режиме
/// изменений каждый можно взять пальцем и унести под другое дело или
/// назад в полоску внизу.
struct PlanPhotoRow: View {
    let links: [String]
    var resolve: ((String) -> URL?)?
    var open: ((URL?) -> Void)?
    /// Касание по точке в ряду — карта (P630).
    var openPoint: ((GeoPoint) -> Void)?
    /// Снимок несут пальцем под другое дело или назад в полоску (P377):
    /// своим жестом, а не системным перетаскиванием, — чтобы строки
    /// расступались там, куда он встанет. Ход и место пальца на экране.
    var onCarry: ((String, Lift, CGPoint) -> Void)?
    /// Снимок, который сейчас несут, — на своём месте он бледный.
    var carried: String?
    /// Крестик (P623): подержали снимок и не повели — у него крестик, как у
    /// снимка в тексте; касание по крестику — вопрос об удалении.
    var onRemove: ((String) -> Void)? = nil
    /// Место в сетке, куда встанет несомое (P660): соседи расступаются
    /// сразу, пока палец ещё держит, а не после того, как его отпустили.
    var slot: Int? = nil
    /// Где предметы ряда в окне — по ним крестик встаёт на угол (`Cross`, P713).
    @State private var frames: [String: CGRect] = [:]

    var body: some View {
        // Сколько угодно вложений — по четыре в ряд, дальше новый ряд
        // (P654): прежде ряд листался вбок, и пятое торчило за краем
        // экрана. Края крайних — вровень с краями плашки.
        PlanPhotoGrid {
            ForEach(shown, id: \.self) { link in
                item(link)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(carried == link ? 0.25 : 1)
                    // Жестами iPhone, как ряд внизу дневника (P541, P673):
                    // жест SwiftUI забирал палец раньше листания, и страницу,
                    // взятую на снимке под делом, было не перевернуть.
                    .modifier(ThumbCarry(report: report(link), stayed: onRemove == nil ? nil : {
                        arm(link)
                    }, together: true, tap: {
                        tapped(link, point: Diary.isPoint(link) ? Geo.point(in: link) : nil)
                    }))
                    .background(GeometryReader { geo in
                        let frame = geo.frame(in: .global)
                        Color.clear
                            .onAppear { frames[link] = frame }
                            .onChange(of: frame) { _, now in frames[link] = now }
                    })
            }
        }
        .padding(.bottom, PlanPhotoLine.below)
        .animation(.easeOut(duration: 0.18), value: shown)
        // Касание пустого места ряда убирает курсор из дела (P660): прежде
        // касание сюда съедалось, и курсор оставался в плашке.
        .contentShape(Rectangle())
        .onTapGesture { hideKeyboard() }
    }

    /// Подержали — крестик, как везде (P713, P720).
    private func arm(_ link: String) {
        guard let onRemove, let frame = frames[link] else { return }
        let label = Diary.isPoint(link) ? T("Удалить точку", "Delete place")
            : Diary.kind(of: link) == .photo ? T("Удалить снимок", "Delete photo") : T("Удалить файл", "Delete file")
        Cross.show(at: frame, label: label, onCross: { onRemove(link) })
    }

    /// Порядок на экране: несомое уже стоит там, куда ляжет (P660), —
    /// тем же правилом, что и при отпускании (`reorderPlanPhoto`).
    private var shown: [String] {
        guard let carried, let slot, let from = links.firstIndex(of: carried) else { return links }
        var out = links
        let to = min(max(slot > from ? slot - 1 : slot, 0), links.count - 1)
        out.remove(at: from)
        out.insert(carried, at: to)
        return out
    }

    /// Снимок — картинкой, точка — квадратом; оба — на одном месте ряда.
    @ViewBuilder private func item(_ link: String) -> some View {
        if Diary.isPoint(link), let point = Geo.point(in: link) {
            PointSquare(point: point)
                .contentShape(Rectangle())
                .onTapGesture { tapped(link, point: point) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(T("Точка на карте: ", "Place on the map: ") + point.label)
        } else if Diary.kind(of: link) != .photo {
            // Голос, видео и файл — квадрат того же размера, с значком
            // (стадия 3): микрофон для голоса, листок — для файла.
            PlanFileSquare(link: link)
                .contentShape(Rectangle())
                .onTapGesture { tapped(link, point: nil) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(FileChip.name(link))
        } else {
            PlanPhotoThumb(url: resolve?(link), fill: true) { tapped(link, point: nil) }
        }
    }

    /// Касание — открыть. Крестик убирает касание мимо него — по покрывалу
    /// `Cross` (P713).
    private func tapped(_ link: String, point: GeoPoint?) {
        if let point {
            openPoint?(point)
        } else {
            open?(resolve?(link))
        }
    }

    private func report(_ link: String) -> ((Lift, CGPoint) -> Void)? {
        guard let onCarry else { return nil }
        return { phase, spot in onCarry(link, phase, spot) }
    }
}

/// Где на экране превью полоски дневника и сама полоска (P380).
enum StripZones {
    static var cells: [Int: CGRect] = [:]
    static var strip: CGRect?

    /// Превью, ближайшее к пальцу по горизонтали, — куда встанет взятое.
    static func nearest(to spot: CGPoint, count: Int) -> Int? {
        cells.filter { $0.key < count }
            .min { abs($0.value.midX - spot.x) < abs($1.value.midX - spot.x) }?.key
    }
}

/// Снимок под делом берут долгим нажатием и ведут (P377). Сам он остаётся
/// на месте — за пальцем идёт его копия, нарисованная планом поверх всего.
struct ThumbCarry: ViewModifier {
    let report: ((Lift, CGPoint) -> Void)?
    /// Подержали — крестик сразу, ещё под пальцем; повели — он уходит
    /// (P432, P713, P720).
    var stayed: (() -> Void)? = nil
    /// Жест вместе с прокруткой ряда (P539): лента внизу дневника листается
    /// вбок, а свой жест на каждом превью не давал ей сдвинуться.
    var together = false
    /// Касание по превью — когда жесты свои, UIKit (P541).
    var tap: (() -> Void)? = nil

    @State private var lifted = false
    /// Палец ушёл от места — рамка остаётся только у копии над пальцем.
    @State private var away = false
    @GestureState private var holding = false

    /// Ход долгого нажатия UIKit — те же отчёты, что у жеста SwiftUI.
    private func held(_ state: UIGestureRecognizer.State, _ spot: CGPoint, _ moved: CGSize,
                      _ report: (Lift, CGPoint) -> Void) {
        switch state {
        case .began:
            lifted = true
            away = false
            stayed?()
            report(.began, spot)
        case .changed:
            guard lifted else { return }
            if !away, hypot(moved.width, moved.height) >= 10 {
                away = true
                Cross.hide()
            }
            // Пока палец на месте — только крестик; несут, когда повели.
            guard away else { return }
            report(.moved(moved), spot)
        case .ended:
            guard lifted else { return }
            lifted = false
            away = false
            report(.ended(.zero), spot)
        default:
            guard lifted else { return }
            lifted = false
            away = false
            report(.cancelled, .zero)
        }
    }

    func body(content: Content) -> some View {
        if let report, together {
            // Жестами iPhone (P541): совместный жест SwiftUI в 137-й отдавал
            // движение пальца прокрутке ряда — превью так и не бралось.
            content
                .overlay {
                    if lifted && !away {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Look.glow, lineWidth: 3)
                            .shadow(color: Look.glow.opacity(0.8), radius: 4)
                            .allowsHitTesting(false)
                    }
                }
                .scaleEffect(lifted && !away ? 1.05 : 1)
                .animation(.easeOut(duration: 0.12), value: lifted && !away)
                .overlay(HoldCatcher(hold: { state, spot, moved in
                    held(state, spot, moved, report)
                }, tap: tap))
        } else if let report {
            content
                // Подержали — превью сразу в синей рамке и чуть крупнее
                // (P391), как точка и дело: видно, что взято именно оно.
                .overlay {
                    if lifted && !away {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Look.glow, lineWidth: 3)
                            .shadow(color: Look.glow.opacity(0.8), radius: 4)
                            .allowsHitTesting(false)
                    }
                }
                .scaleEffect(lifted && !away ? 1.05 : 1)
                .animation(.easeOut(duration: 0.12), value: lifted && !away)
                .gesture(LongPressGesture(minimumDuration: Cross.hold)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                    .updating($holding) { value, state, _ in
                        if case .second(true, _) = value { state = true }
                    }
                    .onChanged { value in
                        guard case .second(true, let drag) = value else { return }
                        if !lifted {
                            lifted = true
                            away = false
                            stayed?()
                            report(.began, drag?.location ?? .zero)
                        }
                        if let drag {
                            if !away, hypot(drag.translation.width, drag.translation.height) >= 10 {
                                away = true
                                Cross.hide()
                            }
                            guard away else { return }
                            report(.moved(drag.translation), drag.location)
                        }
                    }
                    .onEnded { value in
                        guard lifted else { return }
                        lifted = false
                        away = false
                        var spot = CGPoint.zero
                        if case .second(true, let drag) = value, let drag { spot = drag.location }
                        report(.ended(.zero), spot)
                    })
                .onChange(of: holding) { _, now in
                    guard !now else { return }
                    DispatchQueue.main.async {
                        guard lifted else { return }
                        lifted = false
                        away = false
                        report(.cancelled, .zero)
                    }
                }
        } else {
            content
        }
    }
}

/// Голос, видео или файл в ряду плана — квадрат того же размера, что у
/// снимка: значок и название (стадия 3).
struct PlanFileSquare: View {
    let link: String

    var body: some View {
        let icon: String = {
            switch Diary.kind(of: link) {
            case .audio: return "mic"
            case .video: return "film"
            default: return "doc"
            }
        }()
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: DiaryEditor.photoSize.width * 0.26, weight: .semibold))
                .foregroundStyle(Look.accent)
            Text(FileChip.name(link))
                .font(.system(size: max(11, DiaryEditor.photoSize.width * 0.125), weight: .semibold))
                .foregroundStyle(Look.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Look.planBg)
                .overlay(RoundedRectangle(cornerRadius: 8).fill(Look.accent.opacity(0.1)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Look.accent.opacity(0.6), lineWidth: 1.2))
        )
    }
}

struct PlanPhotoThumb: View {
    let url: URL?
    var onOpen: (() -> Void)?
    @State private var image: UIImage?
    /// Чья картинка сейчас показана (P555): копия над пальцем — одна на все
    /// переносы, и прежде показывала снимок, который несли в прошлый раз.
    @State private var shown: URL?
    /// Во всю клетку сетки под делом (P654), а не размером снимка в тексте.
    var fill = false

    init(url: URL?, fill: Bool = false, onOpen: (() -> Void)? = nil) {
        self.url = url
        self.fill = fill
        self.onOpen = onOpen
        _image = State(initialValue: url.flatMap { Photo.cache.object(forKey: PhotoAttachment.key($0)) })
    }

    var body: some View {
        Image(uiImage: image ?? PhotoAttachment.empty)
            .resizable()
            .frame(width: fill ? nil : DiaryEditor.photoSize.width,
                   height: fill ? nil : DiaryEditor.photoSize.height)
            .contentShape(Rectangle())
            .onTapGesture { onOpen?() }
            .task(id: url) {
                if shown != url {
                    shown = url
                    image = url.flatMap { Photo.cache.object(forKey: PhotoAttachment.key($0)) }
                }
                guard image == nil, let url else { return }
                let got = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    guard let raw = Photo.load(url, side: Photo.pageSide) else { return nil }
                    return PhotoAttachment.frame(raw)
                }.value
                guard let got else { return }
                Photo.cache.setObject(got, forKey: PhotoAttachment.key(url))
                image = got
            }
            .accessibilityLabel(T("Фотография", "Photo"))
    }
}

/// Снимок во весь экран.
struct PhotoViewer: View {

    let url: URL?
    /// Убрать снимок из записи; `true` — и удалить файл в корзину (P371).
    /// Пусто — день закрыт для правки.
    var onRemove: ((Bool) -> Void)?
    /// Вернуть снимок из текста в полоску внизу (P216).
    var onReturn: (() -> Void)?
    let close: () -> Void
    /// Снимок ведут пальцем вбок (P583): сколько сдвинут — листатель
    /// двигает за пальцем весь ряд, с соседями.
    var onSlide: ((CGFloat) -> Void)?
    /// Палец отпустили: сдвиг и куда бы он долетел по инерции.
    var onSlideEnd: ((CGFloat, CGFloat) -> Void)?

    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var asking = false
    @State private var saved = false
    /// Насколько снимок стянут пальцем вниз (P270).
    @State private var pulled: CGSize = .zero
    /// Куда пошёл палец: решается по первому движению.
    @State private var sideways: Bool?

    /// Как далеко стянут: 0 — на месте, 1 — почти ушёл.
    private var gone: CGFloat { min(1, abs(pulled.height) / 420) }

    var body: some View {
        ZStack {
            // Фон светлеет, пока снимок тянут вниз: под ним видна страница,
            // как в «Фото» Apple.
            Color.black.opacity(1 - gone).ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale * (1 - gone * 0.3))
                    .offset(x: pulled.width * 0.6, y: pulled.height)
                    .gesture(MagnificationGesture()
                        .onChanged { scale = max(1, $0) }
                        .onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { scale = 1 } })
            } else {
                ProgressView().tint(.white)
            }
        }
        // Листают и стягивают за весь экран, а не только за сам снимок
        // (P1157): у широкого снимка палец на чёрном поле сверху и снизу
        // прежде ничего не двигал.
        .contentShape(Rectangle())
        .simultaneousGesture(swipeDown)
        // Кнопки — внизу (P428): «Готово · Поделиться · Удалить», у снятых
        // в приложении ещё «Сохранить на устройство».
        .overlay(alignment: .bottom) { bar.opacity(pulled == .zero ? 1 : 0) }
        // Под снимком — страница: её видно, пока снимок стягивают.
        .presentationBackground(.clear)
        .task {
            guard let url else { return }
            image = await Task.detached(priority: .userInitiated) {
                Photo.load(url, side: 1400)
            }.value
        }
        .modifier(RemoveQuestion(asking: $asking, act: onRemove))
    }


    /// Свайп вниз убирает снимок, как в «Фото» Apple (P270): потянул
    /// и отпустил — снимок уходит; не дотянул — возвращается на место.
    /// Свайп вверх — так же, снимок уходит вверх (P1166).
    /// Увеличенный снимок не стягивается: там палец двигает картинку.
    private var swipeDown: some Gesture {
        // Мерка — по неподвижному экрану (P1170, автор: «при просмотре
        // вложения трясутся»): снимок сам едет за пальцем, и путь пальца,
        // мерянный по нему, сбивался каждый кадр — снимок дрожал.
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { v in
                guard scale == 1 else { return }
                // Куда пошёл палец — решается один раз: вбок листают
                // снимки, вниз — убирают (P278, P270). Одним жестом, чтобы
                // один не перехватывал другой.
                if sideways == nil {
                    sideways = abs(v.translation.width) > abs(v.translation.height)
                }
                if sideways == true {
                    onSlide?(v.translation.width)
                } else {
                    pulled = v.translation
                }
            }
            .onEnded { v in
                defer { sideways = nil }
                guard scale == 1 else { return }
                if sideways == true {
                    onSlideEnd?(v.translation.width, v.predictedEndTranslation.width)
                    return
                }
                guard pulled != .zero else { return }
                // Вниз или вверх — одинаково (P1166): уходит туда, куда тянули.
                let up = pulled.height < 0
                let pull = abs(pulled.height)
                let flung = up ? -v.predictedEndTranslation.height : v.predictedEndTranslation.height
                if pull > 110 || flung > 280 {
                    Feel.light()
                    withAnimation(.easeOut(duration: 0.2)) {
                        pulled = CGSize(width: pulled.width,
                                        height: (up ? -1 : 1) * AppWindow.bounds.height)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        var still = Transaction()
                        still.disablesAnimations = true
                        withTransaction(still) { close() }
                    }
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { pulled = .zero }
                }
            }
    }

    /// Кнопки над снимком — каждая на тёмной полупрозрачной подложке
    /// (P390): белые значки прямо на снимке пропадали на светлом — на
    /// снимке экрана, бумаге, небе.
    private var bar: some View {
        HStack(spacing: 10) {
            Button(action: close) {
                Text(T("Готово", "Done"))
                    .fontWeight(.semibold)
                    .modifier(OverPhoto())
            }
            Spacer()
            if let url {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up").modifier(OverPhoto(round: true))
                }
            }
            if let onReturn {
                Button(action: onReturn) {
                    Label(T("В конец", "To the end"), systemImage: "arrow.down.to.line")
                        .font(.system(size: 15))
                        .modifier(OverPhoto())
                }
                .accessibilityLabel(T("Перенести в конец записи", "Move to the end of the entry"))
            }
            if let url, let image, CameraShots.taken(url) {
                Button {
                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                    Feel.done()
                    saved = true
                } label: {
                    Image(systemName: saved ? "checkmark" : "square.and.arrow.down")
                        .modifier(OverPhoto(round: true))
                }
                .disabled(saved)
                .accessibilityLabel(T("Сохранить на устройство", "Save to the device"))
            }
            if onRemove != nil {
                Button { asking = true } label: {
                    Image(systemName: "trash").modifier(OverPhoto(round: true))
                }
                .accessibilityLabel(T("Убрать из записи", "Remove from entry"))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }
}

/// Подложка кнопки над снимком (P390): тёмная полупрозрачная, с тонкой
/// светлой кромкой — видна и на светлом снимке, и на тёмном.
struct OverPhoto: ViewModifier {
    var round = false

    func body(content: Content) -> some View {
        content
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, round ? 0 : 14)
            .frame(minWidth: 40, minHeight: 40)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.3), radius: 4, x: 1, y: 1)
            .contentShape(Capsule())
    }
}

/// Вложения полоски во весь экран — листаются вбок (P278): влево —
/// следующее в полоске, вправо — прежнее. Жест один с «убрать вниз», в
/// самом просмотре снимка: общий листатель перехватывал бы то одно, то
/// другое. Видео, голос и документ вбок не листаются — там свои жесты.
struct StripViewer: View {
    let count: Int
    let url: (Int) -> URL?
    /// Что можно сделать с каждым: удалить (из ленты), вернуть в ленту (из
    /// записи) — у каждого своё (P564).
    var remove: (Int) -> ((Bool) -> Void)?
    var giveBack: (Int) -> (() -> Void)?
    let close: () -> Void

    @State private var index: Int
    /// Насколько ряд снимков сдвинут пальцем (P583).
    @State private var drag: CGFloat = 0
    /// Ряд в пути — за пальцем или доезжая (P1157): под ним чёрное.
    /// Отдельно от `drag`: тот обнуляется в начале доезда, а не в конце.
    @State private var moving = false
    /// Промежуток между снимками, пока их листают; чёрный (P1157).
    private static let gap: CGFloat = 20

    init(count: Int, start: Int, url: @escaping (Int) -> URL?,
         remove: @escaping (Int) -> ((Bool) -> Void)?,
         giveBack: @escaping (Int) -> (() -> Void)? = { _ in nil },
         close: @escaping () -> Void) {
        self.count = count
        self.url = url
        self.remove = remove
        self.giveBack = giveBack
        self.close = close
        _index = State(initialValue: start)
    }

    /// Снимки листаются, как в «Фото» (P583): ряд едет за пальцем, сосед
    /// виден и въезжает, отпустили — ряд доезжает до снимка. Прежде снимок
    /// сменялся рывком, когда палец уже отпустили. Соседи собраны заранее
    /// и уже загружены: перелистнули — тот же вид становится открытым.
    var body: some View {
        GeometryReader { geo in
            let step = geo.size.width + Self.gap
            ZStack {
                // Пока ряд едет, под ним чёрное (P1157), как в «Фото»:
                // промежуток между снимками и место за крайним — чёрные, а
                // не окно на страницу. В покое не нужно: у снимка свой
                // чёрный фон, и он светлеет, когда снимок стягивают вниз.
                Color.black
                    .ignoresSafeArea()
                    .opacity(moving ? 1 : 0)
                ForEach(max(0, index - 1)...max(0, min(count - 1, index + 1)), id: \.self) { i in
                    page(i)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .offset(x: CGFloat(i - index) * step + drag)
                        .allowsHitTesting(i == index)
                }
            }
        }
        .presentationBackground(.clear)
    }

    @ViewBuilder private func page(_ i: Int) -> some View {
        let live = i == index
        AttachmentViewer(url: url(i),
                         onRemove: live ? remove(i) : nil,
                         onReturn: live ? giveBack(i) : nil,
                         close: close,
                         onSlide: live ? { slide($0) } : nil,
                         onSlideEnd: live ? { end($0, $1) } : nil)
    }

    /// За краем ряда — снимков нет: ряд тянется втрое туже.
    private func slide(_ x: CGFloat) {
        let edge = (x > 0 && index == 0) || (x < 0 && index == count - 1)
        moving = true
        drag = edge ? x / 3 : x
    }

    private func end(_ x: CGFloat, _ predicted: CGFloat) {
        let width = AppWindow.bounds.width
        let by = x < 0 ? 1 : -1
        let next = index + by
        let far = abs(x) > width * 0.25 || abs(predicted) > width * 0.5
        guard far, (0..<count).contains(next) else {
            if far { Feel.light() }
            withAnimation(.spring(response: 0.3, dampingFraction: 1), completionCriteria: .removed) {
                drag = 0
            } completion: {
                if drag == 0 { moving = false }
            }
            return
        }
        Feel.tick()
        // Новый снимок становится открытым сразу, ряд лишь доезжает до него
        // (P1157): прежде открытым он становился, когда ряд доехал, и
        // быстрый второй взмах приходился на уходящий снимок — листалось
        // через раз. Пружина берёт скорость пальца — ряд не тормозит в миг,
        // когда палец отпустили.
        let step = width + Self.gap
        let left = CGFloat(by) * step + x
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            index = next
            drag = left
        }
        let speed = left == 0 ? 0 : 4 * (predicted - x) / -left
        // Без перелёта за место (P1166, автор: «когда кадр упирается в край
        // экрана, на долю секунды — тонкая белая щель по краю»): пружина
        // чуть недодемпфирована (34 при критических 34,6) проскакивала на
        // долю точки, а чёрное под рядом убиралось, когда ход «по сути
        // кончился», раньше настоящего конца, — в щели была страница.
        // Теперь пружина не перелетает, и чёрное уходит, когда ход совсем
        // кончился.
        withAnimation(.interpolatingSpring(stiffness: 300, damping: 36,
                                           initialVelocity: max(0, min(8, speed))),
                      completionCriteria: .removed) {
            drag = 0
        } completion: {
            if drag == 0 { moving = false }
        }
    }
}

/// Удаление вложения (P371): убрать только со страницы или удалить и сам
/// файл — в корзину на 30 дней. Одно окно на снимки, видео, голос и
/// документы.
struct RemoveQuestion: ViewModifier {
    @Binding var asking: Bool
    let act: ((Bool) -> Void)?

    /// Один короткий вопрос посередине экрана (P556): прежде — лист у
    /// превью с длинным объяснением, он мог уйти под клавиатуру, а снимку
    /// из текста задавался ещё и свой вопрос. Что файл в корзине и где её
    /// найти — говорит строчка после удаления.
    func body(content: Content) -> some View {
        content.alert(T("Что сделать с файлом?", "What should happen to the file?"),
                      isPresented: $asking) {
            Button(T("Убрать со страницы", "Remove from the page")) { act?(false) }
            Button(T("Удалить файл — в корзину на 30 дней",
                     "Delete the file — trash for 30 days"), role: .destructive) { act?(true) }
            Button(T("Отмена", "Cancel"), role: .cancel) { }
        }
    }
}


/// Долгое нажатие и касание по превью — жестами iPhone (P541). Они сами
/// делят палец с прокруткой вокруг: провели быстро — едет ряд или
/// страница; подержали — нажатие взято, и прокрутки этого касания уже нет.
struct HoldCatcher: UIViewRepresentable {
    /// Ход нажатия, место пальца в окне и сдвиг от начала.
    var hold: (UIGestureRecognizer.State, CGPoint, CGSize) -> Void
    var tap: (() -> Void)?

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let press = UILongPressGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = Cross.hold
        view.addGestureRecognizer(press)
        let touch = UITapGestureRecognizer(target: context.coordinator,
                                           action: #selector(Coordinator.tapped))
        // Касание — только если это было не долгое нажатие (P561): прежде
        // подержанное превью, отпущенное на месте, ещё и открывалось.
        touch.require(toFail: press)
        view.addGestureRecognizer(touch)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: HoldCatcher
        private var start: CGPoint = .zero

        init(_ parent: HoldCatcher) { self.parent = parent }

        @objc func pressed(_ g: UILongPressGestureRecognizer) {
            let at = g.location(in: nil)
            if g.state == .began { start = at }
            parent.hold(g.state, at, CGSize(width: at.x - start.x, height: at.y - start.y))
        }

        @objc func tapped() { parent.tap?() }
    }
}

/// Высота строки снимка между делами плана (P204, P205). Сама строка
/// рисуется в ряду вложений; осталась только мерка.
enum PlanPhotoLine {
    /// Высота одного ряда с запасом снизу — столько места открывается под
    /// делом, куда несут первое вложение.
    static var height: CGFloat { PlanPhotoGrid.side(in: AppWindow.bounds.width) + below }
    /// Запас под рядами до следующей плашки (P651: сверху ряд вплотную).
    static let below: CGFloat = 8
}

/// Вложения под делом сеткой по четыре (P654): края крайних — вровень с
/// краями плашки (она уже строки на `inset` с каждого бока), квадраты
/// во всю ширину, между ними узкий зазор.
struct PlanPhotoGrid: Layout {
    static let columns = 4
    static let gap: CGFloat = 3
    /// Плашка дела уже строки на столько с каждого бока (`PlanRowLine.contour`).
    static let inset: CGFloat = 10

    static func side(in width: CGFloat) -> CGFloat {
        floor((width - 2 * inset - CGFloat(columns - 1) * gap) / CGFloat(columns))
    }

    /// Место в сетке под точкой (в координатах самой сетки): перед каким
    /// вложением встать.
    static func slot(at spot: CGPoint, width: CGFloat, count: Int) -> Int {
        let step = side(in: width) + gap
        let col = min(max(Int(((spot.x - inset) + step / 2) / step), 0), columns)
        let row = max(Int(spot.y / step), 0)
        return min(row * columns + col, count)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? AppWindow.bounds.width
        let side = Self.side(in: width)
        let rows = (subviews.count + Self.columns - 1) / Self.columns
        guard rows > 0 else { return CGSize(width: width, height: 0) }
        return CGSize(width: width, height: CGFloat(rows) * side + CGFloat(rows - 1) * Self.gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                       cache: inout ()) {
        let side = Self.side(in: bounds.width)
        for (i, view) in subviews.enumerated() {
            let col = i % Self.columns
            let row = i / Self.columns
            view.place(at: CGPoint(x: bounds.minX + Self.inset + CGFloat(col) * (side + Self.gap),
                                   y: bounds.minY + CGFloat(row) * (side + Self.gap)),
                       anchor: .topLeading,
                       proposal: ProposedViewSize(width: side, height: side))
        }
    }
}

/// Точка на карте квадратом (P587, P588): булавка и название, под ним — что
/// здесь было (P985); без названия — «Место» и сколько до своего места. Один вид в ленте, в плане и в записи.
struct PointSquare: View {
    let point: GeoPoint
    @Environment(\.colorScheme) private var scheme
    /// Пришли снимок карты или подпись (P999) — квадратик рисуется заново.
    @State private var fresh = 0

    var body: some View {
        let dark = scheme == .dark
        // Сверху кусочек карты, снизу подпись: название — или что знают о
        // месте Карты (P999); ниже мельче — что здесь было (P985); без
        // описания — подпись своего места (P559, P984).
        Image(uiImage: PointChip.square(PointTiles.name(for: point),
                                        note: point.about ?? Places.note(for: point),
                                        glowing: false, map: PointTiles.map(point.at, dark: dark)))
            .resizable()
            .scaledToFit()
            // Карта проступает, а не появляется разом (P893).
            .id(fresh)
            .transition(.opacity)
            .onAppear { PointTiles.want(point.at, dark: dark) }
            .onChange(of: dark) { _, now in PointTiles.want(point.at, dark: now) }
            .onReceive(NotificationCenter.default.publisher(for: PointTiles.ready)) { note in
                guard note.object as? String == PointTiles.key(point.at) else { return }
                withAnimation(.easeOut(duration: 0.3)) { fresh += 1 }
            }
    }
}



/// Превью соседних дней — в память заранее (P669; из нижнего слоя — P973).
enum PhotoWarm {
    private static let warming = DispatchQueue(label: "превью соседних дней", qos: .userInitiated)

    /// Прочитать превью в память заранее (P669): ряд внизу берёт снимок по
    /// пути (`PhotoThumb`), ряд под делом — в рамке (`PlanPhotoThumb`).
    static func run(_ items: [(url: URL, plan: Bool)]) {
        guard !items.isEmpty else { return }
        warming.async {
            for (url, plan) in items {
                let key = plan ? PhotoAttachment.key(url) : url.path as NSString
                guard Photo.cache.object(forKey: key) == nil, let raw = Photo.load(url, side: Photo.pageSide) else { continue }
                Photo.cache.setObject(plan ? PhotoAttachment.frame(raw) : raw, forKey: key)
            }
        }
    }
}
