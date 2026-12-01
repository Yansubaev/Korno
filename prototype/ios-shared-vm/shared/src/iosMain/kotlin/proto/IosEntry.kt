// ПРОТОТИП, на выброс: вход для Swift и ручной мост Flow → колбэк (без SKIE).
package proto

import androidx.room3.Room
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import platform.Foundation.NSDocumentDirectory
import platform.Foundation.NSFileManager
import platform.Foundation.NSUserDomainMask

/** Хендл подписки: Swift зовёт close() в onDisappear/deinit. */
class Subscription internal constructor(private val job: Job) {
    fun close() = job.cancel()
}

private val main: CoroutineScope = MainScope()

private fun <T> Flow<T>.watch(block: (T) -> Unit) = Subscription(onEach(block).launchIn(main))

fun ActivityListViewModel.watchState(block: (ActivityListState) -> Unit) = state.watch(block)
fun ActivityListViewModel.watchEvents(block: (ActivityListEvent) -> Unit) = eventFlow.watch(block)
fun ActivityListViewModel.loadRoute(id: Long, block: (List<LatLon>) -> Unit) {
    main.launch { block(route(id)) }
}

@OptIn(ExperimentalForeignApi::class)
object ProtoGraph {
    private val path: String by lazy {
        val docs = NSFileManager.defaultManager.URLForDirectory(
            NSDocumentDirectory, NSUserDomainMask, null, true, null,
        )!!.path!!
        "$docs/korno-proto.db"
    }

    private val database: ProtoDatabase by lazy {
        Room.databaseBuilder<ProtoDatabase>(name = path)
            .setDriver(BundledSQLiteDriver())
            .setQueryCoroutineContext(Dispatchers.IO)
            .build()
    }

    val activityList: ActivityListViewModel by lazy { ActivityListViewModel(database.activityDao(), path) }
    val activityUseCases: ActivityUseCases by lazy { ActivityUseCases(database.activityDao()) }
}

