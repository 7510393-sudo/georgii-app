import Foundation

/// Образцы дней для первого знакомства (P452).
///
/// Новый архив не пуст: вчера, сегодня и завтра (P1140; прежде по два дня
/// в прошлом и будущем, P1035). Вчера — дело с номером и итоги дня, сегодня
/// — дела и короткое знакомство, завтра — как переставить и перенести дело.
///
/// Это обычные файлы дней — стираются, как любая запись, или весь день
/// уходит в корзину. Ложатся только туда, где файла дня ещё нет: поверх
/// чужого ничего не пишется. Русский и английский — здесь, ещё восемь
/// языков — в `SamplesText.swift` (P471).
enum Samples {

    static func seed(_ vault: Vault) {
        // Проверки заводят свои папки и считают в них файлы — образцы им
        // только мешали бы.
        guard NSClassFromString("XCTestCase") == nil, !Vault.isPreview else { return }
        let cal = Calendar.current
        let today = DayStore.today()
        let yesterday = cal.date(byAdding: .day, value: -1, to: today) ?? today
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today
        // По одной карточке в прошлом и в будущем (P1140, автор: «слишком
        // много текста; по одной фразе на карточках прошлого и будущего и
        // несколько простых фраз на сегодня»; вместо двух и двух, P1035).
        put(vault, .planner, yesterday, body: Samples.yesterdayPlan)
        put(vault, .diary, yesterday, body: Samples.walk, title: Samples.walkTitle)
        put(vault, .planner, today, body: Samples.todayPlan)
        put(vault, .diary, today, body: Samples.todayDiary, title: Samples.todayTitle)
        put(vault, .planner, tomorrow, body: Samples.tomorrowPlan)
    }

    // MARK: - Тексты образцов — и для мультфильма первого запуска (P1065); тексты автора (P1140)

    static var yesterdayPlan: String {
        SamplesText.text(.yesterdayPlan) ?? T("""
        - [ ] Если нажать точно на номер дела, вы можете отметить его выполненным — и сразу полегчает!
        """, """
        - [ ] Tap right on a task's number to mark it done — and feel better at once!
        """)
    }

    static var walk: String {
        SamplesText.text(.walk) ?? T("""
        ## How did it go?

        - Если нажать точно на номер дела, вы можете отметить его выполненным — и сразу полегчает!: Здесь удобно отметить, как прошло запланированное дело

        «Если бы я не записал это лично, сам бы ни за что не поверил!»

        — Барон И. К. Ф. фон Мюнхгаузен
        """, """
        ## How did it go?

        - Tap right on a task's number to mark it done — and feel better at once!: This is a handy place to note how a planned task went

        “Had I not written it down myself, I would never have believed it!”

        — Baron H. K. F. von Münchhausen
        """)
    }

    static var walkTitle: String {
        SamplesText.text(.walkTitle) ?? T("""
        Как оно всё было
        """, """
        How it all went
        """)
    }

    static var todayPlan: String {
        SamplesText.text(.todayPlan) ?? T("""
        - [ ] 09:00 Здесь можно записывать дела и ставить напоминание
        - [ ] Здесь можно видеть дела из Календаря Apple
        """, """
        - [ ] 09:00 Here you can write tasks and set reminders
        - [ ] Here you can see events from Apple Calendar
        """)
    }

    static var todayDiary: String {
        SamplesText.text(.todayDiary) ?? T("""
        Знакомьтесь, это ДНЕВНИК — место для доказательства, что всё было именно так!

        Слева ваша КАРТА (свайп вправо). Вы можете открывать новые земли и называть их как вам нравится.

        Справа ваш КАЛЕНДАРЬ (свайп влево). Там вы можете окинуть мудрым взглядом Прошлое и Будущее.

        Ваши записи и файлы не шифруются. Они доступны для вас всегда, даже если мы расстанемся.

        Чувствуйте себя как дома!
        """, """
        Meet the DIARY — your proof that it all really happened this way!

        On the left is your MAP (swipe right). Discover new lands and name them as you like.

        On the right is your CALENDAR (swipe left). Cast a wise eye over the Past and the Future.

        Your entries and files are not encrypted. They are always there for you, even if we part ways.

        Make yourself at home!
        """)
    }

    static var todayTitle: String {
        SamplesText.text(.todayTitle) ?? T("""
        День прошёл бурно!
        """, """
        What a day!
        """)
    }

    static var tomorrowPlan: String {
        SamplesText.text(.tomorrowPlan) ?? T("""
        - [ ] Дела можно менять местами: нажмите долго на запись и тяните куда хотите
        - [ ] Можно перенести или удалить: нажмите долго на эту скучную запись и тяните вправо или влево
        """, """
        - [ ] Tasks can swap places: press and hold a task and drag it wherever you like
        - [ ] You can move or delete: press and hold this boring task and drag it right or left
        """)
    }

    /// Положить день — только если его файла ещё нет.
    private static func put(_ vault: Vault, _ folder: Vault.Folder, _ date: Date,
                            body: String, title: String? = nil) {
        guard let url = vault.file(folder, for: date),
              !FileManager.default.fileExists(atPath: url.path) else { return }
        var file = DayFile(body: body)
        file.set("date", Vault.stamp(date))
        if let title { file.set("title", title) }
        vault.write(file.text, to: folder, for: date)
    }
}
