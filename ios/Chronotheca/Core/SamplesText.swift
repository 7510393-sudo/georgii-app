import Foundation

/// Тексты образцов дней на восьми языках, кроме русского и английского
/// (P471): на них образцы стоят прямо в `Samples.swift`. Служебное в тексте
/// не переводится: «## How did it go?» — по нему приложение узнаёт итоги
/// дня. Ответ в итогах дня начинается ровно с названия вчерашнего дела.
/// Тексты — автора (P1140).
enum SamplesText {

    enum Key { case yesterdayPlan, walk, walkTitle, todayPlan, todayDiary, todayTitle, tomorrowPlan }

    /// Текст образца на языке приложения; нет такого языка — `nil`, и
    /// `Samples` берёт русский или английский.
    static func text(_ key: Key) -> String? {
        table[Lang.code]?[key]
    }

    private static let table: [String: [Key: String]] = [
        "de": de, "es": es, "fr": fr, "it": it, "nl": nl, "pt": pt, "uk": uk, "ka": ka, "ja": ja,
    ]

    // MARK: - Deutsch

    private static let de: [Key: String] = [
        .yesterdayPlan: "- [ ] Tippen Sie genau auf die Nummer, um die Aufgabe abzuhaken — und gleich wird es leichter!",
        .walk: """
        ## How did it go?

        - Tippen Sie genau auf die Nummer, um die Aufgabe abzuhaken — und gleich wird es leichter!: Hier notieren Sie bequem, wie eine geplante Aufgabe lief

        „Hätte ich es nicht selbst aufgeschrieben, ich hätte es nie geglaubt!“

        — Baron H. K. F. von Münchhausen
        """,
        .walkTitle: "Wie es wirklich war",
        .todayPlan: """
        - [ ] 09:00 Hier schreiben Sie Aufgaben und stellen Erinnerungen
        - [ ] Hier sehen Sie Termine aus dem Apple-Kalender
        """,
        .todayDiary: """
        Darf ich vorstellen: das TAGEBUCH — Ihr Beweis, dass alles genau so war!

        Links ist Ihre KARTE (nach rechts wischen). Entdecken Sie neue Länder und benennen Sie sie, wie Sie möchten.

        Rechts ist Ihr KALENDER (nach links wischen). Dort überblicken Sie mit weisem Blick Vergangenheit und Zukunft.

        Ihre Einträge und Dateien sind nicht verschlüsselt. Sie sind immer für Sie da, auch wenn wir uns trennen.

        Fühlen Sie sich wie zu Hause!
        """,
        .todayTitle: "Was für ein Tag!",
        .tomorrowPlan: """
        - [ ] Aufgaben lassen sich tauschen: Nummer halten und ziehen, wohin Sie möchten
        - [ ] Verschieben oder löschen: Nummer dieser langweiligen Aufgabe halten und nach rechts oder links ziehen
        """,
    ]

    // MARK: - Español

    private static let es: [Key: String] = [
        .yesterdayPlan: "- [ ] Toca justo el número de la tarea para marcarla hecha, ¡y enseguida te sentirás mejor!",
        .walk: """
        ## How did it go?

        - Toca justo el número de la tarea para marcarla hecha, ¡y enseguida te sentirás mejor!: Aquí es cómodo anotar cómo fue la tarea planeada

        «¡Si no lo hubiera escrito yo mismo, jamás lo habría creído!»

        — Barón H. K. F. von Münchhausen
        """,
        .walkTitle: "Cómo fue todo",
        .todayPlan: """
        - [ ] 09:00 Aquí puedes anotar tareas y poner recordatorios
        - [ ] Aquí ves los eventos del Calendario de Apple
        """,
        .todayDiary: """
        Te presento el DIARIO: la prueba de que todo fue exactamente así.

        A la izquierda está tu MAPA (desliza a la derecha). Descubre nuevas tierras y ponles el nombre que quieras.

        A la derecha está tu CALENDARIO (desliza a la izquierda). Desde ahí abarcas con mirada sabia el Pasado y el Futuro.

        Tus entradas y archivos no están cifrados. Siempre están a tu alcance, aunque un día nos separemos.

        ¡Estás en tu casa!
        """,
        .todayTitle: "¡Qué día!",
        .tomorrowPlan: """
        - [ ] Las tareas pueden cambiar de lugar: mantén pulsado el número y arrastra adonde quieras
        - [ ] Se puede mover o borrar: mantén pulsado el número de esta tarea aburrida y arrastra a la derecha o a la izquierda
        """,
    ]

