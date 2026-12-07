package com.htodoai.h_todo_ai

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

internal data class WidgetTask(
    val id: String,
    val title: String,
    val course: String,
    val dueDateKey: String,
    val dueHour: Int?,
    val dueMinute: Int?,
    val priorityRank: Int,
    val isCompleted: Boolean,
    val markedIncomplete: Boolean,
)

internal data class WidgetSnapshot(
    val todayKey: String,
    val todayTasks: List<WidgetTask>,
    val incompleteTasks: List<WidgetTask>,
    val todayTotal: Int,
    val todayDone: Int,
    val nextUp: WidgetTask?,
)

internal object WidgetTaskStore {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val KEY_TASKS = "flutter.htodo_tasks_v1"
    private const val KEY_UPDATED_AT = "flutter.htodo_last_updated_at_v1"

    fun todayDateKey(): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        return fmt.format(Date())
    }

    fun loadSnapshot(context: Context): WidgetSnapshot {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_TASKS, null)
        val todayKey = todayDateKey()
        val parsed = parseTasks(raw)

        val todayTasks = parsed
            .filter { it.dueDateKey == todayKey }
            .sortedWith(
                compareBy<WidgetTask>(
                    { it.isCompleted },
                    { it.dueHour ?: 24 },
                    { it.dueMinute ?: 60 },
                    { it.priorityRank },
                ),
            )

        val incompleteTasks = parsed
            .filter { !it.isCompleted && (it.markedIncomplete || it.dueDateKey < todayKey) }
            .sortedWith(
                compareBy<WidgetTask>(
                    { it.dueDateKey },
                    { it.dueHour ?: 24 },
                    { it.dueMinute ?: 60 },
                    { it.priorityRank },
                ),
            )

        val nowMs = System.currentTimeMillis()
        val activeUpcoming = parsed.filter {
            !it.isCompleted && !it.markedIncomplete && it.dueDateKey >= todayKey
        }
        val futureUpcoming = activeUpcoming.filter {
            val cal = parseDueCalendar(it)
            cal == null || cal.timeInMillis >= nowMs
        }
        val nextPool = if (futureUpcoming.isNotEmpty()) futureUpcoming else activeUpcoming
        val nextUp = nextPool.minWithOrNull(
            compareBy<WidgetTask>(
                { it.dueDateKey },
                { it.dueHour ?: 23 },
                { it.dueMinute ?: 59 },
                { it.priorityRank },
            ),
        )

        return WidgetSnapshot(
            todayKey = todayKey,
            todayTasks = todayTasks,
            incompleteTasks = incompleteTasks,
            todayTotal = todayTasks.size,
            todayDone = todayTasks.count { it.isCompleted },
            nextUp = nextUp,
        )
    }

    fun toggleTaskComplete(context: Context, taskId: String) {
        mutateTask(context, taskId) { obj ->
            val nextDone = !obj.optBoolean("isCompleted", false)
            obj.put("isCompleted", nextDone)
            if (nextDone) {
                obj.put("completedAt", nowIsoString())
            } else {
                obj.remove("completedAt")
            }
            obj.put("markedIncomplete", false)
        }
    }

    fun completeTask(context: Context, taskId: String) {
        mutateTask(context, taskId) { obj ->
            obj.put("isCompleted", true)
            if (obj.optString("completedAt", "").isEmpty()) {
                obj.put("completedAt", nowIsoString())
            }
            obj.put("markedIncomplete", false)
        }
    }

    fun refreshAllWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)

        val todayIds = manager.getAppWidgetIds(
            ComponentName(context, TodayTasksWidgetProvider::class.java),
        )
        if (todayIds.isNotEmpty()) {
            TodayTasksWidgetProvider.updateWidgets(context, manager, todayIds)
        }

        val nextIds = manager.getAppWidgetIds(
            ComponentName(context, NextUpWidgetProvider::class.java),
        )
        if (nextIds.isNotEmpty()) {
            NextUpWidgetProvider.updateWidgets(context, manager, nextIds)
        }
    }

    fun buildLaunchIntent(context: Context, action: String?): Intent {
        val launch = Intent(context, MainActivity::class.java).apply {
            this.action = if (action.isNullOrEmpty()) {
                Intent.ACTION_MAIN
            } else {
                "com.htodoai.h_todo_ai.WIDGET_ACTION_$action"
            }
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (!action.isNullOrEmpty()) {
                putExtra(MainActivity.EXTRA_WIDGET_ACTION, action)
            }
        }
        return launch
    }

    fun formatDueTime(task: WidgetTask): String? {
        val h = task.dueHour ?: return null
        val m = task.dueMinute ?: return null
        val period = if (h >= 12) "PM" else "AM"
        val h12 = if (h % 12 == 0) 12 else h % 12
        return String.format(Locale.US, "%d:%02d %s", h12, m, period)
    }

    fun formatNextCountdown(task: WidgetTask, todayKey: String): String {
        val cal = parseDueCalendar(task) ?: return task.dueDateKey
        val nowMs = System.currentTimeMillis()
        val diffMs = cal.timeInMillis - nowMs
        if (diffMs < 0) {
            return if (task.dueDateKey < todayKey) "Overdue (${task.dueDateKey})" else "Due now"
        }
        val totalMin = (diffMs / 60000L).toInt()
        val hours = totalMin / 60
        val mins = totalMin % 60
        return when {
            hours >= 24 -> "In ${hours / 24}d"
            hours > 0 -> "In ${hours}h ${mins}m"
            else -> "In ${maxOf(1, mins)}m"
        }
    }

    private fun parseDueCalendar(task: WidgetTask): Calendar? {
        val parts = task.dueDateKey.split("-")
        if (parts.size != 3) return null
        val y = parts[0].toIntOrNull() ?: return null
        val m = parts[1].toIntOrNull() ?: return null
        val d = parts[2].toIntOrNull() ?: return null
        return Calendar.getInstance().apply {
            set(Calendar.YEAR, y)
            set(Calendar.MONTH, m - 1)
            set(Calendar.DAY_OF_MONTH, d)
            set(Calendar.HOUR_OF_DAY, task.dueHour ?: 23)
            set(Calendar.MINUTE, task.dueMinute ?: 59)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
    }

    private fun mutateTask(
        context: Context,
        taskId: String,
        transform: (JSONObject) -> Unit,
    ) {
        if (taskId.isEmpty()) return
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_TASKS, null) ?: return
            val arr = JSONArray(raw)
            var changed = false
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                if (obj.optString("id") == taskId) {
                    transform(obj)
                    arr.put(i, obj)
                    changed = true
                    break
                }
            }
            if (changed) {
                prefs.edit()
                    .putString(KEY_TASKS, arr.toString())
                    .putString(KEY_UPDATED_AT, nowIsoString())
                    .apply()
                refreshAllWidgets(context)
            }
        } catch (_: Throwable) {
            // Keep launcher broadcast safe if preferences are malformed.
        }
    }

    private fun parseTasks(raw: String?): List<WidgetTask> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "").trim()
                    if (id.isEmpty()) continue
                    if (!obj.optBoolean("hasDueDate", true)) continue
                    val dueRaw = obj.optString("dueDate", "")
                    val dueKey = if (dueRaw.length >= 10) dueRaw.substring(0, 10) else ""
                    if (dueKey.isEmpty()) continue
                    val hour = if (obj.isNull("dueHour")) null else obj.optInt("dueHour")
                    val minute = if (obj.isNull("dueMinute")) null else obj.optInt("dueMinute")
                    val prio = when (obj.optString("priority", "medium").lowercase(Locale.US)) {
                        "high" -> 0
                        "low" -> 2
                        else -> 1
                    }
                    add(
                        WidgetTask(
                            id = id,
                            title = obj.optString("title", "Untitled Task"),
                            course = obj.optString("courseOrCategory", "").trim(),
                            dueDateKey = dueKey,
                            dueHour = hour,
                            dueMinute = minute,
                            priorityRank = prio,
                            isCompleted = obj.optBoolean("isCompleted", false),
                            markedIncomplete = obj.optBoolean("markedIncomplete", false),
                        ),
                    )
                }
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun nowIsoString(): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US)
        return fmt.format(Date())
    }
}
