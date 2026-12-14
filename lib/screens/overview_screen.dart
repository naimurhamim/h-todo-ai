import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/task_item.dart';
import '../providers/task_provider.dart';
import '../providers/update_provider.dart';
import '../theme/app_tokens.dart';
import '../widgets/circular_progress_ring.dart';
import '../widgets/glass_surface.dart';
import '../widgets/notifications_sheet.dart';
import '../widgets/task_card.dart';
import '../widgets/task_detail_sheet.dart';
import '../widgets/task_editor_sheet.dart';
import '../widgets/task_swipe_feedback.dart';

/// Frosted glass Today Dashboard with progress ring, focus stats, and next deadline widgets.
class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.onGoToPlan,
    required this.onGoToAiChat,
    required this.onGoToUpdate,
  });

  final VoidCallback onGoToPlan;
  final VoidCallback onGoToAiChat;
  final VoidCallback onGoToUpdate;

  DateTime _normalize(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  Widget build(BuildContext context) {
    final taskProvider = context.watch<TaskProvider>();
    final updateProvider = context.watch<UpdateProvider>();
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= AppLayout.railBreakpoint;

    final now = DateTime.now();
    final today = _normalize(now);
    final tomorrow = today.add(const Duration(days: 1));

    final incompleteCount = taskProvider.incompleteCount(today);
    final focusStats = taskProvider.computeFocusStats(now: now);

    final todayTasks = taskProvider.tasks
        .where((t) => t.hasDueDate && _normalize(t.dueDate) == today)
        .toList()
      ..sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        if (!a.isCompleted && a.isPinned != b.isPinned) {
          return a.isPinned ? -1 : 1;
        }
        return a.priority.index.compareTo(b.priority.index);
      });

    final todayTotal = todayTasks.length;
    final todayCompleted = todayTasks.where((t) => t.isCompleted).length;
    final todayRatio = todayTotal == 0
        ? (taskProvider.tasks.isEmpty
            ? 0.0
            : taskProvider.completedCount / taskProvider.tasks.length)
        : todayCompleted / todayTotal;

    int sortByDueAndPriority(TaskItem a, TaskItem b) {
      final d = _normalize(a.dueDate).compareTo(_normalize(b.dueDate));
      if (d != 0) return d;
      final h = (a.dueHour ?? 23).compareTo(b.dueHour ?? 23);
      if (h != 0) return h;
      final m = (a.dueMinute ?? 59).compareTo(b.dueMinute ?? 59);
      if (m != 0) return m;
      return a.priority.index.compareTo(b.priority.index);
    }

    final pendingSorted = taskProvider.tasks
        .where((t) => t.hasDueDate && !t.isCompleted)
        .toList()
      ..sort(sortByDueAndPriority);
    final activeUpcoming = pendingSorted
        .where((t) => !t.isInIncompleteSection(today))
        .toList();
    final futureUpcoming = activeUpcoming.where((t) {
      final dueAt = DateTime(
        t.dueDate.year,
        t.dueDate.month,
        t.dueDate.day,
        t.dueHour ?? 23,
        t.dueMinute ?? 59,
      );
      return !dueAt.isBefore(now);
    }).toList();
    final nextTask = futureUpcoming.isNotEmpty
        ? futureUpcoming.first
        : (activeUpcoming.isNotEmpty ? activeUpcoming.first : null);

    final todayRemaining = pendingSorted
        .where((t) => _normalize(t.dueDate) == today)
        .toList();
    final tomorrowRemaining = pendingSorted
        .where((t) => _normalize(t.dueDate) == tomorrow)
        .toList();
    final laterRemaining = pendingSorted
        .where((t) => _normalize(t.dueDate).isAfter(tomorrow))
        .toList();

    final String upcomingScopeLabel;
    final List<TaskItem> upcomingPreviewTasks;
    if (todayRemaining.isNotEmpty) {
      upcomingScopeLabel = 'Today';
      upcomingPreviewTasks = todayRemaining;
    } else if (tomorrowRemaining.isNotEmpty) {
      upcomingScopeLabel = 'Tomorrow';
      upcomingPreviewTasks = tomorrowRemaining;
    } else if (laterRemaining.isNotEmpty) {
      upcomingScopeLabel = 'Soon';
      upcomingPreviewTasks = laterRemaining;
    } else if (pendingSorted.isNotEmpty) {
      upcomingScopeLabel = 'Pending';
      upcomingPreviewTasks = pendingSorted;
    } else {
      upcomingScopeLabel = '';
      upcomingPreviewTasks = const [];
    }

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppLayout.maxContentWidth),
          child: ListView(
            cacheExtent: 500,
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              wide ? AppSpacing.xl : AppLayout.navClearance,
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Overview',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          DateFormat('EEEE, d MMM').format(today),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GlassCircleButton(
                    icon: Icons.notifications_none_rounded,
                    tooltip: 'Notifications',
                    badgeCount:
                        taskProvider.dueTodayCount +
                        (updateProvider.hasUpdate ? 1 : 0),
                    size: 42,
                    onTap: () => NotificationsSheet.show(
                      context,
                      onOpenUpdate: onGoToUpdate,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              GlassContainer(
                borderRadius: AppRadius.lg,
                blur: 0,
                elevated: true,
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    "Today's Progress",
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colors.textSecondary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.primarySoft,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.pill,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.local_fire_department_rounded,
                                          size: 13,
                                          color: colors.primary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${focusStats.streakDays}d streak • ${focusStats.completedLast7Days} wk',
                                          style:
                                              textTheme.labelSmall?.copyWith(
                                            color: colors.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    todayTotal == 0
                                        ? '${taskProvider.completedCount}'
                                        : '$todayCompleted',
                                    style: textTheme.headlineMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    todayTotal == 0
                                        ? '/${taskProvider.tasks.length} tasks'
                                        : '/$todayTotal tasks',
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        CircularProgressRing(
                          progress: todayRatio,
                          size: 76,
                          strokeWidth: 7,
                          centerChild: Text(
                            '${(todayRatio * 100).round()}%',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: _MiniStatBox(
                            label: 'Pending',
                            count: taskProvider.pendingCount,
                            total: taskProvider.tasks.length,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: _MiniStatBox(
                            label: 'Due Today',
                            count: taskProvider.dueTodayCount,
                            total: taskProvider.tasks.length,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: _MiniStatBox(
                            label: 'Completed',
                            count: taskProvider.completedCount,
                            total: taskProvider.tasks.length,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: _NextCountdownWidget(
                      nextTask: nextTask,
                      now: now,
                      onTap: nextTask != null
                          ? () => TaskDetailSheet.show(context, nextTask.id)
                          : onGoToAiChat,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: _UpcomingTasksPreviewWidget(
                      tasks: upcomingPreviewTasks,
                      scopeLabel: upcomingScopeLabel,
                      onOpenTask: (id) => TaskDetailSheet.show(context, id),
                      onOpenCard: upcomingPreviewTasks.isNotEmpty
                          ? onGoToPlan
                          : onGoToAiChat,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    "Today's Tasks",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (incompleteCount > 0)
                        GlassPillButton(
                          icon: Icons.history_toggle_off_rounded,
                          label: 'Incomplete ($incompleteCount)',
                          onTap: onGoToPlan,
                        ),
                      GlassPillButton(
                        icon: Icons.add_rounded,
                        label: 'Add',
                        onTap: () => TaskEditorSheet.show(
                          context,
                          initialDate: today,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (todayTasks.isEmpty)
                GlassContainer(
                  borderRadius: AppRadius.lg,
                  blur: 0,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    children: [
                      Icon(
                        Icons.event_available_rounded,
                        size: 28,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'No tasks scheduled for today',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Use Auto-Plan to paste a class or work schedule, or add a task manually.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      GlassPillButton(
                        icon: Icons.auto_awesome_rounded,
                        iconColor: colors.primary,
                        label: 'Open AI Auto-Plan',
                        onTap: onGoToAiChat,
                      ),
                    ],
                  ),
                )
              else
                for (var i = 0; i < todayTasks.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.sm),
                  TaskCard(
                    task: todayTasks[i],
                    onToggleComplete: () =>
                        taskProvider.toggleTaskComplete(todayTasks[i].id),
                    onToggleSubtask: (subId) =>
                        taskProvider.toggleSubtaskComplete(
                      todayTasks[i].id,
                      subId,
                    ),
                    onTogglePin: () =>
                        taskProvider.toggleTaskPin(todayTasks[i].id),
                    onDelete: () =>
                        taskProvider.deleteTask(todayTasks[i].id),
                    onSwipeComplete: () =>
                        TaskSwipeFeedback.handleSwipeComplete(
                      context,
                      taskProvider,
                      todayTasks[i],
                    ),
                    onSwipeIncomplete: () =>
                        TaskSwipeFeedback.handleSwipeIncomplete(
                      context,
                      taskProvider,
                      todayTasks[i],
                    ),
                    onMoveToToday: todayTasks[i].isInIncompleteSection(today)
                        ? () => TaskSwipeFeedback.handleMoveToToday(
                              context,
                              taskProvider,
                              todayTasks[i],
                            )
                        : null,
                    onTap: () =>
                        TaskDetailSheet.show(context, todayTasks[i].id),
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStatBox extends StatelessWidget {
  const _MiniStatBox({
    required this.label,
    required this.count,
    required this.total,
  });

  final String label;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final ratio = total == 0 ? 0.0 : (count / total).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$count',
            style: textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 4,
              backgroundColor: colors.border.withValues(alpha: 0.5),
              valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _NextCountdownWidget extends StatelessWidget {
  const _NextCountdownWidget({
    required this.nextTask,
    required this.now,
    required this.onTap,
  });

  final TaskItem? nextTask;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;

    String headline = 'Clear';
    String caption = 'No pending deadlines';
    double outer = 0;
    double inner = 0;

    if (nextTask != null) {
      final dueAt = DateTime(
        nextTask!.dueDate.year,
        nextTask!.dueDate.month,
        nextTask!.dueDate.day,
        nextTask!.dueHour ?? 23,
        nextTask!.dueMinute ?? 59,
      );
      final diff = dueAt.difference(now);
      if (diff.isNegative) {
        headline = 'Overdue';
        outer = 1.0;
        inner = 0.85;
      } else if (diff.inHours < 24) {
        final h = diff.inHours;
        final m = diff.inMinutes.remainder(60);
        headline = '${h}h ${m}m';
        outer = (1 - (diff.inMinutes / (24 * 60))).clamp(0.15, 0.95);
        inner = 0.65;
      } else {
        headline = '${diff.inDays}d left';
        outer = (1 - (diff.inDays / 14)).clamp(0.2, 0.9);
        inner = 0.55;
      }
      caption = nextTask!.title;
    }

    return GlassContainer(
      borderRadius: AppRadius.lg,
      blur: 0,
      elevated: true,
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          Text(
            'Next Due',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.md),
          CircularProgressRing(
            progress: outer,
            secondaryProgress: inner,
            doubleArc: true,
            size: 108,
            strokeWidth: 7,
            centerChild: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  nextTask == null ? 'Status' : 'Due in',
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  headline,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _UpcomingTasksPreviewWidget extends StatelessWidget {
  const _UpcomingTasksPreviewWidget({
    required this.tasks,
    required this.scopeLabel,
    required this.onOpenTask,
    required this.onOpenCard,
  });

  final List<TaskItem> tasks;
  final String scopeLabel;
  final ValueChanged<String> onOpenTask;
  final VoidCallback onOpenCard;

  String _formatTrailingTime(TaskItem task, String scope) {
    if (task.formattedDueTime != null) return task.formattedDueTime!;
    if (scope == 'Soon' || scope == 'Pending') {
      return DateFormat('d MMM').format(task.dueDate);
    }
    return task.type.label;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final visibleCount = tasks.length > 3 ? 2 : tasks.length;
    final extraCount = tasks.length - visibleCount;

    return GlassContainer(
      borderRadius: AppRadius.lg,
      blur: 0,
      elevated: true,
      onTap: onOpenCard,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: SizedBox(
        height: 168,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Upcoming Tasks',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (scopeLabel.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      scopeLabel,
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (tasks.isEmpty) ...[
              const Spacer(),
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: colors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: colors.primary,
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'All clear today',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Paste any schedule in AI chat to generate tasks & reminders.',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall,
              ),
              const Spacer(),
            ] else ...[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    for (var i = 0; i < visibleCount; i++) ...[
                      if (i > 0) const SizedBox(height: 6),
                      _UpcomingShortRow(
                        title: tasks[i].title,
                        meta: _formatTrailingTime(tasks[i], scopeLabel),
                        onTap: () => onOpenTask(tasks[i].id),
                      ),
                    ],
                    if (extraCount > 0) ...[
                      const Spacer(),
                      Row(
                        children: [
                          Text(
                            '+ $extraCount more upcoming',
                            style: textTheme.labelSmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 14,
                            color: colors.primary,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UpcomingShortRow extends StatelessWidget {
  const _UpcomingShortRow({
    required this.title,
    required this.meta,
    required this.onTap,
  });

  final String title;
  final String meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: colors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(
                color: colors.textSecondary,
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
