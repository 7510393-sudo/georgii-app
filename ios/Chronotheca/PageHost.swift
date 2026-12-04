import SwiftUI
import UIKit

/// Страница дня или календаря в своей рамке.
///
/// Прежде это была книга системы с загибом листа (P178, P266, P475, P485):
/// лист загибался под пальцем, по стрелкам и по дороге домой. Загиб убран
/// (P779): разделы меняются свайпом, а следующий день или месяц просто
/// встаёт на место. Рамка UIKit оставлена ради одного: страница не
/// подбирается ни под клавиатуру, ни под края экрана.
/// Под клавиатуру — иначе весь экран вместе с шестерёнкой и нижними
/// разделами вздрагивает, едва человек ставит курсор. Под края — иначе
/// календарь, наезжая сверху, проходит под часами и вырезом камеры:
/// страница отступает от них, а у места отступ снимается, и текст прыгает
/// в самом конце хода. Своё место на экране страница получает от оболочки
/// (решение P191).
struct PageHost<Content: View>: UIViewControllerRepresentable {

    /// Прозрачная рамка (P850): у листа «Дня» вокруг корешка и скруглений
    /// видно то, что под листом, — прежде там была светлая заливка рамки.
    var clear = false
    /// Низ листа «Дня» срезается со скруглёнными углами маской самой рамки
    /// (P1184): маску SwiftUI снаружи iPhone применяет к рамке UIKit
    /// прямоугольником, а внутри рамки она не держалась (снимки 15 и 10).
    var cut: PaperCut?
    let content: () -> Content

    func makeCoordinator() -> PaperCut.Mask { PaperCut.Mask() }

    /// Страница лежит в той же книге системы, что и прежде (P783): голая
    /// рамка из P779 на телефоне совпала с тем, что день перестал
    /// прокручиваться. Книга не листается — ни пальцем, ни ходом: в ней
    /// одна страница, жесты книги выключены.
    func makeUIViewController(context: Context) -> UIPageViewController {
        let book = UIPageViewController(
            transitionStyle: .pageCurl,
            navigationOrientation: .horizontal,
            options: [.spineLocation: UIPageViewController.SpineLocation.min.rawValue])
        book.isDoubleSided = false
        book.view.backgroundColor = clear ? .clear : UIColor(Look.chrome)
        let host = UIHostingController(rootView: content())
        host.view.backgroundColor = clear ? .clear : UIColor(Look.chrome)
        host.view.isOpaque = !clear
        host.safeAreaRegions = []
        book.setViewControllers([host], direction: .forward, animated: false)
        context.coordinator.attach(book.view, cut: cut)
        for gesture in book.gestureRecognizers {
            gesture.isEnabled = false
        }
        return book
    }

    func updateUIViewController(_ book: UIPageViewController, context: Context) {
        (book.viewControllers?.first as? UIHostingController<Content>)?.rootView = content()
        context.coordinator.attach(book.view, cut: cut)
    }
}
