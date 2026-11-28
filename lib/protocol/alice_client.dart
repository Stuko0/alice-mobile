import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../net/server_config.dart';
import 'json_rpc.dart';
import 'models.dart';

/// Typed facade over the gateway's JSON-RPC methods.
class AliceClient {
  AliceClient({
    required JsonRpcClient rpc,
    required this.server,
    http.Client? httpClient,
  })  : _rpc = rpc,
        _http = httpClient ?? http.Client();

  final JsonRpcClient _rpc;
  final ServerConfig server;
  final http.Client _http;

  Stream<AliceEvent> get events => _rpc.events.map(AliceEvent.fromParams);

  bool get isClosed => _rpc.isClosed;

  Future<Map<String, dynamic>> raw(
    String method, [
    Map<String, dynamic>? params,
    Duration timeout = const Duration(seconds: 60),
  ]) =>
      _rpc.call(method, params, timeout);

  // ── Sessions ──────────────────────────────────────────────────────────

  Future<List<SessionRow>> listSessions(
      {int limit = 100, String? query}) async {
    final result = await _rpc.call('session.list', {
      'limit': limit,
      if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
    });
    final rows = result['sessions'];
    if (rows is! List) {
      return const [];
    }
    return rows
        .whereType<Map>()
        .map((e) => SessionRow.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<SessionHandle> resume(String storedId) async {
    final result = await _rpc.call(
        'session.resume',
        {
          'session_id': storedId,
          // The transcript is paged separately; resume would otherwise ship the
          // whole history on every reconnect.
          'include_messages': false,
        },
        const Duration(seconds: 90));
    return SessionHandle.fromJson(result);
  }

  Future<SessionHandle> createSession({String? cwd, String? title}) async {
    final result = await _rpc.call(
        'session.create',
        {
          'source': 'mobile',
          if (cwd != null && cwd.isNotEmpty) 'cwd': cwd,
          if (title != null && title.isNotEmpty) 'title': title,
        },
        const Duration(seconds: 90));
    return SessionHandle.fromJson(result);
  }

  Future<HistoryPage> history(
    String liveId, {
    int limit = 40,
    int? beforeSeq,
  }) async {
    final result = await _rpc.call('session.history', {
      'session_id': liveId,
      'limit': limit,
      if (beforeSeq != null) 'before_seq': beforeSeq,
    });
    return HistoryPage.fromJson(result);
  }

  Future<void> prompt(String liveId, String text) =>
      _rpc.call('prompt.submit', {'session_id': liveId, 'text': text});

  Future<void> interrupt(String liveId) =>
      _rpc.call('session.interrupt', {'session_id': liveId});

  Future<void> compress(String liveId) =>
      _rpc.call('session.compress', {'session_id': liveId});

  Future<void> branch(String liveId) =>
      _rpc.call('session.branch', {'session_id': liveId});

  Future<void> deleteSession(String liveId) =>
      _rpc.call('session.delete', {'session_id': liveId});

  Future<void> setTitle(String liveId, String title) =>
      _rpc.call('session.title', {'session_id': liveId, 'title': title});

  Future<void> closeSession(String liveId) =>
      _rpc.call('session.close', {'session_id': liveId});

  // ── Prompts / approvals ───────────────────────────────────────────────

  Future<void> approve(String liveId, String choice, {bool all = false}) =>
      _rpc.call('approval.respond', {
        'session_id': liveId,
        'choice': choice,
        'all': all,
      });

  Future<void> answerClarify(String liveId, String requestId, String answer) =>
      _rpc.call('clarify.respond',
          {'session_id': liveId, 'request_id': requestId, 'answer': answer});

  Future<void> answerSudo(String liveId, String requestId, String password) =>
      _rpc.call('sudo.respond', {
        'session_id': liveId,
        'request_id': requestId,
        'password': password
      });

  Future<void> answerSecret(String liveId, String requestId, String value) =>
      _rpc.call('secret.respond',
          {'session_id': liveId, 'request_id': requestId, 'value': value});

  // ── Projects / activity ───────────────────────────────────────────────

  Future<List<ProjectInfo>> projectsTree() async {
    final result = await _rpc.call('projects.tree', {'preview_limit': 3});
    final projects = result['projects'];
    if (projects is! List) {
      return const [];
    }
    return projects
        .whereType<Map>()
        .map((e) => ProjectInfo.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<List<ProcessInfo>> processes(String liveId) async {
    final result = await _rpc.call('process.list', {'session_id': liveId});
    final rows = result['processes'];
    if (rows is! List) {
      return const [];
    }
    return rows
        .whereType<Map>()
        .map((e) => ProcessInfo.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<void> killProcess(String liveId, String processId) => _rpc
      .call('process.kill', {'session_id': liveId, 'process_id': processId});

  // ── Attachments ───────────────────────────────────────────────────────

  /// Uploads raw bytes (no base64 bloat) and returns the server-side path.
  Future<String> upload(Uint8List bytes, String name) async {
    final uri = server.httpBase.replace(
      path: '/api/upload',
      queryParameters: {'name': name},
    );
    final response = await _http.post(
      uri,
      headers: {'Authorization': 'Bearer ${server.token}'},
      body: bytes,
    );
    if (response.statusCode != 200) {
      throw Exception(
          'upload failed (${response.statusCode}): ${_errorBody(response.body)}');
    }
    final body = jsonDecode(response.body);
    final path = (body is Map ? body['path'] : null)?.toString() ?? '';
    if (path.isEmpty) {
      throw Exception('upload returned no path');
    }
    return path;
  }

  Future<void> attachImage(String liveId, String path) =>
      _rpc.call('image.attach', {'session_id': liveId, 'path': path});

  static String _errorBody(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {}
    return body.length > 200 ? body.substring(0, 200) : body;
  }
}
