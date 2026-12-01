// ПРОТОТИП (Korno#30): «толстые» общие use case'ы под нативную Swift-ViewModel.
package proto

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

sealed interface AddResult {
    data class Added(val id: Long) : AddResult
    data class Rejected(val reason: String) : AddResult
}

class ActivityUseCases(private val dao: ActivityDao) {
    fun observe(query: String): Flow<List<ActivityItemUi>> = dao.observeAll().map { all ->
        all.filter { query.isBlank() || it.title.contains(query, ignoreCase = true) }.map { it.toUi() }
    }

    suspend fun addDemo(): AddResult {
        val activity = demoActivity()
        return if (activity.title.endsWith("13")) AddResult.Rejected("Не любим 13")
        else AddResult.Added(dao.insert(activity))
    }

    suspend fun delete(id: Long) = dao.delete(id)

    suspend fun launchCount(): Int = dao.launchCount()
}
