// Распознавание рукописи (проверка к iPad): новый путь Vision (iOS 26) —
// RecognizeDocumentsRequest. Если не соберётся — прогон это переживёт.
import Foundation
import Vision

for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    print("### Vision, документ целиком (iOS 26), \(url.lastPathComponent)\n")
    print("```")
    do {
        let request = RecognizeDocumentsRequest()
        let observations = try await request.perform(on: url)
        for obs in observations {
            print(obs.document.text.transcript)
        }
    } catch {
        print("ошибка: \(error)")
    }
    print("```\n")
}
