# Готовность стека Korno к KMP на текущих версиях

Исследование к #23 (карта — #21). Дата: 2026-11-30. Источники — официальная документация
и release notes; ссылки стоят у каждого утверждения. Где первоисточник молчит, это помечено
**«проверить в спайке»**.

## Коротко

1. **Kotlin 2.2.10 — главный блокер, его нужно поднять до 2.4.21.** Для iOS-таргетов
   библиотеки приходят klib-ами, а у klib нет прямой совместимости: старый компилятор не
   обязан читать klib, собранный новым ([Kotlin evolution principles][evo]). Актуальные
   версии Koin, Ktor, Kermit и kotlinx-datetime собраны на Kotlin 2.3.x, так что на 2.2.10
   они для iOS либо недоступны, либо работают без гарантий (подробности ниже).
2. **Room: целиться в Room 3 (`androidx.room3`, стабилен с 3.0.0 от 2026-07-01).** Офдока по
   Room KMP уже написана под Room 3 ([Room KMP][room-kmp]). Переход возможен без потери
   данных: формат файла SQLite и схема не меняются, а поверхность, которую надо переписать,
   небольшая: `Migration5To6`, `MIGRATION_11_12` и тест миграций. Все DAO уже
   `suspend`/`Flow`.
3. **На Android сначала `AndroidSQLiteDriver`, на iOS — `BundledSQLiteDriver`.** Тогда
   `korno.db` открывает тот же системный SQLite, который его и записал. Bundled на Android
   включается отдельным шагом, если понадобится.
4. **DataStore: перейти на `datastore-preferences-core` 1.3.0 и явно указать прежний путь**
   `filesDir/datastore/user_preferences.preferences_pb`. В офпримере KMP путь другой
   (`filesDir/<name>`), и если скопировать пример как есть, настройки молча обнулятся.
5. **Мост в Swift: SKIE.** Swift export всё ещё Alpha. KMP-NativeCoroutines требует
   аннотаций и обёрток на стороне Swift, а по sealed-классам даёт меньше, чем SKIE.
6. **AGP 9: доменные `kotlin.jvm`-модули → `kotlin.multiplatform`** (`jvm()` + iOS). Модули с
   Android-кодом → `com.android.kotlin.multiplatform.library`. В модуле приложения KMP и
   `com.android.application` вместе не применяются. Gradle Managed Devices в новом плагине
   есть, поэтому правило «только `kornoEmulator`» сохраняется.
7. **`java.util.Calendar` → kotlinx-datetime, но первый день недели — через
   `expect/actual`.** В kotlinx-datetime нет локалезависимых API. Есть и ловушка: при
   `minSdk 24` kotlinx-datetime требует core library desugaring.
8. **Тесты: `@ParameterizedTest` в kotlin.test нет.** Переносить в `commonTest` стоит тесты
   без JUnit5-специфики. Параметризованные (21 использование) пусть остаются в `jvmTest` на
   JUnit5, это поддерживается.

## Что есть сейчас (по коду)

| Что | Где | Значение для KMP |
|---|---|---|
| Kotlin 2.2.10, AGP 9.3.2, Gradle 9.5.0, KSP 2.3.9 | `gradle/libs.versions.toml`, `gradle/wrapper/gradle-wrapper.properties` | Kotlin поднимать (см. §1) |
| Built-in Kotlin, `CommonExtension` (новый DSL) | `build-logic/.../KornoBuildConfig.kt`, нет `kotlin-android` | Под AGP 9/10 уже готово |
| Room 2.8.4, БД v14, 13 автомиграций, 1 ручная | `core/database/.../KornoDatabase.kt` | `SupportSQLiteDatabase` используется в двух местах (`Migration5To6.onPostMigrate`, `MIGRATION_11_12`) |
| DAO: только `suspend` и `Flow` | `core/database/.../dao/TrackDao.kt` | Требование Room KMP уже выполнено |
| Тест миграций на `SupportSQLiteDatabase` | `core/database/src/androidTest/.../KornoDatabaseMigrationTest.kt` | Переписать на `SQLiteConnection` |
| DataStore через делегат `preferencesDataStore("user_preferences")` | `core/data/.../DataStoreUserPreferencesRepository.kt`, `core/logging/src/debug/...` | Делегат есть только на Android |
| `java.util.Calendar` | `core/domain/.../CalendarPeriod.kt` и 3 ViewModel в `feature/*/presentation` | ViewModel остаются на Android, если презентацию не шарим |
| `Math.toRadians`, `System.currentTimeMillis`, `@Volatile` | `core/track-processing`, `feature/tracking/domain` | Механическая замена (`kotlin.math`, `kotlin.time.Clock`, `kotlin.concurrent.Volatile`) |
| Ktor (`korno.android.ktor`) | `data/remote` — в модуле только `build.gradle.kts` | Сети пока нет; Darwin-движок понадобится позже |
| Kermit | `core/logging` (debug) | Мультиплатформенный, менять только версию |
| Тесты: 40 unit + 7 androidTest | `*/src/test`, `*/src/androidTest` | `@ParameterizedTest`×21, `@EnumSource`×14, `@TempDir`×1, `java.lang.reflect.Proxy`×2, assertk×176, mockk не используется |

