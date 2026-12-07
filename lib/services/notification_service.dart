import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/reminder_settings.dart';
import '../models/task_item.dart';
import 'home_widget_service.dart';
import 'storage_service.dart';

/// Background action entry point invoked by Android when tapping `Mark Done`
/// or `Snooze 1h` directly from a notification while the app is closed.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse details) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final service = NotificationService();
  await service.handleNotificationAction(details);
}

/// Immutable description of one scheduled reminder for a task.
@immutable
class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.isDayBefore,
    this.isCustomTime = false,
  });

  final int id;
  final DateTime scheduledAt;
  final String title;
  final String body;
  final bool isDayBefore;
  final bool isCustomTime;
}

/// Pure, deterministic reminder calculator (testable without platform plugins).
abstract final class NotificationScheduleCalculator {
  static const int maxScheduledAlarms = 99;

  static DateTime? _effectiveFutureTime(DateTime target, DateTime refNow) {
    if (target.isAfter(refNow)) return target;
    final elapsed = refNow.difference(target);
    if (!elapsed.isNegative &&
        elapsed.inSeconds < 60 &&
        target.year == refNow.year &&
        target.month == refNow.month &&
        target.day == refNow.day &&
        target.hour == refNow.hour &&
        target.minute == refNow.minute) {
      return refNow.add(const Duration(seconds: 5));
    }
    return null;
  }

  static List<ScheduledReminder> compute(
    TaskItem task,
    ReminderSettings settings, {
    DateTime? now,
  }) {
    if (!settings.enabled || task.isCompleted || !task.hasDueDate) {
      return const [];
    }

    final refNow = now ?? DateTime.now();
    final safeBase = task.notificationBaseId & 0x0FFFFFFF;
    final dueDay = DateTime(
      task.dueDate.year,
      task.dueDate.month,
      task.dueDate.day,
    );

    final coursePrefix = task.courseOrCategory.trim().isNotEmpty
        ? '${task.courseOrCategory.trim()} • '
        : '';

    if (task.hasDueTime) {
      final taskTimeTarget = DateTime(
        dueDay.year,
        dueDay.month,
        dueDay.day,
        task.dueHour!,
        task.dueMinute!,
      );
      final effectiveTaskTime = _effectiveFutureTime(taskTimeTarget, refNow);
      if (effectiveTaskTime == null) {
        return const [];
      }
      return [
        ScheduledReminder(
          id: safeBase * 3 + 2,
          scheduledAt: effectiveTaskTime,
          title: 'Reminder: ${task.title}',
          body: '${coursePrefix}Scheduled for ${task.formattedDueTime}.',
          isDayBefore: false,
          isCustomTime: true,
        ),
      ];
    }

    final reminders = <ScheduledReminder>[];

    final dayBeforeDate = dueDay.subtract(const Duration(days: 1));
    final dayBeforeTarget = DateTime(
      dayBeforeDate.year,
      dayBeforeDate.month,
      dayBeforeDate.day,
      settings.dayBeforeHour,
      settings.dayBeforeMinute,
    );
    final effectiveDayBefore = _effectiveFutureTime(dayBeforeTarget, refNow);
    if (effectiveDayBefore != null) {
      reminders.add(
        ScheduledReminder(
          id: safeBase * 3,
          scheduledAt: effectiveDayBefore,
          title: 'Upcoming tomorrow: ${task.title}',
          body: '${coursePrefix}Due tomorrow.',
          isDayBefore: true,
        ),
      );
    }

    final endOfDayTarget = DateTime(
      dueDay.year,
      dueDay.month,
      dueDay.day,
      settings.endOfDayHour,
      settings.endOfDayMinute,
    );
    final effectiveEndOfDay = _effectiveFutureTime(endOfDayTarget, refNow);
    if (effectiveEndOfDay != null) {
      reminders.add(
        ScheduledReminder(
          id: safeBase * 3 + 1,
          scheduledAt: effectiveEndOfDay,
          title: 'Mark task complete: ${task.title}',
          body:
              '${coursePrefix}End-of-day check-in — tap to cross off if done.',
          isDayBefore: false,
        ),
      );
    }

    return reminders;
  }

