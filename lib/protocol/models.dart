/// Typed views over the JSON the gateway returns. Every `fromJson` is
/// defensive: a new server field or a missing optional must never crash the
/// app, because the app and the server version independently.
library;

int _int(Object? value, [int fallback = 0]) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

String _str(Object? value, [String fallback = '']) =>
    value == null ? fallback : value.toString();

Map<String, dynamic> _map(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};

List<Map<String, dynamic>> _list(Object? value) => value is List
    ? value.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const [];

class SessionRow {
  const SessionRow({
    required this.id,
    required this.title,
    required this.preview,
    required this.startedAt,
    required this.updatedAt,
    required this.messageCount,
    required this.source,
    required this.cwd,
    required this.gitBranch,
    required this.gitRepoRoot,
  });

  final String id;
  final String title;
  final String preview;
  final int startedAt;
  final int updatedAt;
  final int messageCount;
  final String source;
  final String cwd;
  final String gitBranch;
  final String gitRepoRoot;

  factory SessionRow.fromJson(Map<String, dynamic> json) => SessionRow(
        id: _str(json['id']),
        title: _str(json['title']),
        preview: _str(json['preview']),
        startedAt: _int(json['started_at']),
        updatedAt: _int(json['updated_at'], _int(json['started_at'])),
        messageCount: _int(json['message_count']),
        source: _str(json['source']),
        cwd: _str(json['cwd']),
        gitBranch: _str(json['git_branch']),
        gitRepoRoot: _str(json['git_repo_root']),
      );

  String get displayTitle =>
      title.trim().isNotEmpty ? title.trim() : 'Untitled session';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'preview': preview,
        'started_at': startedAt,
        'updated_at': updatedAt,
        'message_count': messageCount,
        'source': source,
        'cwd': cwd,
        'git_branch': gitBranch,
        'git_repo_root': gitRepoRoot,
      };
}

class HistoryMessage {
  const HistoryMessage({
    required this.seq,
    required this.role,
    required this.text,
    required this.name,
    required this.context,
  });

  final int seq;
  final String role;
  final String text;
  final String? name;
  final String? context;

  Map<String, dynamic> toJson() => {
        'seq': seq,
        'role': role,
        'text': text,
        if (name != null) 'name': name,
        if (context != null) 'context': context,
      };

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';
  bool get isTool => role == 'tool';

  factory HistoryMessage.fromJson(Map<String, dynamic> json) => HistoryMessage(
        seq: _int(json['seq']),
        role: _str(json['role'], 'assistant'),
        text: _str(json['text']),
        name: json['name']?.toString(),
        context: json['context']?.toString(),
      );
}

class HistoryPage {
  const HistoryPage({
    required this.messages,
    required this.total,
    required this.hasOlder,
    required this.hasNewer,
  });

  final List<HistoryMessage> messages;
  final int total;
  final bool hasOlder;
  final bool hasNewer;

  factory HistoryPage.fromJson(Map<String, dynamic> json) => HistoryPage(
        messages: _list(json['messages']).map(HistoryMessage.fromJson).toList(),
        total: _int(json['total'], _int(json['count'])),
        hasOlder: json['has_older'] == true,
        hasNewer: json['has_newer'] == true,
      );
}

/// A live session: `liveId` is the process-local id used by RPCs and events,
/// `storedId` is the persistent session id shown in lists.
class SessionHandle {
  const SessionHandle(
      {required this.liveId, required this.storedId, required this.info});

  final String liveId;
  final String storedId;
  final Map<String, dynamic> info;

  String get title => _str(info['title']);
  String get cwd => _str(info['cwd']);
  String get model => _str(info['model']);

  factory SessionHandle.fromJson(Map<String, dynamic> json) => SessionHandle(
        liveId: _str(json['session_id']),
        storedId: _str(json['resumed'],
            _str(json['stored_session_id'], _str(json['session_id']))),
        info: _map(json['info']),
      );
}

class AliceEvent {
  const AliceEvent(
      {required this.type, required this.sessionId, required this.payload});

  final String type;
  final String sessionId;
  final Map<String, dynamic> payload;

  factory AliceEvent.fromParams(Map<String, dynamic> params) => AliceEvent(
        type: _str(params['type']),
        sessionId: _str(params['session_id']),
        payload: _map(params['payload']),
      );
}

class ToolActivity {
  ToolActivity({
    required this.id,
    required this.name,
    required this.context,
    this.status = 'running',
  });

  final String id;
  final String name;
  final String context;
  String status;
  String? summary;
  String? inlineDiff;
  double? durationS;

  void complete(Map<String, dynamic> payload) {
    status = 'done';
    summary = payload['summary']?.toString();
    inlineDiff = payload['inline_diff']?.toString();
    final duration = payload['duration_s'];
    if (duration is num) {
      durationS = duration.toDouble();
    }
  }

  void fail() => status = 'error';

  String get label => context.isNotEmpty ? '$name · $context' : name;
}

class ApprovalRequest {
  const ApprovalRequest({
    required this.command,
    required this.description,
    required this.patternKeys,
  });

  final String command;
  final String description;
  final List<String> patternKeys;

  factory ApprovalRequest.fromJson(Map<String, dynamic> json) =>
      ApprovalRequest(
        command: _str(json['command']),
        description: _str(json['description']),
        patternKeys: (json['pattern_keys'] is List)
            ? (json['pattern_keys'] as List).map((e) => e.toString()).toList()
            : const [],
      );
}

class PromptRequest {
  const PromptRequest({
    required this.kind,
    required this.requestId,
    required this.question,
    required this.choices,
    required this.envVar,
  });

  final String kind; // clarify | sudo | secret
  final String requestId;
  final String question;
  final List<String> choices;
  final String envVar;

  factory PromptRequest.fromJson(String kind, Map<String, dynamic> json) =>
      PromptRequest(
        kind: kind,
        requestId: _str(json['request_id']),
        question: _str(json['question'], _str(json['prompt'], '')),
        choices: (json['choices'] is List)
            ? (json['choices'] as List).map((e) => e.toString()).toList()
            : const [],
        envVar: _str(json['env_var']),
      );
}

class ProjectInfo {
  const ProjectInfo({
    required this.id,
    required this.label,
    required this.path,
    required this.sessionCount,
    required this.lastActive,
    required this.previews,
  });

  final String id;
  final String label;
  final String path;
  final int sessionCount;
  final int lastActive;
  final List<SessionRow> previews;

  factory ProjectInfo.fromJson(Map<String, dynamic> json) => ProjectInfo(
        id: _str(json['id']),
        label: _str(json['label'], _str(json['path'], 'Project')),
        path: _str(json['path']),
        sessionCount: _int(json['sessionCount']),
        lastActive: _int(json['lastActive'] is num
            ? (json['lastActive'] as num).round()
            : null),
        previews:
            _list(json['previewSessions']).map(SessionRow.fromJson).toList(),
      );
}

class ProcessInfo {
  const ProcessInfo({
    required this.id,
    required this.command,
    required this.status,
    required this.startedAt,
    required this.outputTail,
  });

  final String id;
  final String command;
  final String status;
  final int startedAt;
  final String outputTail;

  factory ProcessInfo.fromJson(Map<String, dynamic> json) {
    final started = json['started_at'] ?? json['startedAt'];
    return ProcessInfo(
      id: _str(json['process_id'], _str(json['session_id'], _str(json['id']))),
      command: _str(json['command'], _str(json['description'], '')),
      status: _str(json['status'], 'running'),
      startedAt: started is num ? started.toInt() : _int(started),
      outputTail: _str(json['output_tail'], _str(json['preview'], '')),
    );
  }
}
