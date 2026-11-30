# Бесплатный Apple ID и omarchy-apple-dev: что из нужного Korno работает на iOS

Исследование к #22 (родитель — #21, перевод на KMP). Дата: 2026-11-30.
Тулчейн: `~/omarchy-apple-dev` @ `29245fb` (2026-11-25), режим **full** (SDK из Xcode.xip), xtool как
подписчик и установщик. Ничего не собиралось и не ставилось на устройство — только чтение документации и кода.

## Короткий ответ

| Что нужно Korno | Бесплатный Apple ID | Чем обеспечивается |
|---|---|---|
| Фоновая геолокация (`UIBackgroundModes: location`, `allowsBackgroundLocationUpdates`, `CLBackgroundActivitySession`) | **да** | Ключ `Info.plist`, не entitlement; capability «Background modes» доступна бесплатному аккаунту |
| `CMMotionActivityManager`, `CMPedometer` | **да** | Только `NSMotionUsageDescription` в `Info.plist`, entitlement нет |
| Импорт/экспорт файлов (`fileImporter`/`fileExporter`, `UIDocumentPickerViewController`, `ShareLink`) | **да** | Системные контроллеры, entitlement не нужен. iCloud Documents/CloudKit — **нет** |
| Подпись | 7 дней | Потом приложение не запускается до переподписи и переустановки |
| Лимиты | 3 приложения на устройство, 10 App ID за 7 дней, 3 устройства | Лимиты Personal Team |
| Данные при переподписи | сохраняются, если установить поверх (тот же bundle ID) | Удалите приложение — `korno.db` пропадёт |
| KMP-фреймворк в SwiftUI | **да**, проверенный путь | `build-framework.sh --dynamic --xcframework` → локальный `.binaryTarget` в `Package.swift` |
| MapLibre Native iOS через SPM | **скорее да, но не проверено** | Это удалённый `binaryTarget` с динамическим xcframework; xtool встраивает такие в `Frameworks/` |

Для Korno ничего блокирующего нет. Реальные издержки — переустановка каждые 7 дней и риск потерять базу,
если удалить приложение (например, чтобы освободить один из трёх слотов). Поэтому на iOS экспорт/бэкап
данных важен с первого дня.

## 1. Фоновая геолокация

