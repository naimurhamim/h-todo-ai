import 'dart:async';

import 'package:flutter/material.dart';

import '../models/task_item.dart';
import '../providers/task_provider.dart';
import '../theme/app_tokens.dart';
import 'glass_surface.dart';

/// Shared swipe and Move-to-Today feedback handlers with a top floating glass Undo/OK bar.
abstract final class TaskSwipeFeedback {
  static OverlayEntry? _activeEntry;

  static Future<void> handleSwipeComplete(
    BuildContext context,
    TaskProvider provider,
    TaskItem task,
  ) async {
    final prev = await provider.markTaskComplete(task.id);
    if (prev == null || !context.mounted) return;
    _showTopUndoPopup(
      context,
      icon: Icons.check_circle_outline_rounded,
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
    _showTopUndoPopup(
      context,
      icon: Icons.history_toggle_off_rounded,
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
    showUndoPopup(
      context,
      icon: Icons.today_rounded,
      message: '"${task.title}" moved to Today',
      onUndo: () => provider.restoreTaskSnapshot(prev),
    );
  }

  static void showUndoPopup(
    BuildContext context, {
    required IconData icon,
    required String message,
    required Future<void> Function() onUndo,
    Duration duration = const Duration(seconds: 5),
  }) {
    _showTopUndoPopup(
      context,
      icon: icon,
      message: message,
      onUndo: onUndo,
      duration: duration,
    );
  }

  static void dismissActive() {
    final entry = _activeEntry;
    _activeEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  static void _showTopUndoPopup(
    BuildContext context, {
    required IconData icon,
    required String message,
    required Future<void> Function() onUndo,
    Duration duration = const Duration(seconds: 5),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismissActive();

    late final OverlayEntry entry;
    void removeEntry() {
      if (identical(_activeEntry, entry)) {
        _activeEntry = null;
      }
      if (entry.mounted) {
        entry.remove();
      }
    }

    entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              0,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Material(
                  type: MaterialType.transparency,
                  child: _TopSwipeUndoToast(
                    icon: icon,
                    message: message,
                    duration: duration,
                    onUndo: () {
                      removeEntry();
                      onUndo();
                    },
                    onOk: removeEntry,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
  }
}

class _TopSwipeUndoToast extends StatefulWidget {
  const _TopSwipeUndoToast({
    required this.icon,
    required this.message,
    required this.duration,
    required this.onUndo,
    required this.onOk,
  });

  final IconData icon;
  final String message;
  final Duration duration;
  final VoidCallback onUndo;
  final VoidCallback onOk;

  @override
  State<_TopSwipeUndoToast> createState() => _TopSwipeUndoToastState();
}

class _TopSwipeUndoToastState extends State<_TopSwipeUndoToast> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, () {
      if (mounted) {
        widget.onOk();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;

    return GlassContainer(
      borderRadius: AppRadius.lg,
      blur: 10,
      elevated: true,
      borderColor: colors.glassBorder,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(
            widget.icon,
            size: 18,
            color: colors.primary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              widget.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          TextButton(
            onPressed: widget.onUndo,
            style: TextButton.styleFrom(
              foregroundColor: colors.primary,
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(48, 32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Undo'),
          ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: widget.onOk,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(44, 32),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
