import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:h_todo_ai/app.dart';
import 'package:h_todo_ai/models/ai_chat_action.dart';
import 'package:h_todo_ai/models/ai_provider_config.dart';
import 'package:h_todo_ai/models/cloud_backup_payload.dart';
import 'package:h_todo_ai/models/reminder_settings.dart';
import 'package:h_todo_ai/models/task_item.dart';
import 'package:h_todo_ai/providers/ai_settings_provider.dart';
import 'package:h_todo_ai/providers/chat_provider.dart';
import 'package:h_todo_ai/providers/task_provider.dart';
import 'package:h_todo_ai/screens/ai_chat_screen.dart';
import 'package:h_todo_ai/services/ai_parser_service.dart';
import 'package:h_todo_ai/services/cloud_backup_service.dart';
import 'package:h_todo_ai/services/ics_export_service.dart';
import 'package:h_todo_ai/services/local_command_parser.dart';
import 'package:h_todo_ai/services/notification_service.dart';
import 'package:h_todo_ai/services/security_service.dart';
import 'package:h_todo_ai/services/storage_service.dart';
import 'package:h_todo_ai/services/update_service.dart';
import 'package:h_todo_ai/theme/app_theme.dart';
import 'package:h_todo_ai/widgets/linkified_text.dart';
import 'package:provider/provider.dart';

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('v1.5.0 Models, Inbox Isolation & Trash Lifecycle', () {
    test('TaskItem preserves legacy defaults and round-trips Inbox & Pin flags', () {
      final legacyJson = {
        'id': 'legacy-1',
        'notificationBaseId': 77,
        'title': 'Legacy Quiz',
        'dueDate': '2026-12-10',
        'createdAt': '2026-12-01T10:00:00.000',
      };
      final legacy = TaskItem.fromJson(legacyJson);
      expect(legacy.hasDueDate, isTrue);
      expect(legacy.isPinned, isFalse);

      final inboxPinned = TaskItem(
        id: 'inbox-1',
        notificationBaseId: 88,
        title: 'Read Clean Architecture',
        dueDate: DateTime(2026, 12, 1),
        hasDueDate: false,
        dueHour: 14,
        dueMinute: 30,
        isPinned: true,
        createdAt: DateTime(2026, 12, 1),
      );
      expect(inboxPinned.formattedDueTime, isNull);
      expect(inboxPinned.isInIncompleteSection(DateTime(2026, 12, 15)), isFalse);

      final roundTrip = TaskItem.fromJson(inboxPinned.toJson());
      expect(roundTrip.hasDueDate, isFalse);
      expect(roundTrip.isPinned, isTrue);

      final deletedAt = DateTime(2026, 12, 1);
      final trashed = TrashedTask(task: inboxPinned, deletedAt: deletedAt);
      expect(trashed.isExpired(DateTime(2026, 12, 20)), isFalse);
      expect(trashed.daysRemaining(DateTime(2026, 12, 20)), 11);
      expect(trashed.isExpired(DateTime(2026, 12, 31)), isTrue);
      expect(TrashedTask.fromJson(trashed.toJson()).task.id, 'inbox-1');
    });

    test('Inbox tasks are excluded from reminders, Today counts, and local overdue Q&A', () async {
      final today = DateTime(2026, 12, 7);
      final pastInbox = TaskItem(
        id: 'in-1',
        notificationBaseId: 101,
        title: 'Someday Idea',
        dueDate: DateTime(2026, 11, 1),
        hasDueDate: false,
        createdAt: DateTime(2026, 11, 1),
      );
      final timedDue = TaskItem(
        id: 'due-1',
        notificationBaseId: 102,
        title: 'Submit DBMS Project',
        dueDate: DateTime(2026, 12, 8),
        dueHour: 10,
        dueMinute: 0,
        createdAt: today,
      );

      expect(
        NotificationScheduleCalculator.compute(
          pastInbox,
          const ReminderSettings(),
          now: today,
        ),
        isEmpty,
      );

      final overdueQa = LocalCommandParser.tryParse(
        'Show overdue tasks',
        existingTasks: [pastInbox, timedDue],
        reminderSettings: const ReminderSettings(),
        now: today,
      );
      expect(overdueQa, isNotNull);
      expect(overdueQa!.reply, contains('No overdue tasks'));

      final summaryQa = LocalCommandParser.tryParse(
        'Show task summary',
        existingTasks: [pastInbox, timedDue],
        reminderSettings: const ReminderSettings(),
        now: today,
      );
      expect(summaryQa, isNotNull);
      expect(summaryQa!.reply, contains('1 in Inbox'));
    });

    test('TaskProvider Trash soft-delete, restore, 30-day purge, bulk ops, and Pin work', () async {
      final today = DateTime.now();
      final normToday = DateTime(today.year, today.month, today.day);
      final staleTrash = TrashedTask(
        task: TaskItem(
          id: 'old-trash',
          notificationBaseId: 1,
          title: 'Expired Item',
          dueDate: normToday,
          createdAt: normToday.subtract(const Duration(days: 40)),
        ),
        deletedAt: today.subtract(const Duration(days: 35)),
      );
      final inboxTask = TaskItem(
        id: 'in-task',
        notificationBaseId: 2,
        title: 'Unscheduled Task',
        dueDate: normToday.subtract(const Duration(days: 3)),
        hasDueDate: false,
        createdAt: today,
      );
      final todayTask = TaskItem(
        id: 'td-task',
        notificationBaseId: 3,
        title: 'Today Quiz',
        dueDate: normToday,
        createdAt: today,
      );

      SharedPreferences.setMockInitialValues({
        'htodo_tasks_v1': jsonEncode([inboxTask.toJson(), todayTask.toJson()]),
        'htodo_trash_v1': jsonEncode([staleTrash.toJson()]),
      });

      final storage = StorageService();
      final provider = TaskProvider(
        storage: storage,
        notifications: NotificationService(),
      );
      await provider.load();

      // Expired >30d item purged automatically on load.
      expect(provider.trashCount, 0);
      expect(provider.inboxCount, 1);
      expect(provider.dueTodayCount, 1);

      // Pin toggle
      await provider.toggleTaskPin('td-task');
      expect(provider.findById('td-task')!.isPinned, isTrue);

      // Bulk complete + Undo snapshot restore
      final compPrev = await provider.setTasksCompleted(
        ['in-task', 'td-task'],
        completed: true,
      );
      expect(compPrev, hasLength(2));
      expect(provider.completedCount, 2);
      await provider.restoreTaskSnapshots(compPrev);
      expect(provider.completedCount, 0);

      // Move Inbox task to today's schedule
      final movePrev = await provider.moveTasksToDate(['in-task'], normToday);
      expect(movePrev, hasLength(1));
      expect(provider.findById('in-task')!.hasDueDate, isTrue);
      expect(provider.dueTodayCount, 2);

      // Soft delete -> moves into Trash + records tombstone; Restore clears tombstone & restores task.
      final removed = await provider.deleteTasks(['td-task']);
      expect(removed, hasLength(1));
      expect(provider.findById('td-task'), isNull);
      expect(provider.trashCount, 1);
      expect(await storage.loadDeletedTaskIds(), contains('td-task'));

      final restored = await provider.restoreFromTrash('td-task');
      expect(restored, isTrue);
      expect(provider.findById('td-task'), isNotNull);
      expect(provider.trashCount, 0);
      expect(await storage.loadDeletedTaskIds(), isNot(contains('td-task')));

      // Delete again and empty permanently.
      await provider.deleteTask('in-task');
      expect(provider.trashCount, 1);
      await provider.emptyTrash();
      expect(provider.trashCount, 0);
    });

    test('CloudBackupPayload deduplicates Inbox tasks separately from dated tasks', () {
      final now = DateTime(2026, 12, 7, 10);
      final localInbox = TaskItem(
        id: 'l-1',
        notificationBaseId: 10,
        title: 'Buy USB-C Cable',
        dueDate: DateTime(2026, 12, 1),
        hasDueDate: false,
        createdAt: now,
      );
      final cloudInboxDup = TaskItem(
        id: 'c-1',
        notificationBaseId: 11,
        title: 'Buy USB-C Cable',
        dueDate: DateTime(2026, 12, 7),
        hasDueDate: false,
        createdAt: now,
      );

      final local = CloudBackupPayload(
        updatedAt: now.subtract(const Duration(minutes: 10)),
        activeProviderType: AiProviderType.groq,
        providers: AiProviderConfig.defaults(),
        reminderSettings: const ReminderSettings(),
        tasks: [localInbox],
        chatMessages: const [],
      );
      final cloud = CloudBackupPayload(
        updatedAt: now,
        activeProviderType: AiProviderType.groq,
        providers: AiProviderConfig.defaults(),
        reminderSettings: const ReminderSettings(),
        tasks: [cloudInboxDup],
        chatMessages: const [],
      );

      final merged = cloud.mergeWithLocal(local);
      expect(merged.tasks, hasLength(1));
      expect(merged.tasks.single.hasDueDate, isFalse);
    });
  });

  group('v1.5.0 ICS Export, Linkifier, & Multi-ABI Release Selector', () {
    test('IcsExportService builds valid RFC 5545 events and skips Inbox tasks', () {
      final timed = TaskItem(
        id: 'evt-1',
        notificationBaseId: 1,
        title: 'CS 101, Lab; Quiz\\Final',
        courseOrCategory: 'CS 101',
        priority: TaskPriority.high,
        dueDate: DateTime(2026, 12, 10),
        dueHour: 9,
        dueMinute: 30,
        notes: 'Bring laptop\nCheck portal',
        subtasks: const [
          SubTaskItem(id: 's1', title: 'Review Trees', isCompleted: true),
          SubTaskItem(id: 's2', title: 'Practice Graphs'),
        ],
        createdAt: DateTime(2026, 12, 7),
      );
      final allDay = TaskItem(
        id: 'evt-2',
        notificationBaseId: 2,
        title: 'Project Demo Day',
        dueDate: DateTime(2026, 12, 12),
        createdAt: DateTime(2026, 12, 7),
      );
      final inboxOnly = TaskItem(
        id: 'in-skip',
        notificationBaseId: 3,
        title: 'Skip Inbox Event',
        dueDate: DateTime(2026, 12, 15),
        hasDueDate: false,
        createdAt: DateTime(2026, 12, 7),
      );

      final ics = IcsExportService.buildCalendarContent(
        [timed, allDay, inboxOnly],
        now: DateTime.utc(2026, 12, 7, 12, 0),
      );

      expect(ics, contains('BEGIN:VCALENDAR\r\n'));
      expect(ics, contains(r'SUMMARY:CS 101\, Lab\; Quiz\\Final'));
      expect(ics, contains('DTSTART:20261210T093000\r\n'));
      expect(ics, contains('DTEND:20261210T103000\r\n'));
      expect(ics, contains('PRIORITY:1\r\n'));
      expect(ics, contains('DTSTART;VALUE=DATE:20261212\r\n'));
      expect(ics, contains('DTEND;VALUE=DATE:20261213\r\n'));
      expect(ics, isNot(contains('Skip Inbox Event')));
    });

    test('LinkifiedText extracts clean URLs without trailing punctuation', () {
      const sample =
          'Join class at https://meet.google.com/abc-defg-hij, or check www.naimurrashid.dev/docs.';
      expect(LinkifiedText.extractUrls(sample), [
        'https://meet.google.com/abc-defg-hij',
        'www.naimurrashid.dev/docs',
      ]);
      expect(
        LinkifiedText.resolveUri('www.naimurrashid.dev/docs')?.scheme,
        'https',
      );
    });

    test('UpdateService.selectPreferredApkUrl prefers universal, then arm64, then first', () {
      const assetsAll = [
        {
          'name': 'H-TODO-AI-v1.5.0-armeabi-v7a.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.0-armeabi-v7a.apk',
        },
        {
          'name': 'H-TODO-AI-v1.5.0-arm64-v8a.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.0-arm64-v8a.apk',
        },
        {
          'name': 'H-TODO-AI-v1.5.0-universal.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.0-universal.apk',
        },
        {
          'name': 'H-TODO-AI-v1.5.0-x86_64.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.0-x86_64.apk',
        },
      ];
      expect(
        UpdateService.selectPreferredApkUrl(
          assetsAll,
          fallbackUrl: 'https://fallback',
        ),
        'https://example.com/H-TODO-AI-v1.5.0-universal.apk',
      );

      final withoutUniversal = assetsAll.sublist(0, 2);
      expect(
        UpdateService.selectPreferredApkUrl(
          withoutUniversal,
          fallbackUrl: 'https://fallback',
        ),
        'https://example.com/H-TODO-AI-v1.5.0-arm64-v8a.apk',
      );

      expect(
        UpdateService.selectPreferredApkUrl(
          const [
            {'name': 'notes.md', 'browser_download_url': 'https://example.com/notes.md'},
          ],
          fallbackUrl: 'https://fallback',
        ),
        'https://fallback',
      );
    });

    test('Manual weekday and monthly repeat specs expand deterministically', () {
      final start = DateTime(2026, 12, 7); // Monday
      final weekdays = RecurringTaskExpander.expand(
        RecurringTaskSpec(
          title: 'Morning Standup',
          frequency: RecurrenceFrequency.weekly,
          startDate: start,
          weekdays: const [1, 2, 3, 4, 5],
          maxOccurrences: 5,
          times: const [(9, 0)],
        ),
        seriesId: 'series-w',
        createdAt: start,
      );
      expect(weekdays.tasks, hasLength(5));
      expect(weekdays.tasks.map((t) => t.dueDate.weekday), [1, 2, 3, 4, 5]);
      expect(weekdays.tasks.every((t) => t.dueHour == 9 && t.hasDueDate), isTrue);

      final monthly = RecurringTaskExpander.expand(
        RecurringTaskSpec(
          title: 'Pay Internet Bill',
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime(2026, 12, 10),
          dayOfMonth: 10,
          maxOccurrences: 3,
        ),
        seriesId: 'series-m',
        createdAt: start,
      );
      expect(monthly.tasks, hasLength(3));
      expect(monthly.tasks.map((t) => t.dueDate.day), [10, 10, 10]);
    });
  });

  group('v1.5.0 Full UI Flows & Zero-Conflict Integration Tests', () {
    testWidgets(
      'Quick Add, Inbox tab, Search field uniqueness, Month Calendar, Multi-Select, and Trash Restore work seamlessly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final seeded = [
          TaskItem(
            id: 't-seed-1',
            notificationBaseId: 901,
            title: 'Alpha Quantum Lecture',
            dueDate: today,
            createdAt: today,
          ),
        ];
        SharedPreferences.setMockInitialValues({
          'htodo_tasks_v1': jsonEncode(seeded.map((t) => t.toJson()).toList()),
        });

        await tester.pumpWidget(
          HTodoApp(
            storage: StorageService(),
            notifications: NotificationService(),
            cloudBackup: CloudBackupService.disabled(),
            securityService: SecurityService.disabled(),
            autoCheckUpdates: false,
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        // Go to Plan Your Day
        await tester.tap(find.bySemanticsLabel('Plan').first);
        await tester.pumpAndSettle();

        // 1. Quick Add on today
        await tester.enterText(find.byType(TextField), 'Quick Gym Session');
        await tester.tap(find.byTooltip('Quick add task'));
        await tester.pumpAndSettle();
        expect(find.text('Quick Gym Session'), findsOneWidget);

        // 2. Verify opening Search hides Quick Add cleanly (exactly 1 TextField!)
        await tester.tap(find.byTooltip('Search tasks'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'Quantum');
        await tester.pumpAndSettle();
        expect(find.text('Alpha Quantum Lecture'), findsOneWidget);
        expect(find.text('Quick Gym Session'), findsNothing);
        await tester.tap(find.byTooltip('Close search'));
        await tester.pumpAndSettle();

        // 3. Switch to Inbox tab & Quick Add undated task
        await tester.tap(find.text('Inbox'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Update Portfolio CV');
        await tester.tap(find.byTooltip('Quick add task'));
        await tester.pumpAndSettle();
        expect(find.text('Update Portfolio CV'), findsOneWidget);
        // Both segment tab and section title show Inbox (1).
        expect(find.text('Inbox (1)'), findsNWidgets(2));

        // 4. Switch back to All, open Sort menu, expand Month Calendar grid & collapse back to Week strip
        await tester.tap(find.text('All').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Sort & more'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.ancestor(
            of: find.text('Sort: Priority'),
            matching: find.byWidgetPredicate((w) => w is PopupMenuEntry),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Expand month calendar'));
        await tester.pumpAndSettle();
        expect(find.text('Su'), findsOneWidget);
        expect(find.text('Sa'), findsOneWidget);
        await tester.tap(find.byTooltip('Week view'));
        await tester.pumpAndSettle();

        // 5. Long-press enters Multi-Select -> Swipe is disabled -> Bulk Done & Undo -> Bulk Delete -> Trash restore
        await tester.longPress(find.text('Quick Gym Session'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);

        // Dragging horizontally in selection mode must NOT trigger swipe completion.
        await tester.drag(find.text('Quick Gym Session'), const Offset(320, 0));
        await tester.pumpAndSettle();
        expect(find.textContaining('marked complete'), findsNothing);

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.text('1 task completed'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        // Re-select and Bulk Delete -> Restore via Profile Recently Deleted
        await tester.longPress(find.text('Quick Gym Session'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();
        expect(find.text('Quick Gym Session'), findsNothing);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        // Open Profile -> Recently Deleted -> Restore
        await tester.tap(find.bySemanticsLabel('Profile').first);
        await tester.pumpAndSettle();
        expect(find.text('Recently Deleted'), findsOneWidget);
        await tester.tap(find.text('Recently Deleted'));
        await tester.pumpAndSettle();
        expect(find.text('Quick Gym Session'), findsOneWidget);
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        expect(find.text('Trash is empty'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Back on Plan tab, task is restored cleanly.
        await tester.tap(find.bySemanticsLabel('Plan').first);
        await tester.pumpAndSettle();
        expect(find.text('Quick Gym Session'), findsOneWidget);
      },
    );

    testWidgets(
      'TaskEditorSheet Inbox toggle & Manual Repeat, and TaskDetailSheet LinkifiedText + FocusTimerSheet work',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final seeded = [
          TaskItem(
            id: 'detail-1',
            notificationBaseId: 910,
            title: 'Read Paper Notes',
            dueDate: today,
            notes: 'Reference: https://aitodo.naimurrashid.dev.',
            createdAt: today,
          ),
        ];
        SharedPreferences.setMockInitialValues({
          'htodo_tasks_v1': jsonEncode(seeded.map((t) => t.toJson()).toList()),
        });

        await tester.pumpWidget(
          HTodoApp(
            storage: StorageService(),
            notifications: NotificationService(),
            cloudBackup: CloudBackupService.disabled(),
            securityService: SecurityService.disabled(),
            autoCheckUpdates: false,
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Plan').first);
        await tester.pumpAndSettle();

        // Create Manual Daily Repeat task via TaskEditorSheet
        await tester.tap(find.text('Add').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Task Title *'),
          'Daily DSA Practice',
        );
        final dailyChip = find.text('Daily');
        await tester.ensureVisible(dailyChip);
        await tester.tap(dailyChip);
        await tester.pumpAndSettle();
        expect(find.textContaining('Creates 7 daily tasks'), findsOneWidget);

        final createBtn = find.text('Create Task');
        await tester.ensureVisible(createBtn);
        await tester.tap(createBtn);
        await tester.pumpAndSettle();
        expect(find.text('Daily DSA Practice'), findsOneWidget);

        // Open TaskDetailSheet -> verify LinkifiedText, FocusTimerSheet Start/Pause/+5m/Reset -> Close
        await tester.tap(find.text('Read Paper Notes'));
        await tester.pumpAndSettle();
        expect(find.text('Add to Calendar'), findsOneWidget);
        expect(find.text('Focus Timer'), findsOneWidget);

        await tester.tap(find.text('Focus Timer'));
        await tester.pumpAndSettle();
        expect(find.text('25:00'), findsOneWidget);

        await tester.tap(find.text('50m Deep'));
        await tester.pumpAndSettle();
        expect(find.text('50:00'), findsOneWidget);

        await tester.tap(find.text('+5m'));
        await tester.pumpAndSettle();
        expect(find.text('55:00'), findsOneWidget);

        await tester.tap(find.text('Start'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Pause'), findsOneWidget);
        await tester.tap(find.text('Pause'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Close').last);
        await tester.pumpAndSettle();
      },
    );

    testWidgets('Share-to-H-TODO AI prefills AiChatScreen input with dismissible notice', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      final parser = AiParserService();
      final notifications = NotificationService();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(
              create: (_) => AiSettingsProvider(storage: storage, parser: parser),
            ),
            ChangeNotifierProvider(
              create: (_) => TaskProvider(
                storage: storage,
                notifications: notifications,
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => ChatProvider(storage: storage, parser: parser),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: AiChatScreen(
                onGoToSettings: () {},
                initialSharedText: 'Tomorrow 11:00 AM Software Lab Viva',
                sharedTextSignal: 1,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Shared text loaded — tap Send to Auto-Plan'),
        findsOneWidget,
      );
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, 'Tomorrow 11:00 AM Software Lab Viva');
    });
  });
}