## 1. Kotlin: версия

- Последний стабильный — **2.4.21** (2026-10-08); 2.5.0 запланирован на декабрь 2026
  ([Kotlin releases][kt-rel]).
- «klib binaries are backwards compatible starting with Kotlin 1.9.20… Forward compatibility
  is not guaranteed» ([evo]). Для JVM прямая совместимость есть максимум на одну языковую
  версию вперёд, и то не гарантирована (там же).
- На каких Kotlin собраны библиотеки (из их `libs.versions.toml` на теге релиза):
  Ktor 3.6.2 → 2.3.21, Kermit 2.2.0 → 2.3.21, Koin 4.2.0 → 2.3.20
  ([release notes Koin 4.2.0][koin-420]). kotlinx-datetime прямо пишет: «compatible with the
  Kotlin Standard Library not lower than 2.3.21» ([README][dt]).
- Совместимость Kotlin 2.4.20–2.4.21: Gradle 7.6.3–9.7.0, AGP 8.5.2–9.3.1, Xcode 26.4
  ([KMP compatibility guide][kmp-compat]). AGP 9.3.2 — патч сверх протестированной 9.3.1;
  **проверить в спайке**, что предупреждений нет.
- AGP 9.0 зависит в рантайме от KGP 2.2.10 и подтягивает KGP до неё. С AGP 9.6 KGP по
  умолчанию — 2.4.20, а ограничение на версию KSP снято ([AGP 9.0 release notes][agp9]).
  Поднимать KGP выше 2.2.10 разрешено явным объявлением версии (там же), то есть ровно так,
  как сейчас сделано в `build-logic/build.gradle.kts` через каталог.

**Рекомендация:** `kotlin = "2.4.21"`, `ksp = "2.3.14"` (KSP2 версионируется независимо от
Kotlin; последний релиз — 2.3.14 от 2026-11-13, [google/ksp releases][ksp]).

## 2. Room → KMP без потери данных

### Что говорит документация

- Room 2.x поддерживает KMP с 2.7.0. Последняя версия 2.8.5 (2026-09-09); 2.8.0 поднял
  minSdk до 23 и минимальный AGP для Room Gradle Plugin до 8.4 ([Room release notes][room2]).
- **Room 3.0.0 стабилен с 2026-07-01**, текущая версия 3.0.3, ветка 3.1 в alpha. Главные
  отличия: пакет и maven-группа `androidx.room3`, «SupportSQLite APIs are no longer
  supported, unless you are using the `androidx.room3:room3-sqlite-wrapper`», только
  корутины, только KSP и генерация Kotlin, обязателен `SQLiteDriver`
  ([Room 3 release notes][room3]). 3.1.0-alpha03 требует kotlinc 2.2 (там же).
- «If Room was being used in a KMP project, then migrating to 3.0 is simpler as it mostly
  involves updating import references» ([room3]).
- В KMP колбэки миграций принимают `SQLiteConnection`:
  `override suspend fun migrate(connection: SQLiteConnection)` и
  `override suspend fun onPostMigrate(connection: SQLiteConnection)` ([room-kmp]).
