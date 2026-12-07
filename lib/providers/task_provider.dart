import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_chat_action.dart';
import '../models/custom_task_type.dart';
import '../models/reminder_settings.dart';
import '../models/task_item.dart';
import '../services/home_widget_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';

/// Rolling 7-day completion and streak metrics displayed in Overview.
@immutable
class TaskFocusStats {
  const TaskFocusStats({
    required this.completedLast7Days,
    required this.streakDays,
  });

  final int completedLast7Days;
  final int streakDays;
}

/// Result of reconciling newly parsed tasks against already saved tasks.
class TaskUpsertResult {
  const TaskUpsertResult({
    required this.added,
    required this.updated,
    required this.skipped,
    required this.affectedTaskIds,
  });

  final int added;
  final int updated;
  final int skipped;
  final List<String> affectedTaskIds;
}

/// Summary of executing batch To-Do actions parsed from AI chat.
class TaskActionExecutionResult {
  const TaskActionExecutionResult({
    this.added = 0,
    this.updated = 0,
    this.skipped = 0,
    this.completed = 0,
    this.uncompleted = 0,
    this.rescheduled = 0,
    this.deleted = 0,
    this.subtasksUpdated = 0,
    this.wasCapped = false,
    this.affectedTaskIds = const [],
    this.deletedTasks = const [],
  });

  final int added;
  final int updated;
  final int skipped;
  final int completed;
  final int uncompleted;
  final int rescheduled;
  final int deleted;
  final int subtasksUpdated;
  final bool wasCapped;
  final List<String> affectedTaskIds;
  final List<TaskItem> deletedTasks;

  bool get hasChanges =>
      added > 0 ||
      updated > 0 ||
      completed > 0 ||
      uncompleted > 0 ||
      rescheduled > 0 ||
      deleted > 0 ||
      subtasksUpdated > 0;
}

/// Manages tasks, filters, completion cross-off state, and reminder syncing.
class TaskProvider extends ChangeNotifier {
  TaskProvider({
    required StorageService storage,
    required NotificationService notifications,
    ReminderSettings Function()? readReminderSettings,
  })  : _storage = storage,
        _notifications = notifications,
        _readReminderSettings =
            readReminderSettings ?? (() => const ReminderSettings());

  final StorageService _storage;
  final NotificationService _notifications;
  final ReminderSettings Function() _readReminderSettings;

  List<TaskItem> _tasks = [];
  List<CustomTaskType> _customTaskTypes = [];
  List<TrashedTask> _trashedTasks = [];
  bool _loaded = false;
  VoidCallback? _onDataChanged;

  void setOnDataChanged(VoidCallback? callback) {
    _onDataChanged = callback;
  }

  List<TaskItem> get tasks => List.unmodifiable(_tasks);
  List<CustomTaskType> get customTaskTypes =>
      List.unmodifiable(_customTaskTypes);
  List<TrashedTask> get trashedTasks => List.unmodifiable(_trashedTasks);
  int get trashCount => _trashedTasks.length;
  int get inboxCount =>
      _tasks.where((t) => !t.hasDueDate && !t.isCompleted).length;
  bool get isLoaded => _loaded;

  int get pendingCount => _tasks.where((t) => !t.isCompleted).length;
  int get completedCount => _tasks.where((t) => t.isCompleted).length;

  int incompleteCount([DateTime? now]) {
    final ref = now ?? DateTime.now();
    return _tasks.where((t) => t.isInIncompleteSection(ref)).length;
  }

  TaskFocusStats computeFocusStats({DateTime? now}) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final windowStart = today.subtract(const Duration(days: 6));

    var completed7 = 0;
    final activeDays = <DateTime>{};
    for (final t in _tasks) {
      if (!t.isCompleted || t.completedAt == null) continue;
      final c = t.completedAt!;
      final compDay = DateTime(c.year, c.month, c.day);
      activeDays.add(compDay);
      if (!compDay.isBefore(windowStart) && !compDay.isAfter(today)) {
        completed7++;
      }
    }

    var streak = 0;
    var cursor = activeDays.contains(today)
        ? today
        : today.subtract(const Duration(days: 1));
    while (activeDays.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    return TaskFocusStats(
      completedLast7Days: completed7,
      streakDays: streak,
    );
  }

  int get dueTodayCount {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _tasks
        .where(
          (t) =>
              t.hasDueDate &&
              !t.isCompleted &&
              DateTime(t.dueDate.year, t.dueDate.month, t.dueDate.day) == today,
        )
        .length;
  }

