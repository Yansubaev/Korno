// ПРОТОТИП, на выброс: нативная Swift-ViewModel поверх общих use case'ов через SKIE (Korno#30).
import MapLibre
// Swift 6: классы Kotlin не Sendable, без @preconcurrency deinit со списком подписок не компилируется.
@preconcurrency import Shared
import SwiftUI

@main
struct KornoProtoApp: App {
    var body: some Scene {
        WindowGroup { ActivityListScreen() }
    }
}

/// Нативная ViewModel (решение «Общая ViewModel на SwiftUI»): склеивает общие use case'ы через SKIE.
@MainActor @Observable
final class ActivityListModel {
    private let useCases = ProtoGraph.shared.activityUseCases
    let legacyVm = ProtoGraph.shared.activityList // только для карты на экране деталей
    var items: [ActivityItemUi] = []
    var query = ""
    var launchCount: Int32 = 0
    var message: String?
    var openId: Int64?

    /// SKIE: Flow → AsyncSequence; задача перезапускается при смене query (.task(id:)).
    func observe() async {
        for await list in useCases.observe(query: query) { items = list }
    }

    /// SKIE: suspend → async throws; sealed → исчерпывающий switch через onEnum(of:).
    func add() async {
        do {
            switch onEnum(of: try await useCases.addDemo()) {
            case .added(let r): message = "Добавлена активность #\(r.id)"
            case .rejected(let r): message = "Отклонено: \(r.reason)"
            }
        } catch { message = "Ошибка: \(error)" }
    }

    func delete(_ id: Int64) async { try? await useCases.delete(id: id) }

    func loadLaunches() async { launchCount = (try? await useCases.launchCount())?.int32Value ?? -1 }
}

struct ActivityListScreen: View {
    @State private var model = ActivityListModel()

    var body: some View {
        NavigationStack {
            List {
                Section { Text("Запусков: \(model.launchCount) · SKIE").font(.headline) }
                ForEach(model.items, id: \.id) { item in
                    Button { model.openId = item.id } label: {
                        VStack(alignment: .leading) {
                            Text(item.title).font(.body)
                            Text("\(item.kind) · \(item.distance) · \(item.duration)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { Button("Удалить", role: .destructive) { Task { await model.delete(item.id) } } }
                }
            }
            .searchable(text: $model.query)
            .task(id: model.query) { await model.observe() }
            .task { await model.loadLaunches() }
            .navigationTitle("Активности")
            .toolbar { Button("Добавить") { Task { await model.add() } } }
            .navigationDestination(item: Binding(
                get: { model.openId.map(DetailId.init) },
                set: { model.openId = $0?.id }
            )) { ActivityDetailScreen(vm: model.legacyVm, id: $0.id) }
            .alert(model.message ?? "", isPresented: Binding(
                get: { model.message != nil },
                set: { if !$0 { model.message = nil } }
            )) {}
        }
    }
}

struct DetailId: Hashable, Identifiable { let id: Int64 }

struct ActivityDetailScreen: View {
    let vm: ActivityListViewModel
    let id: Int64
    @State private var route: [LatLon] = []

    var body: some View {
        RouteMap(route: route)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Маршрут #\(id)")
            .onAppear { vm.loadRoute(id: id) { route = $0 } }
    }
}

struct RouteMap: UIViewRepresentable {
    let route: [LatLon]

    func makeUIView(context: Context) -> MLNMapView {
        MLNMapView(frame: .zero, styleURL: URL(string: "https://demotiles.maplibre.org/style.json"))
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        if let old = map.annotations { map.removeAnnotations(old) }
        guard !route.isEmpty else { return }
        var coords = route.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let line = MLNPolyline(coordinates: &coords, count: UInt(coords.count))
        map.addAnnotation(line)
        map.setVisibleCoordinates(&coords, count: UInt(coords.count),
                                  edgePadding: UIEdgeInsets(top: 40, left: 40, bottom: 40, right: 40), animated: false)
    }
}
