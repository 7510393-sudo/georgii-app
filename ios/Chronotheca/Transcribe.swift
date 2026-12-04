import Foundation
import Speech

/// Голосовая запись — в текст (P378). Распознаёт сам iPhone; где для
/// языка есть распознавание без сети, запись не уходит с телефона.
/// Сама запись остаётся — текст ложится рядом с ней.
enum Transcribe {

    /// Задача распознавания держится, пока идёт: иначе она обрывается.
    // periphery:ignore - не читается: держит задачу, пока идёт
    private static var running: SFSpeechRecognitionTask?

    /// Распознаватель на языке приложения: сперва с краем телефона
    /// («ru-RU», «en-GB»), потом любой с тем же языком.
    static func recognizer() -> SFSpeechRecognizer? {
        let code = Lang.code
        let phone = Locale.current
        if phone.language.languageCode?.identifier == code, let r = SFSpeechRecognizer(locale: phone) {
            return r
        }
        let found = SFSpeechRecognizer.supportedLocales()
            .filter { $0.language.languageCode?.identifier == code }
            .sorted { $0.identifier < $1.identifier }
        return found.first.flatMap(SFSpeechRecognizer.init(locale:)) ?? SFSpeechRecognizer()
    }

    /// Распознать файл. `done` — текст или что помешало, на главном потоке.
    static func run(_ url: URL, done: @escaping (String?, String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                return DispatchQueue.main.async {
                    done(nil, T("Чтобы превращать голос в текст, разрешите распознавание речи: Настройки \(Device.word) → RollingDays. Запись остаётся как есть.",
                                "To turn your voice into text, allow speech recognition: \(Device.word) Settings → RollingDays. The recording stays as it is."))
                }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let local = Attachment.fetch(url) ?? url
                DispatchQueue.main.async {
                    guard let r = recognizer(), r.isAvailable else {
                        return done(nil, T("Этот язык \(Device.word) пока не распознаёт — запись остаётся, её можно послушать.",
                                           "The \(Device.word) can’t recognise this language yet — the recording stays, and you can listen to it."))
                    }
                    let request = SFSpeechURLRecognitionRequest(url: local)
                    // Промежуточные ответы нужны: после каждой паузы iPhone
                    // начинает распознавать заново, и последний ответ несёт
                    // только последний кусок — из 20 секунд оставались два
                    // слова (P380). Куски собираются по порядку.
                    request.shouldReportPartialResults = true
                    request.addsPunctuation = true
                    if r.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
                    var pieces = Pieces()
                    running = r.recognitionTask(with: request) { result, error in
                        if let result {
                            pieces.take(result.bestTranscription)
                            guard result.isFinal else { return }
                            running = nil
                            let text = pieces.text
                            DispatchQueue.main.async {
                                text.isEmpty
                                    ? done(nil, T("В записи не слышно слов — сама запись осталась.", "No words could be heard in the recording — the recording itself is still here."))
                                    : done(text, nil)
                            }
                        } else if let error {
                            running = nil
                            let text = pieces.text
                            DispatchQueue.main.async {
                                text.isEmpty ? done(nil, error.localizedDescription) : done(text, nil)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Куски распознанного: новый кусок узнаётся по тому, что его первое
    /// слово звучит позже, чем кончилось последнее слово прежнего.
    struct Pieces {
        private var done: [String] = []
        private var current = ""
        private var currentEnd: TimeInterval = 0

        mutating func take(_ t: SFTranscription) {
            let start = t.segments.first?.timestamp ?? 0
            if !current.isEmpty, start >= currentEnd - 0.05 {
                done.append(current)
            }
            current = t.formattedString
            currentEnd = t.segments.last.map { $0.timestamp + $0.duration } ?? currentEnd
        }

        var text: String {
            (done + [current]).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
    }

    /// Распознаётся ли этот язык без сети — для честной строки под кнопкой.
    static var onPhone: Bool { recognizer()?.supportsOnDeviceRecognition ?? false }
}