  TaskItem? findById(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> load() async {
    _tasks = await _storage.loadTasks();
    _customTaskTypes = await _storage.loadCustomTaskTypes();
    final loadedTrash = await _storage.loadTrashedTasks();
    final now = DateTime.now();
    _trashedTasks = loadedTrash.where((item) => !item.isExpired(now)).toList();
    if (_trashedTasks.length != loadedTrash.length) {
      await _storage.saveTrashedTasks(_trashedTasks);
    }
    _loaded = true;
    final settings = await _storage.loadReminderSettings();
    await _notifications.rescheduleAll(_tasks, settings);
    notifyListeners();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  /// Reloads tasks from SharedPreferences if a native home widget or
  /// notification action modified local storage while paused/backgrounded.
  Future<bool> reloadFromStorageIfChanged() async {
    if (!_loaded) return false;
    await _storage.reload();
    final latest = await _storage.loadTasks();
    if (_taskListsEqual(_tasks, latest)) return false;

    _tasks = latest;
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return true;
  }

  static bool _taskListsEqual(List<TaskItem> a, List<TaskItem> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final ta = a[i];
      final tb = b[i];
      if (ta.id != tb.id ||
          ta.title != tb.title ||
          ta.courseOrCategory != tb.courseOrCategory ||
          ta.type != tb.type ||
          ta.priority != tb.priority ||
          ta.hasDueDate != tb.hasDueDate ||
          ta.dateKey != tb.dateKey ||
          ta.dueHour != tb.dueHour ||
          ta.dueMinute != tb.dueMinute ||
          ta.notes != tb.notes ||
          ta.isCompleted != tb.isCompleted ||
          ta.completedAt?.toIso8601String() !=
              tb.completedAt?.toIso8601String() ||
          ta.markedIncomplete != tb.markedIncomplete ||
          ta.isPinned != tb.isPinned ||
          ta.subtasks.length != tb.subtasks.length) {
        return false;
      }
      for (var j = 0; j < ta.subtasks.length; j++) {
        if (ta.subtasks[j].id != tb.subtasks[j].id ||
            ta.subtasks[j].title != tb.subtasks[j].title ||
            ta.subtasks[j].isCompleted != tb.subtasks[j].isCompleted) {
          return false;
        }
      }
    }
    return true;
  }

  Future<CustomTaskType?> addCustomTaskType({
    required String name,
    required String iconKey,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final norm = trimmed.toLowerCase();
    for (final existing in _customTaskTypes) {
      if (existing.name.trim().toLowerCase() == norm) {
        return existing;
      }
    }
    final created = CustomTaskType(
      id: const Uuid().v4(),
      name: trimmed,
      iconKey: iconKey,
    );
    _customTaskTypes = [..._customTaskTypes, created];
    await _storage.saveCustomTaskTypes(_customTaskTypes);
    notifyListeners();
    _onDataChanged?.call();
    return created;
  }

  Future<void> updateCustomTaskType(CustomTaskType updated) async {
    final idx = _customTaskTypes.indexWhere((c) => c.id == updated.id);
    if (idx == -1) return;
    _customTaskTypes[idx] = updated;
    await _storage.saveCustomTaskTypes(_customTaskTypes);

    var tasksChanged = false;
    _tasks = _tasks.map((task) {
      if (task.customTypeId != updated.id) return task;
      tasksChanged = true;
      return task.copyWith(
        customTypeLabel: updated.name,
        customTypeIconKey: updated.iconKey,
      );
    }).toList();
    if (tasksChanged) {
      await _storage.saveTasks(_tasks);
    }

    notifyListeners();
    _onDataChanged?.call();
  }

  Future<void> deleteCustomTaskType(String id) async {
    final before = _customTaskTypes.length;
    _customTaskTypes = _customTaskTypes.where((c) => c.id != id).toList();
    if (_customTaskTypes.length == before) return;
    await _storage.saveCustomTaskTypes(_customTaskTypes);
    notifyListeners();
    _onDataChanged?.call();
  }

  Future<void> addTask(TaskItem task) async {
    await addTasks([task]);
  }

  Future<void> addTasks(List<TaskItem> newTasks) async {
    if (newTasks.isEmpty) return;
    _tasks = [..._tasks, ...newTasks];
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  /// Inserts new AI-parsed tasks while skipping exact duplicates and merging
  /// newly discovered syllabus items, notes, or due times into matching tasks.
  Future<TaskUpsertResult> upsertParsedTasks(List<TaskItem> incoming) async {
    if (incoming.isEmpty) {
      return const TaskUpsertResult(
        added: 0,
        updated: 0,
        skipped: 0,
        affectedTaskIds: [],
      );
    }

    final working = List<TaskItem>.from(_tasks);
    final affectedIds = <String>[];
    var added = 0;
    var updated = 0;
    var skipped = 0;

    for (final candidate in incoming) {
      final matchIndex =
          working.indexWhere((existing) => _isSameScheduledTask(existing, candidate));

      if (matchIndex == -1) {
        working.add(candidate);
        affectedIds.add(candidate.id);
        added++;
        continue;
      }

      final existing = working[matchIndex];
      final merged = _mergeTaskDetails(existing, candidate);
      if (merged != null) {
        working[matchIndex] = merged;
        if (!affectedIds.contains(merged.id)) {
          affectedIds.add(merged.id);
        }
        updated++;
      } else {
        if (!affectedIds.contains(existing.id)) {
          affectedIds.add(existing.id);
        }
        skipped++;
      }
    }

    if (added > 0 || updated > 0) {
      _tasks = working;
      await _storage.saveTasks(_tasks);
      await _notifications.rescheduleAll(
        _tasks,
        _readReminderSettings(),
        force: true,
      );
      notifyListeners();
      _onDataChanged?.call();
      unawaited(HomeWidgetService.refreshWidgets(_tasks));
    }

    return TaskUpsertResult(
      added: added,
      updated: updated,
      skipped: skipped,
      affectedTaskIds: affectedIds,
    );
  }

  /// Executes a batch of conversational To-Do actions (single, recurring,
  /// and bulk delete/complete/reschedule/update) atomically with one save & sync.
  Future<TaskActionExecutionResult> executeAiActions(
    List<AiTaskAction> actions,
  ) async {
    if (actions.isEmpty) {
      return const TaskActionExecutionResult();
    }

    const uuid = Uuid();
    var working = List<TaskItem>.from(_tasks);
    final affectedIds = <String>[];
    final deletedSnapshots = <TaskItem>[];

    var added = 0;
    var updated = 0;
    var skipped = 0;
    var completed = 0;
    var uncompleted = 0;
    var rescheduled = 0;
    var deleted = 0;
    var subtasksUpdated = 0;
    var wasCapped = false;

    void markAffected(String id) {
      if (!affectedIds.contains(id)) {
        affectedIds.add(id);
      }
    }

    for (final action in actions) {
      if (action.type == AiActionType.add) {
        final candidate = action.newTask;
        if (candidate == null) continue;
        final dupIndex = working.indexWhere(
          (existing) => _isSameScheduledTask(existing, candidate),
        );
        if (dupIndex == -1) {
          working.add(candidate);
          markAffected(candidate.id);
          added++;
        } else {
          final existing = working[dupIndex];
          final merged = _mergeTaskDetails(existing, candidate);
          if (merged != null) {
            working[dupIndex] = merged;
            markAffected(merged.id);
            updated++;
          } else {
            markAffected(existing.id);
            skipped++;
          }
        }
        continue;
      }

      if (action.type == AiActionType.addRecurring) {
        final spec = action.recurringSpec;
        if (spec == null) continue;
        final seriesId = uuid.v4();
        final expanded = RecurringTaskExpander.expand(
          spec,
          seriesId: seriesId,
          createdAt: DateTime.now(),
        );
        if (expanded.wasCapped) wasCapped = true;
        for (final candidate in expanded.tasks) {
          final dupIndex = working.indexWhere(
            (existing) => _isSameScheduledTask(existing, candidate),
          );
          if (dupIndex == -1) {
            working.add(candidate);
            markAffected(candidate.id);
            added++;
          } else {
            final existing = working[dupIndex];
            final merged = _mergeTaskDetails(existing, candidate);
            if (merged != null) {
              working[dupIndex] = merged;
              markAffected(merged.id);
              updated++;
            } else {
              markAffected(existing.id);
              skipped++;
            }
          }
        }
        continue;
      }

      if (action.type == AiActionType.bulkDelete ||
          action.type == AiActionType.bulkReschedule ||
          action.type == AiActionType.bulkUpdate ||
          action.type == AiActionType.bulkComplete ||
          action.type == AiActionType.bulkUncomplete) {
        final filter = action.bulkFilter;
        if (filter == null || !filter.hasExplicitSelector) continue;

        if (action.type == AiActionType.bulkDelete) {
          final kept = <TaskItem>[];
          for (final item in working) {
            if (_matchesBulkFilter(item, filter)) {
              deletedSnapshots.add(item);
              affectedIds.remove(item.id);
              deleted++;
            } else {
              kept.add(item);
            }
          }
          working = kept;
          continue;
        }

        for (var i = 0; i < working.length; i++) {
          final current = working[i];
          if (!_matchesBulkFilter(current, filter)) continue;

          switch (action.type) {
            case AiActionType.bulkComplete:
              if (!current.isCompleted) {
                working[i] = current.copyWith(
                  isCompleted: true,
                  completedAt: DateTime.now(),
                );
                completed++;
              }
              markAffected(current.id);
            case AiActionType.bulkUncomplete:
              if (current.isCompleted) {
                working[i] = current.copyWith(
                  isCompleted: false,
                  clearCompletedAt: true,
                );
                uncompleted++;
              }
              markAffected(current.id);
            case AiActionType.bulkReschedule:
            case AiActionType.bulkUpdate:
              final nextDate = action.shiftDays != null
                  ? DateTime(
                      current.dueDate.year,
                      current.dueDate.month,
                      current.dueDate.day + action.shiftDays!,
                    )
                  : (action.newDueDate ?? current.dueDate);
              final hasNewTime =
                  action.newDueHour != null && action.newDueMinute != null;
              final mergedSubs = _mergeNewSubtaskTitles(
                current.subtasks,
                action.addSubtasks,
                uuid,
              );
              final nextNotes =
                  _mergeActionNotes(current.notes, action.newNotes);
              final next = current.copyWith(
                title: action.newTitle ?? current.title,
                courseOrCategory:
                    action.newCourseOrCategory ?? current.courseOrCategory,
                type: action.newTaskType ?? current.type,
                priority: action.newPriority ?? current.priority,
                dueDate: nextDate,
                dueHour: hasNewTime ? action.newDueHour : current.dueHour,
                dueMinute: hasNewTime ? action.newDueMinute : current.dueMinute,
                clearDueTime: action.clearDueTime && !hasNewTime,
                notes: nextNotes,
                subtasks: mergedSubs,
              );
              final dateOrTimeChanged = next.dateKey != current.dateKey ||
                  next.dueHour != current.dueHour ||
                  next.dueMinute != current.dueMinute;
              final anyChanged = dateOrTimeChanged ||
                  next.title != current.title ||
                  next.courseOrCategory != current.courseOrCategory ||
                  next.type != current.type ||
                  next.priority != current.priority ||
                  next.notes != current.notes ||
                  next.subtasks.length != current.subtasks.length;
              if (anyChanged) {
                working[i] = next;
                if (action.type == AiActionType.bulkReschedule ||
                    dateOrTimeChanged) {
                  rescheduled++;
                } else {
                  updated++;
                }
              }
              markAffected(next.id);
            case AiActionType.add:
            case AiActionType.addRecurring:
            case AiActionType.complete:
            case AiActionType.uncomplete:
            case AiActionType.delete:
            case AiActionType.reschedule:
            case AiActionType.update:
            case AiActionType.bulkDelete:
            case AiActionType.completeSubtask:
            case AiActionType.uncompleteSubtask:
            case AiActionType.updateReminderSettings:
              break;
          }
        }
        continue;
      }

      final idx = _resolveTargetIndex(working, action.taskId, action.taskQuery);
      if (idx == -1) continue;
      final current = working[idx];

      switch (action.type) {
        case AiActionType.add:
        case AiActionType.addRecurring:
        case AiActionType.bulkDelete:
        case AiActionType.bulkReschedule:
        case AiActionType.bulkUpdate:
        case AiActionType.bulkComplete:
        case AiActionType.bulkUncomplete:
        case AiActionType.updateReminderSettings:
          break;
        case AiActionType.complete:
          if (!current.isCompleted) {
            final next = current.copyWith(
              isCompleted: true,
              completedAt: DateTime.now(),
            );
            working[idx] = next;
            completed++;
          }
          markAffected(current.id);
        case AiActionType.uncomplete:
          if (current.isCompleted) {
            final next = current.copyWith(
              isCompleted: false,
              clearCompletedAt: true,
            );
            working[idx] = next;
            uncompleted++;
          }
          markAffected(current.id);
        case AiActionType.delete:
          deletedSnapshots.add(current);
          working.removeAt(idx);
          affectedIds.remove(current.id);
          deleted++;
        case AiActionType.reschedule:
        case AiActionType.update:
          final nextDate = action.newDueDate ?? current.dueDate;
          final hasNewTime =
              action.newDueHour != null && action.newDueMinute != null;
          final mergedSubs = _mergeNewSubtaskTitles(
            current.subtasks,
            action.addSubtasks,
            uuid,
          );
          final nextNotes = _mergeActionNotes(current.notes, action.newNotes);
          final next = current.copyWith(
            title: action.newTitle ?? current.title,
            courseOrCategory:
                action.newCourseOrCategory ?? current.courseOrCategory,
            type: action.newTaskType ?? current.type,
            priority: action.newPriority ?? current.priority,
            dueDate: nextDate,
            dueHour: hasNewTime ? action.newDueHour : current.dueHour,
            dueMinute: hasNewTime ? action.newDueMinute : current.dueMinute,
            clearDueTime: action.clearDueTime && !hasNewTime,
            notes: nextNotes,
            subtasks: mergedSubs,
          );
          final dateOrTimeChanged = next.dateKey != current.dateKey ||
              next.dueHour != current.dueHour ||
              next.dueMinute != current.dueMinute;
          working[idx] = next;
          if (action.type == AiActionType.reschedule || dateOrTimeChanged) {
            rescheduled++;
          } else {
            updated++;
          }
          markAffected(next.id);
        case AiActionType.completeSubtask:
        case AiActionType.uncompleteSubtask:
          final targetDone = action.type == AiActionType.completeSubtask;
          final queryNorm = _normalizeKey(action.subtaskTitle ?? '');
          if (queryNorm.isEmpty) break;
          var changedSub = false;
          final updatedSubs = current.subtasks.map((s) {
            final subNorm = _normalizeKey(s.title);
            final matches = subNorm == queryNorm ||
                subNorm.contains(queryNorm) ||
                queryNorm.contains(subNorm);
            if (matches && s.isCompleted != targetDone) {
              changedSub = true;
              return s.copyWith(isCompleted: targetDone);
            }
            return s;
          }).toList();
          if (changedSub) {
            working[idx] = current.copyWith(subtasks: updatedSubs);
            subtasksUpdated++;
          }
          markAffected(current.id);
      }
    }

    final result = TaskActionExecutionResult(
      added: added,
      updated: updated,
      skipped: skipped,
      completed: completed,
      uncompleted: uncompleted,
      rescheduled: rescheduled,
      deleted: deleted,
      subtasksUpdated: subtasksUpdated,
      wasCapped: wasCapped,
      affectedTaskIds: affectedIds,
      deletedTasks: deletedSnapshots,
    );

    if (result.hasChanges) {
      _tasks = working;
      await _storage.saveTasks(_tasks);
      if (deletedSnapshots.isNotEmpty) {
        await _storage.recordDeletedTaskIds(
          deletedSnapshots.map((t) => t.id),
        );
      }
      final settings = _readReminderSettings();
      await _notifications.rescheduleAll(_tasks, settings, force: true);
      notifyListeners();
      _onDataChanged?.call();
      unawaited(HomeWidgetService.refreshWidgets(_tasks));
    }

    return result;
  }

  /// Restores tasks deleted via AI chat when the user taps Undo.
  Future<void> restoreDeletedTasks(List<TaskItem> restored) async {
    if (restored.isEmpty) return;
    final existingIds = _tasks.map((t) => t.id).toSet();
    final toAdd = restored.where((t) => !existingIds.contains(t.id)).toList();
    final restoredIds = restored.map((t) => t.id).toSet();
    final beforeTrash = _trashedTasks.length;
    _trashedTasks = _trashedTasks
        .where((item) => !restoredIds.contains(item.task.id))
        .toList();
    if (_trashedTasks.length != beforeTrash) {
      await _storage.saveTrashedTasks(_trashedTasks);
    }
    if (toAdd.isEmpty) return;

    _tasks = [..._tasks, ...toAdd];
    await _storage.saveTasks(_tasks);
    await _storage.removeDeletedTaskIds(toAdd.map((t) => t.id));
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  static bool _matchesBulkFilter(TaskItem t, BulkTaskFilter f) {
    if (!f.hasExplicitSelector) return false;

    if (f.seriesId != null && f.seriesId!.trim().isNotEmpty) {
      if (t.seriesId != f.seriesId!.trim()) return false;
    }

    if (f.titleQuery != null && f.titleQuery!.trim().isNotEmpty) {
      final q = _normalizeKey(f.titleQuery!);
      final titleNorm = _normalizeKey(t.title);
      final combinedNorm = _normalizeKey('${t.courseOrCategory} ${t.title}');
      final matchesTitle = titleNorm == q ||
          titleNorm.contains(q) ||
          combinedNorm.contains(q) ||
          (titleNorm.length >= 3 && q.contains(titleNorm));
      if (!matchesTitle) return false;
    }

    if (f.courseQuery != null && f.courseQuery!.trim().isNotEmpty) {
      final cq = _normalizeKey(f.courseQuery!);
      final courseNorm = _normalizeKey(t.courseOrCategory);
      if (courseNorm.isEmpty ||
          !(courseNorm.contains(cq) || cq.contains(courseNorm))) {
        return false;
      }
    }

    if (f.taskType != null && t.type != f.taskType) {
      return false;
    }

    final d = DateTime(t.dueDate.year, t.dueDate.month, t.dueDate.day);
    if (f.dateFrom != null) {
      final from = DateTime(
        f.dateFrom!.year,
        f.dateFrom!.month,
        f.dateFrom!.day,
      );
      if (d.isBefore(from)) return false;
    }
    if (f.dateTo != null) {
      final to = DateTime(f.dateTo!.year, f.dateTo!.month, f.dateTo!.day);
      if (d.isAfter(to)) return false;
    }

    if (f.matchTime != null) {
      if (!t.hasDueTime ||
          t.dueHour != f.matchTime!.$1 ||
          t.dueMinute != f.matchTime!.$2) {
        return false;
      }
    }

    if (f.completedOnly && !t.isCompleted) return false;
    if (f.pendingOnly && t.isCompleted) return false;

    return true;
  }

  static int _resolveTargetIndex(
    List<TaskItem> working,
    String? taskId,
    String? taskQuery,
  ) {
    final cleanedId = taskId?.trim() ?? '';
    if (cleanedId.isNotEmpty) {
      final exact = working.indexWhere((t) => t.id == cleanedId);
      if (exact != -1) return exact;
    }

    final queryNorm = _normalizeKey(taskQuery ?? '');
    if (queryNorm.isEmpty) return -1;

    final exactIndices = <int>[];
    final fuzzyIndices = <int>[];
    for (var i = 0; i < working.length; i++) {
      final t = working[i];
      final titleNorm = _normalizeKey(t.title);
      final combinedNorm = _normalizeKey('${t.courseOrCategory} ${t.title}');
      if (titleNorm == queryNorm || combinedNorm == queryNorm) {
        exactIndices.add(i);
      } else if (titleNorm.contains(queryNorm) ||
          combinedNorm.contains(queryNorm) ||
          (titleNorm.length >= 3 && queryNorm.contains(titleNorm))) {
        fuzzyIndices.add(i);
      }
    }

    if (exactIndices.length == 1) return exactIndices.first;
    if (exactIndices.isEmpty && fuzzyIndices.length == 1) {
      return fuzzyIndices.first;
    }
    return -1;
  }

  static List<SubTaskItem> _mergeNewSubtaskTitles(
    List<SubTaskItem> existing,
    List<String> incomingTitles,
    Uuid uuid,
  ) {
    if (incomingTitles.isEmpty) return existing;
    final seen = existing
        .map((s) => _normalizeKey(s.title))
        .where((k) => k.isNotEmpty)
        .toSet();
    final added = <SubTaskItem>[];
    for (final raw in incomingTitles) {
      final trimmed = raw.trim();
      final key = _normalizeKey(trimmed);
      if (key.isEmpty || seen.contains(key)) continue;
      seen.add(key);
      added.add(SubTaskItem(id: uuid.v4(), title: trimmed));
    }
    return added.isEmpty ? existing : [...existing, ...added];
  }

  static String _mergeActionNotes(String existingNotes, String? incomingNotes) {
    final incoming = incomingNotes?.trim() ?? '';
    if (incoming.isEmpty) return existingNotes;
    if (_normalizeKey(existingNotes).contains(_normalizeKey(incoming))) {
      return existingNotes;
    }
    return existingNotes.trim().isEmpty
        ? incoming
        : '${existingNotes.trim()}\n\n$incoming';
  }

  static String _normalizeKey(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\-–—_:,./\\()\[\]]+'), ' ')
      .trim();

  static bool _isSameScheduledTask(TaskItem existing, TaskItem incoming) {
    if (existing.hasDueDate != incoming.hasDueDate) return false;
    if (existing.hasDueDate && existing.dateKey != incoming.dateKey) return false;

    if (existing.hasDueTime &&
        incoming.hasDueTime &&
        (existing.dueHour != incoming.dueHour ||
            existing.dueMinute != incoming.dueMinute)) {
      return false;
    }

    final existingCourse = _normalizeKey(existing.courseOrCategory);
    final incomingCourse = _normalizeKey(incoming.courseOrCategory);
    final courseCompatible = existingCourse.isEmpty ||
        incomingCourse.isEmpty ||
        existingCourse == incomingCourse ||
        existingCourse.contains(incomingCourse) ||
        incomingCourse.contains(existingCourse);
    if (!courseCompatible) return false;

    final existingTitle = _normalizeKey(existing.title);
    final incomingTitle = _normalizeKey(incoming.title);
    if (existingTitle == incomingTitle) return true;

    return existing.type == incoming.type &&
        existingCourse.isNotEmpty &&
        incomingCourse.isNotEmpty &&
        (existingTitle.contains(incomingTitle) ||
            incomingTitle.contains(existingTitle));
  }

  static TaskItem? _mergeTaskDetails(TaskItem existing, TaskItem incoming) {
    final existingSubKeys = existing.subtasks
        .map((s) => _normalizeKey(s.title))
        .where((k) => k.isNotEmpty)
        .toSet();
    final extraSubtasks = <SubTaskItem>[];
    for (final sub in incoming.subtasks) {
      final key = _normalizeKey(sub.title);
      if (key.isEmpty || existingSubKeys.contains(key)) continue;
      existingSubKeys.add(key);
      extraSubtasks.add(sub);
    }

    final existingNotesNorm = _normalizeKey(existing.notes);
    final incomingNotesTrimmed = incoming.notes.trim();
    final incomingNotesNorm = _normalizeKey(incomingNotesTrimmed);
    final hasNewNotes = incomingNotesNorm.isNotEmpty &&
        !existingNotesNorm.contains(incomingNotesNorm);

    final addsDueTime = !existing.hasDueTime && incoming.hasDueTime;
    final addsCourse = existing.courseOrCategory.trim().isEmpty &&
        incoming.courseOrCategory.trim().isNotEmpty;

    if (extraSubtasks.isEmpty && !hasNewNotes && !addsDueTime && !addsCourse) {
      return null;
    }

    final combinedNotes = hasNewNotes
        ? (existing.notes.trim().isEmpty
            ? incomingNotesTrimmed
            : '${existing.notes.trim()}\n\n$incomingNotesTrimmed')
        : existing.notes;

    return existing.copyWith(
      courseOrCategory:
          addsCourse ? incoming.courseOrCategory : existing.courseOrCategory,
      dueHour: addsDueTime ? incoming.dueHour : existing.dueHour,
      dueMinute: addsDueTime ? incoming.dueMinute : existing.dueMinute,
      notes: combinedNotes,
      subtasks: extraSubtasks.isEmpty
          ? existing.subtasks
          : [...existing.subtasks, ...extraSubtasks],
    );
  }

  Future<void> updateTask(TaskItem updated) async {
    final index = _tasks.indexWhere((t) => t.id == updated.id);
    if (index == -1) return;
    _tasks[index] = updated;
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  Future<void> deleteTask(String id) async {
    await deleteTasks([id]);
  }

  /// Soft-deletes every task matching [ids] into Recently Deleted Trash and returns snapshots for Undo.
  Future<List<TaskItem>> deleteTasks(Iterable<String> ids) async {
    final targetIds = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (targetIds.isEmpty) return const [];

    final removed = <TaskItem>[];
    final kept = <TaskItem>[];
    for (final t in _tasks) {
      if (targetIds.contains(t.id)) {
        removed.add(t);
      } else {
        kept.add(t);
      }
    }
    if (removed.isEmpty) return const [];

    final now = DateTime.now();
    final removedIds = removed.map((t) => t.id).toSet();
    _tasks = kept;
    _trashedTasks = [
      for (final t in removed) TrashedTask(task: t, deletedAt: now),
      ..._trashedTasks.where((e) => !removedIds.contains(e.task.id)),
    ];

    await _storage.saveTasks(_tasks);
    await _storage.saveTrashedTasks(_trashedTasks);
    await _storage.recordDeletedTaskIds(removedIds);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return removed;
  }

  /// Restores one task from Recently Deleted Trash back into active tasks.
  Future<bool> restoreFromTrash(String id) async {
    final idx = _trashedTasks.indexWhere((e) => e.task.id == id);
    if (idx == -1) return false;
    final entry = _trashedTasks[idx];
    _trashedTasks = [
      for (var i = 0; i < _trashedTasks.length; i++)
        if (i != idx) _trashedTasks[i],
    ];
    if (_tasks.every((t) => t.id != entry.task.id)) {
      _tasks = [..._tasks, entry.task];
      await _storage.saveTasks(_tasks);
    }
    await _storage.saveTrashedTasks(_trashedTasks);
    await _storage.removeDeletedTaskIds([entry.task.id]);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return true;
  }

  /// Restores every item currently inside Recently Deleted Trash.
  Future<void> restoreAllFromTrash() async {
    if (_trashedTasks.isEmpty) return;
    final existingIds = _tasks.map((t) => t.id).toSet();
    final restored = <TaskItem>[];
    for (final entry in _trashedTasks) {
      if (!existingIds.contains(entry.task.id)) {
        restored.add(entry.task);
        existingIds.add(entry.task.id);
      }
    }
    _trashedTasks = [];
    await _storage.saveTrashedTasks(_trashedTasks);
    if (restored.isNotEmpty) {
      _tasks = [..._tasks, ...restored];
      await _storage.saveTasks(_tasks);
      await _storage.removeDeletedTaskIds(restored.map((t) => t.id));
    }
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  Future<void> permanentlyDeleteFromTrash(String id) async {
    final before = _trashedTasks.length;
    _trashedTasks = _trashedTasks.where((e) => e.task.id != id).toList();
    if (_trashedTasks.length == before) return;
    await _storage.saveTrashedTasks(_trashedTasks);
    notifyListeners();
  }

  Future<void> emptyTrash() async {
    if (_trashedTasks.isEmpty) return;
    _trashedTasks = [];
    await _storage.saveTrashedTasks(_trashedTasks);
    notifyListeners();
  }

  /// Toggles pinned status so key tasks remain anchored at the top of lists.
  Future<void> toggleTaskPin(String id) async {
    final index = _tasks.indexWhere((t) => t.id == id);
    if (index == -1) return;
    final current = _tasks[index];
    _tasks[index] = current.copyWith(isPinned: !current.isPinned);
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  /// Bulk sets completion across [ids] and returns previous snapshots for Undo.
  Future<List<TaskItem>> setTasksCompleted(
    Iterable<String> ids, {
    required bool completed,
  }) async {
    final targetIds = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (targetIds.isEmpty) return const [];
    final previous = <TaskItem>[];
    final now = DateTime.now();
    for (var i = 0; i < _tasks.length; i++) {
      final current = _tasks[i];
      if (!targetIds.contains(current.id)) continue;
      if (current.isCompleted == completed &&
          (!completed || !current.markedIncomplete)) {
        continue;
      }
      previous.add(current);
      _tasks[i] = current.copyWith(
        isCompleted: completed,
        completedAt: completed ? (current.completedAt ?? now) : null,
        clearCompletedAt: !completed,
        markedIncomplete: false,
      );
    }
    if (previous.isEmpty) return const [];
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return previous;
  }

  /// Bulk schedules or reschedules [ids] to normalized [date] (promoting Inbox tasks too).
  Future<List<TaskItem>> moveTasksToDate(
    Iterable<String> ids,
    DateTime date,
  ) async {
    final targetIds = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (targetIds.isEmpty) return const [];
    final normalized = DateTime(date.year, date.month, date.day);
    final previous = <TaskItem>[];
    for (var i = 0; i < _tasks.length; i++) {
      final current = _tasks[i];
      if (!targetIds.contains(current.id)) continue;
      final dueDay = DateTime(
        current.dueDate.year,
        current.dueDate.month,
        current.dueDate.day,
      );
      final needsUpdate = !current.hasDueDate ||
          dueDay != normalized ||
          current.isCompleted ||
          current.markedIncomplete;
      if (!needsUpdate) continue;
      previous.add(current);
      _tasks[i] = current.copyWith(
        dueDate: normalized,
        hasDueDate: true,
        isCompleted: false,
        clearCompletedAt: true,
        markedIncomplete: false,
      );
    }
    if (previous.isEmpty) return const [];
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return previous;
  }

  /// Restores a list of prior snapshots atomically (used for bulk Undo).
  Future<void> restoreTaskSnapshots(List<TaskItem> previousList) async {
    if (previousList.isEmpty) return;
    final byId = {for (final item in previousList) item.id: item};
    var changed = false;
    for (var i = 0; i < _tasks.length; i++) {
      final prev = byId[_tasks[i].id];
      if (prev != null) {
        _tasks[i] = prev;
        changed = true;
      }
    }
    if (!changed) return;
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  Future<void> toggleTaskComplete(String id) async {
    final index = _tasks.indexWhere((t) => t.id == id);
    if (index == -1) return;
    final current = _tasks[index];
    final nextDone = !current.isCompleted;
    final updated = current.copyWith(
      isCompleted: nextDone,
      completedAt: nextDone ? DateTime.now() : null,
      clearCompletedAt: !nextDone,
      markedIncomplete: false,
    );
    _tasks[index] = updated;
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  /// Marks [id] completed via swipe or quick action. Returns previous snapshot for Undo.
  Future<TaskItem?> markTaskComplete(String id) async {
    final index = _tasks.indexWhere((t) => t.id == id);
    if (index == -1) return null;
    final current = _tasks[index];
    if (current.isCompleted && !current.markedIncomplete) return null;
    _tasks[index] = current.copyWith(
      isCompleted: true,
      completedAt: current.completedAt ?? DateTime.now(),
      markedIncomplete: false,
    );
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return current;
  }

  /// Moves [id] into the Incomplete bucket via left swipe. Returns previous snapshot for Undo.
  Future<TaskItem?> markTaskIncomplete(String id) async {
    final index = _tasks.indexWhere((t) => t.id == id);
    if (index == -1) return null;
    final current = _tasks[index];
    if (!current.isCompleted && current.markedIncomplete) return null;
    _tasks[index] = current.copyWith(
      isCompleted: false,
      clearCompletedAt: true,
      markedIncomplete: true,
    );
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return current;
  }

  /// Pulls an incomplete or overdue task into today's active schedule.
  Future<TaskItem?> moveTaskToToday(String id, {DateTime? now}) async {
    final index = _tasks.indexWhere((t) => t.id == id);
    if (index == -1) return null;
    final current = _tasks[index];
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final dueDay = DateTime(
      current.dueDate.year,
      current.dueDate.month,
      current.dueDate.day,
    );
    final needsUpdate = !current.hasDueDate ||
        dueDay != today ||
        current.isCompleted ||
        current.markedIncomplete;
    if (!needsUpdate) return null;

    _tasks[index] = current.copyWith(
      dueDate: today,
      hasDueDate: true,
      isCompleted: false,
      clearCompletedAt: true,
      markedIncomplete: false,
    );
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
    return current;
  }

  /// Restores an exact prior snapshot after an Undo SnackBar tap.
  Future<void> restoreTaskSnapshot(TaskItem previous) async {
    final index = _tasks.indexWhere((t) => t.id == previous.id);
    if (index == -1) return;
    _tasks[index] = previous;
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(
      _tasks,
      _readReminderSettings(),
      force: true,
    );
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  Future<void> toggleSubtaskComplete(String taskId, String subtaskId) async {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;
    final current = _tasks[index];
    final updatedSubs = current.subtasks
        .map(
          (s) => s.id == subtaskId
              ? s.copyWith(isCompleted: !s.isCompleted)
              : s,
        )
        .toList();
    _tasks[index] = current.copyWith(subtasks: updatedSubs);
    await _storage.saveTasks(_tasks);
    notifyListeners();
    _onDataChanged?.call();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  /// Replaces local tasks (and custom types when provided) from a cloud restore
  /// without triggering re-upload.
  Future<void> applyRestoredState(
    List<TaskItem> restoredTasks,
    ReminderSettings settings, {
    List<CustomTaskType>? customTaskTypes,
  }) async {
    _tasks = List<TaskItem>.from(restoredTasks);
    if (customTaskTypes != null) {
      _customTaskTypes = List<CustomTaskType>.from(customTaskTypes);
      await _storage.saveCustomTaskTypes(_customTaskTypes);
    }
    _loaded = true;
    await _storage.saveTasks(_tasks);
    await _notifications.rescheduleAll(_tasks, settings, force: true);
    notifyListeners();
    unawaited(HomeWidgetService.refreshWidgets(_tasks));
  }

  Future<void> rescheduleAllNotifications(ReminderSettings settings) async {
    await _notifications.rescheduleAll(_tasks, settings, force: true);
  }

  /// Refreshes the 99-alarm rolling window when returning to the foreground.
  Future<void> refreshRollingNotifications(ReminderSettings settings) async {
    if (!_loaded) return;
    await _notifications.rescheduleAll(_tasks, settings, force: false);
  }
}