- Пока в Room 2.x не задан `SQLiteDriver`, работает «compatibility mode», где доступны оба
  API, Support SQLite и драйверный. Это и позволяет мигрировать постепенно ([room-kmp]).
- Для KMP нужны `@ConstructedBy(KornoDatabaseConstructor::class)` и
  `expect object … : RoomDatabaseConstructor<KornoDatabase>`. KSP подключается на каждый
  таргет (`kspAndroid`, `kspIosArm64`, `kspIosSimulatorArm64`) ([room-kmp]).
- На Android путь передаётся через `context.getDatabasePath("…").absolutePath`, на iOS —
  `NSDocumentDirectory` ([room-kmp]).
- В KMP недоступны `setQueryCallback`, `setAutoCloseTimeout`, `createFromAsset/File`,
  `enableMultiInstanceInvalidation` ([room-kmp]). Korno ничего из этого не использует.
- Тест миграций: `MigrationTestHelper(instrumentation, databaseClass, driver = AndroidSQLiteDriver(), file = …)`,
  `createDatabase(n)` и `runMigrationsAndValidate` возвращают `SQLiteConnection`
  ([Migrating Room databases][room-mig]).

### Драйвер

| Драйвер | Артефакт | Платформы |
|---|---|---|
| `AndroidSQLiteDriver` | `androidx.sqlite:sqlite-framework` | Android (системный SQLite) |
| `NativeSQLiteDriver` | `androidx.sqlite:sqlite-framework` | iOS/macOS/Linux, нужен `-lsqlite3` |
| `BundledSQLiteDriver` | `androidx.sqlite:sqlite-bundled` | Все, SQLite собран из исходников |

Google рекомендует Bundled как «the most consistent and up-to-date version of SQLite across
all the supported KMP platforms» ([SQLite KMP][sqlite-kmp]).

**Для Korno на Android — `AndroidSQLiteDriver`, по крайней мере на первом шаге.**
Обоснование (это вывод, не цитата):

- `korno.db` записан системным SQLite. Если тот же движок продолжит его читать, у миграции
  на KMP не появится второго источника риска.
- Комментарий к `MIGRATION_11_12` опирается на поведение системного SQLite (`DROP COLUMN`
  только с SQLite 3.35). С Bundled оно стало бы другим, хотя для уже написанных миграций это
  безвредно.
- Формат файла SQLite обратно совместим, поэтому позже переключиться на Bundled можно
  отдельным, обособленным шагом.

На iOS берём `BundledSQLiteDriver`: базы там пока нет, и одна и та же версия SQLite на обеих
платформах важнее.

### Почему данные не потеряются (и что проверить)

- Файл и имя `korno.db` остаются прежними, если на Android передать
  `getDatabasePath(DATABASE_NAME).absolutePath`.
- Room сверяет `identityHash` из `room_master_table` с хэшем схемы. Пока сущности не
  меняются, хэш тот же (`schemas/…/14.json`, `formatVersion: 1`). **Проверить в спайке:**
  Room 3 считает хэш для той же схемы так же, как 2.8. Если нет, Room упадёт при открытии
  (`fallbackToDestructiveMigration` в Korno не задан, так что падение, а не стирание). Это
  ловит тест «создать v14 на 2.8 → открыть на 3.x».
- **Ни в коем случае не добавлять `fallbackToDestructiveMigration*`**: документация прямо
  предупреждает, что он «permanently deletes all data» ([room-mig]).
- Каталог схем: Room 3 Gradle Plugin пишет схемы в каталоги по вариантам, например
  `schemas/flavorOneDebug/…` ([room3]). **Проверить в спайке**, как он раскладывает их в KMP
  с одним вариантом Android и iOS-таргетами, и не нужно ли перенести существующие `1..14.json`.

### Порядок (предложение)

1. На Room 2.8.5, ещё Android-only: переписать `Migration5To6` и `MIGRATION_11_12` на
   `SQLiteConnection`, задать `setDriver(AndroidSQLiteDriver())`, тест миграций — на
   драйверный `MigrationTestHelper`. Прогнать `:core:database:kornoEmulatorDebugAndroidTest`.
   Заодно проверить на эмуляторе с копией реальной v14-базы.