- `allowsBackgroundLocationUpdates`: «Apps that receive location updates when running in the background must
  include the `UIBackgroundModes` key (with the `location` value) in their app’s `Info.plist` file… Setting the
  value to `true` but omitting the `UIBackgroundModes` key and `location` value… is a fatal error that terminates
  the app.» — [Apple, allowsBackgroundLocationUpdates](https://developer.apple.com/documentation/corelocation/cllocationmanager/allowsbackgroundlocationupdates).
- `UIBackgroundModes` — это ключ Information Property List; Xcode добавляет его через capability «Background
  Modes» — [Apple, UIBackgroundModes](https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes).
  В подписи он не участвует, а значит, профиль и тип аккаунта на него не влияют.
- `CLBackgroundActivitySession` (iOS 17+): «start a background activity session that allows a when-in-use
  authorized app to receive location updates or monitoring events» — [Apple, CLBackgroundActivitySession](https://developer.apple.com/documentation/corelocation/clbackgroundactivitysession-3mzv3).
  Создавать её нужно, пока приложение на переднем плане, и пересоздавать при запуске в фоне — [Apple, Handling location updates in the background](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background).
  Трекинг тренировки Apple там прямо называет допустимым случаем.
- Таблица capability: строка «Background modes» отмечена во всех трёх колонках, включая «Apple Developer»
  (бесплатное соглашение, без программы). Для сравнения: Push notifications, iCloud (CloudKit, Documents,
  key-value), Sign in with Apple, Associated domains, WeatherKit — **только платные** —
  [Apple, Supported capabilities (iOS)](https://developer.apple.com/help/account/reference/supported-capabilities-ios).
- В xtool `UIBackgroundModes` и строки `NSLocation*UsageDescription` попадают в бандл из `Info.plist`, на который
  указывает `infoPath` в `xtool.yml` ([PackSchema.swift](https://github.com/xtool-org/xtool/blob/main/Sources/PackLib/PackSchema.swift)).
  Файл entitlements (`entitlementsPath`) для геолокации не нужен.

Вывод: всё перечисленное в вопросе работает на бесплатном аккаунте. Минимальный `Info.plist`:
`UIBackgroundModes = [location]`, `NSLocationWhenInUseUsageDescription` (и `…AlwaysAndWhenInUse…`, если будет
запрос Always).

## 2. CoreMotion

- `CMMotionActivityManager` (iOS 7+) и `CMPedometer` (iOS 8+): «To use this API, you must include the
  `NSMotionUsageDescription` key… If you don’t include a usage description string, your app crashes» —
  [CMMotionActivityManager](https://developer.apple.com/documentation/coremotion/cmmotionactivitymanager),
  [CMPedometer](https://developer.apple.com/documentation/coremotion/cmpedometer),
  [NSMotionUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsmotionusagedescription).
- Entitlement для CoreMotion нет, и в таблице capability его тоже нет. Работает на бесплатном аккаунте.
  CoreMotion есть в SDK full-режима. В no-Xcode-режиме его нет: список фреймворков там короткий
  (`~/omarchy-apple-dev/README.md`, «Two install modes»), поэтому Korno нужен именно full.

## 3. Файлы: пикер и экспорт

- `fileExporter` (iOS 14+) — «Presents a system dialog for exporting a document… to a file on disk»;
  `UIDocumentPickerViewController` (iOS 8+) — «provides access to documents or destinations outside your app’s
  sandbox»; `ShareLink` (iOS 16+) — системный share sheet —
  [fileExporter](https://developer.apple.com/documentation/swiftui/view/fileexporter(ispresented:document:contenttype:defaultfilename:oncompletion:)),
  [UIDocumentPickerViewController](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller),
  [ShareLink](https://developer.apple.com/documentation/swiftui/sharelink).
- Entitlement не требуется: пикер работает вне процесса приложения и отдаёт security-scoped URL. Сохранение в
  «Файлы → На iPhone» и в iCloud Drive через системный пикер работает. Недоступно бесплатному аккаунту только
  **своё** iCloud-хранилище (iCloud documents/CloudKit в таблице выше).
- Для экспорта GPX/бэкапа базы этого достаточно. Опционально `UIFileSharingEnabled` +
  `LSSupportsOpeningDocumentsInPlace` в `Info.plist`, чтобы папка Documents приложения появилась в «Файлах».
  Это тоже ключи plist, не entitlements.

## 4. Подпись на 7 дней, лимиты, судьба данных

Лимиты Personal Team — [Apple, Choosing a membership](https://developer.apple.com/support/compare-memberships/):

> You can register up to 10 App IDs, which expire after 7 days. You can register up to 3 devices, which expire
> after 7 days. You can install up to 3 apps per device. Provisioning profiles that enable apps to be installed
> on a device will expire 7 days from issuance. You'll need to rebuild and reinstall your app to your device after
> expiration.

Как это делает xtool ([DeveloperServicesAddAppOperation.swift](https://github.com/xtool-org/xtool/blob/main/Sources/XKit/DeveloperServices/App%20IDs/DeveloperServicesAddAppOperation.swift),
[ProvisioningIdentifiers.swift](https://github.com/xtool-org/xtool/blob/main/Sources/XKit/Utilities/ProvisioningIdentifiers.swift),
[DeveloperServices+OpenAPI.swift](https://github.com/xtool-org/xtool/blob/main/Sources/XKit/DeveloperServices/OpenAPI/DeveloperServices%2BOpenAPI.swift)):

- Для бесплатной команды xtool **молча выбрасывает** из entitlements всё, что помечено `isFree: false`
  (Associated Domains, Sign in with Apple и т. п.), и разрешает только одну App Group. Сборка пройдёт, но
  возможности не будет. Korno из этого ничего не нужно.
- Bundle ID на устройстве переписывается в `XTL-<TEAMID>.<bundleID из xtool.yml>`. Для входа по Apple ID
  `identityID` — это team ID, то есть префикс стабилен, пока тот же Apple ID. **Сменить Apple ID** — получится
  другой bundle ID: новое приложение с пустой базой, старое останется рядом со своими данными.
- В профиль добавляется `get-task-allow = true` (dev-подпись). Фоновому режиму это не мешает.

Что происходит с данными (`korno.db` в контейнере приложения):

- **Истёк профиль** — приложение перестаёт запускаться, но остаётся установленным вместе с контейнером.
  Переподпись и `xtool install` поверх (тот же bundle ID) — это обновление, данные сохраняются.
  Apple пишет только «rebuild and reinstall». Сохранение контейнера при обновлении — стандартное поведение
  установщика iOS, отдельной гарантии для free-профилей в документации нет. Проверить на первом цикле.
- **Удаление приложения** (вручную или чтобы освободить один из 3 слотов) — контейнер удаляется, база
  теряется. Это тот же класс риска, что уже стоил истории активностей на Android (см. `AGENTS.md`).
- Лимит в 10 App ID за 7 дней важен при экспериментах с bundle ID: каждый новый ID съедает слот на неделю.

## 5. KMP-фреймворк → SwiftUI-приложение

Источники: `~/omarchy-apple-dev/kmp/README.md`, `kmp/build-framework.sh`, `kmp/ios-kmp.init.gradle`.

Механика:

1. На Linux Gradle не линкует Apple-фреймворк: Kotlin/Native выключает Apple-таргеты не на Mac. Klib'ы при этом
   собираются.
2. `ios-kmp.init.gradle` добавляет в каждый KMP-проект задачу `omarchyKmpFrameworks`. Она читает из
   объявленного `iosArm64 { binaries.framework { } }` базовое имя, static/dynamic, export-список,
   `freeCompilerArgs`, `linkerOpts`, `binaryOptions`, Compose-ресурсы, собирает klib'и и печатает всё это
   построчно (`VERSION/FRAMEWORK/INCLUDE/LIBRARY/EXPORT/ARG/LINKER/BINOPT/RESOURCES`). Берётся DEBUG-фреймворк,
   если объявлен, иначе RELEASE.
3. `build-framework.sh` сам вызывает `kotlinc-native -produce framework`. Компилятор думает, что он на Mac
   (`-Dos.name=Mac OS X`). Ему подкладывают iOS-runtime из macOS-дистрибутива Kotlin/Native (~300 МБ с Maven
   Central), LLVM/libffi для Linux (~580 МБ, SHA-256 закреплены для K/N 2.3 и 2.4), `ld64.lld` из toolset SDK
   под именем `ld` и iOS SDK из Xcode.xip. Результат — `<module>/build/omarchy-kmp/ios_arm64/<Name>.framework`,
   с `--xcframework` ещё и `<Name>.xcframework` (только слайс `ios-arm64`).
4. SwiftUI-приложение — обычный xtool-пакет: `.binaryTarget(name: "Shared", path: "Frameworks/Shared.xcframework")`
   и зависимость app-таргета от него. Xtool встраивает динамический фреймворк в `Frameworks/` и подписывает его
   ([Packer.swift](https://github.com/xtool-org/xtool/blob/main/Sources/PackLib/Packer.swift): для `binaryTarget`,
   если бинарь не статический архив, — `packFile(… "Frameworks/\(name).framework", sign: true)`). Статический
   фреймворк не встраивается, он линкуется в исполняемый файл.

Рабочий шаблон уже лежит у пользователя: `~/StudioProjects/HalerChatClient/iosApp/` и
`~/Projects/QuizStudio/iosApp/` (`Package.swift` + `xtool.yml` + `build.sh`). `build.sh` вызывает
`build-framework.sh --module :composeApp --dynamic --xcframework`, копирует xcframework в `Frameworks/`, затем
`CONFIGURATION=debug ship.sh --device`, затем `xtool install`.

Известные ограничения (из README/скрипта):

- Сборка всегда оптимизированная и **без debug info**: Linux LLVM падает на debug info Apple-таргетов.
  Kotlin-код в LLDB символьно не отлаживается.
- Только `iosArm64` (устройство) и `iosSimulatorArm64`. Симулятора на Linux всё равно нет.
- Статический фреймворк Compose Multiplatform падает на дубликатах Skia-символов (`-all_load`), отсюда
  `--dynamic`. Для Korno с нативным SwiftUI (без Compose на iOS) статический, вероятно, тоже сработает, но
  `--dynamic` — проверенный путь.
- Gradle не умеет сам: `build-framework.sh` — отдельный шаг перед `xtool dev build`; первая линковка идёт
  несколько минут.
- Проверено на Kotlin 2.4.21, Swift 6.4.1, iPhoneOS 27.x SDK (x86_64 — 2026-11-05, aarch64 — 2026-11-08).
- Не проверено в документации тулчейна: KMP-зависимости с cinterop и нативными статическими библиотеками
  (например, `androidx.sqlite:sqlite-bundled` для Room KMP). `LINKER`-опции и klib'и передаются, так что в
  принципе должно работать, но это стоит проверить первым прототипом.

Отличие от `docs/TEST-MATRIX.md`: таблица описывает **no-Xcode**-режим. Там нет `NavigationStack` и
`Binding` из `@State`, и бесплатный Apple ID в нём «not checked». В full-режиме доступен весь SDK, и установка
через бесплатный Apple ID — основной сценарий (`README.md`: «A free Apple ID covers device installs»).

## 6. MapLibre Native iOS

- Официальная SPM-дистрибуция [maplibre/maplibre-gl-native-distribution](https://github.com/maplibre/maplibre-gl-native-distribution)
  (последний релиз 7.1.0, 2026-11-26) — это `Package.swift` с одним **удалённым** `binaryTarget`:
  `MapLibre.dynamic.xcframework.zip` + checksum. Исходников, которые надо компилировать, нет.
- Значит, тулчейну не нужно собирать C++ MapLibre. SwiftPM скачивает и распаковывает xcframework, линкер берёт
  слайс `ios-arm64`, xtool встраивает динамический `MapLibre.framework` в `Frameworks/` и подписывает его
  (тот же путь в `Packer.swift`, что и у KMP-фреймворка).
- Косвенное подтверждение: Flutter-пайплайн omarchy-apple-dev уже переваривает удалённые binary targets
  (Sentry) — `flutter/build.sh`, комментарий к шагу 4: «SwiftBuild also stages unreferenced binaryTargets into
  products (Sentry.framework here, which rcodesign cannot re-sign)». Это про `rcodesign`/ship-путь, у
  `xtool install` подписчик свой.
- **Прямой проверки MapLibre в репозитории тулчейна нет.** Риски, которые стоит снять прототипом:
  (а) подпись готового чужого фреймворка xtool'ом; (б) ресурсы внутри `MapLibre.framework` (шейдеры/бандлы)
  копируются как есть — должно быть нормально; (в) Swift-интерфейс MapLibre — Obj-C-заголовки, импорт через
  модульную карту xcframework; SwiftUI-обёртки нет, нужен `UIViewRepresentable`. Сборка из исходников (Bazel)
  на Linux под iOS — отдельная история, не нужна.
- Бесплатный аккаунт на MapLibre не влияет: entitlement не нужен. Строка «Maps» в таблице Apple относится к
  MapKit.

## Что проверить первым прототипом (нужен реальный iPhone — только с явного разрешения)

1. Пустой SwiftUI-пакет + `UIBackgroundModes: location` + `CLBackgroundActivitySession`: трек пишется при
   заблокированном экране.
2. Переподпись после 7 дней поверх установленного приложения: данные в `Documents/` на месте.
3. `MapLibre` из SPM-дистрибуции: `xtool dev build` проходит, карта рисуется.
4. KMP-модуль с Room KMP (`sqlite-bundled`) через `build-framework.sh --dynamic --xcframework`.
