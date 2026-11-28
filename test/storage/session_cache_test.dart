import 'package:alice_mobile/protocol/models.dart';
import 'package:alice_mobile/storage/session_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

SessionRow _session(String id, {int updated = 1}) => SessionRow(
      id: id,
      title: 'Session $id',
      preview: 'preview',
      startedAt: 1,
      updatedAt: updated,
      messageCount: 2,
      source: 'mobile',
      cwd: '/repo',
      gitBranch: 'main',
      gitRepoRoot: '/repo',
    );

HistoryMessage _message(int seq, String text) => HistoryMessage(
      seq: seq,
      role: seq.isEven ? 'user' : 'assistant',
      text: text,
      name: null,
      context: null,
    );

void main() {
  test('memory cache round-trips sessions and messages', () async {
    final cache = MemorySessionCache();
    await cache.saveSessions('srv', [_session('b', updated: 2), _session('a')]);
    await cache
        .saveMessages('srv', 'b', [_message(0, 'hi'), _message(1, 'hello')]);

    final sessions = await cache.loadSessions('srv');
    expect(sessions.map((s) => s.id), ['b', 'a']);
    final messages = await cache.loadMessages('srv', 'b');
    expect(messages.map((m) => m.text), ['hi', 'hello']);

    await cache.saveMessages('srv', 'b', [_message(1, 'hello!')]);
    final merged = await cache.loadMessages('srv', 'b');
    expect(merged.map((m) => m.text), ['hi', 'hello!']);

    await cache.clear();
    expect(await cache.loadSessions('srv'), isEmpty);
  });

  test('sqlite cache persists across instances', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final cache =
        SqliteSessionCache(factory: factory, path: inMemoryDatabasePath);

    await cache.saveSessions('srv', [_session('a'), _session('b', updated: 9)]);
    await cache
        .saveMessages('srv', 'a', [_message(0, 'hi'), _message(1, 'there')]);

    final sessions = await cache.loadSessions('srv');
    expect(sessions.map((s) => s.id), ['b', 'a']);
    expect(await cache.loadMessages('srv', 'a'), hasLength(2));

    await cache.saveMessages('srv', 'a', [_message(1, 'there!')]);
    final merged = await cache.loadMessages('srv', 'a');
    expect(merged.last.text, 'there!');

    await cache.clear();
    expect(await cache.loadSessions('srv'), isEmpty);
    expect(await cache.loadMessages('srv', 'a'), isEmpty);
  });
}