    // MARK: - Français

    private static let fr: [Key: String] = [
        .yesterdayPlan: "- [ ] Touchez pile le numéro pour cocher la tâche — et ça soulage tout de suite !",
        .walk: """
        ## How did it go?

        - Touchez pile le numéro pour cocher la tâche — et ça soulage tout de suite !: Ici, on note facilement comment s’est passée une tâche prévue

        « Si je ne l’avais pas écrit moi-même, je ne l’aurais jamais cru ! »

        — Baron H. K. F. von Münchhausen
        """,
        .walkTitle: "Comment tout s’est passé",
        .todayPlan: """
        - [ ] 09:00 Ici, notez vos tâches et réglez des rappels
        - [ ] Ici, vous voyez les événements du Calendrier d’Apple
        """,
        .todayDiary: """
        Voici le JOURNAL : la preuve que tout s’est passé exactement ainsi !

        À gauche, votre CARTE (balayez vers la droite). Découvrez de nouvelles terres et nommez-les comme il vous plaît.

        À droite, votre CALENDRIER (balayez vers la gauche). Embrassez d’un regard sage le Passé et l’Avenir.

        Vos notes et fichiers ne sont pas chiffrés. Ils restent toujours à votre portée, même si nous nous quittons.

        Faites comme chez vous !
        """,
        .todayTitle: "Quelle journée !",
        .tomorrowPlan: """
        - [ ] Les tâches changent de place : maintenez le numéro et glissez où vous voulez
        - [ ] Déplacer ou supprimer : maintenez le numéro de cette tâche ennuyeuse et glissez à droite ou à gauche
        """,
    ]

    // MARK: - Italiano

    private static let it: [Key: String] = [
        .yesterdayPlan: "- [ ] Tocca proprio il numero per segnare l’impegno come fatto — e subito ti senti meglio!",
        .walk: """
        ## How did it go?

        - Tocca proprio il numero per segnare l’impegno come fatto — e subito ti senti meglio!: Qui è comodo annotare com’è andato un impegno

        «Se non l’avessi scritto io stesso, non ci avrei mai creduto!»

        — Barone H. K. F. von Münchhausen
        """,
        .walkTitle: "Com’è andata davvero",
        .todayPlan: """
        - [ ] 09:00 Qui puoi scrivere impegni e impostare promemoria
        - [ ] Qui vedi gli eventi del Calendario di Apple
        """,
        .todayDiary: """
        Ecco il DIARIO: la prova che è andato tutto proprio così!

        A sinistra c’è la tua MAPPA (scorri a destra). Scopri nuove terre e chiamale come vuoi.

        A destra c’è il tuo CALENDARIO (scorri a sinistra). Da lì abbracci con sguardo saggio il Passato e il Futuro.

        Le tue note e i tuoi file non sono cifrati. Restano sempre a tua disposizione, anche se un giorno ci separeremo.

        Fai come a casa tua!
        """,
        .todayTitle: "Che giornata!",
        .tomorrowPlan: """
        - [ ] Gli impegni si scambiano di posto: tieni premuto il numero e trascina dove vuoi
        - [ ] Spostare o eliminare: tieni premuto il numero di questo impegno noioso e trascina a destra o a sinistra
        """,
    ]

    // MARK: - Nederlands

