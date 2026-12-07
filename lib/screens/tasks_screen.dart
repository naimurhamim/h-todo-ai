import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/task_item.dart';
import '../providers/task_provider.dart';
import '../services/ics_export_service.dart';
import '../theme/app_tokens.dart';
import '../widgets/focus_timer_sheet.dart';
import '../widgets/glass_surface.dart';
import '../widgets/task_card.dart';
import '../widgets/task_detail_sheet.dart';
import '../widgets/task_editor_sheet.dart';
import '../widgets/task_swipe_feedback.dart';
import '../widgets/trash_sheet.dart';

enum _PlanStatusTab { all, inbox, incomplete, completed }

enum _TaskSortMode { dueDate, priority, title, created }

enum _TasksMenuAction {
  sortDueDate,
  sortPriority,
  sortTitle,
  sortCreated,
  selectTasks,
  openTrash,
  exportIcs,
}

/// "Plan Your Day" screen matching the middle glassmorphism reference layout.
class TasksScreen extends StatefulWidget {
  const TasksScreen({
    super.key,
    required this.onGoToAiChat,
    required this.onGoToSettings,
  });

  final VoidCallback onGoToAiChat;
  final VoidCallback onGoToSettings;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  static const int _initialWeekPage = 5000;
  static const _uuid = Uuid();

