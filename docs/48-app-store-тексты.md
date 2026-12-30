# RollingDays в App Store — тексты и порядок (17.10, сверено 14.11 и 28.11)

**Сверено 28.11 со сборкой 370** (P1104): описание — простыми знаками
(«-» вместо «•» и «—», «...» вместо «…»), как его принял App Store
Connect 19.11. Исправлено: управление планом (номер подержать и вести:
вверх-вниз — порядок, вправо — на другой день); «How did it go?» →
«How the day went» — строка под каждым из трёх первых дел; календарь —
год и месяц (списка больше нет, вместо него — картотека); добавлена
картотека дней (тянуть «Сегодня» вниз — прошлое, вверх — будущее);
карта — «своя карта мест», без «значков» (значок один — стрелка, P609);
в заметках проверяющим — мультфильм на первом запуске (P1057).

**Сверено 14.11 с приложением после сборки 289** (P950): цена по P908
(£14,99 — цена первого года, £24,99 с iPad; одна покупка на все
устройства Apple), проба — с нажатия «Дайте попробовать — две недели бесплатно» (P1134; прежде месяц, P908),
копия сама раз в неделю (P902), снимок с камеры — и в «Фото» (P903),
места в корзине (P904). Убранного в тексте не было: граница суток (P915)
и перевод папок (P920) нигде не упоминались. Письмо тестировщикам и
«What to Test» — отдельным файлом `docs/80-тестировщики-письмо.md`.

Готовые тексты для App Store Connect. Названия полей — как в самом сайте
(на английском). Лимиты Apple: имя — 30 знаков, подзаголовок — 30,
рекламный текст — 170, ключевые слова — 100 (через запятую, без пробелов),
описание — 4000.

**Не проверено:** тексты не видел Apple; в сайте полей могут быть мелкие
отличия по названиям. Чего приложение не умеет — в конце, это нельзя
обещать (`docs/40-преимущества.md`).

## 1. Запись приложения (App Information)

| Поле | Значение |
|---|---|
| Name | `RollingDays: Diary & Day Planner` (до 30 знаков; P980, `docs/85`) |
| Subtitle (EN) | `Plan, diary, your own files` (27) |
| Подзаголовок (RU) | `План, дневник, ваши файлы` (24) |
| Bundle ID | не менять: `com.kobiashvili.diary` |
| Primary category | Lifestyle |
| Secondary category | Productivity |
| Support URL | `https://rollingdays.app/` |
| Marketing URL | `https://rollingdays.app/` |
| Privacy Policy URL | `https://rollingdays.app/privacy/` |
| Contact e-mail | `support@rollingdays.app` |
| Copyright | `2026 Georgii Kobiashvili` |

## 2. Тексты (English — основной)

**Promotional Text (170):**
Plan the morning. Remember the evening. One page a day in your own files — no account, no subscription.

**Keywords (100):**
`diary,journal,planner,day planner,notebook,notes,markdown,habit,to do,private,photo journal,files`

**Description:** (19.11: App Store Connect не принял названия языков на их письме; принят вариант только из простых знаков — дефисы вместо «•» и «—», «...» вместо «…», языки латиницей. Рекламный текст с “ ” и — принят.)

RollingDays is a diary and a day planner on one page.

Plan the day in the morning. In the evening, write how it went. Add a photo, a voice note or a place. Turn the page.

YOUR ENTRIES ARE YOUR FILES
Every day is a plain text file in a folder you choose - iCloud Drive or On My iPhone. No account, no server of ours, no special format. Delete the app and your entries stay. Open them in any text editor, on a Mac, in Obsidian - in twenty years.

ONE PAGE FOR THE WHOLE DAY
- A plan with numbered tasks: tap the number to mark a task done. Hold a task and drag it up or down to reorder, or to the right to move it to another day.
- Time, repeat and a reminder for a task.
- "How the day went" - a line for each of the day's first three tasks.
- Repeating tasks and habits.
- Your iPhone Calendar events shown in the plan.
- Below the plan - the diary of the day.