  /// Selects up to [maxAlarms] soonest upcoming reminders across all uncompleted tasks.
  static List<({ScheduledReminder reminder, String taskId})>
      computeRollingWindow(
    List<TaskItem> tasks,
    ReminderSettings settings, {
    DateTime? now,
    int maxAlarms = maxScheduledAlarms,
  }) {
    if (!settings.enabled || maxAlarms <= 0) {
      return const [];
    }
    final refNow = now ?? DateTime.now();
    final entries = <({ScheduledReminder reminder, String taskId})>[];
    for (final task in tasks) {
      if (task.isCompleted) continue;
      final computed = compute(task, settings, now: refNow);
      for (final reminder in computed) {
        entries.add((reminder: reminder, taskId: task.id));
      }
    }
    entries.sort((a, b) {
      final timeCmp = a.reminder.scheduledAt.compareTo(b.reminder.scheduledAt);
      if (timeCmp != 0) return timeCmp;
      return a.reminder.id.compareTo(b.reminder.id);
    });
    if (entries.length <= maxAlarms) return entries;
    return entries.sublist(0, maxAlarms);
  }
}

/// Coordinates exact Android/iOS local notifications with a 99-alarm rolling window.
class NotificationService {
  NotificationService({
    FlutterLocalNotificationsPlugin? plugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const int maxScheduledAlarms =
      NotificationScheduleCalculator.maxScheduledAlarms;
  static const String actionMarkDone = 'mark_done';
  static const String actionSnooze1h = 'snooze_1h';

  static const _channelIdDefault = 'htodo_reminders_v2';
  static const _channelIdChime = 'htodo_reminders_chime_v1';
  static const _channelIdBell = 'htodo_reminders_bell_v1';
  static const _channelIdPulse = 'htodo_reminders_pulse_v1';
  static const _channelIdSilent = 'htodo_reminders_silent_v1';

  static const _updateChannelId = 'htodo_app_updates_v1';
  static const _updateChannelName = 'App Updates';
  static const _updateChannelDescription =
      'One-time alerts when a newer H-TODO AI version is available';
  static const int _updateNotificationId = 999001;
  static const String updatePayload = 'app_update';
  static const int _focusCompleteNotificationId = 999996;
  static const int _previewNotificationId = 999997;
  static const int _testScheduledId = 999998;
  static const int _testInstantId = 999999;

  static ({
    String id,
    String name,
    String description,
    Importance importance,
    bool playSound,
    String? rawResource,
  }) _channelSpec(String soundId) {
    switch (ReminderSettings.normalizeSoundId(soundId)) {
      case 'chime':
        return (
          id: _channelIdChime,
          name: 'Reminders (Chime)',
          description: 'Task alerts with warm two-note chime tone',
          importance: Importance.max,
          playSound: true,
          rawResource: 'htodo_chime',
        );
      case 'bell':
        return (
          id: _channelIdBell,
          name: 'Reminders (Bell)',
          description: 'Task alerts with crisp glass bell tone',
          importance: Importance.max,
          playSound: true,
          rawResource: 'htodo_bell',
        );
      case 'pulse':
        return (
          id: _channelIdPulse,
          name: 'Reminders (Pulse)',
          description: 'Task alerts with three-tap pulse tone',
          importance: Importance.max,
          playSound: true,
          rawResource: 'htodo_pulse',
        );
      case 'silent':
        return (
          id: _channelIdSilent,
          name: 'Reminders (Silent)',
          description: 'Visual banner and vibration alerts without sound',
          importance: Importance.high,
          playSound: false,
          rawResource: null,
        );
      default:
        return (
          id: _channelIdDefault,
          name: 'Schedule Reminders',
          description:
              'Day-before alerts, task deadline alerts, and end-of-day check-ins',
          importance: Importance.max,
          playSound: true,
          rawResource: null,
        );
    }
  }

  /// Returns the Android notification channel ID mapped to [soundId].
  static String channelIdForSound(String soundId) => _channelSpec(soundId).id;

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  bool _tzInitialized = false;
  bool _platformReady = false;
  Future<void>? _initFuture;
  bool _permissionRequestInFlight = false;
  String? _lastScheduledSignature;
  String _activeSoundId = 'default';
  void Function(String? payload)? _onNotificationTap;
  VoidCallback? _onTasksMutated;
  String? _pendingLaunchPayload;

  void setOnNotificationTap(void Function(String? payload)? handler) {
    _onNotificationTap = handler;
    final pending = _pendingLaunchPayload;
    if (handler != null && pending != null) {
      _pendingLaunchPayload = null;
      handler(pending);
    }
  }

  void setOnTasksMutated(VoidCallback? callback) {
    _onTasksMutated = callback;
  }

  void _handleNotificationPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    final handler = _onNotificationTap;
    if (handler != null) {
      handler(payload);
    } else {
      _pendingLaunchPayload = payload;
    }
  }

  bool get _supportsPlatformScheduling {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  Future<void> init() {
    if (_initialized) return Future.value();
    return _initFuture ??= _performInit();
  }

  Future<void> _performInit() async {
    _initTimezone();

    if (!_supportsPlatformScheduling) {
      _initialized = true;
      return;
    }

    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const settings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
      );

      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (details) async {
          final handled = await handleNotificationAction(details);
          if (!handled) {
            _handleNotificationPayload(details.payload);
          }
        },
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );
      _platformReady = true;

      try {
        final launchDetails = await _plugin.getNotificationAppLaunchDetails();
        if (launchDetails?.didNotificationLaunchApp == true &&
            launchDetails?.notificationResponse != null) {
          final resp = launchDetails!.notificationResponse!;
          final handled = await handleNotificationAction(resp);
          if (!handled) {
            _handleNotificationPayload(resp.payload);
          }
        }
      } catch (_) {}
    } catch (e) {
      _platformReady = false;
      debugPrint('NotificationService.init warning: $e');
    } finally {
      _initialized = true;
    }