2. Перенести `core/database` на `com.android.kotlin.multiplatform.library`: сущности, DAO и
   `KornoDatabase` — в `commonMain`, билдеры — в `androidMain`/`iosMain`.
3. Перейти на Room 3: сменить импорты и плагин на `androidx.room3`, расширение — на
   `room3 { schemaDirectory(...) }`, и повторить тесты миграций.

Каждый шаг проверяется отдельно, и откатить можно ровно один шаг. Для нашего условия «данные
терять нельзя» это важнее скорости.

## 3. DataStore

- Последняя стабильная — **1.3.0** ([DataStore releases][ds-rel]). В KMP поддерживается
  только Preferences DataStore; KMP есть с 1.1.0, `PreferencesFileSerializer` — с 1.2.0
  ([DataStore KMP][ds-kmp]).
- Артефакты для `commonMain`: `datastore-core` и `datastore-preferences-core`. На Android
  используется `FileStorage(PreferencesFileSerializer) { … }`, на iOS —
  `OkioStorage(FileSystem.SYSTEM, PreferencesSerializer) { … }` ([ds-kmp]).
- **Ловушка с путём.** Делегат `preferencesDataStore(name)` хранит файл в
  `filesDir/datastore/<name>.preferences_pb` через `Context.preferencesDataStoreFile(name)`.
  Функция публичная именно «for testing and backwards compatibility (e.g. if moving from the
  `preferencesDataStore` delegate … to PreferencesDataStoreFactory)»
  ([API reference][ds-ref]). В офпримере KMP путь другой: `context.filesDir.resolve(dataStoreFileName)`
  ([ds-kmp]). **На Android указать `produceFile = { context.preferencesDataStoreFile("user_preferences") }`**,
  иначе получится новый пустой файл, а прежние настройки останутся невидимыми.
- Делегат — синглтон процесса. Новую фабрику тоже нужно держать одним экземпляром
  (`single {}` в Koin), иначе два `DataStore` на один файл.

## 4. Koin на iOS

- Актуальная — **4.2.2** (2026-06-15). В 4.2.0: Kotlin 2.3.20 и «minSdk raised to 23 for
  Android» ([koin-420]); `minSdk 24` у Korno это не задевает.
- Из Swift нельзя вызвать reified `get<T>()`. Рекомендуемый путь — хелпер в `iosMain`,
  реализующий `KoinComponent`, который Swift и вызывает. Koin должен быть запущен до первого
  обращения; платформенные зависимости задаются через `expect/actual platformModule()`
  ([Koin KMP][koin-kmp]).
- `koin-android` и `koin-androidx-compose` остаются в `androidMain` и в модуле приложения, в
  `commonMain` идёт `koin-core`. Значит, `korno.android.koin` разделится на два плагина.

## 5. Ktor и движок Darwin

- Актуальная — **3.6.2** (2026-11-25), собрана на Kotlin 2.3.21 (`libs.versions.toml` на теге).
- `ktor-client-darwin` работает на NSURLSession и настраивается через `configureRequest`/`configureSession`.
  Движок выбирается так: `ktor-client-engine-defaults` в `commonMain` либо OkHttp в
  `androidMain` и Darwin в `iosMain`. `HttpClient()` без аргумента берёт движок из classpath
  ([Ktor engines][ktor-eng]).
- Сейчас в `data/remote` кода нет, так что это не блокер. Правка в convention-плагине —
  разнести движки по source set-ам.

## 6. Kermit

- Актуальная — **2.2.0** (2026-09-08), собрана на Kotlin 2.3.21; 2.1.0 вышла 2026-03-02
  ([Kermit releases][kermit]). Мультиплатформенный изначально, нужен только апгрейд с 2.0.8.
  Для Kermit 2.0.8 и Kotlin 2.2.0 forward-проблем нет, но 2.2.0 потребует поднятого Kotlin.

## 7. Мост Kotlin ↔ Swift