YOUR DAYS AS CARDS
- Pull today's page down and the past opens as a deck of cards; pull it up for the days ahead.
- Tap a card to open its day. Swipe the open day up or down and it goes back to its place.

WHAT GOES INTO A DAY
- Photos, videos, voice notes (with text), files.
- Places: a point in the text and your own map of places. Days with places appear on the map with their photos.
- Steps and sleep from Health, if you allow it.

FIND AND REMEMBER
- Search across everything - only plans, only diary, only photos, only places.
- Calendar by year and month, with a photo for each day.
- "Back then..." - what happened on this day in earlier years.
- A PDF book of any period.

SAFE BY DESIGN
- Backup with byte-for-byte check - once you pick the place, it updates itself every week.
- A 30-day trash for days, photos and files.
- A photo you take in the app also goes to your Photos at full size.
- Your entries are never overwritten: if a file was changed elsewhere, both versions are kept.
- Face ID / passcode lock.

MOVE IN, MOVE OUT
Import from Day One, Diarium, Journey, Markdown and text files. Because your entries are files, leaving is as easy.

FAIR PRICE
The diary is free, always: write every day, one photo or voice note a day, places on the map. The full version - the day plan with tasks and "How did it go?", unlimited attachments, steps and Health, directions and notes on places - try it free for two weeks, from the day you choose. After that, one purchase, like a notebook. No subscription. One purchase for all your Apple devices: when the iPad version comes, it is included. Whatever you choose, everything you wrote stays yours: you can always read, search and take your entries with you.

Eleven languages: English, Russian, Ukrainian, German, French, Spanish, Italian, Portuguese, Dutch, Japanese, Georgian.

**What’s New (первый выпуск):**
First release.

## 3. Тексты (русский) — не применяются (P765: страница App Store только по-английски)

**Рекламный текст:**
Утром — план, вечером — как прошло. Тетрадь дня, где записи — ваши файлы: без учётной записи и без подписки. Цена первого года.

**Описание:**

RollingDays — дневник и планировщик дня на одной странице.

Утром — план. Вечером — как прошёл день. Запись, снимок, голос, место. Страница перевёрнута.

ЗАПИСИ — ВАШИ ФАЙЛЫ
Каждый день — обычный текстовый файл в папке, которую выбрали вы: iCloud Drive или «На iPhone». Без учётной записи, без нашего сервера, без особого формата. Удалили приложение — записи остались. Их откроет любой текстовый редактор, Mac, Obsidian — и через двадцать лет.

ВЕСЬ ДЕНЬ НА ОДНОЙ СТРАНИЦЕ
• План с номерами: касание по номеру — сделано; подержать номер и вести вверх-вниз — переставить, вправо — на другой день.
• Время, повтор и напоминание у дела.
• «Итоги дня» — строка под каждым из трёх первых дел.
• Повторяющиеся дела и привычки.
• События Календаря iPhone — в плане.
• Ниже плана — дневник дня.

ДНИ — КАРТОЧКИ
• Потяните страницу «Сегодня» вниз — откроется прошлое, карточками; вверх — будущие дни.
• Касание по карточке — её день. Смахнули открытый день вверх или вниз — он вернулся на место.

ЧТО ПОПАДАЕТ В ДЕНЬ
• Снимки, видео, голосовые записи (с расшифровкой), файлы.
• Места: точка в тексте и своя карта мест; дни с местами — на карте, со своими снимками.
• Шаги и сон из «Здоровья» — если вы разрешите.

НАЙТИ И ВСПОМНИТЬ
• Поиск по всему — только по плану, только по дневнику, только снимки, места.
• Календарь: год и месяц, у каждого дня — его снимок.
• «А вот когда-то…» — запись этого же числа в прошлые годы.
• PDF-книга за любой срок.