    private static let nl: [Key: String] = [
        .yesterdayPlan: "- [ ] Tik precies op het nummer om de taak af te vinken — en meteen voel je je lichter!",
        .walk: """
        ## How did it go?

        - Tik precies op het nummer om de taak af te vinken — en meteen voel je je lichter!: Hier noteer je makkelijk hoe een geplande taak ging

        ‘Had ik het niet zelf opgeschreven, ik had het nooit geloofd!’

        — Baron H. K. F. von Münchhausen
        """,
        .walkTitle: "Hoe het echt ging",
        .todayPlan: """
        - [ ] 09:00 Hier schrijf je taken en zet je herinneringen
        - [ ] Hier zie je afspraken uit Apple Agenda
        """,
        .todayDiary: """
        Maak kennis met het DAGBOEK — het bewijs dat alles echt zo ging!

        Links is je KAART (veeg naar rechts). Ontdek nieuwe landen en geef ze de naam die je wilt.

        Rechts is je KALENDER (veeg naar links). Daar overzie je met wijze blik het Verleden en de Toekomst.

        Je notities en bestanden zijn niet versleuteld. Ze zijn er altijd voor je, ook als we uit elkaar gaan.

        Voel je thuis!
        """,
        .todayTitle: "Wat een dag!",
        .tomorrowPlan: """
        - [ ] Taken kunnen van plek wisselen: houd het nummer vast en sleep waarheen je wilt
        - [ ] Verplaatsen of verwijderen: houd het nummer van deze saaie taak vast en sleep naar rechts of links
        """,
    ]

    // MARK: - Português

    private static let pt: [Key: String] = [
        .yesterdayPlan: "- [ ] Toque mesmo no número da tarefa para a marcar como feita — e logo se sente mais leve!",
        .walk: """
        ## How did it go?

        - Toque mesmo no número da tarefa para a marcar como feita — e logo se sente mais leve!: Aqui é fácil anotar como correu a tarefa planeada

        «Se não o tivesse escrito eu mesmo, nunca teria acreditado!»

        — Barão H. K. F. von Münchhausen
        """,
        .walkTitle: "Como foi tudo",
        .todayPlan: """
        - [ ] 09:00 Aqui pode escrever tarefas e pôr lembretes
        - [ ] Aqui vê os eventos do Calendário da Apple
        """,
        .todayDiary: """
        Apresento-lhe o DIÁRIO — a prova de que tudo foi mesmo assim!

        À esquerda está o seu MAPA (deslize para a direita). Descubra novas terras e dê-lhes o nome que quiser.

        À direita está o seu CALENDÁRIO (deslize para a esquerda). Dali abarca com olhar sábio o Passado e o Futuro.

        As suas entradas e ficheiros não são cifrados. Estão sempre ao seu alcance, mesmo que um dia nos separemos.

        Sinta-se em casa!
        """,
        .todayTitle: "Que dia!",
        .tomorrowPlan: """
        - [ ] As tarefas trocam de lugar: mantenha premido o número e arraste para onde quiser
        - [ ] Mover ou apagar: mantenha premido o número desta tarefa aborrecida e arraste para a direita ou para a esquerda
        """,
    ]

    // MARK: - Українська

    private static let uk: [Key: String] = [
        .yesterdayPlan: "- [ ] Якщо натиснути точно на номер справи, можна позначити її виконаною — і одразу полегшає!",
        .walk: """
        ## How did it go?

        - Якщо натиснути точно на номер справи, можна позначити її виконаною — і одразу полегшає!: Тут зручно відзначити, як минула запланована справа

        «Якби я не записав це власноруч, сам би ніколи не повірив!»

        — Барон І. К. Ф. фон Мюнхгаузен
        """,
        .walkTitle: "Як воно все було",
        .todayPlan: """
        - [ ] 09:00 Тут можна записувати справи й ставити нагадування
        - [ ] Тут можна бачити справи з Календаря Apple
        """,
        .todayDiary: """
        Знайомтеся, це ЩОДЕННИК — місце для доказу, що все було саме так!

        Ліворуч ваша МАПА (свайп праворуч). Ви можете відкривати нові землі й називати їх як вам до вподоби.

        Праворуч ваш КАЛЕНДАР (свайп ліворуч). Там ви можете окинути мудрим поглядом Минуле й Майбутнє.

        Ваші записи й файли не шифруються. Вони доступні вам завжди, навіть якщо ми розпрощаємося.

        Почувайтеся як удома!
        """,
        .todayTitle: "День минув бурхливо!",
        .tomorrowPlan: """
        - [ ] Справи можна міняти місцями: притримайте номер справи й тягніть куди хочете
        - [ ] Можна перенести або видалити: притримайте номер цього нудного запису й тягніть праворуч чи ліворуч
        """,
    ]