  late DateTime _selectedDay;
  late DateTime _calendarMonth;
  late final DateTime _anchorSunday;
  late PageController _weekPageController;
  final ScrollController _timelineScrollCtrl = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _quickAddCtrl = TextEditingController();
  final GlobalKey _todayAnchorKey = GlobalKey();
  bool _timelineMode = false;
  bool _monthCalendarExpanded = false;
  bool _searchVisible = false;
  String _searchQuery = '';
  _PlanStatusTab _statusTab = _PlanStatusTab.all;
  _TaskSortMode _sortMode = _TaskSortMode.dueDate;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDay = DateTime(now.year, now.month, now.day);
    _calendarMonth = DateTime(now.year, now.month, 1);
    _anchorSunday = _sundayOf(_selectedDay);
    _weekPageController = PageController(initialPage: _initialWeekPage);
  }

  @override
  void dispose() {
    _weekPageController.dispose();
    _timelineScrollCtrl.dispose();
    _searchCtrl.dispose();
    _quickAddCtrl.dispose();
    super.dispose();
  }

  void _jumpToToday() {
    if (!_timelineScrollCtrl.hasClients) return;
    _timelineScrollCtrl.animateTo(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _resetTimelineOffsetNextFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _timelineScrollCtrl.hasClients) {
        _timelineScrollCtrl.jumpTo(0);
      }
    });
  }

  DateTime _normalize(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _sundayOf(DateTime anchor) {
    final normalized = _normalize(anchor);
    final startOffset = normalized.weekday % 7;
    return normalized.subtract(Duration(days: startOffset));
  }

  int _pageForDate(DateTime date) {
    final diffDays = _sundayOf(date).difference(_anchorSunday).inDays;
    return _initialWeekPage + (diffDays ~/ 7);
  }

  List<DateTime> _weekDaysForPage(int page) {
    final sunday = _anchorSunday.add(Duration(days: (page - _initialWeekPage) * 7));
    return List.generate(7, (i) => sunday.add(Duration(days: i)));
  }

  void _stepWeek(int deltaPages) {
    if (_weekPageController.hasClients) {
      if (deltaPages < 0) {
        _weekPageController.previousPage(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _weekPageController.nextPage(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      setState(() {
        _selectedDay = _selectedDay.add(Duration(days: deltaPages * 7));
        _calendarMonth = DateTime(_selectedDay.year, _selectedDay.month, 1);
      });
    }
  }

  void _stepMonth(int deltaMonths) {
    setState(() {
      _calendarMonth = DateTime(
        _calendarMonth.year,
        _calendarMonth.month + deltaMonths,
        1,
      );
    });
  }

  void _syncWeekControllerToDay(DateTime day) {
    final targetPage = _pageForDate(day);
    if (_weekPageController.hasClients) {
      _weekPageController.jumpToPage(targetPage);
    } else {
      _weekPageController.dispose();
      _weekPageController = PageController(initialPage: targetPage);
    }
  }

  int _compareTasks(TaskItem a, TaskItem b) {
    if (a.isPinned != b.isPinned) {
      return a.isPinned ? -1 : 1;
    }
    if (_statusTab != _PlanStatusTab.completed &&
        a.isCompleted != b.isCompleted) {
      return a.isCompleted ? 1 : -1;
    }
    switch (_sortMode) {
      case _TaskSortMode.dueDate:
        final d = a.dueDate.compareTo(b.dueDate);
        if (d != 0) return d;
        final h = (a.dueHour ?? 24).compareTo(b.dueHour ?? 24);
        if (h != 0) return h;
        final m = (a.dueMinute ?? 60).compareTo(b.dueMinute ?? 60);
        if (m != 0) return m;
        return a.priority.index.compareTo(b.priority.index);
      case _TaskSortMode.priority:
        final p = a.priority.index.compareTo(b.priority.index);
        if (p != 0) return p;
        return a.dueDate.compareTo(b.dueDate);
      case _TaskSortMode.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case _TaskSortMode.created:
        return b.createdAt.compareTo(a.createdAt);
    }
  }

  void _enterSelectionWith(String id) {
    setState(() {
      _selectionMode = true;
      _selectedIds
        ..clear()
        ..add(id);
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  Future<void> _submitQuickAdd(
    TaskProvider taskProvider,
    DateTime today,
  ) async {
    final title = _quickAddCtrl.text.trim();
    if (title.isEmpty) return;
    final inInbox = _statusTab == _PlanStatusTab.inbox;
    final id = _uuid.v4();
    final item = TaskItem(
      id: id,
      notificationBaseId: TaskItem.stableBaseIdFromUuid(id),
      title: title,
      dueDate: inInbox ? today : _selectedDay,
      hasDueDate: !inInbox,
      createdAt: DateTime.now(),
    );
    _quickAddCtrl.clear();
    await taskProvider.addTask(item);
  }

  Future<void> _handleBulkComplete(TaskProvider taskProvider) async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    final prev = await taskProvider.setTasksCompleted(ids, completed: true);
    if (!mounted) return;
    _exitSelectionMode();
    if (prev.isEmpty) return;
    TaskSwipeFeedback.showUndoPopup(
      context,
      icon: Icons.check_circle_outline_rounded,
      message: '${prev.length} task${prev.length == 1 ? '' : 's'} completed',
      onUndo: () => taskProvider.restoreTaskSnapshots(prev),
    );
  }

  Future<void> _handleBulkMoveDate(
    TaskProvider taskProvider,
    DateTime targetDate,
    String label,
  ) async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    final prev = await taskProvider.moveTasksToDate(ids, targetDate);
    if (!mounted) return;
    _exitSelectionMode();
    if (prev.isEmpty) return;
    TaskSwipeFeedback.showUndoPopup(
      context,
      icon: Icons.today_rounded,
      message: '${prev.length} task${prev.length == 1 ? '' : 's'} moved to $label',
      onUndo: () => taskProvider.restoreTaskSnapshots(prev),
    );
  }

  Future<void> _handleBulkDelete(TaskProvider taskProvider) async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;
    final removed = await taskProvider.deleteTasks(ids);
    if (!mounted) return;
    _exitSelectionMode();
    if (removed.isEmpty) return;
    TaskSwipeFeedback.showUndoPopup(
      context,
      icon: Icons.delete_outline_rounded,
      message:
          '${removed.length} task${removed.length == 1 ? '' : 's'} moved to Trash',
      onUndo: () => taskProvider.restoreDeletedTasks(removed),
    );
  }

  Future<void> _handleMenuAction(
    _TasksMenuAction action,
    TaskProvider taskProvider,
  ) async {
    switch (action) {
      case _TasksMenuAction.sortDueDate:
        setState(() => _sortMode = _TaskSortMode.dueDate);
      case _TasksMenuAction.sortPriority:
        setState(() => _sortMode = _TaskSortMode.priority);
      case _TasksMenuAction.sortTitle:
        setState(() => _sortMode = _TaskSortMode.title);
      case _TasksMenuAction.sortCreated:
        setState(() => _sortMode = _TaskSortMode.created);
      case _TasksMenuAction.selectTasks:
        setState(() {
          _selectionMode = true;
          _selectedIds.clear();
        });
      case _TasksMenuAction.openTrash:
        await TrashSheet.show(context);
      case _TasksMenuAction.exportIcs:
        try {
          final path = await IcsExportService.shareTasksAsIcs(
            taskProvider.tasks,
          );
          if (path == null && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('No dated tasks available to export'),
              ),
            );
          }
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Could not export .ics calendar')),
            );
          }
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final taskProvider = context.watch<TaskProvider>();
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= AppLayout.railBreakpoint;

    final now = DateTime.now();
    final today = _normalize(now);
    final tomorrow = today.add(const Duration(days: 1));
    final query = _searchQuery.trim().toLowerCase();
    final hasSearchQuery = query.isNotEmpty;

    bool matchesSearch(TaskItem t) {
      if (!hasSearchQuery) return true;
      return t.title.toLowerCase().contains(query) ||
          t.courseOrCategory.toLowerCase().contains(query) ||
          t.notes.toLowerCase().contains(query) ||
          t.subtasks.any((s) => s.title.toLowerCase().contains(query));
    }

    final inboxCount = taskProvider.inboxCount;
    final incompleteCount = taskProvider.incompleteCount(today);

    final statusFiltered = taskProvider.tasks.where((t) {
      final matchesTab = switch (_statusTab) {
        _PlanStatusTab.all => t.hasDueDate || hasSearchQuery,
        _PlanStatusTab.inbox => !t.hasDueDate && !t.isCompleted,
        _PlanStatusTab.incomplete => t.isInIncompleteSection(today),
        _PlanStatusTab.completed => t.isCompleted,
      };
      return matchesTab && matchesSearch(t);
    }).toList()
      ..sort(_compareTasks);

    final showFlatAccumulated = _statusTab == _PlanStatusTab.incomplete ||
        _statusTab == _PlanStatusTab.inbox ||
        hasSearchQuery;

    final selectedDayTasks = showFlatAccumulated
        ? statusFiltered
        : statusFiltered
            .where((t) => _normalize(t.dueDate) == _selectedDay)
            .toList();

    final visibleSelectionPool = (_timelineMode && !showFlatAccumulated)
        ? statusFiltered
        : selectedDayTasks;

    final groupedTimeline = <DateTime, List<TaskItem>>{};
    for (final t in statusFiltered) {
      if (!t.hasDueDate) continue;
      final key = _normalize(t.dueDate);
      groupedTimeline.putIfAbsent(key, () => []).add(t);
    }
    final timelineEntries = groupedTimeline.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    final pastRowsReversed = <_TimelineRow>[];
    final fromTodayRows = <_TimelineRow>[];
    if (_timelineMode && !showFlatAccumulated && timelineEntries.isNotEmpty) {
      final pastEntries =
          timelineEntries.where((e) => e.key.isBefore(today)).toList();
      final fromTodayEntries =
          timelineEntries.where((e) => !e.key.isBefore(today)).toList();

      // If every scheduled item is in the past, anchor the latest past date at 0.0
      // so All Scheduled never opens on an empty viewport.
      if (fromTodayEntries.isEmpty && pastEntries.isNotEmpty) {
        fromTodayEntries.add(pastEntries.removeLast());
      }

      final pastRowsChrono = <_TimelineRow>[];
      for (var i = 0; i < pastEntries.length; i++) {
        final entry = pastEntries[i];
        pastRowsChrono.add(_TimelineRow.header(entry.key, isFirst: i == 0));
        for (final t in entry.value) {
          pastRowsChrono.add(_TimelineRow.task(t));
        }
      }
      pastRowsReversed.addAll(pastRowsChrono.reversed);

      final showTodayGapAnchor = pastEntries.isNotEmpty &&
          fromTodayEntries.isNotEmpty &&
          fromTodayEntries.first.key.isAfter(today);
      if (showTodayGapAnchor) {
        fromTodayRows.add(_TimelineRow.emptyTodayAnchor(today));
      }
      for (var i = 0; i < fromTodayEntries.length; i++) {
        final entry = fromTodayEntries[i];
        fromTodayRows.add(
          _TimelineRow.header(
            entry.key,
            isFirst: i == 0 && !showTodayGapAnchor,
          ),
        );
        for (final t in entry.value) {
          fromTodayRows.add(_TimelineRow.task(t));
        }
      }
    }

    Widget buildHeaderControls({required bool pinned}) {
      final showQuickAdd = !_searchVisible &&
          !_selectionMode &&
          _statusTab != _PlanStatusTab.completed;

      return Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          pinned ? AppSpacing.sm : AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_selectionMode)
              GlassContainer(
                borderRadius: AppRadius.lg,
                blur: 0,
                elevated: true,
                borderColor: colors.primary.withValues(alpha: 0.4),
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        GlassCircleButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Exit selection',
                          size: 36,
                          onTap: _exitSelectionMode,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            '${_selectedIds.length} selected',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              final allVisibleIds = visibleSelectionPool
                                  .map((t) => t.id)
                                  .toSet();
                              if (_selectedIds.length == allVisibleIds.length &&
                                  allVisibleIds.isNotEmpty) {
                                _selectedIds.clear();
                              } else {
                                _selectedIds
                                  ..clear()
                                  ..addAll(allVisibleIds);
                              }
                            });
                          },
                          child: Text(
                            _selectedIds.length == visibleSelectionPool.length &&
                                    visibleSelectionPool.isNotEmpty
                                ? 'Clear All'
                                : 'Select All',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        GlassPillButton(
                          icon: Icons.check_circle_outline_rounded,
                          iconColor: colors.primary,
                          label: 'Done',
                          onTap: _selectedIds.isEmpty
                              ? () {}
                              : () => _handleBulkComplete(taskProvider),
                        ),
                        GlassPillButton(
                          icon: Icons.today_rounded,
                          label: 'Today',
                          onTap: _selectedIds.isEmpty
                              ? () {}
                              : () => _handleBulkMoveDate(
                                    taskProvider,
                                    today,
                                    'Today',
                                  ),
                        ),
                        GlassPillButton(
                          icon: Icons.event_rounded,
                          label: 'Tomorrow',
                          onTap: _selectedIds.isEmpty
                              ? () {}
                              : () => _handleBulkMoveDate(
                                    taskProvider,
                                    tomorrow,
                                    'Tomorrow',
                                  ),
                        ),
                        GlassPillButton(
                          icon: Icons.delete_outline_rounded,
                          iconColor: colors.danger,
                          label: 'Delete',
                          onTap: _selectedIds.isEmpty
                              ? () {}
                              : () => _handleBulkDelete(taskProvider),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Plan Your Day',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  GlassCircleButton(
                    icon: _searchVisible
                        ? Icons.close_rounded
                        : Icons.search_rounded,
                    tooltip: _searchVisible ? 'Close search' : 'Search tasks',
                    size: 38,
                    onTap: () {
                      setState(() {
                        if (_searchVisible) {
                          _searchVisible = false;
                          _searchCtrl.clear();
                          _searchQuery = '';
                        } else {
                          _searchVisible = true;
                        }
                      });
                    },
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  GlassContainer(
                    borderRadius: AppRadius.pill,
                    blur: 0,
                    elevated: true,
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: PopupMenuButton<_TasksMenuAction>(
                        tooltip: 'Sort & more',
                        icon: Icon(
                          Icons.tune_rounded,
                          size: 19,
                          color: _sortMode != _TaskSortMode.dueDate
                              ? colors.primary
                              : colors.textPrimary,
                        ),
                        padding: EdgeInsets.zero,
                      onSelected: (act) =>
                          _handleMenuAction(act, taskProvider),
                      itemBuilder: (context) => [
                        CheckedPopupMenuItem(
                          value: _TasksMenuAction.sortDueDate,
                          checked: _sortMode == _TaskSortMode.dueDate,
                          child: const Text('Sort: Due Date'),
                        ),
                        CheckedPopupMenuItem(
                          value: _TasksMenuAction.sortPriority,
                          checked: _sortMode == _TaskSortMode.priority,
                          child: const Text('Sort: Priority'),
                        ),
                        CheckedPopupMenuItem(
                          value: _TasksMenuAction.sortTitle,
                          checked: _sortMode == _TaskSortMode.title,
                          child: const Text('Sort: Title A-Z'),
                        ),
                        CheckedPopupMenuItem(
                          value: _TasksMenuAction.sortCreated,
                          checked: _sortMode == _TaskSortMode.created,
                          child: const Text('Sort: Recently Added'),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: _TasksMenuAction.selectTasks,
                          child: Text('Select Tasks'),
                        ),
                        PopupMenuItem(
                          value: _TasksMenuAction.openTrash,
                          child: Text(
                            taskProvider.trashCount > 0
                                ? 'Recently Deleted (${taskProvider.trashCount})'
                                : 'Recently Deleted',
                          ),
                        ),
                          const PopupMenuItem(
                            value: _TasksMenuAction.exportIcs,
                            child: Text('Export Schedule (.ics)'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  GlassContainer(
                    borderRadius: AppRadius.pill,
                    blur: 0,
                    elevated: true,
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ViewToggleIcon(
                          icon: Icons.calendar_today_outlined,
                          tooltip: 'Week Grid View',
                          selected: !_timelineMode,
                          onTap: () {
                            if (!_timelineMode) return;
                            final targetPage = _pageForDate(_selectedDay);
                            _weekPageController.dispose();
                            _weekPageController = PageController(
                              initialPage: targetPage,
                            );
                            setState(() => _timelineMode = false);
                          },
                        ),
                        _ViewToggleIcon(
                          icon: Icons.view_agenda_outlined,
                          tooltip: 'Full Timeline View',
                          selected: _timelineMode,
                          onTap: () {
                            if (_timelineMode) return;
                            setState(() => _timelineMode = true);
                            _resetTimelineOffsetNextFrame();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            if (_searchVisible) ...[
              const SizedBox(height: AppSpacing.sm),
              GlassContainer(
                borderRadius: AppRadius.md,
                blur: 0,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (value) => setState(() => _searchQuery = value),
                  decoration: InputDecoration(
                    hintText: 'Search tasks, courses, notes...',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 32),
                    suffixIcon: hasSearchQuery
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            GlassContainer(
              borderRadius: AppRadius.pill,
              blur: 0,
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  Expanded(
                    child: _SegmentItem(
                      label: 'All',
                      selected: _statusTab == _PlanStatusTab.all,
                      onTap: () {
                        setState(() => _statusTab = _PlanStatusTab.all);
                        if (_timelineMode) _resetTimelineOffsetNextFrame();
                      },
                    ),
                  ),
                  Expanded(
                    child: _SegmentItem(
                      label: inboxCount > 0 ? 'Inbox ($inboxCount)' : 'Inbox',
                      selected: _statusTab == _PlanStatusTab.inbox,
                      onTap: () {
                        setState(() => _statusTab = _PlanStatusTab.inbox);
                      },
                    ),
                  ),
                  Expanded(
                    child: _SegmentItem(
                      label: incompleteCount > 0
                          ? 'Incomplete ($incompleteCount)'
                          : 'Incomplete',
                      selected: _statusTab == _PlanStatusTab.incomplete,
                      onTap: () {
                        setState(() => _statusTab = _PlanStatusTab.incomplete);
                      },
                    ),
                  ),
                  Expanded(
                    child: _SegmentItem(
                      label: 'Completed',
                      selected: _statusTab == _PlanStatusTab.completed,
                      onTap: () {
                        setState(() => _statusTab = _PlanStatusTab.completed);
                        if (_timelineMode) _resetTimelineOffsetNextFrame();
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (!_timelineMode && !showFlatAccumulated) ...[
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _monthCalendarExpanded
                          ? DateFormat('MMMM yyyy').format(_calendarMonth)
                          : DateFormat('d MMMM, yyyy').format(_selectedDay),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  GlassCircleButton(
                    icon: _monthCalendarExpanded
                        ? Icons.view_week_outlined
                        : Icons.calendar_month_outlined,
                    tooltip: _monthCalendarExpanded
                        ? 'Week view'
                        : 'Expand month calendar',
                    iconColor: _monthCalendarExpanded ? colors.primary : null,
                    size: 36,
                    onTap: () {
                      setState(() {
                        _monthCalendarExpanded = !_monthCalendarExpanded;
                        if (_monthCalendarExpanded) {
                          _calendarMonth = DateTime(
                            _selectedDay.year,
                            _selectedDay.month,
                            1,
                          );
                        } else {
                          _syncWeekControllerToDay(_selectedDay);
                        }
                      });
                    },
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  GlassCircleButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: _monthCalendarExpanded
                        ? 'Previous month'
                        : 'Previous week',
                    size: 36,
                    onTap: () => _monthCalendarExpanded
                        ? _stepMonth(-1)
                        : _stepWeek(-1),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  GlassCircleButton(
                    icon: Icons.chevron_right_rounded,
                    tooltip:
                        _monthCalendarExpanded ? 'Next month' : 'Next week',
                    size: 36,
                    onTap: () => _monthCalendarExpanded
                        ? _stepMonth(1)
                        : _stepWeek(1),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (_monthCalendarExpanded)
                _MonthCalendarGrid(
                  month: _calendarMonth,
                  selectedDay: _selectedDay,
                  today: today,
                  tasks: statusFiltered,
                  onSelectDay: (day) {
                    setState(() {
                      _selectedDay = day;
                      _calendarMonth = DateTime(day.year, day.month, 1);
                    });
                    _syncWeekControllerToDay(day);
                  },
                  onJumpToday: () {
                    setState(() {
                      _selectedDay = today;
                      _calendarMonth = DateTime(today.year, today.month, 1);
                    });
                    _syncWeekControllerToDay(today);
                  },
                )
              else
                SizedBox(
                  height: 142,
                  child: PageView.builder(
                    controller: _weekPageController,
                    onPageChanged: (page) {
                      final days = _weekDaysForPage(page);
                      final slot = _selectedDay.weekday % 7;
                      final nextSelected = days[slot];
                      if (nextSelected != _selectedDay) {
                        setState(() {
                          _selectedDay = nextSelected;
                          _calendarMonth = DateTime(
                            nextSelected.year,
                            nextSelected.month,
                            1,
                          );
                        });
                      }
                    },
                    itemBuilder: (context, page) {
                      final pageWeekDays = _weekDaysForPage(page);
                      return Row(
                        children: pageWeekDays.map((day) {
                          final selected = day == _selectedDay;
                          final isToday = day == today;
                          final dayItems = statusFiltered
                              .where((t) => _normalize(t.dueDate) == day)
                              .toList();

                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: GlassContainer(
                                borderRadius: AppRadius.md,
                                blur: 0,
                                elevated: selected,
                                borderColor: selected
                                    ? colors.primary
                                    : (isToday
                                        ? colors.textSecondary
                                        : colors.glassBorder),
                                onTap: () => setState(() => _selectedDay = day),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 4,
                                ),
                                child: SizedBox(
                                  height: 118,
                                  child: Column(
                                    children: [
                                      Text(
                                        '${day.day}',
                                        style: textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        DateFormat('E')
                                            .format(day)
                                            .substring(0, 2),
                                        style: textTheme.labelSmall,
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(
                                        child: dayItems.isEmpty
                                            ? const SizedBox.shrink()
                                            : Wrap(
                                                alignment: WrapAlignment.center,
                                                spacing: 2,
                                                runSpacing: 4,
                                                children: dayItems
                                                    .take(4)
                                                    .map(
                                                      (item) => Icon(
                                                        taskIconForItem(
                                                          item,
                                                          taskProvider
                                                              .customTaskTypes,
                                                        ),
                                                        size: 13,
                                                        color: item.isCompleted
                                                            ? colors
                                                                .textSecondary
                                                            : colors
                                                                .textPrimary,
                                                      ),
                                                    )
                                                    .toList(),
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
            ],
            if (showQuickAdd) ...[
              const SizedBox(height: AppSpacing.md),
              GlassContainer(
                borderRadius: AppRadius.md,
                blur: 0,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  4,
                  6,
                  4,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.flash_on_rounded,
                      size: 17,
                      color: colors.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: TextField(
                        controller: _quickAddCtrl,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) =>
                            _submitQuickAdd(taskProvider, today),
                        decoration: InputDecoration(
                          hintText: _statusTab == _PlanStatusTab.inbox
                              ? 'Quick add to Inbox...'
                              : 'Quick add for ${DateFormat('d MMM').format(_selectedDay)}...',
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Quick add task',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _submitQuickAdd(taskProvider, today),
                      icon: Icon(
                        Icons.add_circle_rounded,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(
              height: (_timelineMode || showFlatAccumulated)
                  ? AppSpacing.md
                  : AppSpacing.lg,
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                Text(
                  hasSearchQuery
                      ? 'Search Results (${statusFiltered.length})'
                      : (_statusTab == _PlanStatusTab.inbox
                          ? 'Inbox ($inboxCount)'
                          : (_statusTab == _PlanStatusTab.incomplete
                              ? 'Incomplete Tasks ($incompleteCount)'
                              : (_timelineMode ? 'All Scheduled' : 'Agenda'))),
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (_timelineMode &&
                        !showFlatAccumulated &&
                        timelineEntries.isNotEmpty)
                      GlassPillButton(
                        icon: Icons.today_rounded,
                        iconColor: colors.primary,
                        label: 'Today',
                        onTap: _jumpToToday,
                      ),
                    GlassPillButton(
                      icon: Icons.auto_awesome_rounded,
                      iconColor: colors.primary,
                      label: 'Auto-Plan',
                      selected: true,
                      onTap: widget.onGoToAiChat,
                    ),
                    GlassPillButton(
                      icon: Icons.add_rounded,
                      label: 'Add',
                      onTap: () => TaskEditorSheet.show(
                        context,
                        initialDate: _selectedDay,
                        initialInbox: _statusTab == _PlanStatusTab.inbox,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
    }

    Widget buildTaskCardWidget(TaskItem item) {
      final canMoveToToday =
          item.isInIncompleteSection(today) || !item.hasDueDate;
      return TaskCard(
        task: item,
        selectionMode: _selectionMode,
        isSelected: _selectedIds.contains(item.id),
        onLongPress:
            _selectionMode ? null : () => _enterSelectionWith(item.id),
        onToggleComplete: () => taskProvider.toggleTaskComplete(item.id),
        onToggleSubtask: (subId) =>
            taskProvider.toggleSubtaskComplete(item.id, subId),
        onTogglePin: () => taskProvider.toggleTaskPin(item.id),
        onStartFocus: () => FocusTimerSheet.show(context, task: item),
        onDelete: () => taskProvider.deleteTask(item.id),
        onSwipeComplete: () =>
            TaskSwipeFeedback.handleSwipeComplete(context, taskProvider, item),
        onSwipeIncomplete: () => TaskSwipeFeedback.handleSwipeIncomplete(
          context,
          taskProvider,
          item,
        ),
        onMoveToToday: canMoveToToday
            ? () => TaskSwipeFeedback.handleMoveToToday(
                  context,
                  taskProvider,
                  item,
                )
            : null,
        onTap: () {
          if (_selectionMode) {
            _toggleSelection(item.id);
          } else {
            TaskDetailSheet.show(context, item.id);
          }
        },
      );
    }

    Widget buildTimelineRow(_TimelineRow row) {
      if (row.headerDate != null) {
        final d = row.headerDate!;
        final label = row.isEmptyAnchor
            ? 'Today • ${DateFormat('d MMM yyyy').format(d)} • Nothing scheduled'
            : (d == today
                ? 'Today • ${DateFormat('d MMM yyyy').format(d)}'
                : DateFormat('EEE, d MMM yyyy').format(d));
        return Padding(
          padding: EdgeInsets.only(
            top: row.isFirst ? AppSpacing.xs : AppSpacing.lg,
            bottom: AppSpacing.sm,
          ),
          child: Text(
            label,
            style: textTheme.labelLarge?.copyWith(
              color: (d == today && !row.isEmptyAnchor)
                  ? colors.primary
                  : colors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: buildTaskCardWidget(row.task!),
      );
    }

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppLayout.maxContentWidth),
          child: (_timelineMode && !showFlatAccumulated)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    buildHeaderControls(pinned: true),
                    Expanded(
                      child: timelineEntries.isEmpty
                          ? SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(
                                AppSpacing.lg,
                                0,
                                AppSpacing.lg,
                                wide ? AppSpacing.xl : AppLayout.navClearance,
                              ),
                              child: _EmptyAgendaCard(
                                onGoToAiChat: widget.onGoToAiChat,
                                onAddManual: () =>
                                    TaskEditorSheet.show(context),
                              ),
                            )
                          : CustomScrollView(
                              controller: _timelineScrollCtrl,
                              center: _todayAnchorKey,
                              cacheExtent: 500,
                              slivers: [
                                if (pastRowsReversed.isNotEmpty)
                                  SliverPadding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.lg,
                                    ),
                                    sliver: SliverList.builder(
                                      itemCount: pastRowsReversed.length,
                                      itemBuilder: (context, index) =>
                                          buildTimelineRow(
                                        pastRowsReversed[index],
                                      ),
                                    ),
                                  ),
                                SliverPadding(
                                  key: _todayAnchorKey,
                                  padding: EdgeInsets.fromLTRB(
                                    AppSpacing.lg,
                                    0,
                                    AppSpacing.lg,
                                    wide
                                        ? AppSpacing.xl
                                        : AppLayout.navClearance,
                                  ),
                                  sliver: SliverList.builder(
                                    itemCount: fromTodayRows.length,
                                    itemBuilder: (context, index) =>
                                        buildTimelineRow(fromTodayRows[index]),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                )
              : CustomScrollView(
                  cacheExtent: 500,
                  slivers: [
                    SliverToBoxAdapter(
                      child: buildHeaderControls(pinned: false),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        wide ? AppSpacing.xl : AppLayout.navClearance,
                      ),
                      sliver: selectedDayTasks.isEmpty
                          ? SliverToBoxAdapter(
                              child: _EmptyAgendaCard(
                                title: hasSearchQuery
                                    ? 'No matching tasks'
                                    : (_statusTab == _PlanStatusTab.inbox
                                        ? 'Inbox is empty'
                                        : (_statusTab == _PlanStatusTab.incomplete
                                            ? 'All caught up!'
                                            : 'Nothing planned for this day')),
                                subtitle: hasSearchQuery
                                    ? 'Try a different keyword or clear the search filter.'
                                    : (_statusTab == _PlanStatusTab.inbox
                                        ? 'Use Quick Add above or toggle "No due date (Inbox)" in Add to capture tasks without a deadline.'
                                        : (_statusTab == _PlanStatusTab.incomplete
                                            ? 'Left-swiped tasks and missed items from previous days will gather here.'
                                            : 'Switch days above, paste a schedule in Auto-Plan, or tap Add.')),
                                onGoToAiChat: widget.onGoToAiChat,
                                onAddManual: () => TaskEditorSheet.show(
                                  context,
                                  initialDate: _selectedDay,
                                  initialInbox:
                                      _statusTab == _PlanStatusTab.inbox,
                                ),
                              ),
                            )
                          : SliverList.separated(
                              itemCount: selectedDayTasks.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: AppSpacing.sm),
                              itemBuilder: (context, index) =>
                                  buildTaskCardWidget(selectedDayTasks[index]),
                            ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MonthCalendarGrid extends StatelessWidget {
  const _MonthCalendarGrid({
    required this.month,
    required this.selectedDay,
    required this.today,
    required this.tasks,
    required this.onSelectDay,
    required this.onJumpToday,
  });

  final DateTime month;
  final DateTime selectedDay;
  final DateTime today;
  final List<TaskItem> tasks;
  final ValueChanged<DateTime> onSelectDay;
  final VoidCallback onJumpToday;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    const weekdayLabels = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    final firstDay = DateTime(month.year, month.month, 1);
    final leadingBlanks = firstDay.weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final totalCells = ((leadingBlanks + daysInMonth + 6) ~/ 7) * 7;

    final pendingDays = <int>{};
    final doneDays = <int>{};
    for (final t in tasks) {
      if (!t.hasDueDate) continue;
      if (t.dueDate.year == month.year && t.dueDate.month == month.month) {
        if (t.isCompleted) {
          doneDays.add(t.dueDate.day);
        } else {
          pendingDays.add(t.dueDate.day);
        }
      }
    }

    return GlassContainer(
      borderRadius: AppRadius.lg,
      blur: 0,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          Row(
            children: [
              for (final w in weekdayLabels)
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: totalCells,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              childAspectRatio: 1.08,
            ),
            itemBuilder: (context, index) {
              final dayNum = index - leadingBlanks + 1;
              if (dayNum < 1 || dayNum > daysInMonth) {
                return const SizedBox.shrink();
              }
              final cellDate = DateTime(month.year, month.month, dayNum);
              final isSelected = cellDate == selectedDay;
              final isToday = cellDate == today;
              final hasPending = pendingDays.contains(dayNum);
              final hasDoneOnly = !hasPending && doneDays.contains(dayNum);

              return InkWell(
                onTap: () => onSelectDay(cellDate),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? colors.primary
                        : (isToday
                            ? colors.primarySoft
                            : Colors.transparent),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: isToday && !isSelected
                        ? Border.all(
                            color: colors.primary.withValues(alpha: 0.55),
                          )
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$dayNum',
                        style: textTheme.labelMedium?.copyWith(
                          fontWeight: (isSelected || isToday)
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected
                              ? colors.onPrimary
                              : colors.textPrimary,
                        ),
                      ),
                      if (hasPending || hasDoneOnly) ...[
                        const SizedBox(height: 2),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isSelected
                                ? colors.onPrimary
                                : (hasPending
                                    ? colors.primary
                                    : colors.textSecondary),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onJumpToday,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.today_rounded, size: 15),
              label: const Text('Today'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineRow {
  const _TimelineRow.header(this.headerDate, {this.isFirst = false})
      : task = null,
        isEmptyAnchor = false;

  const _TimelineRow.emptyTodayAnchor(this.headerDate)
      : task = null,
        isFirst = true,
        isEmptyAnchor = true;

  const _TimelineRow.task(this.task)
      : headerDate = null,
        isFirst = false,
        isEmptyAnchor = false;

  final DateTime? headerDate;
  final TaskItem? task;
  final bool isFirst;
  final bool isEmptyAnchor;
}

class _ViewToggleIcon extends StatelessWidget {
  const _ViewToggleIcon({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 40,
          height: 36,
          decoration: BoxDecoration(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Icon(
            icon,
            size: 18,
            color: selected ? colors.textPrimary : colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _SegmentItem extends StatelessWidget {
  const _SegmentItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? colors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: selected ? colors.textPrimary : colors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
        ),
      ),
    );
  }
}

class _EmptyAgendaCard extends StatelessWidget {
  const _EmptyAgendaCard({
    this.title = 'Nothing planned for this day',
    this.subtitle =
        'Switch days above, paste a schedule in Auto-Plan, or tap Add.',
    required this.onGoToAiChat,
    required this.onAddManual,
  });

  final String title;
  final String subtitle;
  final VoidCallback onGoToAiChat;
  final VoidCallback onAddManual;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    return GlassContainer(
      borderRadius: AppRadius.lg,
      blur: 0,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          Icon(
            Icons.event_note_rounded,
            size: 28,
            color: colors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.center,
            children: [
              GlassPillButton(
                icon: Icons.auto_awesome_rounded,
                iconColor: colors.primary,
                label: 'AI Auto-Plan',
                selected: true,
                onTap: onGoToAiChat,
              ),
              GlassPillButton(
                icon: Icons.add_rounded,
                label: 'Add Manually',
                onTap: onAddManual,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