СОХРАННОСТЬ
• Резервная копия со сверкой байт в байт — место выбираете раз, дальше она обновляется сама раз в неделю.
• Корзина на 30 дней — для дней, снимков, файлов и мест.
• Снимок с камеры приложения ложится и в «Фото» — в полном размере.
• Записи не затираются: если файл изменили в другом месте, целы обе версии.
• Замок Face ID / код.

ПЕРЕЕХАТЬ — И УЕХАТЬ
Перенос из Day One, Diarium, Journey, Markdown и текстовых файлов. А уйти так же просто — записи и так файлы.

ЧЕСТНАЯ ЦЕНА
Дневник — бесплатно, всегда: писать каждый день, одно фото или голос в день, точки на карте. Полная версия — план дня с делами и «Как прошло?», вложения без счёта, шаги и «Здоровье», навигатор и описание мест — две недели бесплатно, с того дня, когда вы начнёте. Дальше разовая покупка, как блокнот. Без подписки. Одна покупка на все ваши устройства Apple: выйдет версия для iPad — она уже ваша. Это цена первого года; с версией для iPad она вырастет. Что бы вы ни выбрали, написанное — ваше: его всегда можно читать, искать и забрать с собой.

Одиннадцать языков: English, Русский, Українська, Deutsch, Français, Español, Italiano, Português, Nederlands, 日本語, ქართული.

## 4. Покупки (Monetization → In-App Purchases)

Коды покупок **не меняются** — приложение обращается к ним по коду. Меняются
только названия, которые видит человек:

1. **Проба, 14 дней** (P1134; прежде месяц) — Non-Consumable
   - Reference Name: `14-day Trial`
   - Product ID: `com.kobiashvili.diary.trial30` (код прежний — не менять)
   - Price: Free
   - Display Name: `14-day Trial` / «Проба на 14 дней» (срок в названии требует Apple, 3.1.1)
   - Description: `Two weeks of the full version for free.` / «Две недели полной версии бесплатно.»
2. **Полная версия** — Non-Consumable
   - Reference Name: `RollingDays Full`
   - Product ID: `com.kobiashvili.diary.full`
   - Price: £14.99 (Tier по сетке Apple) — цена первого года (P908); с
     выходом iPad поднять до £24.99 в той же покупке, код не меняется
   - Display Name: `RollingDays for good` / «RollingDays навсегда»
   - Description: `One purchase for all your Apple devices.` / «Одна покупка на все устройства Apple.» (до 55 знаков)
   - Одна покупка на iPhone, iPad и Mac получается сама: покупка привязана
     к приложению и учётной записи Apple, а iPad и Mac будут тем же
     приложением (тот же Bundle ID). Отдельное приложение для iPad её бы
     не унаследовало — так не делать.
3. Каждой нужен **Review Screenshot** — снимок листка покупки из приложения
   (Настройки → «RollingDays навсегда»).

Цены по странам Apple переводит сама; править по каждой стране можно потом.

## 5. App Privacy (анкета о данных)

Приложение не собирает ничего на свои серверы: серверов нет.
Ответ на главный вопрос: **«Data Not Collected»** (мы ничего не собираем).
Но Apple считает «сбором» любую передачу данных за пределы устройства; у вас
такая передача только внутри служб Apple (погода по месту, расшифровка
голоса). Если форма начнёт спрашивать про это отдельно, отвечайте по правде и
сверяйте со справкой «App Privacy Details» — я не могу проверить это отсюда.

Страницы политики — `https://rollingdays.app/privacy/` (две языковые версии).

## 6. Возрастной рейтинг и прочее

- Age Rating: во всех вопросах — «None»; итог ожидаемый **4+**.
- Content Rights: чужого содержимого нет.
- Export Compliance: приложение использует только шифрование, встроенное в
  систему (Face ID, HTTPS Apple) — ответ «нет собственного шифрования»
  (Exempt). В `Info.plist` можно поставить `ITSAppUsesNonExemptEncryption = NO`
  — скажете, добавлю.
