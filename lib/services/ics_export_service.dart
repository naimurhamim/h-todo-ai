import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/task_item.dart';
import '../widgets/task_type_icons.dart';

/// Builds RFC 5545 `.ics` iCalendar files and opens the system share sheet.
abstract final class IcsExportService {
  static const String _exportSubdir = 'htodo_exports';

  /// Escapes backslash, semicolon, comma, and line breaks per RFC 5545 section 3.3.11.
  static String escapeText(String raw) {
    return raw
        .replaceAll('\\', r'\\')
        .replaceAll('\r\n', r'\n')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\n')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
  }

  static String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}'
      '${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';

  static String _formatLocalDateTime(DateTime d) =>
      '${_formatDate(d)}T'
      '${d.hour.toString().padLeft(2, '0')}'
      '${d.minute.toString().padLeft(2, '0')}'
      '${d.second.toString().padLeft(2, '0')}';

  static String _formatUtcStamp(DateTime d) {
    final u = d.toUtc();
    return '${_formatDate(u)}T'
        '${u.hour.toString().padLeft(2, '0')}'
        '${u.minute.toString().padLeft(2, '0')}'
        '${u.second.toString().padLeft(2, '0')}Z';
  }

  static int _icsPriority(TaskPriority priority) {
    switch (priority) {
      case TaskPriority.high:
        return 1;
      case TaskPriority.medium:
        return 5;
      case TaskPriority.low:
        return 9;
    }
  }

  /// Generates RFC 5545 calendar content for all dated [tasks] (skipping Inbox items).
  static String buildCalendarContent(
    List<TaskItem> tasks, {
    DateTime? now,
  }) {
    final dated = tasks.where((t) => t.hasDueDate).toList();
    final stamp = _formatUtcStamp(now ?? DateTime.now());
    final buf = StringBuffer()
      ..write('BEGIN:VCALENDAR\r\n')
      ..write('VERSION:2.0\r\n')
      ..write('PRODID:-//H-TODO AI//Schedule Export//EN\r\n')
      ..write('CALSCALE:GREGORIAN\r\n')
      ..write('METHOD:PUBLISH\r\n');

    for (final task in dated) {
      final dueDay = DateTime(
        task.dueDate.year,
        task.dueDate.month,
        task.dueDate.day,
      );
      final descParts = <String>[];
      if (task.courseOrCategory.trim().isNotEmpty) {
        descParts.add('Course / Group: ${task.courseOrCategory.trim()}');
      }
      if (task.notes.trim().isNotEmpty) {
        descParts.add(task.notes.trim());
      }
      if (task.subtasks.isNotEmpty) {
        final subLines = task.subtasks
            .map((s) => '${s.isCompleted ? '[x]' : '[ ]'} ${s.title}')
            .join('\n');
        descParts.add('Checklist:\n$subLines');
      }
      final description = descParts.join('\n\n');
      final category = taskLabelForItem(task);

      buf
        ..write('BEGIN:VEVENT\r\n')
        ..write('UID:${escapeText(task.id)}@htodoai.local\r\n')
        ..write('DTSTAMP:$stamp\r\n');

      if (task.hasDueTime) {
        final start = DateTime(
          dueDay.year,
          dueDay.month,
          dueDay.day,
          task.dueHour!,
          task.dueMinute!,
        );
        final end = start.add(const Duration(hours: 1));
        buf
          ..write('DTSTART:${_formatLocalDateTime(start)}\r\n')
          ..write('DTEND:${_formatLocalDateTime(end)}\r\n');
      } else {
        final nextDay = dueDay.add(const Duration(days: 1));
        buf
          ..write('DTSTART;VALUE=DATE:${_formatDate(dueDay)}\r\n')
          ..write('DTEND;VALUE=DATE:${_formatDate(nextDay)}\r\n');
      }

      buf
        ..write('SUMMARY:${escapeText(task.title)}\r\n')
        ..write('CATEGORIES:${escapeText(category)}\r\n')
        ..write('PRIORITY:${_icsPriority(task.priority)}\r\n')
        ..write('STATUS:${task.isCompleted ? 'COMPLETED' : 'CONFIRMED'}\r\n');
      if (description.isNotEmpty) {
        buf.write('DESCRIPTION:${escapeText(description)}\r\n');
      }
      buf.write('END:VEVENT\r\n');
    }

    buf.write('END:VCALENDAR\r\n');
    return buf.toString();
  }

  /// Writes dated [tasks] to a temporary `.ics` file and opens the OS share sheet.
  /// Returns `null` when there are no dated tasks to export.
  static Future<String?> shareTasksAsIcs(
    List<TaskItem> tasks, {
    String? suggestedFileName,
  }) async {
    final dated = tasks.where((t) => t.hasDueDate).toList();
    if (dated.isEmpty) return null;

    final now = DateTime.now();
    final stamp = '${now.year}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}-'
        '${now.minute.toString().padLeft(2, '0')}';
    final fileName = suggestedFileName ?? 'htodo_ai_schedule_$stamp.ics';

    final tempRoot = await getTemporaryDirectory();
    final exportDir = Directory('${tempRoot.path}/$_exportSubdir');
    if (await exportDir.exists()) {
      await _cleanOldTempIcs(exportDir);
    } else {
      await exportDir.create(recursive: true);
    }

    final file = File('${exportDir.path}/$fileName');
    await file.writeAsString(
      buildCalendarContent(dated, now: now),
      flush: true,
    );

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/calendar')],
        text: 'H-TODO AI Schedule',
      ),
    );
    return file.path;
  }

  static Future<void> _cleanOldTempIcs(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.ics')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
