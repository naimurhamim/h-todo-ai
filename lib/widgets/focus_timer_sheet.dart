import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/task_item.dart';
import '../providers/task_provider.dart';
import '../services/notification_service.dart';
import '../theme/app_tokens.dart';
import 'circular_progress_ring.dart';
import 'glass_surface.dart';

/// Frosted modal Pomodoro Focus & Break timer bound cleanly to one task.
class FocusTimerSheet extends StatefulWidget {
  const FocusTimerSheet({
    super.key,
    required this.task,
    this.notifications,
  });

  final TaskItem task;
  final NotificationService? notifications;

  static Future<void> show(
    BuildContext context, {
    required TaskItem task,
    NotificationService? notifications,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FocusTimerSheet(
        task: task,
        notifications: notifications,
      ),
    );
  }

  @override
  State<FocusTimerSheet> createState() => _FocusTimerSheetState();
}

class _FocusTimerSheetState extends State<FocusTimerSheet> {
  static const List<({String label, int minutes})> _presets = [
    (label: '25m Focus', minutes: 25),
    (label: '50m Deep', minutes: 50),
    (label: '5m Break', minutes: 5),
    (label: '15m Break', minutes: 15),
  ];

  int _selectedMinutes = 25;
  late Duration _totalDuration = const Duration(minutes: 25);
  late Duration _remaining = const Duration(minutes: 25);
  DateTime? _endsAt;
  Timer? _ticker;
  bool _running = false;
  bool _completed = false;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _selectPreset(int minutes) {
    _ticker?.cancel();
    setState(() {
      _selectedMinutes = minutes;
      _totalDuration = Duration(minutes: minutes);
      _remaining = _totalDuration;
      _endsAt = null;
      _running = false;
      _completed = false;
    });
  }

  void _startOrPause() {
    if (_running) {
      _ticker?.cancel();
      if (_endsAt != null) {
        final left = _endsAt!.difference(DateTime.now());
        _remaining = left.isNegative ? Duration.zero : left;
      }
      setState(() {
        _running = false;
        _endsAt = null;
      });
      return;
    }

    if (_remaining <= Duration.zero) {
      _remaining = _totalDuration;
    }

    _endsAt = DateTime.now().add(_remaining);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    setState(() {
      _running = true;
      _completed = false;
    });
  }

  void _onTick() {
    if (!mounted || !_running || _endsAt == null) return;
    final left = _endsAt!.difference(DateTime.now());
    if (left <= Duration.zero) {
      _ticker?.cancel();
      HapticFeedback.mediumImpact();
      setState(() {
        _remaining = Duration.zero;
        _running = false;
        _endsAt = null;
        _completed = true;
      });
      unawaited(
        (widget.notifications ?? NotificationService())
            .showFocusCompleteNotification(
          title: 'Focus Session Complete',
          body: 'Finished $_selectedMinutes min session for "${widget.task.title}".',
        ),
      );
      return;
    }
    setState(() => _remaining = left);
  }

  void _reset() {
    _ticker?.cancel();
    setState(() {
      _remaining = _totalDuration;
      _endsAt = null;
      _running = false;
      _completed = false;
    });
  }

  void _addFiveMinutes() {
    const extra = Duration(minutes: 5);
    setState(() {
      _totalDuration += extra;
      _remaining += extra;
      _completed = false;
      if (_running && _endsAt != null) {
        _endsAt = _endsAt!.add(extra);
      }
    });
  }

  String _formatClock(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 999 * 60);
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final taskProvider = context.watch<TaskProvider>();
    final liveTask = taskProvider.findById(widget.task.id) ?? widget.task;
    final isDone = liveTask.isCompleted;

    final progress = _totalDuration.inSeconds > 0
        ? (1.0 - (_remaining.inSeconds / _totalDuration.inSeconds)).clamp(0.0, 1.0)
        : 0.0;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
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
        child: SingleChildScrollView(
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
                          'Focus Timer',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          liveTask.title,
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
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                alignment: WrapAlignment.center,
                children: _presets.map((preset) {
                  return ChoiceChip(
                    label: Text(preset.label),
                    selected: _selectedMinutes == preset.minutes,
                    onSelected: (_) => _selectPreset(preset.minutes),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.xl),
              Center(
                child: CircularProgressRing(
                  progress: _completed ? 1.0 : progress,
                  size: 196,
                  strokeWidth: 10,
                  centerChild: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _formatClock(_remaining),
                        style: textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _completed
                            ? 'Session complete!'
                            : (_running ? 'Focusing...' : 'Ready'),
                        style: textTheme.labelMedium?.copyWith(
                          color: _completed ? colors.primary : colors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  FilledButton.icon(
                    onPressed: _startOrPause,
                    icon: Icon(
                      _running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                    label: Text(_running ? 'Pause' : 'Start'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _reset,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Reset'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _addFiveMinutes,
                    icon: const Icon(Icons.more_time_rounded, size: 18),
                    label: const Text('+5m'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              GlassPillButton(
                icon: isDone
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                iconColor: isDone ? colors.primary : colors.textPrimary,
                label: isDone ? 'Task Completed' : 'Mark Task Done',
                selected: isDone,
                onTap: () => taskProvider.toggleTaskComplete(liveTask.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