- Advertising Identifier (IDFA): не используется.
- Страны: Pricing and Availability → выбрать нужные (см. разбор о странах;
  Россию включайте, только если согласны на трудности с оплатой).

## 7. Заметки для проверяющих Apple (App Review → Notes)

```
RollingDays is a diary and day planner. No account is needed.
On first launch a short animation shows the gestures (tap "Close").
Then choose where entries are kept: "In iCloud" or "On this iPhone".
Sample days are added so every screen can be seen.
The diary, three tasks a day with "How did it go?", one attachment
a day and places on the map are free. The full version (unlimited
tasks and attachments, repeating tasks, weather, Health, directions, notes on places,
Sync with another device) starts with "Let me try - two weeks free" on the
purchase sheet (non-consumable "14-day Trial", free). After 14 days
a one-time purchase "RollingDays for good" keeps it open; without it
the app returns to the free part.
Reading, search, import and moving the folder never need a purchase.
Permissions (camera, adding to Photos, microphone, speech recognition,
location, calendar, Health, notifications, Face ID) are optional and
asked only when the feature is used. A photo taken with the in-app
camera is also added to Photos; the app never reads the Photos library
except for pictures the user picks.
Entries are plain files in the user's own folder; the app has no server.
Contact: support@rollingdays.app
```

## 8. Снимки экрана (Screenshots)

**Размеры.** Apple требует снимки для iPhone **6.9″ (1320×2868)** — или 6.5″
(1284×2778). Снимки, которые делает наша проверка, — **1206×2622 (6.3″)**:
в магазин в таком виде не принимаются, растягивать нельзя. Нужно запустить
съёмку на симуляторе iPhone 16 Pro Max (или Plus) — это отдельная
доработка сценария «Снимки экрана»; сделаю, когда скажете.

**Порядок (история одного дня, 5–6 снимков):**
1. Утро — план с делами и событиями Календаря.
2. День — снимок под делом, точка на карте.
3. Вечер — «Как прошло?» и запись.
4. Через год — «А вот когда-то…».
5. Календарь / поиск.
6. Папка в «Файлах» — «это всё ваше».

Подписи на снимках (короткие, по желанию):
«Plan the morning» / «Remember the evening» / «Your files, forever» /
«No subscription».

## 8а. Налоговая форма (Business → Agreements, Tax, and Banking)

Я не бухгалтер: это общий порядок, который Apple ведёт по шагам.

1. **Paid Apps Agreement** — «Request» → принять; заполнить контакты
   (имя как в паспорте: Georgii Kobiashvili).
2. **Bank Information:** британский счёт (sort code, номер счёта, IBAN,
   название банка). Имя владельца счёта должно совпадать с именем аккаунта.
3. **Tax Forms → U.S. Tax Forms → W-8BEN** (форма для физического лица
   не из США):
   - Name: как в паспорте.
   - Country of citizenship: ваше гражданство (как в паспорте).
   - Permanent residence address: ваш адрес в Англии; mailing address тот же.
   - Foreign tax identification number: британский — обычно National
     Insurance number или UTR.
   - Part II (договор): Country — United Kingdom; ставка по доходам в виде
     «royalties» — **0%** (по договору США–Великобритания; сверьте в
     подсказках мастера Apple).
   - Подписать и отправить; форма действует до конца третьего календарного
     года после подписи, потом Apple напомнит.
4. Если форма просит «Tax categories» по другим странам (Австралия,
   Бразилия и т. д.) — Apple покажет, что заполнить, для стран продаж.
5. Статус договора должен стать **Active**; до этого покупки в
   TestFlight/магазине не приходят.

## 9. Тестировщики (TestFlight)

