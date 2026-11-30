# Сигналы движения на iOS против Android

Исследование к #24 (карта миграции — #21). Вопрос: как источники сигналов iOS соотносятся
с теми, что сейчас питают запись и автоопределение вида сегмента (ADR 0007), и что из этого
следует для профилей записи, калибровки и общего интерфейса источников сигналов.

Источники — документация Apple (JSON-версии страниц `developer.apple.com/documentation/…`,
прочитаны 2026-11-30), сессии WWDC23 10180 «Discover streamlined location updates» и
WWDC24 10212 «What's new in location authorization», документация Android. Где вывод сделан
нами, а не написан у Apple, это помечено словом **«вывод»**: такие места нужно проверить на
устройстве.

## Что потребляет запись сегодня

| Сигнал | Android-источник | Куда идёт |
|---|---|---|
| Фикс GNSS | `DefaultLocationClient`: Fused Location, `PRIORITY_HIGH_ACCURACY`, `GRANULARITY_FINE`, `maxUpdateDelay = 0`, интервал = нижняя граница | `LocationSample` → фильтр выбросов, Калман, детектор остановок, декодер вида |
| Частота опроса | `LocationUpdatePolicy`: 1/2/5 с по настройке точности; на устоявшейся автопаузе ×2 (≤15 с); ручная пауза 60 с и `LOW_POWER` | `LocationUpdateConfig(intervalMillis, accuracy)` |
| Распознавание | `ActivityRecognitionSignalSource`: `requestActivityUpdates(15 000 мс)`, broadcast, `DetectedActivity` 0–100 по каждому варианту | `RecognitionSample.confidences: Map<RecognizedActivity, Int>` → эмиссии `ActivityModeDecoder` |
| Шаги | `StepCounterClient`: `TYPE_STEP_COUNTER`, кумулятивный с загрузки, время по `SensorEvent.timestamp` | `DetectorSignal.StepCounter(counter)` → каденс за 20 с, улики «шагов нет» и «каденс ходьбы» |
| Доступность авторежима | разрешение `ACTIVITY_RECOGNITION` + Play Services | `IsAutoModeAvailableUseCase` |

От фикса используются: координаты, `accuracy`, доплеровская `speed` и `speedAccuracy`,
`bearing`/`bearingAccuracy`, высота с вертикальной точностью, возраст фикса (по монотонным
часам), а для диагностики — `provider` и число спутников. Сетевой фикс в обработке
распознаётся не по `provider`, а по признаку «нет скорости и погрешность > 15 м»
(`TrackProcessingConfig.networkFixAccuracyMeters`).

Декодер (`ModeDecoderConfig`) рассчитан на свойства именно Android-источников: вердикт
распознавания «держится до следующего», но не дольше `recognitionMaxAgeMillis = 60 с`;
уверенность — распределение по видам с добавкой `recognitionSmoothingPercent`; `ON_FOOT` —
зонтик, который делится между ходьбой и бегом; ответ, где `UNKNOWN`/`STILL`/`TILTING` выше
любого вида движения, — «ничего не говорит».

## Местоположение: CoreLocation против Fused Location

### Как просить частоту

У CoreLocation **нет интервала**. Рычаги стандартного сервиса — `desiredAccuracy`,
`distanceFilter` и `activityType`:

- `desiredAccuracy` — «служба делает всё возможное», приложение «должно быть готово к менее
  точным данным»; после запроса высокой точности какое-то время идут грубые фиксы, пока
  приёмник не догонит. По умолчанию на iOS — `kCLLocationAccuracyBest`.
  [desiredAccuracy](https://developer.apple.com/documentation/corelocation/cllocationmanager/desiredaccuracy)
  Это поведение Korno уже выбрало и на Android (`setWaitForAccurateLocation(false)`).
- `kCLLocationAccuracyBestForNavigation` подмешивает другие датчики и из-за расхода
  рекомендован «только когда устройство на зарядке».
  [kCLLocationAccuracyBestForNavigation](https://developer.apple.com/documentation/corelocation/kcllocationaccuracybestfornavigation)
  Для записи — `kCLLocationAccuracyBest`.
- `distanceFilter` — минимальный горизонтальный сдвиг от прошлого доставленного фикса;
  по умолчанию `kCLDistanceFilterNone` — «все перемещения».
  [distanceFilter](https://developer.apple.com/documentation/corelocation/cllocationmanager/distancefilter)
- `startUpdatingLocation()`: после первого фикса события генерируются «в первую очередь,
  когда превышен `distanceFilter`», но могут приходить и в других случаях, например при более
  точном показании.
  [startUpdatingLocation()](https://developer.apple.com/documentation/corelocation/cllocationmanager/startupdatinglocation())

Частоту выдачи Apple не документирует. **Вывод**: при `Best` + `distanceFilterNone` фиксы
идут с темпом решения приёмника (на практике около 1 Гц), то есть это аналог режима HIGH
(1 с), а режимы BALANCED (2 с) и BATTERY_SAVER (5 с) напрямую не выражаются. Получить их
можно только двумя путями: прореживать фиксы в приложении (батарею это не экономит — чип
работает так же) или задать `distanceFilter`/понизить `desiredAccuracy` (экономит, но меняет
смысл: шаг по расстоянию, а не по времени, и при понижении точности система вправе не
включать GNSS — ровно та беда, от которой `LocationUpdatePolicy` держит `HIGH` на Android).

### activityType и автопауза системы

- `activityType` — подсказка алгоритмам CoreLocation, **когда система может приостановить
  обновления**; по умолчанию `.other`.
  [activityType](https://developer.apple.com/documentation/corelocation/cllocationmanager/activitytype)
- `.fitness` — «выделенные фитнес-сессии: ходьба, бег, велосипед»; **отключает indoor
  positioning**; может приостановить обновления, если пользователь долго не сдвигается.
  `.otherNavigation` — велосипед, самокат, поезд, лодка, пешая навигация вне дорог.
  `.automotiveNavigation` — по дорогам (привязка к дорожной сети).
  [fitness](https://developer.apple.com/documentation/corelocation/clactivitytype/fitness),
  [otherNavigation](https://developer.apple.com/documentation/corelocation/clactivitytype/othernavigation)
- `pausesLocationUpdatesAutomatically` по умолчанию **`true`**. После паузы перезапуск —
  забота приложения, а **при авторизации «при использовании» пауза отнимает доступ к
  обновлениям до следующего запуска приложения**. Apple сама советует выключать это свойство.
  [pausesLocationUpdatesAutomatically](https://developer.apple.com/documentation/corelocation/cllocationmanager/pauseslocationupdatesautomatically)

Для Korno это значит: у записи свой детектор остановок и своя автопауза, а системная пауза
CoreLocation с ними конфликтует — длинная стоянка (привал, остановка автобуса дольше
нескольких минут) может закончиться тем, что запись перестанет получать фиксы. На
`CLLocationManager` её нужно выключить явно (`pausesLocationUpdatesAutomatically = false`).
`activityType` для авторежима — **вывод**: `.otherNavigation`, а не `.fitness`, потому что
в авторежиме бывает транспорт и помещения (вокзал, метро), а `.fitness` выключает
позиционирование в помещениях. `.automotiveNavigation` не подходит: привязка к дороге
испортит пешие и велосипедные участки. Менять `activityType` на лету по виду сегмента
документация разрешает («если пользователь меняет тип активности — обновите и
`activityType`»), но смысла в этом мало, раз системная пауза выключена.

### CLLocationUpdate.liveUpdates (iOS 17+)

Новый API — `AsyncSequence` `CLLocationUpdate` с полем `location` и флагом `isStationary`;
конфигурации — те же, что `CLActivityType` (`default`, `automotiveNavigation`,
`otherNavigation`, `fitness`, `airborne`).
[CLLocationUpdate](https://developer.apple.com/documentation/corelocation/cllocationupdate),
[LiveConfiguration](https://developer.apple.com/documentation/corelocation/cllocationupdate/liveconfiguration)

- Автопауза встроена: «как только устройство достаточно долго неподвижно», приходит
  обновление с `isStationary = true`, и обновления приостанавливаются до начала движения
  (WWDC23 10180; [isStationary](https://developer.apple.com/documentation/corelocation/cllocationupdate/isstationary)).
  Выключателя для неё ни в документации, ни в сессии нет; ни интервала, ни
  `distanceFilter`, ни `desiredAccuracy` у API тоже нет.
- Во время паузы приложение может быть **приостановлено** (suspended) и будет разбужено,
  когда обновления возобновятся; после завершения система перезапускает приложение в фоне,
  если вызвать `liveUpdates` и пересоздать `CLBackgroundActivitySession` сразу при запуске
  (WWDC23 10180).

**Вывод**: для записи трека `liveUpdates` хуже `CLLocationManager`. Пауза по
неподвижности — системная, со своим порогом, и пока приложение приостановлено, не
работает ни наш детектор остановок, ни CoreMotion-подписки (см. ниже). Записывать стоит
через `CLLocationManager` с `pausesLocationUpdatesAutomatically = false`; `liveUpdates`
годится разве что для прогрева перед стартом.

### Deferred и significant updates

- `allowDeferredLocationUpdates(untilTraveled:timeout:)` и
  `deferredLocationUpdatesAvailable()` **устарели с iOS 13**; батчинг работал только в фоне
  и только при входе системы в режим низкого потребления.
  [allowDeferredLocationUpdates](https://developer.apple.com/documentation/corelocation/cllocationmanager/allowdeferredlocationupdates(untiltraveled:timeout:))
  Аналога `setMaxUpdateDelayMillis` нет, и он не нужен: Korno батчинг и так выключает.
- `startMonitoringSignificantLocationChanges()` — событие при сдвиге **от 500 м и не чаще
  раза в 5 минут**, зато перезапускает убитое приложение в фоне.
  [startMonitoringSignificantLocationChanges()](https://developer.apple.com/documentation/corelocation/cllocationmanager/startmonitoringsignificantlocationchanges())
  Для трека бесполезно; как страховка «перезапустить запись после убийства процесса» —
  возможно, но это отдельное решение.

### Поля фикса

| `LocationSample` | `CLLocation` | Заметка |
|---|---|---|
| `accuracyMeters` | `horizontalAccuracy` | отрицательное значение = недействительно |
| `speedMetersPerSecond` | `speed` | **отрицательное = недействительно**; Apple: «только для информации» ([speed](https://developer.apple.com/documentation/corelocation/cllocation/speed)) |
| `speedAccuracyMetersPerSecond` | `speedAccuracy` (iOS 10+) | отрицательное = скорость недействительна ([speedAccuracy](https://developer.apple.com/documentation/corelocation/cllocation/speedaccuracy)) |
| `bearingDegrees` / `bearingAccuracyDegrees` | `course` / `courseAccuracy` (iOS 13.4+) | отрицательное = недействительно ([courseAccuracy](https://developer.apple.com/documentation/corelocation/cllocation/courseaccuracy)) |
| `altitudeMeters` / `verticalAccuracyMeters` | `altitude` / `verticalAccuracy` | |
| `ageMillis` | — | монотонной метки нет, только `timestamp` (`Date`); возраст = сейчас − `timestamp` по настенным часам |
| `provider` | — | нет; есть только `sourceInformation` (iOS 15+): симуляция / внешний аксессуар ([CLLocationSourceInformation](https://developer.apple.com/documentation/corelocation/cllocationsourceinformation)) |
| `satelliteCount` | — | нет |

Отрицательные «недействительные» значения адаптер обязан превращать в `null`: иначе
`speed = -1` попадёт в доплеровские улики декодера и детектора остановок. Признак сетевого
фикса в `OutlierFilterUseCase` (нет скорости и погрешность > 15 м) на iOS продолжит
работать, если адаптер честно отдаёт `null`.

### Точность как разрешение

Аналог «приблизительной» геолокации — `accuracyAuthorization = .reducedAccuracy`: тогда
`desiredAccuracy` ни на что не влияет, точность всегда `kCLLocationAccuracyReduced`.
[accuracyAuthorization](https://developer.apple.com/documentation/corelocation/cllocationmanager/accuracyauthorization)
В отличие от Android, точность можно попросить временно —
`requestTemporaryFullAccuracyAuthorization(withPurposeKey:)`, только из переднего плана;
истечение откладывается, пока идёт непрерывная фоновая сессия с индикатором — Apple прямо
называет фитнес-приложения.
[requestTemporaryFullAccuracyAuthorization](https://developer.apple.com/documentation/corelocation/cllocationmanager/requesttemporaryfullaccuracyauthorization(withpurposekey:completion:))

## Распознавание: CMMotionActivityManager против Activity Recognition

| | Android Activity Recognition (как в Korno) | `CMMotionActivityManager` |
|---|---|---|
| Виды | `IN_VEHICLE`, `ON_BICYCLE`, `ON_FOOT` (зонтик), `WALKING`, `RUNNING`, `STILL`, `TILTING`, `UNKNOWN` | булевы `stationary`, `walking`, `running`, `automotive`, `cycling`, `unknown` ([CMMotionActivity](https://developer.apple.com/documentation/coremotion/cmmotionactivity)) |
| Уверенность | 0–100 **по каждому** варианту | одна на всю оценку: `low` / `medium` / `high` ([CMMotionActivityConfidence](https://developer.apple.com/documentation/coremotion/cmmotionactivityconfidence)) |
| Взаимоисключаемость | распределение | флаги **не взаимоисключающие**: машина на светофоре — `automotive` и `stationary` сразу; все `false` — движение, не похожее ни на что из перечня |
| Частота | раз в ~15 с (запрошенный интервал), повторяя тот же вердикт | при старте — текущее состояние, дальше **только при смене** ([startActivityUpdates](https://developer.apple.com/documentation/coremotion/cmmotionactivitymanager/startactivityupdates(to:withhandler:))) |
| Время | время результата | `startDate` — **момент, когда смена произошла**, а не момент доставки |
| В фоне | broadcast-интент; в doze почти молчит (ADR 0007) | best effort; пока приложение приостановлено, не доставляется, после возобновления приходит только последнее |
| История | нет | `queryActivityStarting(from:to:)` — до **7 дней**, «задержка до нескольких минут ожидаема» ([queryActivityStarting](https://developer.apple.com/documentation/coremotion/cmmotionactivitymanager/queryactivitystarting(from:to:to:withhandler:))) |
| Разрешение | `ACTIVITY_RECOGNITION` | `NSMotionUsageDescription` (без строки приложение падает при вызове) ([CMMotionActivityManager](https://developer.apple.com/documentation/coremotion/cmmotionactivitymanager)) |
| Зависимость | Play Services | нет; `isActivityAvailable()` |

Что это значит для декодера:

1. **Вердикт живёт до следующего.** iOS сообщает только смены, поэтому
   `recognitionMaxAgeMillis = 60 с` на iOS выкинет вердикт посреди долгой однородной поездки:
   двадцать минут на велосипеде — это одно событие `cycling` в начале. Для iOS «срок жизни»
   вердикта — до следующего события, а не минута.
2. **Уверенность нужно синтезировать.** Эмиссия декодера — логарифм доли вида в
   распределении. Из iOS приходит набор флагов и одна ступень уверенности. **Вывод**:
   адаптер превращает отмеченные виды в проценты по ступени (например, `low`/`medium`/`high`
   → условные 30/60/90, неотмеченные — 0, сглаживание декодера сделает остальное), и эти
   числа — калибровочный параметр платформы, а не константа.
3. **`automotive` + `stationary` — это транспорт, а не «ничего не говорит».** Сейчас
   `movementConfidences()` отбрасывает ответ, где `STILL` не ниже лучшего вида движения;
   у iOS такой ответ типичен для пробки и светофора. Адаптер должен не выставлять
   `STILL` наравне с `automotive` (или декодер — учитывать, что на iOS флаги
   независимы).
4. **Зонтика `ON_FOOT` нет** — `walking` и `running` раздельные; ветка «зонтик делится
   пополам» на iOS не нужна. `TILTING` тоже нет.
5. **Хайкинга датчики не выдают** — как и на Android; доменное правило из `CONTEXT.md`
   не меняется.
6. **История закрывает дыры.** Пробел, когда доставка молчала, восстанавливается
   `queryActivityStarting` за интервал записи — этого у Android нет вовсе. **Вывод**: при
   сохранении (итоговый трек, `RedecodeActivitySegmentsUseCase`) iOS может перечитать всю
   историю распознавания за запись и декодировать по ней, а живая подписка нужна только для
   живого вида. Минуты задержки истории для итоговой разметки не страшны.

## Шаги: CMPedometer против TYPE_STEP_COUNTER

| | Android `TYPE_STEP_COUNTER` | `CMPedometer` |
|---|---|---|
| Что отдаёт | кумулятивный счётчик с перезагрузки | `CMPedometerData`: шаги, дистанция, темп, **`currentCadence`**, этажи — накопленно **от заданной `startDate`** до текущего момента ([startUpdates](https://developer.apple.com/documentation/coremotion/cmpedometer/startupdates(from:withhandler:)), [CMPedometerData](https://developer.apple.com/documentation/coremotion/cmpedometerdata)) |
| Задержка | «до 10 секунд» ([Android motion sensors](https://developer.android.com/develop/sensors-and-location/sensors/sensors_motion)) | частота не документирована («регулярно») |
| Каденс | считаем сами за 20 с, шаги/мин | `currentCadence` — **шаги в секунду**, может быть `nil` (нет данных или устройство не умеет; `isCadenceAvailable()`) ([currentCadence](https://developer.apple.com/documentation/coremotion/cmpedometerdata/currentcadence)) |
| В фоне | в doze показания приходят пачками | пока приложение приостановлено, доставка останавливается; после возобновления продолжается |
| История | нет | `queryPedometerData(from:to:)` — до 7 дней, можно параллельно с живыми обновлениями ([queryPedometerData](https://developer.apple.com/documentation/coremotion/cmpedometer/querypedometerdata(from:to:withhandler:))) |
| События | нет | `startEventUpdates` — `pause`/`resume` пешей активности (iOS 10+) ([CMPedometerEventType](https://developer.apple.com/documentation/coremotion/cmpedometereventtype)) |

`StepCounterReading(counter, timestamp)` ложится на iOS без изменений модели: `counter =
numberOfSteps` от старта записи, `timestamp = endDate`. Декодер считает разность счётчика,
так что начало отсчёта неважно. `currentCadence` в общую модель тащить не нужно —
каденс уже считается из счётчика одинаково для обеих платформ; можно использовать только
для сверки при калибровке.

Улика «движется, а шагов нет» (ADR 0007) требует отличать «шагомера нет» от «шагов ноль».
На iOS «шагомер есть» = `isStepCountingAvailable()` и разрешение на Motion & Fitness;
**вывод**: адаптер должен выдавать стартовое показание `0` сразу после подписки, иначе
поездка без единого шага выглядит как запись без шагомера.

## Фон, блокировка экрана, батарея

- **Фоновая геолокация**: `UIBackgroundModes` с `location` + `allowsBackgroundLocationUpdates
  = true`, запуск обновлений из переднего плана; тогда система держит приложение запущенным
  и показывает синий индикатор. Без `UIBackgroundModes` — падение.
  [allowsBackgroundLocationUpdates](https://developer.apple.com/documentation/corelocation/cllocationmanager/allowsbackgroundlocationupdates)
  С iOS 17 — `CLBackgroundActivitySession` (или Live Activity), позволяющая приложению с
  «при использовании» получать обновления в фоне; создаётся только в переднем плане,
  после перезапуска в фоне к ней можно лишь присоединиться.
  [CLBackgroundActivitySession](https://developer.apple.com/documentation/corelocation/clbackgroundactivitysession-3mzv3),
  [Handling location updates in the background](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background)
  Это аналог foreground service; разрешение «всегда» записи не нужно — как и на Android,
  где запись идёт из видимого сервиса.
- **Always с iOS 18** действует только пока держится `CLServiceSession`, начатая в
  переднем плане (WWDC24 10212).
- **Убийство процесса**: при `startUpdatingLocation` после завершения приложения
  «доставка новых событий прекращается совсем»; `liveUpdates` и significant changes
  умеют перезапускать приложение в фоне. Аналог `RecoverActiveSessionUseCase` на iOS
  обязан пересоздать подписки сразу при запуске.
- **CoreMotion в фоне**: доставка идёт только пока приложение не приостановлено.
  **Вывод**: пока непрерывная фоновая геолокация держит процесс живым, подписки
  `CMMotionActivityManager` и `CMPedometer` продолжают работать и при заблокированном
  экране; если процесс приостановлен (например, системной паузой `liveUpdates`), пропуск
  закрывается историческими запросами. Аналога «распознавание замолкает через минуту
  после выключения экрана» (doze, ADR 0007) по документации нет — проверить на устройстве
  первым делом.
- **Батарея**: `BestForNavigation` — только на зарядке; иначе экономию дают
  `distanceFilter`, понижение `desiredAccuracy` и системная пауза
  (`pausesLocationUpdatesAutomatically`/`isStationary`). Интервальной экономии, как
  ×2 на устоявшейся автопаузе, нет. **Вывод**: аналог `LocationUpdatePolicy` для
  автопаузы на iOS — увеличенный `distanceFilter` (выход из паузы всё равно требует сдвига),
  для ручной паузы — пониженная точность (`kCLLocationAccuracyHundredMeters`) без
  остановки подписки, чтобы приложение не потеряло фоновый режим. Насколько это экономит
  — мерить.

## Что это значит для профилей записи и калибровки

1. **Пороги обработки трека (`TrackProcessingConfig`) переносимы как модель, но не как
   числа.** Почти все числа выведены из записей одного Pixel 7 Pro: шум доплера стоящего
   приёмника 0.4–1.3 м/с (`crawlSpeedMetersPerSecond`), погрешности 6–13 м у GNSS и от 60 м у
   сетевых фиксов (`networkFixAccuracyMeters`), `stopRadiusMeters = 12`. CoreLocation
   отдаёт уже отфильтрованное решение (с фьюжном датчиков), и шум будет другим. До первых
   iPhone-записей с эталонной разметкой менять пороги нечем — но нужно быть готовыми, что
   профиль записи станет функцией (вид сегмента, чувствительность, **платформа**).
2. **Режимы точности не совпадают.** На iOS HIGH ≈ «как есть», BALANCED и BATTERY_SAVER
   либо прореживание в приложении, либо `distanceFilter`. Пороги, завязанные на шаг опроса
   (`stopWindowMillis`, `minimumSpeedWindowMillis`, комментарий в `LocationUpdatePolicy` про
   схлопывание окна детектора), на iOS при `distanceFilter` увидят переменный шаг, а на
   стоянке — его отсутствие. Проще всего на iOS для записи всегда брать `distanceFilterNone`
   и прореживать по времени в адаптере — тогда пороги видят тот же шаг, что на Android,
   ценой экономии в режимах BALANCED/BATTERY_SAVER.
3. **Параметры распознавания в `ModeDecoderConfig` — платформенные**:
   `recognitionMaxAgeMillis`, `recognitionWeightPerSecond`, сглаживание и таблица
   «ступень → проценты». Остальные улики (скорость, каденс, «шагов нет») платформенно
   нейтральны, но их пороги (`stepFreeCadenceStepsPerMinute`, диапазон каденса ходьбы)
   тоже взяты с одного шагомера.
4. **Калибровка (`tools/track-calibration`) уже почти готова к iOS**: `LogTrackReader` читает
   те же строки лога (`Activity recognized` с `detectedActivity`/`confidencePercent`/
   `alternatives`, `Step counter reading` со `stepCounter`). Нужно: (а) чтобы iOS писала
   лог в том же формате и **с полем платформы** в метаданных записи — иначе серии
   Android и iOS смешаются в одном прогоне; (б) записывать в лог исходные флаги и ступень
   уверенности CoreMotion, а не только синтезированные проценты, чтобы таблицу «ступень →
   проценты» можно было перебирать в инструменте, как сейчас перебираются пороги трека.
5. **Доступность авторежима** на iOS: `CMMotionActivityManager.isActivityAvailable()` +
   разрешение Motion & Fitness + точная геолокация; Play Services не участвуют.

## Что это значит для общего интерфейса источников сигналов

Предлагается не общий интерфейс «клиента», а общие **данные** плюс платформенные адаптеры
(`expect`/`actual` или реализации одного интерфейса в `androidMain`/`iosMain`):

- `LocationSample` — переносится как есть: все платформенно-специфичные поля уже
  nullable. Контракт адаптера: «недействительно» = `null`, никогда не отрицательное число.
- `StepCounterReading(counter, timestamp)` — как есть; контракт: стартовое показание при
  подписке, `counter` — монотонный с любым началом.
- `RecognitionSample(timestamp, confidences)` — модель годится, но нужен источник/платформа
  (сырые значения iOS в логе) и разные параметры декодера. Синтез процентов — в адаптере
  iOS, не в декодере, чтобы `ActivityModeDecoder` остался общим.
- `LocationUpdateConfig(intervalMillis, accuracy)` — **не переносится**: на iOS нет
  интервала. Общим должен стать вход политики — состояние записи (идёт / автопауза
  устоялась / подсказка движения / ручная пауза) и выбранная точность, — а перевод в
  `LocationRequest` или в (`desiredAccuracy`, `distanceFilter`, прореживание) делает
  платформа. `LocationUpdatePolicy` в нынешнем виде остаётся в `androidMain`.
- `TrackingSignal` (диагностика) — платформенный: broadcast'ы Play Services, батарея,
  doze на iOS выглядят иначе. Общими имеет смысл держать только те сигналы, которые читает
  `track-calibration` (`Activity recognized`, `Step counter reading`, фиксы).
- Историческая дочитка (`queryActivityStarting`, `queryPedometerData`) — возможность только
  iOS; в общий интерфейс её не тянуть, а использовать в iOS-реализации пересчёта итогового
  трека.

## Что проверить на устройстве в первую очередь

1. Фактический темп фиксов при `Best` + `distanceFilterNone` + `.otherNavigation`, на ходу и
   на стоянке, с экраном вкл/выкл.
2. Продолжают ли приходить события `CMMotionActivityManager` и `CMPedometer` при
   заблокированном экране во время фоновой записи (аналог проверки doze из записи 46).
3. Шум `speed`/`speedAccuracy` у стоящего iPhone — ему соответствуют
   `stationarySpeedMetersPerSecond` и `crawlSpeedMetersPerSecond`.
4. Как часто iOS шлёт `automotive` вместе со `stationary` и как ведёт себя `cycling`
   (в документации описан только флагом).
