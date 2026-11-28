import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

import '../protocol/models.dart';

/// Offline-first cache: the session list and the last page of each transcript
/// render instantly and stay readable with no network.
abstract class SessionCache {
  Future<void> saveSessions(String serverId, List<SessionRow> sessions);

  Future<List<SessionRow>> loadSessions(String serverId);

  Future<void> saveMessages(
      String serverId, String sessionId, List<HistoryMessage> messages);

  Future<List<HistoryMessage>> loadMessages(String serverId, String sessionId,
      {int limit = 40});

  Future<void> clear();
}

class MemorySessionCache implements SessionCache {
  final Map<String, List<SessionRow>> _sessions = {};
  final Map<String, List<HistoryMessage>> _messages = {};

  @override
  Future<void> saveSessions(String serverId, List<SessionRow> sessions) async {
    _sessions[serverId] = List.of(sessions);
  }

  @override
  Future<List<SessionRow>> loadSessions(String serverId) async =>
      List.of(_sessions[serverId] ?? const []);

  @override
  Future<void> saveMessages(
      String serverId, String sessionId, List<HistoryMessage> messages) async {
    final key = '$serverId::$sessionId';
    final merged = <int, HistoryMessage>{
      for (final m in _messages[key] ?? const <HistoryMessage>[]) m.seq: m,
      for (final m in messages) m.seq: m,
    };
    final ordered = merged.values.toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    _messages[key] = ordered;
  }

  @override
  Future<List<HistoryMessage>> loadMessages(String serverId, String sessionId,
      {int limit = 40}) async {
    final all = _messages['$serverId::$sessionId'] ?? const <HistoryMessage>[];
    return all.length <= limit ? all : all.sublist(all.length - limit);
  }

  @override
  Future<void> clear() async {
    _sessions.clear();
    _messages.clear();
  }
}

class SqliteSessionCache implements SessionCache {
  SqliteSessionCache({sqflite.DatabaseFactory? factory, String? path})
      : _factory = factory ?? sqflite.databaseFactory,
        _path = path;

  final sqflite.DatabaseFactory _factory;
  final String? _path;
  sqflite.Database? _db;

  Future<sqflite.Database> get _database async {
    final existing = _db;
    if (existing != null) {
      return existing;
    }
    final path =
        _path ?? p.join(await _factory.getDatabasesPath(), 'alice_mobile.db');
    final db = await _factory.openDatabase(
      path,
      options: sqflite.OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE sessions(
              server_id TEXT NOT NULL,
              id TEXT NOT NULL,
              updated_at INTEGER NOT NULL,
              json TEXT NOT NULL,
              PRIMARY KEY(server_id, id)
            )
          ''');
          await db.execute('''
            CREATE TABLE messages(
              server_id TEXT NOT NULL,
              session_id TEXT NOT NULL,
              seq INTEGER NOT NULL,
              json TEXT NOT NULL,
              PRIMARY KEY(server_id, session_id, seq)
            )
          ''');
        },
      ),
    );
    _db = db;
    return db;
  }

  @override
  Future<void> saveSessions(String serverId, List<SessionRow> sessions) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn
          .delete('sessions', where: 'server_id = ?', whereArgs: [serverId]);
      for (final session in sessions) {
        await txn.insert(
          'sessions',
          {
            'server_id': serverId,
            'id': session.id,
            'updated_at': session.updatedAt,
            'json': jsonEncode(session.toJson()),
          },
          conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<List<SessionRow>> loadSessions(String serverId) async {
    final db = await _database;
    final rows = await db.query(
      'sessions',
      where: 'server_id = ?',
      whereArgs: [serverId],
      orderBy: 'updated_at DESC',
    );
    return rows
        .map((r) => SessionRow.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveMessages(
      String serverId, String sessionId, List<HistoryMessage> messages) async {
    final db = await _database;
    await db.transaction((txn) async {
      for (final message in messages) {
        await txn.insert(
          'messages',
          {
            'server_id': serverId,
            'session_id': sessionId,
            'seq': message.seq,
            'json': jsonEncode(message.toJson()),
          },
          conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<List<HistoryMessage>> loadMessages(String serverId, String sessionId,
      {int limit = 40}) async {
    final db = await _database;
    final rows = await db.query(
      'messages',
      where: 'server_id = ? AND session_id = ?',
      whereArgs: [serverId, sessionId],
      orderBy: 'seq ASC',
    );
    final messages = rows
        .map((r) => HistoryMessage.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
    return messages.length <= limit
        ? messages
        : messages.sublist(messages.length - limit);
  }

  @override
  Future<void> clear() async {
    final db = await _database;
    await db.delete('sessions');
    await db.delete('messages');
  }
}

final sessionCacheProvider =
    Provider<SessionCache>((ref) => SqliteSessionCache());