Готовые тексты — **`docs/80-тестировщики-письмо.md`** (14.11): описание
для TestFlight, «What to Test» к ближайшей сборке, письмо-приглашение.

## 10. Чего нельзя обещать

Android, веб; iPad и Mac — только как «одна покупка их включит, когда
выйдут» (P908), без сроков и без снимков; собственная синхронизация (только iCloud Drive);
шифрование записей (нарочно нет — замок приложения); несколько дневников,
шаблоны, ИИ; **погода** — пока не подтверждено, что WeatherKit включён у
знака приложения: в описание вынесено только «Photos, videos, voice, files,
places» — слово «погода» там нарочно не стоит.

**Риск, о котором сказать автору (14.11):** Apple иногда отклоняет
описание, где упомянуто то, чего в приложении ещё нет (правило 2.3 —
«метаданные о том, что есть»). Фразы про iPad стоят только в разделе цены
и говорят о покупке, а не о функции. Если проверка придерётся — убрать
два предложения про iPad из описания, цена и покупка от этого не меняются.

## 11. Описание для 1.0.2 — текст автора (2.12, P1155)

Заменяет описание из раздела 2 при выпуске 1.0.2. Только простые знаки.

```
RollingDays - a diary and a day planner.
No account, no servers.

YOUR ENTRIES ARE PLAIN, UNENCRYPTED FILES
Every day is a text file in your own folder - on your phone or in iCloud. Open them in Files, on a Mac, in any text editor - today or twenty years from now. They are protected by your iPhone passcode and your Apple ID. Delete the app and your entries stay where they are.

A NEW PAGE EVERY DAY
In the morning, a plan with tasks and reminders. In the evening, a few lines about how it went. Photos, voice notes, files and places go into the same day.

PAST AND FUTURE AS A LIBRARY CARD CATALOGUE
Pull the page down for the days behind, up for the days ahead. A calendar with a photo for each day, your own map of places, search across all your entries.

SAFE
Your entries are never silently overwritten: if a file was changed elsewhere, both versions are kept. Weekly backup, a 30-day trash, Face ID lock.

FREE TO COME AND GO
Import from Day One, Diarium, Journey and text files. Leaving is just as easy - your files are always with you.

ONE PURCHASE, FOR GOOD
The diary is free, always. The plan and unlimited attachments - two weeks free, then one purchase for good, no subscription.
```

## 12. Отправка 1.1 (сборка 408 или новее) — после отказа 1.0.4 по 2.1(b) (7.12, P1224)

Файлы — в ветке `claude/laughing-dirac-njcom6` (9.12: сняты на 415,
P1264; прежде — `claude/awesome-hopper-cbzaan`), папка `docs/appstore/`
(на GitHub: открыть файл → «Download raw file»). Сборка — **416** (9.12).

| Что | iPhone 6.9″ | iPad 13″ |
|---|---|---|
| Снимки (по порядку 01–09) | `docs/appstore/01…09-*.png` (1320×2868) | `docs/appstore/ipad/01…09-*.png` (2064×2752) |
| Ролик (App Preview) | `docs/appstore/ролик.mp4` (886×1920) | `docs/appstore/ipad/ролик.mp4` (1200×1600) |

**Порядок в App Store Connect:**

1. «Приложения» → RollingDays → слева версия **1.0.4** (отклонённая).
   Номер версии исправить на **1.1** (версия не выходила — номер
   правится, как 1.0.2 → 1.0.3 3.12).
2. «Сборка»: убрать 401 (кнопка «−» видна только мышкой), «＋» → **последняя проверенная (408 или 409)**.
3. «Предварительный просмотр и снимки экрана» → **iPhone 6.9″**: ролик
   `ролик.mp4` первым; снимки — оставить или заменить на 01–09.
4. Там же → **iPad 13″**: снимки `ipad/01…09`, ролик `ipad/ролик.mp4`.
   Без снимков iPad версию с iPad не отправить.
