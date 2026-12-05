// Распознавание рукописи (проверка к iPad): старый путь Vision —
// VNRecognizeTextRequest, на самом устройстве, без сети.
// Запуск: swift vision.swift картинка...
import Foundation
import Vision

func recognize(_ url: URL, langs: [String], correction: Bool) -> String {
    let req = VNRecognizeTextRequest()
    req.recognitionLevel = .accurate
    req.recognitionLanguages = langs
    req.usesLanguageCorrection = correction
    let handler = VNImageRequestHandler(url: url, options: [:])
    do { try handler.perform([req]) } catch { return "ошибка: \(error)" }
    let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    return lines.joined(separator: "\n")
}

let probe = VNRecognizeTextRequest()
probe.recognitionLevel = .accurate
let supported = (try? probe.supportedRecognitionLanguages()) ?? []
print("Языки (точный режим): \(supported.joined(separator: ", "))\n")

for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    print("## \(url.lastPathComponent)\n")
    for (langs, corr) in [(["ru-RU"], true), (["ru-RU", "en-US"], true), (["ru-RU", "en-US"], false)] {
        print("### Vision, \(langs.joined(separator: "+")), поправка словарём: \(corr ? "да" : "нет")\n")
        print("```")
        print(recognize(url, langs: langs, correction: corr))
        print("```\n")
    }
}