    // MARK: - ქართული

    private static let ka: [Key: String] = [
        .yesterdayPlan: "- [ ] ზუსტად საქმის ნომერზე შეხებით მას შესრულებულად მონიშნავთ — და მაშინვე შეგიმსუბუქდებათ!",
        .walk: """
        ## How did it go?

        - ზუსტად საქმის ნომერზე შეხებით მას შესრულებულად მონიშნავთ — და მაშინვე შეგიმსუბუქდებათ!: აქ მოსახერხებელია ჩანიშნოთ, როგორ ჩაიარა დაგეგმილმა საქმემ

        „ეს რომ თავად არ ჩამეწერა, არასოდეს დავიჯერებდი!“

        — ბარონი ი. კ. ფ. ფონ მიუნჰჰაუზენი
        """,
        .walkTitle: "როგორ იყო ყველაფერი",
        .todayPlan: """
        - [ ] 09:00 აქ შეგიძლიათ საქმეების ჩაწერა და შეხსენების დაყენება
        - [ ] აქ ჩანს Apple-ის კალენდრის მოვლენები
        """,
        .todayDiary: """
        გაიცანით — ეს არის დღიური, მტკიცებულება, რომ ყველაფერი სწორედ ასე იყო!

        მარცხნივ თქვენი რუკაა (გადაფურცლეთ მარჯვნივ). შეგიძლიათ აღმოაჩინოთ ახალი მიწები და დაარქვათ მათ, როგორც გსურთ.

        მარჯვნივ თქვენი კალენდარია (გადაფურცლეთ მარცხნივ). იქიდან ბრძნული მზერით გადახედავთ წარსულსა და მომავალს.

        თქვენი ჩანაწერები და ფაილები არ იშიფრება. ისინი ყოველთვის თქვენთვის ხელმისაწვდომია, თუნდაც დავშორდეთ.

        იგრძენით თავი შინ!
        """,
        .todayTitle: "რა დღე იყო!",
        .tomorrowPlan: """
        - [ ] საქმეებს ადგილს შეუცვლით: დააჭირეთ ნომერს და გადაიტანეთ, სადაც გსურთ
        - [ ] გადატანა ან წაშლა: დააჭირეთ ამ მოსაწყენი ჩანაწერის ნომერს და გაწიეთ მარჯვნივ ან მარცხნივ
        """,
    ]

    // MARK: - 日本語

    private static let ja: [Key: String] = [
        .yesterdayPlan: "- [ ] 番号をぴったりタップすると完了に — すぐに気が楽になります！",
        .walk: """
        ## How did it go?

        - 番号をぴったりタップすると完了に — すぐに気が楽になります！: 予定がどうだったか、ここに書いておくと便利です

        「自分で書き留めていなかったら、私自身まったく信じなかっただろう！」

        — ミュンヒハウゼン男爵
        """,
        .walkTitle: "すべてはこうだった",
        .todayPlan: """
        - [ ] 09:00 ここに予定を書いて、リマインダーを設定できます
        - [ ] ここにはAppleカレンダーの予定が表示されます
        """,
        .todayDiary: """
        ご紹介します、これが日記 — すべてが本当にこうだったという証拠です！

        左にはあなたの地図（右へスワイプ）。新しい土地を見つけて、好きな名前を付けられます。

        右にはあなたのカレンダー（左へスワイプ）。過去と未来を賢者のまなざしで見渡せます。

        記録とファイルは暗号化されません。いつでもあなたのそばにあります、たとえ私たちが別れても。

        どうぞ、くつろいでください！
        """,
        .todayTitle: "にぎやかな一日だった！",
        .tomorrowPlan: """
        - [ ] 予定は入れ替えられます：番号を長押しして好きな場所へドラッグ
        - [ ] 移動や削除も：この退屈な予定の番号を長押しして左右へドラッグ
        """,
    ]
}
