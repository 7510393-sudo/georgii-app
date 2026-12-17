// Замер перьев PencilKit (P1387): какую толщину допускает каждый вид пера
// и какой ширины линию он рисует при одной и той же толщине точки.
// Запускается на машине Apple (macOS — тот же PencilKit, что на iPad):
//   swift docs/ipad/scripts/pens.swift <папка для картинки>
import AppKit
import PencilKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let kinds: [(String, String, PKInkingTool.InkType)] = [
    ("Перьевое перо", "fountainPen", .fountainPen),
    ("Ручка", "pen", .pen),
    ("Шариковая", "monoline", .monoline),
]
// Наши ступени — свои у каждого пера (P1389, как `HandDesk.nibs`).
let table: [String: [CGFloat]] = ["fountainPen": [1.5, 2.5, 4], "pen": [2, 4.5, 9], "monoline": [0.75, 1.25, 2]]
func steps(_ code: String) -> [CGFloat] { table[code] ?? [2, 3, 5] }

print("## Что допускает каждый вид пера\n")
print("| Перо | Тип Apple | Допустимо | По умолчанию | Наши три ступени после поправки Apple |")
print("|---|---|---|---|---|")
for (name, code, type) in kinds {
    let r = type.validWidthRange
    let ours = steps(code).map { s -> String in
        String(format: "%.2f", PKInkingTool(type, color: .black, width: s).width)
    }.joined(separator: " / ")
    print("| \(name) | \(code) | \(String(format: "%.2f", r.lowerBound))…\(String(format: "%.2f", r.upperBound)) | \(String(format: "%.2f", type.defaultWidth)) | \(ours) |")
}

// Нарисовать штрих: горизонталь и вертикаль, ровный нажим, перо прямо.
func stroke(_ type: PKInkingTool.InkType, _ size: CGFloat, from a: CGPoint, to b: CGPoint) -> PKStroke {
    var points: [PKStrokePoint] = []
    let n = 40
    for i in 0...n {
        let t = CGFloat(i) / CGFloat(n)
        let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        points.append(PKStrokePoint(location: p, timeOffset: Double(i) * 0.01,
                                    size: CGSize(width: size, height: size), opacity: 1,
                                    force: 1, azimuth: .pi / 4, altitude: .pi / 3))
    }
    let path = PKStrokePath(controlPoints: points, creationDate: Date())
    return PKStroke(ink: PKInk(type, color: .black), path: path)
}

// Толщина тёмного в пикселях по строке или столбцу.
func thickness(_ img: CGImage, x: Int? = nil, y: Int? = nil) -> Int {
    let w = img.width, h = img.height
    var data = [UInt8](repeating: 255, count: w * h)
    let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    var count = 0
    if let x { for yy in 0..<h where data[yy * w + x] < 128 { count += 1 } }
    if let y { for xx in 0..<w where data[y * w + xx] < 128 { count += 1 } }
    return count
}

print("\n## Какой ширины линия при толщине точки (в точках экрана, масштаб 2)\n")
print("| Перо | Точка | Вниз | Вбок | Вбок : вниз |")
print("|---|---|---|---|---|")
var all: [PKStroke] = []
var row: CGFloat = 0
for (name, code, type) in kinds {
    for (i, s) in steps(code).enumerated() {
        let size = s
        let down = stroke(type, size, from: CGPoint(x: 50, y: 10), to: CGPoint(x: 50, y: 90))
        let side = stroke(type, size, from: CGPoint(x: 10, y: 50), to: CGPoint(x: 90, y: 50))
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let scale: CGFloat = 2
        func measure(_ st: PKStroke, vertical: Bool) -> Double {
            let image = PKDrawing(strokes: [st]).image(from: rect, scale: scale)
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return -1 }
            let mid = vertical ? cg.height / 2 : cg.width / 2
            let px = vertical ? thickness(cg, y: mid) : thickness(cg, x: mid)
            return Double(px) / Double(scale)
        }
        let v = measure(down, vertical: true)
        let hz = measure(side, vertical: false)
        print("| \(name) | \(String(format: "%.2f", size)) | \(String(format: "%.1f", v)) | \(String(format: "%.1f", hz)) | 1 : \(String(format: "%.2f", v / max(hz, 0.01))) |")
        // Для картинки: три ступени в ряд, перо — строкой.
        let x0 = 20 + CGFloat(i) * 140
        all.append(stroke(type, size, from: CGPoint(x: x0, y: row + 20), to: CGPoint(x: x0, y: row + 100)))
        all.append(stroke(type, size, from: CGPoint(x: x0 + 20, y: row + 60), to: CGPoint(x: x0 + 110, y: row + 60)))
    }
    row += 120
}
let sheet = PKDrawing(strokes: all).image(from: CGRect(x: 0, y: 0, width: 440, height: row), scale: 2)
if let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
   let png = rep.representation(using: .png, properties: [:]) {
    try? png.write(to: URL(fileURLWithPath: out).appendingPathComponent("перья.png"))
    print("\nКартинка: строки — перьевое, ручка, шариковая; столбцы — три ступени.")
}
print("\nОговорка: нажим, наклон и скорость стилуса здесь заданы ровными; на iPad толщину точки из толщины пера и нажима считает сам PencilKit.")