    if (!_platformReady || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      for (final option in ReminderSettings.soundOptions) {
        final spec = _channelSpec(option.id);
        await androidImpl?.createNotificationChannel(
          AndroidNotificationChannel(
            spec.id,
            spec.name,
            description: spec.description,
            importance: spec.importance,
            playSound: spec.playSound,
            sound: spec.rawResource == null
                ? null
                : RawResourceAndroidNotificationSound(spec.rawResource!),
            enableVibration: true,
          ),
        );
      }
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _updateChannelId,
          _updateChannelName,
          description: _updateChannelDescription,
          importance: Importance.defaultImportance,
          playSound: true,
        ),
      );
    } catch (e) {
      debugPrint('NotificationService channel warning: $e');
    }

    await _requestAndroidPermissions(requestExactAlarm: false);
  }

  Future<void> _requestAndroidPermissions({
    required bool requestExactAlarm,
  }) async {
    if (!_platformReady ||
        defaultTargetPlatform != TargetPlatform.android ||
        _permissionRequestInFlight) {
      return;
    }
    _permissionRequestInFlight = true;
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl == null) return;
      await androidImpl.requestNotificationsPermission();
      if (requestExactAlarm) {
        final canExact = await androidImpl.canScheduleExactNotifications();
        if (canExact == false) {
          await androidImpl.requestExactAlarmsPermission();
        }
      }
    } catch (e) {
      debugPrint('NotificationService permission warning: $e');
    } finally {
      _permissionRequestInFlight = false;
    }
  }

  void _initTimezone() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    final localLocation = _resolveLocalLocation(DateTime.now());
    tz.setLocalLocation(localLocation);
    _tzInitialized = true;
  }

  tz.Location _resolveLocalLocation(DateTime now) {
    final offsetMs = now.timeZoneOffset.inMilliseconds;
    // Check common matching zone first (e.g., Asia/Dhaka for +06:00).
    if (offsetMs == const Duration(hours: 6).inMilliseconds &&
        tz.timeZoneDatabase.locations.containsKey('Asia/Dhaka')) {
      return tz.getLocation('Asia/Dhaka');
    }

    for (final entry in tz.timeZoneDatabase.locations.entries) {
      final zoneOffset = entry.value.currentTimeZone.offset;
      if (zoneOffset == offsetMs && !entry.key.startsWith('Etc/')) {
        return entry.value;
      }
    }
    for (final entry in tz.timeZoneDatabase.locations.entries) {
      final zoneOffset = entry.value.currentTimeZone.offset;
      if (zoneOffset == offsetMs) {
        return entry.value;
      }
    }
    return tz.UTC;
  }

  tz.TZDateTime _toLocalTz(DateTime dt) {
    return tz.TZDateTime(
      tz.local,
      dt.year,
      dt.month,
      dt.day,
      dt.hour,
      dt.minute,
      dt.second,
    );
  }

  static int _snoozeNotificationId(TaskItem task) =>
      0x20000000 + (task.notificationBaseId & 0x0FFFFFFF);

  NotificationDetails _notificationDetails({
    String? soundId,
    bool includeActions = true,
  }) {
    final resolvedSound =
        ReminderSettings.normalizeSoundId(soundId ?? _activeSoundId);
    final spec = _channelSpec(resolvedSound);
    final actions = includeActions
        ? const <AndroidNotificationAction>[
            AndroidNotificationAction(
              actionMarkDone,
              'Mark Done',
              showsUserInterface: false,
              cancelNotification: true,
            ),
            AndroidNotificationAction(
              actionSnooze1h,
              'Snooze 1h',
              showsUserInterface: false,
              cancelNotification: true,
            ),
          ]
        : null;

    return NotificationDetails(
      android: AndroidNotificationDetails(
        spec.id,
        spec.name,
        channelDescription: spec.description,
        icon: '@mipmap/ic_launcher',
        importance: spec.importance,
        priority: spec.playSound ? Priority.max : Priority.high,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
        playSound: spec.playSound,
        sound: spec.rawResource == null
            ? null
            : RawResourceAndroidNotificationSound(spec.rawResource!),
        enableVibration: true,
        actions: actions,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: resolvedSound != 'silent',
      ),
      macOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: resolvedSound != 'silent',
      ),
    );
  }

  Future<AndroidScheduleMode> _resolveScheduleMode({
    bool promptIfDenied = false,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return AndroidScheduleMode.exactAllowWhileIdle;
    }
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl == null) return AndroidScheduleMode.exactAllowWhileIdle;
      var canExact = await androidImpl.canScheduleExactNotifications();
      if (canExact != true && promptIfDenied) {
        await _requestAndroidPermissions(requestExactAlarm: true);
        canExact = await androidImpl.canScheduleExactNotifications();
      }
      if (canExact == true) {
        return AndroidScheduleMode.exactAllowWhileIdle;
      }
    } catch (_) {}
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  Future<void> _zonedScheduleWithFallback({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime tzDate,
    required AndroidScheduleMode preferredMode,
    String? payload,
    String? soundId,
    bool includeActions = true,
  }) async {
    final modes = <AndroidScheduleMode>[
      preferredMode,
      if (preferredMode != AndroidScheduleMode.exactAllowWhileIdle)
        AndroidScheduleMode.exactAllowWhileIdle,
      if (preferredMode != AndroidScheduleMode.alarmClock)
        AndroidScheduleMode.alarmClock,
      if (preferredMode != AndroidScheduleMode.inexactAllowWhileIdle)
        AndroidScheduleMode.inexactAllowWhileIdle,
    ];

    final details = _notificationDetails(
      soundId: soundId,
      includeActions: includeActions,
    );

    for (final mode in modes) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          tzDate,
          details,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          androidScheduleMode: mode,
          payload: payload,
        );
        return;
      } catch (e) {
        debugPrint('zonedSchedule failed for mode $mode (id=$id): $e');
      }
    }
  }

  Future<void> _scheduleTaskReminders(
    TaskItem task,
    ReminderSettings settings, {
    required AndroidScheduleMode mode,
  }) async {
    final reminders = NotificationScheduleCalculator.compute(task, settings);
    if (reminders.isEmpty) return;

    for (final r in reminders) {
      final tzDate = _toLocalTz(r.scheduledAt);
      await _zonedScheduleWithFallback(
        id: r.id,
        title: r.title,
        body: r.body,
        tzDate: tzDate,
        preferredMode: mode,
        payload: task.id,
        soundId: settings.notificationSound,
      );
    }
  }

  Future<void> scheduleForTask(
    TaskItem task,
    ReminderSettings settings,
  ) async {
    _lastScheduledSignature = null;
    await init();
    await cancelForTask(task);

    if (!_supportsPlatformScheduling || !_platformReady) return;

    final mode = await _resolveScheduleMode(promptIfDenied: false);
    await _scheduleTaskReminders(task, settings, mode: mode);
  }

  Future<void> cancelForTask(TaskItem task) async {
    _lastScheduledSignature = null;
    if (!_supportsPlatformScheduling || !_platformReady) return;
    final safeBase = task.notificationBaseId & 0x0FFFFFFF;
    final todayExtraBase = 0x40000000 + safeBase * 3;
    final legacyBase = task.notificationBaseId;
    final idsToCancel = <int>{
      safeBase * 3,
      safeBase * 3 + 1,
      safeBase * 3 + 2,
      _snoozeNotificationId(task),
      todayExtraBase,
      todayExtraBase + 1,
      todayExtraBase + 2,
      legacyBase * 2,
      legacyBase * 2 + 1,
    };
    for (final id in idsToCancel) {
      try {
        await _plugin.cancel(id);
      } catch (_) {}
    }
  }

  Future<void> rescheduleAll(
    List<TaskItem> tasks,
    ReminderSettings settings, {
    bool force = false,
  }) async {
    _activeSoundId =
        ReminderSettings.normalizeSoundId(settings.notificationSound);
    await init();
    if (!_supportsPlatformScheduling || !_platformReady) return;

    final window = NotificationScheduleCalculator.computeRollingWindow(
      tasks,
      settings,
      maxAlarms: maxScheduledAlarms,
    );
    final buf = StringBuffer()
      ..write(settings.enabled ? '1' : '0')
      ..write('|')
      ..write(_activeSoundId);
    for (final entry in window) {
      final r = entry.reminder;
      buf
        ..write(';')
        ..write(r.id)
        ..write('|')
        ..write(r.scheduledAt.millisecondsSinceEpoch)
        ..write('|')
        ..write(r.title)
        ..write('|')
        ..write(r.body);
    }
    final signature = buf.toString();
    if (!force && signature == _lastScheduledSignature) return;

    try {
      await _plugin.cancelAll();
    } catch (_) {}

    if (!settings.enabled || window.isEmpty) {
      _lastScheduledSignature = signature;
      return;
    }

    final mode = await _resolveScheduleMode(promptIfDenied: false);
    for (final entry in window) {
      final r = entry.reminder;
      await _zonedScheduleWithFallback(
        id: r.id,
        title: r.title,
        body: r.body,
        tzDate: _toLocalTz(r.scheduledAt),
        preferredMode: mode,
        payload: entry.taskId,
        soundId: _activeSoundId,
      );
    }
    _lastScheduledSignature = signature;
  }

  /// Handles `Mark Done` and `Snooze 1h` Android notification actions safely in
  /// both foreground and background isolates. Returns `true` when handled.
  Future<bool> handleNotificationAction(
    NotificationResponse details, {
    StorageService? storageOverride,
    DateTime? now,
  }) async {
    final actionId = details.actionId?.trim() ?? '';
    final taskId = details.payload?.trim() ?? '';
    if (taskId.isEmpty || taskId == updatePayload) return false;
    if (actionId != actionMarkDone && actionId != actionSnooze1h) {
      return false;
    }

    final storage = storageOverride ?? StorageService();
    await storage.reload();
    final tasks = await storage.loadTasks();
    final index = tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return false;

    final target = tasks[index];
    final settings = await storage.loadReminderSettings();
    final refNow = now ?? DateTime.now();

    if (actionId == actionMarkDone) {
      final updated = List<TaskItem>.from(tasks);
      updated[index] = target.copyWith(
        isCompleted: true,
        completedAt: target.completedAt ?? refNow,
        markedIncomplete: false,
      );
      await storage.saveTasks(updated);
      try {
        await init();
        await cancelForTask(target);
        await rescheduleAll(updated, settings, force: true);
      } catch (_) {}
      await HomeWidgetService.refreshWidgets(updated);
      _onTasksMutated?.call();
      return true;
    }

    // actionSnooze1h: schedule a dedicated reminder 1 hour from now without
    // altering the task's actual due date/time.
    try {
      await init();
      if (_supportsPlatformScheduling && _platformReady) {
        final mode = await _resolveScheduleMode(promptIfDenied: false);
        final coursePrefix = target.courseOrCategory.trim().isNotEmpty
            ? '${target.courseOrCategory.trim()} • '
            : '';
        await _zonedScheduleWithFallback(
          id: _snoozeNotificationId(target),
          title: 'Snoozed Reminder: ${target.title}',
          body: '${coursePrefix}Snoozed for 1 hour.',
          tzDate: _toLocalTz(refNow.add(const Duration(hours: 1))),
          preferredMode: mode,
          payload: target.id,
          soundId: settings.notificationSound,
        );
      }
    } catch (_) {}
    return true;
  }

  /// Sends a short alert using [soundId] so users can audition each tone.
  Future<String> previewSound(String soundId) async {
    final normalized = ReminderSettings.normalizeSoundId(soundId);
    final label = ReminderSettings.soundOptions
        .firstWhere(
          (o) => o.id == normalized,
          orElse: () => ReminderSettings.soundOptions.first,
        )
        .label;
    await init();
    if (!_supportsPlatformScheduling || !_platformReady) {
      return 'Saved "$label" sound (device audio preview runs on Android/iOS).';
    }
    try {
      await _plugin.show(
        _previewNotificationId,
        'H-TODO AI Sound Preview',
        '$label reminder tone active.',
        _notificationDetails(soundId: normalized, includeActions: false),
      );
      return normalized == 'silent'
          ? 'Preview sent in Silent mode (banner & vibration only).'
          : 'Playing "$label" alert tone.';
    } catch (e) {
      return 'Could not preview sound: $e';
    }
  }

  Future<String> showTestNotification({String? soundId}) async {
    final resolvedSound =
        ReminderSettings.normalizeSoundId(soundId ?? _activeSoundId);
    await init();
    if (!_supportsPlatformScheduling || !_platformReady) {
      return 'Reminders are scheduled on Android/iOS devices (not supported in this desktop/web preview).';
    }
    try {
      await _plugin.show(
        _testInstantId,
        'H-TODO AI Reminder Active',
        'Immediate test alert — a timed exact alarm will also fire in 10 seconds.',
        _notificationDetails(soundId: resolvedSound, includeActions: false),
      );

      final mode = await _resolveScheduleMode(promptIfDenied: true);
      final scheduledAt =
          tz.TZDateTime.now(tz.local).add(const Duration(seconds: 10));
      await _zonedScheduleWithFallback(
        id: _testScheduledId,
        title: 'H-TODO AI Timed Alarm Test',
        body: 'Exact background alarm verified — task reminders are working.',
        tzDate: scheduledAt,
        preferredMode: mode,
        soundId: resolvedSound,
        includeActions: false,
      );

      final pending = await _plugin.pendingNotificationRequests();
      final count = pending.length;
      return 'Test alert sent + 10s scheduled alarm queued ($count active alarm${count == 1 ? '' : 's'} on device).';
    } catch (e) {
      return 'Could not show notification: $e';
    }
  }

  /// Displays a single quiet update notification linking back to Check for Updates.
  Future<void> showUpdateNotification({required String latestVersion}) async {
    await init();
    if (!_supportsPlatformScheduling || !_platformReady) return;
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _updateChannelId,
          _updateChannelName,
          channelDescription: _updateChannelDescription,
          icon: '@mipmap/ic_launcher',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          visibility: NotificationVisibility.public,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
        macOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );
      await _plugin.show(
        _updateNotificationId,
        'H-TODO AI v$latestVersion Available',
        'Tap to open Profile -> Check for Updates.',
        details,
        payload: updatePayload,
      );
    } catch (e) {
      debugPrint('showUpdateNotification warning: $e');
    }
  }

  Future<void> cancelUpdateNotification() async {
    if (!_supportsPlatformScheduling || !_platformReady) return;
    try {
      await _plugin.cancel(_updateNotificationId);
    } catch (_) {}
  }

  /// Alerts the user when an in-app Pomodoro focus or break session finishes.
  Future<void> showFocusCompleteNotification({
    required String title,
    required String body,
    String? soundId,
  }) async {
    final resolvedSound =
        ReminderSettings.normalizeSoundId(soundId ?? _activeSoundId);
    await init();
    if (!_supportsPlatformScheduling || !_platformReady) return;
    try {
      await _plugin.show(
        _focusCompleteNotificationId,
        title,
        body,
        _notificationDetails(soundId: resolvedSound, includeActions: false),
      );
    } catch (e) {
      debugPrint('showFocusCompleteNotification warning: $e');
    }
  }
}
