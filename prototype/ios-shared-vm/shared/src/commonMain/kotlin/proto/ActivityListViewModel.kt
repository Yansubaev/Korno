// ПРОТОТИП, на выброс: MVI-ViewModel в commonMain, SwiftUI только рисует.
package proto

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlin.math.cos
import kotlin.math.sin
import kotlin.time.Clock
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class LatLon(val lat: Double, val lon: Double)

data class ActivityItemUi(
    val id: Long,
    val title: String,
    val kind: String,
    val distance: String,
    val duration: String,
)

data class ActivityListState(
    val isLoading: Boolean = true,
    val query: String = "",
    val items: List<ActivityItemUi> = emptyList(),
    val launchCount: Int = 0,
    val databasePath: String = "",
)

sealed interface ActivityListAction {
    data class QueryChanged(val query: String) : ActivityListAction
    data object AddDemo : ActivityListAction
    data class Delete(val id: Long) : ActivityListAction
    data class Open(val id: Long) : ActivityListAction
}

sealed interface ActivityListEvent {
    data class Message(val text: String) : ActivityListEvent
    data class OpenDetail(val id: Long) : ActivityListEvent
}

class ActivityListViewModel(
    private val dao: ActivityDao,
    private val databasePath: String,
) : ViewModel() {

    private val query = MutableStateFlow("")
    private val launches = MutableStateFlow(0)
    private val events = Channel<ActivityListEvent>(Channel.BUFFERED)
    val eventFlow: Flow<ActivityListEvent> = events.receiveAsFlow()

    val state: StateFlow<ActivityListState> = combine(dao.observeAll(), query, launches) { all, q, n ->
        ActivityListState(
            isLoading = false,
            query = q,
            items = all.filter { q.isBlank() || it.title.contains(q, ignoreCase = true) }.map { it.toUi() },
            launchCount = n,
            databasePath = databasePath,
        )
    }.stateIn(viewModelScope, SharingStarted.Eagerly, ActivityListState(databasePath = databasePath))

    init {
        viewModelScope.launch {
            dao.insertLaunch(LaunchEntity(at = Clock.System.now().toEpochMilliseconds()))
            launches.value = dao.launchCount()
        }
    }

    fun onAction(action: ActivityListAction) {
        when (action) {
            is ActivityListAction.QueryChanged -> query.value = action.query
            ActivityListAction.AddDemo -> viewModelScope.launch {
                val id = dao.insert(demoActivity())
                events.send(ActivityListEvent.Message("Добавлена активность #$id"))
            }
            is ActivityListAction.Delete -> viewModelScope.launch {
                dao.delete(action.id)
                events.send(ActivityListEvent.Message("Удалена #${action.id}"))
            }
            is ActivityListAction.Open -> viewModelScope.launch { events.send(ActivityListEvent.OpenDetail(action.id)) }
        }
    }

    suspend fun route(id: Long): List<LatLon> = dao.get(id)?.route.orEmpty()
        .split(';').filter { it.isNotBlank() }
        .map { p -> p.split(",").let { LatLon(it[0].toDouble(), it[1].toDouble()) } }
}

internal fun ActivityEntity.toUi() = ActivityItemUi(
    id = id,
    title = title,
    kind = kind,
    distance = "${(distanceMeters / 10).toInt() / 100.0} км",
    duration = "${durationMillis / 60_000} мин",
)

internal fun demoActivity(): ActivityEntity {
    val now = Clock.System.now().toEpochMilliseconds()
    val kinds = listOf("Бег", "Ходьба", "Велосипед")
    val n = (now / 1000 % 1000).toInt()
    // Кружок вокруг центра Москвы — чтобы на карте было что показать.
    val route = (0..36).joinToString(";") { i ->
        val a = i * 10.0 * kotlin.math.PI / 180
        "${55.7558 + 0.01 * sin(a)},${37.6173 + 0.018 * cos(a)}"
    }
    return ActivityEntity(
        title = "Тренировка $n",
        kind = kinds[n % kinds.size],
        startedAt = now,
        distanceMeters = 3000.0 + n * 7,
        durationMillis = 20L * 60_000 + n * 1000,
        route = route,
    )
}
