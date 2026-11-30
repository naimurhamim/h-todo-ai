import 'package:flutter/material.dart';

import 'app.dart';
import 'services/cloud_backup_service.dart';
import 'services/notification_service.dart';
import 'services/security_service.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final storage = StorageService();
  final notifications = NotificationService();
  await notifications.init();

  runApp(
    HTodoApp(
      storage: storage,
      notifications: notifications,
      cloudBackup: CloudBackupService(),
      securityService: SecurityService(),
    ),
  );
}
