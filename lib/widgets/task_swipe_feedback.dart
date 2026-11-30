import 'package:flutter/material.dart';

import '../models/task_item.dart';
import '../providers/task_provider.dart';

/// Shared swipe and Move-to-Today feedback handlers with one-tap Undo SnackBars.
abstract final class TaskSwipeFeedback {
  static Future<void> handleSwipeComplete(
    BuildContext context,
    TaskProvider provider,
    TaskItem task,
  ) async {
    final prev = await provider.markTaskComplete(task.id);
    if (prev == null || !context.mounted) return;
    _showUndoSnackBar(
      context,
      message: '"${task.title}" marked complete',
      onUndo: () => provider.restoreTaskSnapshot(prev),
    );
  }

  static Future<void> handleSwipeIncomplete(
    BuildContext context,
    TaskProvider provider,
    TaskItem task,
  ) async {
    final prev = await provider.markTaskIncomplete(task.id);
    if (prev == null || !context.mounted) return;
    _showUndoSnackBar(
      context,
      message: '"${task.title}" kept in Incomplete',
      onUndo: () => provider.restoreTaskSnapshot(prev),
    );
  }

  static Future<void> handleMoveToToday(
    BuildContext context,
    TaskProvider provider,
    TaskItem task,
  ) async {
    final prev = await provider.moveTaskToToday(task.id);
    if (prev == null || !context.mounted) return;
    _showUndoSnackBar(
      context,
      message: '"${task.title}" moved to Today',
      onUndo: () => provider.restoreTaskSnapshot(prev),
    );
  }

  static void _showUndoSnackBar(
    BuildContext context, {
    required String message,
    required Future<void> Function() onUndo,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            onUndo();
          },
        ),
      ),
    );
  }
}
