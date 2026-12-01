// ПРОТОТИП, на выброс: SwiftUI только рисует State общей ViewModel и шлёт ей Action.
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

/// Весь «клей» между Kotlin и SwiftUI: подписка на State/Event и проброс Action.
@MainActor
final class ActivityListStore: ObservableObject {
    let vm = ProtoGraph.shared.activityList
    // Без SKIE: StateFlow<T>.value приходит как Any?, дефолтные аргументы Kotlin в Swift не видны.
    @Published var state: ActivityListState
    @Published var message: String?
    @Published var openId: Int64?
    private var subs: [Subscription] = []

    init() {
        state = vm.state.value as! ActivityListState
        subs.append(vm.watchState { [weak self] in self?.state = $0 })
        subs.append(vm.watchEvents { [weak self] event in
            switch event {
            case let e as ActivityListEventMessage: self?.message = e.text
            case let e as ActivityListEventOpenDetail: self?.openId = e.id
            default: break // без SKIE switch по sealed не исчерпывающий
            }
        })
    }

    deinit { subs.forEach { $0.close() } }

    func send(_ action: ActivityListAction) { vm.onAction(action: action) }
}

struct ActivityListScreen: View {
    @StateObject private var store = ActivityListStore()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Запусков: \(store.state.launchCount)").font(.headline)
                    Text(store.state.databasePath).font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(store.state.items, id: \.id) { item in
                    Button { store.send(ActivityListActionOpen(id: item.id)) } label: {
                        VStack(alignment: .leading) {
                            Text(item.title).font(.body)
                            Text("\(item.kind) · \(item.distance) · \(item.duration)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { Button("Удалить", role: .destructive) { store.send(ActivityListActionDelete(id: item.id)) } }
                }
            }
            .overlay { if store.state.isLoading { ProgressView() } }
            .searchable(text: Binding(
                get: { store.state.query },
                set: { store.send(ActivityListActionQueryChanged(query: $0)) }
            ))
            .navigationTitle("Активности")
            .toolbar { Button("Добавить") { store.send(ActivityListActionAddDemo.shared) } }
            .navigationDestination(item: Binding(
                get: { store.openId.map(DetailId.init) },
                set: { store.openId = $0?.id }
            )) { ActivityDetailScreen(vm: store.vm, id: $0.id) }
            .alert(store.message ?? "", isPresented: Binding(
                get: { store.message != nil },
                set: { if !$0 { store.message = nil } }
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
