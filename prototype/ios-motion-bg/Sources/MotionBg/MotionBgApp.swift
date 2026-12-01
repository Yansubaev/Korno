// СТЕНД, на выброс (Yansubaev/Korno#31). Держит фоновую геолокацию и пишет в JSONL
// каждое событие трёх потоков: фикс, активность CoreMotion, шагомер. Плюс жизненный цикл
// (фон/передний план, блокировка экрана) и по «Стоп» — история CoreMotion за сессию,
// чтобы сравнить её с тем, что пришло живьём.
import CoreLocation
import CoreMotion
import SwiftUI
import UIKit

@main
struct MotionBgApp: App {
    @State private var bench = Bench()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup { BenchView(bench: bench) }
            .onChange(of: phase) { _, p in bench.log("phase", ["phase": "\(p)"]) }
    }
}

struct BenchView: View {
    let bench: Bench

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(bench.running ? "Запись идёт" : "Стоп").font(.title.bold())
            Group {
                Text("Фиксов: \(bench.fixes)")
                Text("Событий активности: \(bench.activities)")
                Text("Событий шагомера: \(bench.pedometers), шагов: \(bench.steps)")
                Text("Последнее: \(bench.last)")
            }.monospacedDigit()
            Button(bench.running ? "Стоп" : "Старт") { bench.running ? bench.stop() : bench.start() }
                .buttonStyle(.borderedProminent)
            if let url = bench.file { ShareLink("Отправить лог", item: url) }
            Spacer()
        }.padding()
    }
}

@Observable
final class Bench: NSObject, CLLocationManagerDelegate {
    var running = false
    var fixes = 0
    var activities = 0
    var pedometers = 0
    var steps = 0
    var last = "—"
    var file: URL?

    private let location = CLLocationManager()
    private let activity = CMMotionActivityManager()
    private let pedometer = CMPedometer()
    private var handle: FileHandle?
    private var startedAt = Date()

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = kCLDistanceFilterNone
        location.activityType = .fitness
        location.pausesLocationUpdatesAutomatically = false
        location.showsBackgroundLocationIndicator = true
        let nc = NotificationCenter.default
        for (name, tag) in [
            (UIApplication.protectedDataWillBecomeUnavailableNotification, "locked"),
            (UIApplication.protectedDataDidBecomeAvailableNotification, "unlocked"),
            (UIApplication.didEnterBackgroundNotification, "background"),
            (UIApplication.willEnterForegroundNotification, "foreground"),
        ] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.log("lifecycle", ["event": tag]) }
        }
    }

    func start() {
        startedAt = Date()
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("motion-\(Int(startedAt.timeIntervalSince1970)).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
        file = url
        fixes = 0; activities = 0; pedometers = 0; steps = 0
        running = true
        log("start", [
            "activityAvailable": CMMotionActivityManager.isActivityAvailable(),
            "stepsAvailable": CMPedometer.isStepCountingAvailable(),
            "motionAuth": CMMotionActivityManager.authorizationStatus().rawValue,
        ])

        location.requestWhenInUseAuthorization()
        location.allowsBackgroundLocationUpdates = true
        location.startUpdatingLocation()

        activity.startActivityUpdates(to: .main) { [weak self] a in
            guard let self, let a else { return }
            activities += 1
            log("activity", [
                "at": a.startDate.timeIntervalSince1970,
                "lagSec": Date().timeIntervalSince(a.startDate),
                "confidence": a.confidence.rawValue,
                "stationary": a.stationary, "walking": a.walking, "running": a.running,
                "cycling": a.cycling, "automotive": a.automotive, "unknown": a.unknown,
            ])
        }
        pedometer.startUpdates(from: startedAt) { [weak self] d, e in
            DispatchQueue.main.async {
                guard let self else { return }
                if let e { self.log("pedometerError", ["error": "\(e)"]); return }
                guard let d else { return }
                self.pedometers += 1
                self.steps = d.numberOfSteps.intValue
                self.log("pedometer", [
                    "steps": d.numberOfSteps.intValue,
                    "end": d.endDate.timeIntervalSince1970,
                    "lagSec": Date().timeIntervalSince(d.endDate),
                    "cadence": d.currentCadence?.doubleValue ?? -1,
                ])
            }
        }
    }

    func stop() {
        location.stopUpdatingLocation()
        activity.stopActivityUpdates()
        pedometer.stopUpdates()
        let end = Date()
        // История за ту же сессию: сравнение с живыми событиями покажет, что система
        // накопила, но не доставила.
        activity.queryActivityStarting(from: startedAt, to: end, to: .main) { [weak self] list, e in
            guard let self else { return }
            if let e { log("historyActivityError", ["error": "\(e)"]) }
            for a in list ?? [] {
                log("historyActivity", [
                    "at": a.startDate.timeIntervalSince1970, "confidence": a.confidence.rawValue,
                    "stationary": a.stationary, "walking": a.walking, "running": a.running,
                    "cycling": a.cycling, "automotive": a.automotive, "unknown": a.unknown,
                ])
            }
            pedometer.queryPedometerData(from: startedAt, to: end) { d, pe in
                DispatchQueue.main.async {
                    self.log("historyPedometer", ["steps": d?.numberOfSteps.intValue ?? -1, "error": pe.map { "\($0)" } ?? ""])
                    self.log("stop", [:])
                    try? self.handle?.close()
                    self.handle = nil
                    self.running = false
                }
            }
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        for l in locs {
            fixes += 1
            log("fix", [
                "at": l.timestamp.timeIntervalSince1970,
                "lagSec": Date().timeIntervalSince(l.timestamp),
                "acc": l.horizontalAccuracy, "speed": l.speed,
            ])
        }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        log("locationError", ["error": "\(error)"])
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        log("locationAuth", ["status": m.authorizationStatus.rawValue, "precise": m.accuracyAuthorization == .fullAccuracy])
    }

    func locationManagerDidPauseLocationUpdates(_ m: CLLocationManager) { log("locationPaused", [:]) }
    func locationManagerDidResumeLocationUpdates(_ m: CLLocationManager) { log("locationResumed", [:]) }

    func log(_ type: String, _ fields: [String: Any]) {
        let now = Date()
        var row = fields
        row["type"] = type
        row["t"] = now.timeIntervalSince1970
        row["appState"] = UIApplication.shared.applicationState.rawValue // 0 active, 1 inactive, 2 background
        last = "\(type) \(now.formatted(date: .omitted, time: .standard))"
        guard let handle, var data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) else { return }
        data.append(0x0A)
        handle.write(data)
    }
}