| | SKIE | KMP-NativeCoroutines | Swift export |
|---|---|---|---|
| Статус | 0.10.16 (2026-11-10), «Support for Kotlin 2.4.21» ([SKIE 0.10.16][skie-cl]) | v1.0.7 (2026-11-15), Kotlin 2.4.21 ([release][kmpnc]) | **Alpha**: «breaking changes are expected» ([Swift export][swexp]) |
| suspend → async | да | да (через обёртки) | да |
| Flow → AsyncSequence | да, прозрачно | да (через обёртки) | да (`.asAsyncSequence()`) |
| sealed → exhaustive switch | да | нет | да (`.sealedType()`) |
| enum → Swift enum | да | нет | да |
| Ограничения | Отстаёт от релизов Kotlin на «a couple of working days» ([SKIE intro][skie]) | Аннотации на Kotlin-стороне | Только direct integration; классы — только final от `Any`; generics в основном не поддерживаются ([swexp]) |

SKIE заявляет: «Sealed class and sealed interface handling allows you to exhaustively switch
on sealed Kotlin hierarchies from Swift» и «Kotlin Flows are automatically and transparently
converted to Swift AsyncSequences» ([SKIE][skie-home]).

Документация SKIE на момент чтения называет верхней границей Kotlin 2.4.10, а release notes
0.10.16 добавляют 2.4.21 ([skie], [skie-cl]). Ориентироваться на release notes.

**Рекомендация: SKIE.** Ему не нужны ни аннотации, ни обёртки, и он закрывает все три
требования: Flow, suspend и sealed. Swift export пересмотреть, когда он выйдет из Alpha. Если
SKIE начнёт заметно отставать от Kotlin, запасной вариант — KMP-NativeCoroutines.

## 8. AGP 9 и convention-плагины

- `com.android.library` вместе с KMP опирается на API, которые в AGP 9 устарели и требуют
  opt-in, а в AGP 10 будут удалены ([Android-KMP plugin][kmp-plugin],
  [AGP roadmap][agp-road]). AGP 10.0 ожидается в конце 2026 года; в нём перестают работать
  флаги `android.newDsl` и `android.builtInKotlin` ([agp-road]). Последняя стабильная AGP —
  9.5.3, в alpha идёт 9.6.0 (maven.google.com).
- `org.jetbrains.kotlin.multiplatform` нельзя применять в одном подпроекте с
  `com.android.library`/`com.android.application` при новом DSL. Приложение должно остаться
  отдельным модулем ([agp9]); у Korno `:app` уже отдельный.
- Чем `com.android.kotlin.multiplatform.library` отличается ([kmp-plugin]):
  - Один вариант: нет build types и flavors, нет `BuildConfig`.
  - Конфигурация пишется в `kotlin { android { namespace; compileSdk; minSdk } }`; верхнего
    блока `android {}` нет.
  - Каталоги: `src/main` → `src/androidMain`, `src/test` → `src/androidHostTest`,
    `src/androidTest` → `src/androidDeviceTest`.
  - Тесты выключены по умолчанию: нужны `withHostTest {}` и `withDeviceTest { instrumentationRunner = … }`.
  - Android-ресурсы надо включать явно (`androidResources { enable = true }`), Java — тоже
    (`withJava()`).
  - Зависимости объявляются в `sourceSets { androidMain.dependencies { … } }`.
  - Вместо `debugImplementation` используется `"androidRuntimeClasspath"(…)`.
- **Gradle Managed Devices остаются:** у `KotlinMultiplatformAndroidDeviceTest` есть
  `managedDevices {}` ([API][kmp-devtest]). **Проверить в спайке** имя задачи
  (вероятно, `kornoEmulatorAndroidDeviceTest` вместо `…DebugAndroidTest`) и поправить
  `AGENTS.md`. Правило «не запускать `connectedAndroidTest`» остаётся в силе. В AGP 9.0
  исправлен баг «`com.android.kotlin.multiplatform.library` crashes with Gradle Managed
  Devices» ([agp9]).
- **Debug-only source set:** у `core/logging` есть `src/debug`, а в новом плагине вариантов
  нет. Документация советует держать такой код в отдельном `com.android.library`-модуле и
  подключать его из `androidMain` ([kmp-plugin]).

Что это значит для `build-logic` (предложение):