5. «Что нового в этой версии» — текст ниже.
6. «Покупки и подписки» на странице версии: обе покупки («14-day Trial» и
   «RollingDays Full») — на месте; если их нет или у них «Требуются
   действия разработчика» — «Добавить для проверки» у покупок, потом у
   версии, потом «Отправить» из «Черновики» (порядок 5.12).
7. «Информация для проверки приложения» → «Заметки» — текст ниже.
8. Ответ Apple в «Центре решений» (App Review → сообщения) — текст ниже.
   Затем «Отправить на проверку».

**What’s New (1.1):**

```
RollingDays is now on iPad. Upright, the page fills the screen; on its side, the day, the map and the calendar sit side by side.
New: Sync. Keep your iPhone and iPad in step over your own Wi-Fi - no cloud, no account. Compare a six-digit code, and your entries are exchanged directly.
The full version is easier to find: Settings, right under Language.
Smoother moving of tasks and photos, and many small fixes.
```

**Заметки для проверяющих (добавить в начало к разделу 7):**

```
Purchases: Settings (gear, top right) -> "Full version", right under
"Language" -> "RollingDays for good" -> "Open". The same purchase sheet
also opens by itself once, after the first-launch animation and folder
choice. "Let me try - two weeks free" is the "14-day Trial" (free,
non-consumable); "RollingDays for good" is the one-time purchase.
Sync (Settings -> "Sync with another device") needs two devices on the
same Wi-Fi; it is optional.
Background audio: a voice note keeps recording while the screen is
locked (diary -> "+" -> voice note, then lock the device). This is the
only use of the audio background mode.
```

**Ответ Apple (Resolution Center):**

```
Hello,

Thank you for the review. In version 1.0.4 the purchase sheet could be
covered by the first-launch animation, and the purchase row was at the
very bottom of Settings. In 1.1 (build 416):

- The purchase sheet opens once after the first-launch animation and the
  folder choice are finished.
- In Settings (gear, top right) "Full version" is the second section,
  right under "Language": "RollingDays for good" -> "Open".
- If the App Store does not answer, the sheet says so and offers
  "Try again" instead of showing disabled buttons.

Both in-app purchases ("14-day Trial" and "RollingDays Full") are
submitted with this version.

Best regards
```

## 13. Отправка версии 2 (сборка 434) — 12.12, P1316

Бесплатная часть меняется для всех (P1306–P1308, P1316).

1. **Distribution** → «＋» рядом с «iOS App» → версия **2**.
2. **Build** → «＋» → **434**.
3. Снимки и ролики iPhone и iPad — перешли из 1.1; проверить, что на месте.
4. **What's New** — текст ниже.
5. **In-App Purchases and Subscriptions** — обе покупки на месте.
6. **Notes** для проверяющих — прежние.
7. **Add for Review** → **Submit for Review**.

**What's New (2):**

```
Repeating tasks keep their name on every day, even if you name them after setting the repeat.
Moving photos and places within your diary now feels like the rest of iPhone: the item stays under your finger and a line shows where it goes.
Smoother page turns and closing of days, better rotation on iPad, and many small fixes.
The free version now includes three tasks a day and one attachment; repeating tasks, weather and Compare are part of the full version.
```

**What to Test (TestFlight, 434):**

```
New in this build:
• Repeating tasks: if you set "every day" first and type the name later, the name now goes to all following days. Tasks that were left "Untitled" are fixed automatically when you open the app.
• Moving a photo or a place in the diary text now works like in Apple apps: it stays under your finger, a blue line shows where it will land.
Anything odd, slow or unclear: take a screenshot in the app and tap "Share Beta Feedback". A few words are plenty.
```

## 14. Отправка версии 3 (сборка 471 или новее) — 19.12, P1415

Что нового с версии 2 (434): перо на iPad (P1346–P1400), расшифровка
рукописи Apple и Google (P1366, P1399, P1414, P1415), календарь на iPad
(P1409, P1411), закрытие дней (P1327), ссылки Google на карте (P1412),
возврат на «Сегодня» после простоя (P1408).

