import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/task_provider.dart';
import '../theme/app_tokens.dart';
import 'glass_surface.dart';
import 'task_type_icons.dart';

/// Frosted modal showing soft-deleted tasks with 30-day recovery & purge actions.
class TrashSheet extends StatelessWidget {
  const TrashSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const TrashSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final taskProvider = context.watch<TaskProvider>();
    final trashed = taskProvider.trashedTasks;
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: GlassContainer(
        borderRadius: AppRadius.xl,
        blur: 10,
        elevated: true,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recently Deleted',
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        trashed.isEmpty
                            ? '30-day recovery bin'
                            : '${trashed.length} item${trashed.length == 1 ? '' : 's'} • Auto-purged after 30 days',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trashed.isNotEmpty) ...[
                  TextButton(
                    onPressed: () => taskProvider.restoreAllFromTrash(),
                    child: const Text('Restore All'),
                  ),
                  TextButton(
                    onPressed: () => _confirmEmpty(context, taskProvider),
                    child: Text(
                      'Empty',
                      style: TextStyle(color: colors.danger),
                    ),
                  ),
                ],
                GlassCircleButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (trashed.isEmpty)
              GlassContainer(
                borderRadius: AppRadius.md,
                blur: 0,
                fillColor: colors.surfaceSubtle,
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 32,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Trash is empty',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Deleted tasks stay here for 30 days so you can restore anything anytime.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: trashed.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final entry = trashed[index];
                    final task = entry.task;
                    final daysLeft = entry.daysRemaining(now);
                    return GlassContainer(
                      borderRadius: AppRadius.md,
                      blur: 0,
                      fillColor: colors.surfaceSubtle,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            taskIconForItem(task, taskProvider.customTaskTypes),
                            size: 20,
                            color: colors.textSecondary,
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$daysLeft day${daysLeft == 1 ? '' : 's'} left',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                taskProvider.restoreFromTrash(task.id),
                            child: const Text('Restore'),
                          ),
                          IconButton(
                            tooltip: 'Delete forever',
                            onPressed: () =>
                                taskProvider.permanentlyDeleteFromTrash(
                              task.id,
                            ),
                            icon: Icon(
                              Icons.delete_forever_outlined,
                              size: 20,
                              color: colors.danger,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmEmpty(
    BuildContext context,
    TaskProvider taskProvider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Empty Trash?'),
        content: const Text(
          'Permanently delete all items in Recently Deleted? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Empty Trash'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await taskProvider.emptyTrash();
    }
  }
}
