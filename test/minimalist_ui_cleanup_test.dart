import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:h_todo_ai/app.dart';
import 'package:h_todo_ai/models/ai_provider_config.dart';
import 'package:h_todo_ai/models/task_item.dart';
import 'package:h_todo_ai/providers/ai_settings_provider.dart';
import 'package:h_todo_ai/providers/chat_provider.dart';
import 'package:h_todo_ai/providers/security_provider.dart';
import 'package:h_todo_ai/providers/task_provider.dart';
import 'package:h_todo_ai/screens/ai_chat_screen.dart';
import 'package:h_todo_ai/services/ai_parser_service.dart';
import 'package:h_todo_ai/services/cloud_backup_service.dart';
import 'package:h_todo_ai/services/local_command_parser.dart';
import 'package:h_todo_ai/services/notification_service.dart';
import 'package:h_todo_ai/services/security_service.dart';
import 'package:h_todo_ai/services/storage_service.dart';
import 'package:h_todo_ai/theme/app_theme.dart';
import 'package:h_todo_ai/widgets/task_card.dart';
import 'package:h_todo_ai/widgets/task_editor_sheet.dart';
import 'package:h_todo_ai/widgets/task_swipe_feedback.dart';

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    TaskSwipeFeedback.dismissActive();
  });

  testWidgets(
    'TaskEditorSheet keeps single top-right pin and collapses 21 types to 7 core chips + More/Less',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      final taskProvider = TaskProvider(
        storage: storage,
        notifications: NotificationService(),
      );
      await taskProvider.load();
      final aiSettings = AiSettingsProvider(storage: storage);
      await aiSettings.load();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: taskProvider),
            ChangeNotifierProvider.value(value: aiSettings),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => TaskEditorSheet.show(context),
                    child: const Text('Open New'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open New'));
      await tester.pumpAndSettle();

      // Single top-right pin icon, no duplicate 'Pin to top' chip text.
      expect(find.byTooltip('Pin to top'), findsOneWidget);
      expect(find.text('Pin to top'), findsNothing);

      // 7 core types visible, extended types like 'Bank' hidden initially.
      expect(find.text('Task'), findsOneWidget);
      expect(find.text('Study'), findsOneWidget);
      expect(find.text('Work'), findsOneWidget);
      expect(find.text('Bank'), findsNothing);
      expect(find.text('More'), findsOneWidget);

      await tester.ensureVisible(find.text('More'));
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      expect(find.text('Bank'), findsOneWidget);
      expect(find.text('Less'), findsOneWidget);
      expect(find.text('More'), findsNothing);

      await tester.ensureVisible(find.text('Less'));
      await tester.tap(find.text('Less'));
      await tester.pumpAndSettle();

      expect(find.text('Bank'), findsNothing);
      expect(find.text('More'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Close'));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Editing an extended-type task (Bank) auto-expands so 'Bank' is shown.
      final now = DateTime.now();
      final bankTask = TaskItem(
        id: 'bank-1',
        notificationBaseId: 77,
        title: 'Deposit Check',
        type: TaskType.bank,
        dueDate: DateTime(now.year, now.month, now.day),
        createdAt: now,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: taskProvider),
            ChangeNotifierProvider.value(value: aiSettings),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: TaskEditorSheet(existing: bankTask),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bank'), findsOneWidget);
      expect(find.text('Less'), findsOneWidget);
    },
  );

  testWidgets(
    'TaskCard hides chevron when empty and omits Details & Focus when expanded',
    (WidgetTester tester) async {
      final now = DateTime.now();
      final plainTask = TaskItem(
        id: 'plain-1',
        notificationBaseId: 101,
        title: 'Buy Groceries',
        dueDate: now,
        createdAt: now,
      );
      final richTask = TaskItem(
        id: 'rich-1',
        notificationBaseId: 102,
        title: 'Prepare Slides',
        notes: 'Include architecture diagram',
        subtasks: const [
          SubTaskItem(id: 'sub-1', title: 'Export charts'),
        ],
        dueDate: now,
        createdAt: now,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                TaskCard(
                  task: plainTask,
                  onToggleComplete: () {},
                  onTogglePin: () {},
                  onDelete: () {},
                  onTap: () {},
                ),
                TaskCard(
                  task: richTask,
                  onToggleComplete: () {},
                  onTogglePin: () {},
                  onDelete: () {},
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only the rich task renders an expand chevron.
      expect(find.byTooltip('Drop down'), findsOneWidget);
      expect(find.bySemanticsLabel('Expand Buy Groceries details'), findsNothing);
      expect(
        find.bySemanticsLabel('Expand Prepare Slides details'),
        findsOneWidget,
      );

      await tester.tap(find.bySemanticsLabel('Expand Prepare Slides details'));
      await tester.pumpAndSettle();

      expect(find.text('Include architecture diagram'), findsOneWidget);
      expect(find.text('Export charts'), findsOneWidget);
      expect(find.text('Details'), findsNothing);
      expect(find.text('Focus'), findsNothing);
      expect(find.text('Pin'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    },
  );

  testWidgets(
    'Overview, Plan, and Settings remove duplicate controls while preserving core flows',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final seeded = [
        TaskItem(
          id: 'today-1',
          notificationBaseId: 301,
          title: 'Submit Lab Report',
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

      // Overview: calm header with Today's date, no avatar/theme toggle/filter chips.
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text(DateFormat('EEEE, d MMM').format(today)), findsOneWidget);
      expect(find.bySemanticsLabel('Open Profile & Settings'), findsNothing);
      expect(find.byTooltip('Switch to Dark theme'), findsNothing);

      // Plan Your Day: no redundant 'Auto-Plan' pill button in Agenda header.
      await tester.tap(find.bySemanticsLabel('Plan').first);
      await tester.pumpAndSettle();
      expect(find.text('Agenda'), findsOneWidget);
      expect(find.text('Auto-Plan'), findsNothing);
      expect(find.text('Add'), findsOneWidget);

      // Profile: enable PIN via SecurityProvider (staying unlocked) and check lock button deduplication.
      await tester.tap(find.bySemanticsLabel('Profile').first);
      await tester.pumpAndSettle();

      final secProvider = Provider.of<SecurityProvider>(
        tester.element(find.text('Privacy & App Lock')),
        listen: false,
      );
      await secProvider.enablePin('4321');
      await tester.pumpAndSettle();

      expect(find.byTooltip('Lock app now'), findsNothing);
      await tester.tap(find.text('Privacy & App Lock'));
      await tester.pumpAndSettle();
      expect(find.text('Lock Now'), findsOneWidget);

      // Collapse Privacy and open Reminders -> inline Preview + Send Test Notification, no System Sound.
      await tester.tap(find.text('Privacy & App Lock'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reminders'));
      await tester.pumpAndSettle();

      expect(find.text('Preview'), findsOneWidget);
      expect(find.text('Send Test Notification'), findsOneWidget);
      expect(find.text('System Sound'), findsNothing);
    },
  );

  testWidgets(
    'AiChatScreen starts with presets hidden, expands 6 presets, and unifies Undo popup',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      final taskProvider = TaskProvider(
        storage: storage,
        notifications: NotificationService(),
      );
      await taskProvider.load();
      await taskProvider.addTask(
        TaskItem(
          id: 'del-1',
          notificationBaseId: 401,
          title: 'Evening Walk',
          dueDate: DateTime(2026, 12, 15),
          createdAt: DateTime(2026, 12, 14),
        ),
      );

      final aiSettings = AiSettingsProvider(storage: storage);
      await aiSettings.load();
      await aiSettings.setActiveProvider(AiProviderType.groq);
      await aiSettings.updateProviderConfig(
        aiSettings.providers[AiProviderType.groq]!
            .copyWith(apiKey: 'gsk-test-minimalist-cleanup'),
      );

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'reply': 'Removed Evening Walk.',
                    'offTopic': false,
                    'referencedTaskIds': [],
                    'actions': [
                      {'type': 'delete', 'taskId': 'del-1'},
                    ],
                  }),
                },
              },
            ],
          }),
          200,
        );
      });

      final chatProvider = ChatProvider(
        storage: storage,
        parser: AiParserService(client: mockClient),
      );
      await chatProvider.load();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: aiSettings),
            ChangeNotifierProvider.value(value: taskProvider),
            ChangeNotifierProvider.value(value: chatProvider),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: AiChatScreen(onGoToSettings: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Presets collapsed by default; LocalCommandParser.presets trimmed to 6 core presets.
      expect(LocalCommandParser.presets, hasLength(6));
      expect(find.byTooltip('Show quick presets'), findsOneWidget);
      expect(find.text('Quick Task'), findsNothing);

      await tester.tap(find.byTooltip('Show quick presets'));
      await tester.pumpAndSettle();

      final horizontalPresetList = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
      );
      for (final preset in LocalCommandParser.presets) {
        final presetFinder = find.text(preset.label);
        if (presetFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            presetFinder,
            120,
            scrollable: horizontalPresetList,
          );
          await tester.pumpAndSettle();
        }
        expect(presetFinder, findsOneWidget);
      }

      // Send AI delete command -> verify unified TaskSwipeFeedback Undo popup restores cleanly.
      await tester.enterText(find.byType(TextField), 'Delete Evening Walk');
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();

      expect(taskProvider.findById('del-1'), isNull);
      expect(find.text('Removed "Evening Walk"'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(taskProvider.findById('del-1'), isNotNull);
      expect(find.text('Removed "Evening Walk"'), findsNothing);
    },
  );
}
