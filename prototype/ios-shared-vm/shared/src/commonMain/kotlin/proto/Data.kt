// ПРОТОТИП, на выброс: данные — Room 3 KMP + BundledSQLiteDriver.
package proto

import androidx.room3.ConstructedBy
import androidx.room3.Dao
import androidx.room3.Database
import androidx.room3.Entity
import androidx.room3.Insert
import androidx.room3.PrimaryKey
import androidx.room3.Query
import androidx.room3.RoomDatabase
import androidx.room3.RoomDatabaseConstructor
import kotlinx.coroutines.flow.Flow

@Entity(tableName = "activities")
data class ActivityEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val title: String,
    val kind: String,
    val startedAt: Long,
    val distanceMeters: Double,
    val durationMillis: Long,
    /** "lat,lon;lat,lon;…" — прототипу хватает. */
    val route: String,
)

@Entity(tableName = "launches")
data class LaunchEntity(@PrimaryKey(autoGenerate = true) val id: Long = 0, val at: Long)

@Dao
interface ActivityDao {
    @Query("SELECT * FROM activities ORDER BY startedAt DESC")
    fun observeAll(): Flow<List<ActivityEntity>>

    @Query("SELECT * FROM activities WHERE id = :id")
    suspend fun get(id: Long): ActivityEntity?

    @Insert
    suspend fun insert(activity: ActivityEntity): Long

    @Query("DELETE FROM activities WHERE id = :id")
    suspend fun delete(id: Long)

    @Insert
    suspend fun insertLaunch(launch: LaunchEntity)

    @Query("SELECT COUNT(*) FROM launches")
    suspend fun launchCount(): Int
}

@Database(entities = [ActivityEntity::class, LaunchEntity::class], version = 1)
@ConstructedBy(ProtoDatabaseConstructor::class)
abstract class ProtoDatabase : RoomDatabase() {
    abstract fun activityDao(): ActivityDao
}

@Suppress("KotlinNoActualForExpect")
expect object ProtoDatabaseConstructor : RoomDatabaseConstructor<ProtoDatabase> {
    override fun initialize(): ProtoDatabase
}