| Сейчас | Станет |
|---|---|
| `korno.kotlin.domain` (`kotlin.jvm`) | `korno.kmp.library`: `kotlin.multiplatform` + `jvm()` + `iosArm64()` + `iosSimulatorArm64()`, без Android-плагина. Android-приложение подключает `jvm`-вариант |
| `korno.android.library` для данных | `korno.kmp.android.library`: `com.android.kotlin.multiplatform.library` + iOS-таргеты, `configureAndroid` переписать под `KotlinMultiplatformAndroidLibraryExtension` (`CommonExtension` здесь не подходит) |
| `korno.android.room` | `ksp<Target>` на каждый таргет, `room3 {}` |
| `korno.android.koin`, `…ktor` | Делятся на common и android-части |
| `korno.android.feature`, `…compose`, `…application` | Без изменений: UI остаётся на Android |

Таргет `iosX64` (Intel-симуляторы) не добавлять без нужды. Шорткат `ios()` устарел, таргеты
перечисляются явно ([kmp-compat]).

## 9. `java.util.Calendar` → kotlinx-datetime

- Актуальная — **0.8.0** (2026-05-07). Требует stdlib ≥ 2.3.21. С 0.7.0 `Instant` и `Clock`
  переехали в `kotlin.time` ([dt]).
- «Internationalization (such as locale-specific month and day names) is out of the scope» ([dt]).
  **Локального первого дня недели в kotlinx-datetime нет**, а `startOfCalendarPeriodMillis`
  опирается на `Calendar.firstDayOfWeek` (ADR 0001). Значит, нужен
  `expect fun firstDayOfWeek(): DayOfWeek`: на Android — `Calendar.getInstance().firstDayOfWeek`,
  на iOS — `NSCalendar.currentCalendar.firstWeekday`. Остальная арифметика (полночь,
  1-е число, 1 января) делается через `LocalDate`/`TimeZone` в `commonMain`.
- **Ловушка с minSdk:** «If you target Android devices running below API 26, you need to use
  Android Gradle plugin 4.0 or newer» и core library desugaring ([dt]). Сейчас `minSdk = 24`,
  и комментарий в `CalendarPeriod.kt` прямо говорит, что десугаринга нет. Варианты:
  включить `isCoreLibraryDesugaringEnabled` в `:app` или поднять `minSdk` до 26. Решение за
  человеком.
- Три ViewModel в `feature/*/presentation` остаются Android-only (UI — Compose), и их
  `Calendar` можно не трогать.

## 10. Тесты: JUnit5 → kotlin.test

- kotlin.test в `commonTest` транслирует аннотации в выбранный фреймворк: на JVM — JUnit 4,
  JUnit 5 или TestNG; для Android-таргета — JUnit 4. На iOS тест-бинарник гоняет собственный
  раннер Kotlin/Native, а `allTests` запускает всё ([KMP tests][kmp-tests]).
- Параметризованных тестов в kotlin.test нет. Документация отсылает к Kotest для
  data-driven-тестов ([kmp-tests]).
- Что можно взять: assertk мультиплатформенный (артефакт `assertk`, не `assertk-jvm`;
  последняя версия 0.28.1), Turbine 1.2.1 и `kotlinx-coroutines-test` тоже. mockk в unit-тестах
  не используется. Два теста строят фейки через `java.lang.reflect.Proxy`, их придётся
  заменить ручными фейками либо оставить в `jvmTest`.

**Рекомендация:** переносить тест в `commonTest` только вместе с кодом, который он
проверяет, и только если в нём нет `@ParameterizedTest`/`@EnumSource`/`@TempDir`/`Proxy`.
Остальные оставить в `jvmTest` (для модулей с `jvm()`) на JUnit5. Тогда логика проверяется на
JVM как и сейчас, а iOS-прогоны получают общее подмножество. Тотальное переписывание 40
файлов не нужно.

## Рекомендуемые версии