1. **Distribution** → «＋» рядом с «iOS App» → версия **3**.
2. **Build** → «＋» → последняя проверенная (471 или новее).
3. **App Privacy** — сменить «Data Not Collected»: «Да, собираем» →
   Diagnostics → Other Diagnostic Data → Analytics → не связано с
   человеком, не для слежки (`docs/50`; ML Kit шлёт статистику, если
   включить расшифровку Google). Без этого Apple может отклонить.
4. **Политика** на `rollingdays.app/privacy/` — та, что в `docs/44`
   (с абзацем про Google). Проверить, что на сайте свежая.
5. **Описание** — сверить с бесплатной частью версии 2 (P1306): «один
   снимок или голос в день», «полная версия — план дня» и «когда выйдет
   версия для iPad» устарели. Предложение текста — ниже.
6. **Снимки iPad 13″** — по желанию добавить снимок пера (лист с
   рукописью и расшифровкой).
7. **What's New** — текст ниже.
8. **In-App Purchases** — обе покупки на месте.
9. **Notes** для проверяющих — прежние + абзац ниже.
10. **Add for Review** → **Submit for Review**.

**What's New (3):**

```
iPad: write by hand with Apple Pencil on a lined sheet - fountain pen, ballpoint or pencil, in black, blue or red. Your handwriting stays on the page as an attachment, and one tap turns it into text.
Handwriting to text: Apple's recognition, or Google's in Settings - more accurate with joined-up writing, it runs on the iPad. It learns the words you use and the corrections you make.
On iPad the calendar sits in the middle with the day's tasks right under it.
Paste a Google Maps link to put the place on your map.
After a long pause the app opens on Today. Many smaller fixes.
```

**Описание — замена абзаца о бесплатной части:**

```
The diary is free, always: write every day, places on the map, three tasks a day with "How did it go?" and one photo or voice note. The full version - unlimited tasks and attachments, repeating tasks, weather, steps and Health, Compare - try it free for two weeks, from the day you choose. After that, one purchase, like a notebook. No subscription. One purchase for all your Apple devices, iPhone and iPad. Whatever you choose, everything you wrote stays yours: you can always read, search and take your entries with you.
```

**Notes — добавить:**

```
Handwriting (iPad only): tap the pen button at the bottom of the diary
page to raise the lined sheet, write with Apple Pencil (a finger scrolls
the sheet), then tap the "transcribe" button next to the pen. Google
handwriting recognition is optional: Settings -> "Google handwriting
recognition". It downloads a language dictionary from Google once;
handwriting is recognised on the device and is not sent anywhere.
```

## 15. Отправка версии 5 (сборка 497 или новее) — 30.12

Заполнить нужно три вещи: номер версии, «What's New», сборку. Остальное
переходит из версии 4 — только проверить, что на месте.

1. **Distribution** → «＋» рядом с «iOS App» → версия **5**.
2. **What's New** — текст ниже.
3. **Build** → «＋» → последняя проверенная автором (497 или новее).
4. Проверить: снимки и ролики iPhone и iPad, описание, обе покупки, Notes.
5. **App Privacy** — если для версии 3 не сменили, см. раздел 14, шаг 3.
6. **Add for Review** → **Submit for Review**.

В тексте — только то, что появилось после одобрения версии 4 (сборки
493–497). С какой сборкой ушла версия 4, здесь не записано.

**What's New (5):**

```
Closing a day card is now one smooth movement, with a soft glow around the card.
After a pause in writing, tap below your last entry and the cursor starts a new line.
A photo or file moved below your last entry now stays there.
Attachments peek out above the keyboard, and the voice note panel is the same height as the keyboard.
Voice notes turn into text without repeated words.
On iPad, the cards stay on the same day when you rotate the screen.
```
