import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/task_item.dart';

/// Bridges Dart task state and quick actions with Android home-screen widgets
/// and system notification channel settings via a lightweight MethodChannel.
class HomeWidgetService {
  HomeWidgetService._();

  static const MethodChannel _channel = MethodChannel(
    'com.htodoai.h_todo_ai/native',
  );

  /// Optional override allowing unit/widget tests with mock channel handlers
  /// to exercise native MethodChannel invocations explicitly.
  @visibleForTesting
  static bool? testOverrideEnabled;

  static bool get _isAndroid {
    if (testOverrideEnabled != null) return testOverrideEnabled!;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final bindingName = WidgetsBinding.instance.runtimeType.toString();
      if (bindingName.contains('TestWidgetsFlutterBinding')) {
        return false;
      }
    } catch (_) {
      return false;
    }
    return true;
  }

  /// Requests Android `AppWidgetManager` updates after task or reminder mutations.
  static Future<void> refreshWidgets([List<TaskItem>? _]) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('refreshWidgets');
    } catch (_) {
      // Safe no-op in headless tests or before native channel attaches.
    }
  }

  /// Returns and clears any pending launch action (`add_task`, `open_ai`) sent
  /// from an Android home-screen widget tap.
  static Future<String?> consumeInitialAction() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<String>('consumePendingAction');
      final cleaned = raw?.trim();
      return (cleaned == null || cleaned.isEmpty) ? null : cleaned;
    } catch (_) {
      return null;
    }
  }

  /// Returns and clears any pending text shared from another Android app.
  static Future<String?> consumeInitialSharedText() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<String>(
        'consumePendingSharedText',
      );
      final cleaned = raw?.trim();
      return (cleaned == null || cleaned.isEmpty) ? null : cleaned;
    } catch (_) {
      return null;
    }
  }

  /// Listens for live `add_task` / `open_ai` widget intents while the app is open.
  static void listenForWidgetActions(void Function(String action) onAction) {
    listenForNativeEvents(onWidgetAction: onAction);
  }

  /// Listens for live native widget actions and incoming Android text shares.
  static void listenForNativeEvents({
    void Function(String action)? onWidgetAction,
    void Function(String sharedText)? onSharedText,
  }) {
    if (!_isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWidgetAction') {
        final raw = call.arguments?.toString().trim();
        if (raw != null && raw.isNotEmpty) {
          onWidgetAction?.call(raw);
        }
      } else if (call.method == 'onSharedText') {
        final raw = call.arguments?.toString().trim();
        if (raw != null && raw.isNotEmpty) {
          onSharedText?.call(raw);
        }
      }
    });
  }

  /// Opens Android's per-channel notification sound screen directly.
  static Future<void> openNotificationChannelSettings(String channelId) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>(
        'openNotificationChannelSettings',
        {'channelId': channelId},
      );
    } catch (_) {}
  }
}