| | Сейчас | Рекомендация | Почему |
|---|---|---|---|
| Kotlin | 2.2.10 | **2.4.21** | klib forward-несовместимость; зависимости на 2.3.x ([evo], [kt-rel]) |
| KSP | 2.3.9 | **2.3.14** | Последний релиз ([ksp]) |
| AGP | 9.3.2 | 9.3.2 → 9.5.3 | Kotlin 2.4.2x протестирован до AGP 9.3.1 ([kmp-compat]); 9.5.3 — после проверки совместимости |
| Room | 2.8.4 | 2.8.5 → **Room 3.0.3** | Поэтапно, §2 ([room2], [room3]) |
| androidx.sqlite (`sqlite-bundled`, `sqlite-framework`) | — | 2.7.1 | Указано в офдоке ([sqlite-kmp]) |
| DataStore | 1.2.1 | **1.3.0** (`-core`) | ([ds-rel]) |
| Koin | 4.1.1 | **4.2.2** | Собран на Kotlin 2.3.20 ([koin-420]) |
| Ktor | 3.2.3 | **3.6.2** + `ktor-client-darwin` | ([ktor-eng]) |
| Kermit | 2.0.8 | **2.2.0** | ([kermit]) |
| kotlinx-datetime | — | **0.8.0** | Требует Kotlin ≥ 2.3.21 ([dt]) |
| kotlinx-coroutines | 1.10.2 | 1.11.0 | Последний релиз (GitHub releases) |
| kotlinx-serialization | 1.9.0 | 1.13.0 | Последний релиз (GitHub releases) |
| SKIE | — | **0.10.16** | ([skie-cl]) |
| assertk | `assertk-jvm` 0.28.1 | `assertk` 0.28.1 | Мультиплатформенный артефакт |

## Открытые вопросы для спайка

1. Room 3 открывает базу v14, созданную Room 2.8, без ошибки `identityHash`?
2. Куда Room 3 Gradle Plugin в KMP-модуле кладёт схемы, и подхватываются ли существующие
   `schemas/com.ians.korno.core.database.KornoDatabase/*.json`?
3. Как называется задача Gradle Managed Devices в модуле на
   `com.android.kotlin.multiplatform.library`? Нужно поправить `AGENTS.md`.
4. Desugaring или `minSdk 26` для kotlinx-datetime — решение за человеком.
5. Общая ли презентация (ViewModel в KMP) или только domain/data? От этого зависит, трогать
   ли `Calendar` в трёх ViewModel и нужен ли SKIE для `StateFlow` из ViewModel.

[evo]: https://kotlinlang.org/docs/kotlin-evolution-principles.html
[kt-rel]: https://kotlinlang.org/docs/releases.html
[kmp-compat]: https://kotlinlang.org/docs/multiplatform/multiplatform-compatibility-guide.html
[kmp-tests]: https://kotlinlang.org/docs/multiplatform/multiplatform-run-tests.html
[swexp]: https://kotlinlang.org/docs/native-swift-export.html
[room-kmp]: https://developer.android.com/kotlin/multiplatform/room
[sqlite-kmp]: https://developer.android.com/kotlin/multiplatform/sqlite
[room2]: https://developer.android.com/jetpack/androidx/releases/room
[room3]: https://developer.android.com/jetpack/androidx/releases/room3
[room-mig]: https://developer.android.com/training/data-storage/room/migrating-db-versions
[ds-kmp]: https://developer.android.com/kotlin/multiplatform/datastore
[ds-rel]: https://developer.android.com/jetpack/androidx/releases/datastore
[ds-ref]: https://developer.android.com/reference/kotlin/androidx/datastore/preferences/package-summary
[kmp-plugin]: https://developer.android.com/kotlin/multiplatform/plugin
[kmp-devtest]: https://developer.android.com/reference/tools/gradle-api/9.5/com/android/build/api/dsl/KotlinMultiplatformAndroidDeviceTest
[agp9]: https://developer.android.com/build/releases/agp-9-0-0-release-notes
[agp-road]: https://developer.android.com/build/releases/gradle-plugin-roadmap
[koin-kmp]: https://insert-koin.io/docs/reference/koin-mp/kmp/
[koin-420]: https://github.com/InsertKoinIO/koin/releases/tag/4.2.0
[ktor-eng]: https://ktor.io/docs/client-engines.html
[kermit]: https://github.com/touchlab/Kermit/releases
[dt]: https://github.com/Kotlin/kotlinx-datetime/blob/master/README.md
[skie-home]: https://skie.touchlab.co/
[skie]: https://skie.touchlab.co/intro
[skie-cl]: https://skie.touchlab.co/changelog/0.10.16
[kmpnc]: https://github.com/rickclephas/KMP-NativeCoroutines/releases/tag/v1.0.7
[ksp]: https://github.com/google/ksp/releases
