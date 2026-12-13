import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:h_todo_ai/services/update_service.dart';
import 'package:h_todo_ai/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const nativeChannel = MethodChannel('com.htodoai.h_todo_ai/native');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nativeChannel, null);
  });

  group('v1.5.1 Direct In-App Update Service', () {
    test('selectPreferredApkUrl honors supportedAbis and falls back to universal', () {
      const assets = [
        {
          'name': 'H-TODO-AI-v1.5.1-armeabi-v7a.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.1-armeabi-v7a.apk',
        },
        {
          'name': 'H-TODO-AI-v1.5.1-arm64-v8a.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.1-arm64-v8a.apk',
        },
        {
          'name': 'H-TODO-AI-v1.5.1-x86_64.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.1-x86_64.apk',
        },
        {
          'name': 'H-TODO-AI-v1.5.1-universal.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.1-universal.apk',
        },
      ];

      expect(
        UpdateService.selectPreferredApkUrl(
          assets,
          fallbackUrl: 'https://fallback',
          supportedAbis: const ['armeabi-v7a'],
        ),
        'https://example.com/H-TODO-AI-v1.5.1-armeabi-v7a.apk',
      );
      expect(
        UpdateService.selectPreferredApkUrl(
          assets,
          fallbackUrl: 'https://fallback',
          supportedAbis: const ['arm64-v8a', 'armeabi-v7a'],
        ),
        'https://example.com/H-TODO-AI-v1.5.1-arm64-v8a.apk',
      );
      expect(
        UpdateService.selectPreferredApkUrl(
          assets,
          fallbackUrl: 'https://fallback',
          supportedAbis: const ['x86_64'],
        ),
        'https://example.com/H-TODO-AI-v1.5.1-x86_64.apk',
      );

      const universalOnly = [
        {
          'name': 'H-TODO-AI-v1.5.1-universal.apk',
          'browser_download_url':
              'https://example.com/H-TODO-AI-v1.5.1-universal.apk',
        },
      ];
      expect(
        UpdateService.selectPreferredApkUrl(
          universalOnly,
          fallbackUrl: 'https://fallback',
          supportedAbis: const ['arm64-v8a', 'armeabi-v7a'],
        ),
        'https://example.com/H-TODO-AI-v1.5.1-universal.apk',
      );
    });

    test('isDirectApkUrl and parseReleasePayload handle valid & fallback payloads', () {
      expect(
        UpdateService.isDirectApkUrl(
          'https://github.com/naimurhamim/h-todo-ai/releases/download/v1.5.1/H-TODO-AI-v1.5.1-universal.apk',
        ),
        isTrue,
      );
      expect(
        UpdateService.isDirectApkUrl(
          'https://github.com/naimurhamim/h-todo-ai/releases/download/v1.5.1/app.apk?token=123',
        ),
        isTrue,
      );
      expect(
        UpdateService.isDirectApkUrl(
          'https://github.com/naimurhamim/h-todo-ai/releases/tag/v1.5.1',
        ),
        isFalse,
      );
      expect(UpdateService.isDirectApkUrl(''), isFalse);

      final newer = UpdateService.parseReleasePayload(
        jsonEncode({
          'tag_name': 'v1.5.2',
          'body': '',
          'html_url': 'https://github.com/naimurhamim/h-todo-ai/releases/tag/v1.5.2',
          'assets': [
            {
              'name': 'H-TODO-AI-v1.5.2-universal.apk',
              'browser_download_url':
                  'https://example.com/H-TODO-AI-v1.5.2-universal.apk',
            },
          ],
        }),
        currentVersion: '1.5.1',
        supportedAbis: const ['arm64-v8a'],
      );
      expect(newer, isNotNull);
      expect(newer!.latestVersion, '1.5.2');
      expect(newer.notes, 'New improvements and fixes included.');
      expect(newer.downloadUrl, 'https://example.com/H-TODO-AI-v1.5.2-universal.apk');

      final same = UpdateService.parseReleasePayload(
        jsonEncode({'tag_name': 'v1.5.1', 'assets': []}),
        currentVersion: '1.5.1',
      );
      expect(same, isNull);
    });

    test('downloadApkToFile streams bytes, tracks progress, and cleans .part on error/cancel', () async {
      final tempDir = await Directory.systemTemp.createTemp('htodo_upd_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final destOk = File('${tempDir.path}${Platform.pathSeparator}ok.apk');
      final progressEvents = <(int, int)>[];
      final okClient = MockClient.streaming((request, bodyStream) async {
        final chunks = [
          [1, 2, 3, 4],
          [5, 6, 7, 8, 9, 10],
        ];
        return http.StreamedResponse(
          Stream.fromIterable(chunks),
          200,
          contentLength: 10,
        );
      });

      final downloaded = await UpdateService.downloadApkToFile(
        url: 'https://example.com/app.apk',
        destination: destOk,
        client: okClient,
        onProgress: (r, t) => progressEvents.add((r, t)),
      );
      expect(downloaded.existsSync(), isTrue);
      expect(downloaded.lengthSync(), 10);
      expect(File('${destOk.path}.part').existsSync(), isFalse);
      expect(progressEvents.last, (10, 10));

      final destErr = File('${tempDir.path}${Platform.pathSeparator}err.apk');
      final errClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(const Stream.empty(), 503);
      });
      await expectLater(
        UpdateService.downloadApkToFile(
          url: 'https://example.com/err.apk',
          destination: destErr,
          client: errClient,
        ),
        throwsA(isA<HttpException>()),
      );
      expect(destErr.existsSync(), isFalse);
      expect(File('${destErr.path}.part').existsSync(), isFalse);

      final destCancel = File('${tempDir.path}${Platform.pathSeparator}cancel.apk');
      var cancelled = false;
      final cancelClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.fromIterable([
            [1, 2, 3],
            [4, 5, 6],
          ]),
          200,
          contentLength: 6,
        );
      });
      await expectLater(
        UpdateService.downloadApkToFile(
          url: 'https://example.com/cancel.apk',
          destination: destCancel,
          client: cancelClient,
          onProgress: (r, _) {
            if (r > 0) cancelled = true;
          },
          isCancelled: () => cancelled,
        ),
        throwsA(isA<DownloadCancelledException>()),
      );
      expect(destCancel.existsSync(), isFalse);
      expect(File('${destCancel.path}.part').existsSync(), isFalse);
    });

    test('native MethodChannel methods (ABIs, installApk, permission settings) integrate cleanly', () async {
      final calls = <MethodCall>[];
      var responseStatus = 'needs_permission';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'getSupportedAbis':
            return ['arm64-v8a', 'armeabi-v7a'];
          case 'installApk':
            return responseStatus;
          case 'openInstallPermissionSettings':
            return true;
          default:
            return null;
        }
      });

      final abis = await UpdateService.getSupportedAbis();
      expect(abis, ['arm64-v8a', 'armeabi-v7a']);

      expect(await UpdateService.installApk('/tmp/app.apk'), 'needs_permission');
      responseStatus = 'launched';
      expect(await UpdateService.installApk('/tmp/app.apk'), 'launched');

      await UpdateService.openInstallPermissionSettings();
      expect(calls.map((c) => c.method), [
        'getSupportedAbis',
        'installApk',
        'installApk',
        'openInstallPermissionSettings',
      ]);
      expect(calls[1].arguments, {'path': '/tmp/app.apk'});
    });

    testWidgets('showUpdateAvailableDialog displays Update Now and closes cleanly on Later', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  UpdateService.showUpdateAvailableDialog(
                    context,
                    const AppUpdateInfo(
                      currentVersion: '1.5.0',
                      latestVersion: '1.5.1',
                      notes: '## Highlights\n- Added **Shorebird** OTA patches.',
                      downloadUrl: 'https://example.com/H-TODO-AI-v1.5.1-universal.apk',
                      releasePageUrl: 'https://example.com/releases/tag/v1.5.1',
                    ),
                  );
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Update Available'), findsOneWidget);
      expect(find.text('Installed: v1.5.0  •  Latest: v1.5.1'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(find.textContaining('Shorebird'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('Update Available'), findsNothing);
    });
  });

  group('v1.5.1 Shorebird Configuration', () {
    test('shorebird.yaml pins flutter_version 3.41.6 and pubspec bundles shorebird.yaml', () {
      final shorebirdFile = File('shorebird.yaml');
      expect(shorebirdFile.existsSync(), isTrue);
      final sbContent = shorebirdFile.readAsStringSync();
      expect(sbContent, matches(RegExp(r'app_id:\s*[0-9a-f-]{16,}')));
      expect(sbContent, contains('flutter_version: 3.41.6'));

      final pubspecContent = File('pubspec.yaml').readAsStringSync();
      expect(pubspecContent, contains('version: 1.5.1+5001'));
      expect(pubspecContent, contains('- shorebird.yaml'));
    });
  });
}
