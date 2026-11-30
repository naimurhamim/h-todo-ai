import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:h_todo_ai/models/ai_provider_config.dart';
import 'package:h_todo_ai/models/cloud_backup_payload.dart';
import 'package:h_todo_ai/models/reminder_settings.dart';
import 'package:h_todo_ai/models/task_item.dart';
import 'package:h_todo_ai/providers/task_provider.dart';
import 'package:h_todo_ai/services/notification_service.dart';
import 'package:h_todo_ai/services/storage_service.dart';

void main() {
  group('v1.2.0 ReminderSettings & Sound Channels', () {
    test('normalizes sound ids and preserves backward-compatible defaults', () {
      expect(ReminderSettings.normalizeSoundId(null), 'default');
      expect(ReminderSettings.normalizeSoundId('CHIME'), 'chime');
      expect(ReminderSettings.normalizeSoundId('bell'), 'bell');
      expect(ReminderSettings.normalizeSoundId('pulse'), 'pulse');
      expect(ReminderSettings.normalizeSoundId('silent'), 'silent');
      expect(ReminderSettings.normalizeSoundId('unknown-tone'), 'default');

      const legacyMap = {
        'enabled': true,
        'dayBeforeHour': 15,
        'dayBeforeMinute': 30,
        'endOfDayHour': 21,
        'endOfDayMinute': 0,
        'themeMode': 'dark',
      };
      final decodedLegacy = ReminderSettings.fromJson(legacyMap);
      expect(decodedLegacy.notificationSound, 'default');
      expect(decodedLegacy.dayBeforeHour, 15);

      final updated = decodedLegacy.copyWith(notificationSound: 'pulse');
      final roundTrip = ReminderSettings.fromJson(updated.toJson());
      expect(roundTrip.notificationSound, 'pulse');
    });

    test('maps every sound preset to a dedicated Android channel id', () {
      final channels = {
        for (final opt in ReminderSettings.soundOptions)
          opt.id: NotificationService.channelIdForSound(opt.id),
      };
      expect(channels.values.toSet().length, ReminderSettings.soundOptions.length);
      expect(channels['default'], 'htodo_reminders_v2');
      expect(channels['chime'], 'htodo_reminders_chime_v1');
      expect(channels['bell'], 'htodo_reminders_bell_v1');
      expect(channels['pulse'], 'htodo_reminders_pulse_v1');
      expect(channels['silent'], 'htodo_reminders_silent_v1');
    });

    test('CloudBackupPayload preserves local custom sound when cloud uses default', () {
      final now = DateTime(2026, 11, 30, 12);
      final local = CloudBackupPayload(
        schemaVersion: 2,
        updatedAt: now.subtract(const Duration(hours: 2)),
        activeProviderType: AiProviderType.gemini,
        providers: AiProviderConfig.defaults(),
        reminderSettings: const ReminderSettings(notificationSound: 'chime'),
        tasks: const [],
        chatMessages: const [],
      );
      final cloud = CloudBackupPayload(
        schemaVersion: 2,
        updatedAt: now,
        activeProviderType: AiProviderType.gemini,
        providers: AiProviderConfig.defaults(),
        reminderSettings: const ReminderSettings(),
        tasks: const [],
        chatMessages: const [],
      );

      final merged = cloud.mergeWithLocal(local);
      expect(merged.reminderSettings.notificationSound, 'chime');
    });
  });

  group('v1.2.0 Notification Actions & Incomplete Section', () {
    test('handleNotificationAction marks done and keeps snooze intact', () async {
      final today = DateTime(2026, 11, 30);
      final task = TaskItem(
        id: 't-notif-1',
        notificationBaseId: 401,
        title: 'Submit Lab Report',
        dueDate: today,
        dueHour: 16,
        dueMinute: 0,
        markedIncomplete: true,
        createdAt: today,
      );
      SharedPreferences.setMockInitialValues({
        'htodo_tasks_v1': jsonEncode([task.toJson()]),
      });

      final storage = StorageService();
      final service = NotificationService();

      final snoozeHandled = await service.handleNotificationAction(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: NotificationService.actionSnooze1h,
          payload: 't-notif-1',
        ),
        storageOverride: storage,
        now: DateTime(2026, 11, 30, 15, 0),
      );
      expect(snoozeHandled, isTrue);
      final afterSnooze = (await storage.loadTasks()).single;
      expect(afterSnooze.isCompleted, isFalse);
      expect(afterSnooze.dateKey, '2026-11-30');

      final doneHandled = await service.handleNotificationAction(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: NotificationService.actionMarkDone,
          payload: 't-notif-1',
        ),
        storageOverride: storage,
        now: DateTime(2026, 11, 30, 16, 15),
      );
      expect(doneHandled, isTrue);
      final afterDone = (await storage.loadTasks()).single;
      expect(afterDone.isCompleted, isTrue);
      expect(afterDone.markedIncomplete, isFalse);
      expect(afterDone.completedAt, isNotNull);
    });

    test('TaskItem.isInIncompleteSection detects overdue and left-swiped tasks', () {
      final today = DateTime(2026, 11, 30);
      final overdue = TaskItem(
        id: 't-ov',
        notificationBaseId: 1,
        title: 'Overdue Quiz',
        dueDate: DateTime(2026, 11, 28),
        createdAt: DateTime(2026, 11, 27),
      );
      final todayNormal = TaskItem(
        id: 't-td',
        notificationBaseId: 2,
        title: 'Today Task',
        dueDate: today,
        createdAt: today,
      );
      final leftSwiped = todayNormal.copyWith(markedIncomplete: true);
      final doneOverdue = overdue.copyWith(
        isCompleted: true,
        completedAt: today,
      );

      expect(overdue.isInIncompleteSection(today), isTrue);
      expect(todayNormal.isInIncompleteSection(today), isFalse);
      expect(leftSwiped.isInIncompleteSection(today), isTrue);
      expect(doneOverdue.isInIncompleteSection(today), isFalse);
    });

    test('TaskProvider swipe, moveToToday, restore, focus stats, and widget reload work', () async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final twoDaysAgo = today.subtract(const Duration(days: 2));

      final tasks = [
        TaskItem(
          id: 't-overdue',
          notificationBaseId: 10,
          title: 'Missed Physics Lab',
          dueDate: twoDaysAgo,
          createdAt: twoDaysAgo,
        ),
        TaskItem(
          id: 't-active',
          notificationBaseId: 11,
          title: 'Read Chapter 4',
          dueDate: today,
          createdAt: today,
        ),
        TaskItem(
          id: 't-yest-done',
          notificationBaseId: 12,
          title: 'Yesterday Done',
          dueDate: yesterday,
          isCompleted: true,
          completedAt: yesterday.add(const Duration(hours: 18)),
          createdAt: yesterday,
        ),
      ];

      SharedPreferences.setMockInitialValues({
        'htodo_tasks_v1': jsonEncode(tasks.map((t) => t.toJson()).toList()),
      });

      final storage = StorageService();
      final provider = TaskProvider(
        storage: storage,
        notifications: NotificationService(),
      );
      await provider.load();

      expect(provider.incompleteCount(today), 1);

      // Swipe left marks task incomplete and keeps snapshot for undo.
      final leftPrev = await provider.markTaskIncomplete('t-active');
      expect(leftPrev, isNotNull);
      expect(provider.findById('t-active')!.markedIncomplete, isTrue);
      expect(provider.incompleteCount(today), 2);

      // Swipe right completes task; restore snapshot reverses it cleanly.
      final rightPrev = await provider.markTaskComplete('t-active');
      expect(rightPrev, isNotNull);
      expect(provider.findById('t-active')!.isCompleted, isTrue);
      expect(provider.findById('t-active')!.markedIncomplete, isFalse);

      final stats = provider.computeFocusStats(now: today);
      expect(stats.completedLast7Days, 2);
      expect(stats.streakDays, 2);

      await provider.restoreTaskSnapshot(rightPrev!);
      expect(provider.findById('t-active')!.isCompleted, isFalse);
      expect(provider.findById('t-active')!.markedIncomplete, isTrue);

      // Move overdue task to today clears incomplete flag and sets dueDate = today.
      await provider.moveTaskToToday('t-overdue', now: today);
      final moved = provider.findById('t-overdue')!;
      expect(moved.dueDate, today);
      expect(moved.markedIncomplete, isFalse);
      expect(provider.incompleteCount(today), 1);

      // Simulate native home widget mutating SharedPreferences while backgrounded.
      final prefs = await SharedPreferences.getInstance();
      final modified = provider.tasks
          .map(
            (t) => t.id == 't-overdue'
                ? t.copyWith(isCompleted: true, completedAt: today).toJson()
                : t.toJson(),
          )
          .toList();
      await prefs.setString('htodo_tasks_v1', jsonEncode(modified));

      final changed = await provider.reloadFromStorageIfChanged();
      expect(changed, isTrue);
      expect(provider.findById('t-overdue')!.isCompleted, isTrue);
    });
  });
}
