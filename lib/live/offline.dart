import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'api.dart';

class QueuedReport {
  final String nonce;
  final Data data;
  final List<String> photos;
  final String? error;

  QueuedReport(Data row)
    : nonce = row['nonce'],
      data = jsonDecode(row['payload']),
      photos = (jsonDecode(row['photos']) as List).cast<String>(),
      error = row['error'];
}

class ResidentOfflineStore {
  final String scope;
  ResidentOfflineStore(Object userId) : scope = '$origin.$userId';

  static Future<Database>? _database;

  static Future<Database> _open() async {
    final root = await getDatabasesPath();
    return openDatabase(
      path.join(root, 'myhanns_live.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE dashboard (scope TEXT PRIMARY KEY, snapshot TEXT NOT NULL)
        ''');
        await db.execute('''
          CREATE TABLE outbox (
            scope TEXT NOT NULL, nonce TEXT NOT NULL, payload TEXT NOT NULL,
            photos TEXT NOT NULL, error TEXT, PRIMARY KEY (scope, nonce)
          )
        ''');
      },
    );
  }

  Future<Database> get database async {
    try {
      return await (_database ??= _open());
    } catch (_) {
      _database = null;
      rethrow;
    }
  }

  Future<Data?> readDashboard() async {
    final rows = await (await database).query(
      'dashboard',
      where: 'scope = ?',
      whereArgs: [scope],
    );
    return rows.isEmpty ? null : jsonDecode(rows.single['snapshot'] as String);
  }

  Future<void> saveDashboard(List<Data> tickets, Data catalogue) async {
    await (await database).insert('dashboard', {
      'scope': scope,
      'snapshot': jsonEncode({'tickets': tickets, 'catalogue': catalogue}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<QueuedReport>> pending() async {
    final rows = await (await database).query(
      'outbox',
      where: 'scope = ?',
      whereArgs: [scope],
      orderBy: 'nonce',
    );
    return rows.map(QueuedReport.new).toList();
  }

  Future<void> enqueue(String nonce, Data data, List<XFile> photos) async {
    final db = await database;
    final existing = await db.query(
      'outbox',
      columns: ['nonce'],
      where: 'scope = ? AND nonce = ?',
      whereArgs: [scope, nonce],
    );
    if (existing.isNotEmpty) return;
    final directory = await Directory(path.dirname(db.path))
        .createTemp('myhanns-report-');
    try {
      final files = <String>[];
      for (final photo in photos) {
        final dest = path.join(
          directory.path,
          '${files.length}-${path.basename(photo.name)}',
        );
        await photo.saveTo(dest);
        files.add(dest);
      }
      await db.insert('outbox', {
        'scope': scope,
        'nonce': nonce,
        'payload': jsonEncode(data),
        'photos': jsonEncode(files),
      });
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    } finally {
      if (photos.isEmpty && await directory.exists()) await directory.delete();
    }
  }

  Future<void> markFailed(QueuedReport report, String error) async {
    await (await database).update(
      'outbox',
      {'error': error},
      where: 'scope = ? AND nonce = ?',
      whereArgs: [scope, report.nonce],
    );
  }

  Future<void> remove(QueuedReport report) async {
    await (await database).delete(
      'outbox',
      where: 'scope = ? AND nonce = ?',
      whereArgs: [scope, report.nonce],
    );
    if (report.photos.isEmpty) return;
    try {
      await Directory(path.dirname(report.photos.first))
          .delete(recursive: true);
    } on FileSystemException {
      // The report is already sent. Cleanup must not cause another upload.
    }
  }
}
