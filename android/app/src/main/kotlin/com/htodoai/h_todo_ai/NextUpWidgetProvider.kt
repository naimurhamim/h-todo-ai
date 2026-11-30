package com.htodoai.h_todo_ai

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat

class NextUpWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_COMPLETE_NEXT) {
            val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
            WidgetTaskStore.completeTask(context, taskId)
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
        private const val ACTION_COMPLETE_NEXT = "com.htodoai.h_todo_ai.WIDGET_COMPLETE_NEXT"
        private const val EXTRA_TASK_ID = "task_id"

        fun updateWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray,
        ) {
            val snapshot = WidgetTaskStore.loadSnapshot(context)
            val next = snapshot.nextUp
            val secondaryColor = ContextCompat.getColor(context, R.color.widget_text_secondary)
            val warningColor = ContextCompat.getColor(context, R.color.widget_warning)

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_next_up)

                views.setOnClickPendingIntent(
                    R.id.next_body,
                    activityIntent(context, null, 3000 + appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.next_btn_add,
                    activityIntent(context, "add_task", 3100 + appWidgetId),
                )
                views.setOnClickPendingIntent(
                    R.id.next_btn_ai,
                    activityIntent(context, "open_ai", 3200 + appWidgetId),
                )

                if (next == null) {
                    views.setTextViewText(R.id.next_countdown, "Clear")
                    views.setTextColor(R.id.next_countdown, secondaryColor)
                    views.setTextViewText(R.id.next_title, "All caught up")
                    val emptyMeta = if (snapshot.incompleteTasks.isNotEmpty()) {
                        "${snapshot.incompleteTasks.size} incomplete in app • Tap + or AI"
                    } else {
                        "Tap + or AI to schedule your next task"
                    }
                    views.setTextViewText(R.id.next_meta, emptyMeta)
                    views.setViewVisibility(R.id.next_btn_done, View.GONE)
                } else {
                    val countdown = WidgetTaskStore.formatNextCountdown(next, snapshot.todayKey)
                    val isOverdue = countdown.startsWith("Overdue") || countdown == "Due now"
                    views.setTextViewText(R.id.next_countdown, countdown)
                    views.setTextColor(
                        R.id.next_countdown,
                        if (isOverdue) warningColor else secondaryColor,
                    )
                    views.setTextViewText(R.id.next_title, next.title)

                    val timeStr = WidgetTaskStore.formatDueTime(next)
                    val meta = buildList {
                        if (next.course.isNotEmpty()) add(next.course)
                        if (timeStr != null) {
                            add(timeStr)
                        } else {
                            add(next.dueDateKey)
                        }
                    }.joinToString(" • ")
                    views.setTextViewText(R.id.next_meta, meta)
                    views.setViewVisibility(R.id.next_btn_done, View.VISIBLE)

                    val completeBroadcast = Intent(context, NextUpWidgetProvider::class.java).apply {
                        action = ACTION_COMPLETE_NEXT
                        putExtra(EXTRA_TASK_ID, next.id)
                    }
                    val completePending = PendingIntent.getBroadcast(
                        context,
                        3300 + appWidgetId,
                        completeBroadcast,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                    views.setOnClickPendingIntent(R.id.next_btn_done, completePending)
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
