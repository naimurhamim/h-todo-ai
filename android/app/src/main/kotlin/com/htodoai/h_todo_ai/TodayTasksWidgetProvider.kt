package com.htodoai.h_todo_ai

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat

class TodayTasksWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TOGGLE_TASK) {
            val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
            WidgetTaskStore.toggleTaskComplete(context, taskId)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        private const val ACTION_TOGGLE_TASK = "com.htodoai.h_todo_ai.WIDGET_TOGGLE_TASK"
        private const val EXTRA_TASK_ID = "task_id"

        private val ROW_IDS = intArrayOf(R.id.row_1, R.id.row_2, R.id.row_3, R.id.row_4)
        private val CHECK_IDS = intArrayOf(R.id.check_1, R.id.check_2, R.id.check_3, R.id.check_4)
        private val BODY_IDS = intArrayOf(R.id.body_1, R.id.body_2, R.id.body_3, R.id.body_4)
        private val TITLE_IDS = intArrayOf(R.id.title_1, R.id.title_2, R.id.title_3, R.id.title_4)
        private val META_IDS = intArrayOf(R.id.meta_1, R.id.meta_2, R.id.meta_3, R.id.meta_4)

        fun updateWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray,
        ) {
            val snapshot = WidgetTaskStore.loadSnapshot(context)
            val displayTasks = if (snapshot.todayTasks.isNotEmpty()) {
                snapshot.todayTasks.take(ROW_IDS.size)
            } else {
                snapshot.incompleteTasks.take(ROW_IDS.size)
            }

            val progress = if (snapshot.todayTotal == 0) {
                0
            } else {
                ((snapshot.todayDone * 100f) / snapshot.todayTotal).toInt().coerceIn(0, 100)
            }

            val subtitleText = buildString {
                if (snapshot.todayTotal > 0) {
                    append("${snapshot.todayDone}/${snapshot.todayTotal} done")
                } else {
                    append("No tasks due today")
                }
                if (snapshot.incompleteTasks.isNotEmpty()) {
                    append(" • ${snapshot.incompleteTasks.size} incomplete")
                }
            }

            val titleLabel = if (snapshot.todayTasks.isEmpty() && snapshot.incompleteTasks.isNotEmpty()) {
                "Incomplete Tasks"
            } else {
                "Today"
            }

            val textPrimary = ContextCompat.getColor(context, R.color.widget_text_primary)
            val textDone = ContextCompat.getColor(context, R.color.widget_done_text)

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_today)
                views.setTextViewText(R.id.today_title, titleLabel)
                views.setTextViewText(R.id.today_subtitle, subtitleText)
                views.setProgressBar(R.id.today_progress, 100, progress, false)

                views.setOnClickPendingIntent(
                    R.id.header_open_area,
                    activityIntent(context, null, 2000 + appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.btn_add,
                    activityIntent(context, "add_task", 2100 + appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.btn_ai,
                    activityIntent(context, "open_ai", 2200 + appWidgetId),
                )

                if (displayTasks.isEmpty()) {
                    views.setViewVisibility(R.id.empty_state, View.VISIBLE)
                    for (rowId in ROW_IDS) {
                        views.setViewVisibility(rowId, View.GONE)
                    }
                } else {
                    views.setViewVisibility(R.id.empty_state, View.GONE)
                    for (i in ROW_IDS.indices) {
                        if (i >= displayTasks.size) {
                            views.setViewVisibility(ROW_IDS[i], View.GONE)
                            continue
                        }
                        val task = displayTasks[i]
                        views.setViewVisibility(ROW_IDS[i], View.VISIBLE)
                        views.setTextViewText(
                            CHECK_IDS[i],
                            if (task.isCompleted) "✓" else "○",
                        )
                        views.setTextViewText(TITLE_IDS[i], task.title)
                        views.setTextColor(
                            TITLE_IDS[i],
                            if (task.isCompleted) textDone else textPrimary,
                        )
                        views.setInt(
                            TITLE_IDS[i],
                            "setPaintFlags",
                            if (task.isCompleted) {
                                Paint.ANTI_ALIAS_FLAG or Paint.STRIKE_THRU_TEXT_FLAG
                            } else {
                                Paint.ANTI_ALIAS_FLAG
                            },
                        )

                        val timeStr = WidgetTaskStore.formatDueTime(task)
                        val meta = buildList {
                            if (timeStr != null) add(timeStr)
                            if (task.course.isNotEmpty()) add(task.course)
                            if (timeStr == null && task.dueDateKey < snapshot.todayKey) {
                                add("Overdue • ${task.dueDateKey}")
                            }
                        }.joinToString(" • ")

                        if (meta.isEmpty()) {
                            views.setViewVisibility(META_IDS[i], View.GONE)
                        } else {
                            views.setViewVisibility(META_IDS[i], View.VISIBLE)
                            views.setTextViewText(META_IDS[i], meta)
                        }

                        val toggleBroadcast = Intent(context, TodayTasksWidgetProvider::class.java).apply {
                            action = ACTION_TOGGLE_TASK
                            putExtra(EXTRA_TASK_ID, task.id)
                        }
                        val togglePending = PendingIntent.getBroadcast(
                            context,
                            (appWidgetId * 10) + i + 1,
                            toggleBroadcast,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                        )
                        views.setOnClickPendingIntent(CHECK_IDS[i], togglePending)
                        views.setOnClickPendingIntent(
                            BODY_IDS[i],
                            activityIntent(context, null, 2000 + appWidgetId),
                        )
                    }
                }

                appWidgetManager.updateAppWidget(appWidgetId, views)
            }
        }

        private fun activityIntent(
            context: Context,
            action: String?,
            requestCode: Int,
        ): PendingIntent {
            val intent = WidgetTaskStore.buildLaunchIntent(context, action)
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
