import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/notifications.dart';
import '../../net/connection.dart';
import '../../protocol/alice_client.dart';
import '../../protocol/models.dart';
import '../../storage/session_cache.dart';
import 'pending_store.dart';

enum ChatEntryKind { user, assistant, tool, notice }

class ChatEntry {
  ChatEntry({
    required this.id,
    required this.kind,
    required this.text,
    this.tool,
    this.seq,
  });

  final String id;
  final ChatEntryKind kind;
  String text;
  ToolActivity? tool;
  int? seq;
}

class SubagentInfo {
  SubagentInfo({required this.id, required this.title, this.running = true});

  final String id;
  final String title;
  bool running;
}

class ChatState {
  const ChatState({
    this.loading = true,
    this.running = false,
    this.title = '',
    this.error,
    this.statusText,
    this.handle,
    this.entries = const [],
    this.streamingText = '',
    this.approval,
    this.prompt,
    this.usage = const {},
    this.hasOlder = false,
    this.subagents = const [],
  });

  final bool loading;
  final bool running;
  final String title;
  final String? error;
  final String? statusText;
  final SessionHandle? handle;
  final List<ChatEntry> entries;
  final String streamingText;
  final ApprovalRequest? approval;
  final PromptRequest? prompt;
  final Map<String, dynamic> usage;
  final bool hasOlder;
  final List<SubagentInfo> subagents;

  int? get contextPercent => (usage['context_percent'] as num?)?.toInt();
  int? get contextUsed => (usage['context_used'] as num?)?.toInt();
  int? get contextMax => (usage['context_max'] as num?)?.toInt();
  String get model =>
      (usage['model'] ?? handle?.info['model'] ?? '').toString();

  ChatState copyWith({
    bool? loading,
    bool? running,
    String? title,
    String? error,
    String? statusText,
    SessionHandle? handle,
    List<ChatEntry>? entries,
    String? streamingText,
    ApprovalRequest? approval,
    PromptRequest? prompt,
    Map<String, dynamic>? usage,
    bool? hasOlder,
    List<SubagentInfo>? subagents,
    bool clearError = false,
    bool clearStatus = false,
    bool clearApproval = false,
    bool clearPrompt = false,
  }) =>
      ChatState(
        loading: loading ?? this.loading,
        running: running ?? this.running,
        title: title ?? this.title,
        error: clearError ? null : (error ?? this.error),
        statusText: clearStatus ? null : (statusText ?? this.statusText),
        handle: handle ?? this.handle,
        entries: entries ?? this.entries,
        streamingText: streamingText ?? this.streamingText,
        approval: clearApproval ? null : (approval ?? this.approval),
        prompt: clearPrompt ? null : (prompt ?? this.prompt),
        usage: usage ?? this.usage,
        hasOlder: hasOlder ?? this.hasOlder,
        subagents: subagents ?? this.subagents,
      );
}

class ChatArgs {
  const ChatArgs(this.storedId, {this.cwd, this.title});

  final String storedId;
  final String? cwd;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is ChatArgs && other.storedId == storedId && other.cwd == cwd;

  @override
  int get hashCode => Object.hash(storedId, cwd);
}

/// Owns one open session: resume/create, history paging, live events, prompts.
class ChatController extends StateNotifier<ChatState> {
  ChatController(this._ref, this.args)
      : super(ChatState(title: args.title ?? '')) {
    _listenToConnection();
    unawaited(_open());
  }

  final Ref _ref;
  final ChatArgs args;
  AliceClient? _client;
  StreamSubscription<AliceEvent>? _events;
  Timer? _flushTimer;
  final List<ChatEntry> _pendingDeltas = [];
  int _localId = 0;

  String get _liveId => state.handle?.liveId ?? '';

  void _listenToConnection() {
    _ref.listen<AliceClient?>(
      aliceClientProvider,
      (previous, next) {
        if (next == null || identical(next, _client)) {
          return;
        }
        _client = next;
        _events?.cancel();
        _events = next.events.listen(_onEvent);
        if (state.handle == null) {
          unawaited(_open());
        } else {
          unawaited(_reconnect());
        }
      },
    );
    final current = _ref.read(aliceClientProvider);
    if (current != null) {
      _client = current;
      _events = current.events.listen(_onEvent);
    }
  }

  Future<void> _open() async {
    final client = _client ?? _ref.read(aliceClientProvider);
    if (client == null) {
      state = state.copyWith(loading: false, error: 'Not connected.');
      return;
    }
    try {
      final handle = args.storedId == 'new'
          ? await client.createSession(cwd: args.cwd)
          : await client.resume(args.storedId);
      if (!mounted) {
        return;
      }
      state = state.copyWith(
        handle: handle,
        title: state.title.isEmpty ? handle.title : state.title,
        usage: handle.info['usage'] is Map
            ? (handle.info['usage'] as Map).cast<String, dynamic>()
            : state.usage,
        loading: false,
        clearError: true,
      );

      final cache = _ref.read(sessionCacheProvider);
      final cached = await cache.loadMessages(
        client.server.id,
        handle.storedId,
        limit: 40,
      );
      if (cached.isNotEmpty && mounted && state.entries.isEmpty) {
        state = state.copyWith(
          entries: _entriesFromHistory(cached),
          hasOlder: true,
        );
      }

      final page = await client.history(handle.liveId, limit: 40);
      if (!mounted) {
        return;
      }
      await cache.saveMessages(
          client.server.id, handle.storedId, page.messages);
      if (!mounted) {
        return;
      }
      final latest = _entriesFromHistory(page.messages);
      state = state.copyWith(
          entries: _mergeHistory(state.entries, latest),
          hasOlder: page.hasOlder);
    } catch (error) {
      if (mounted) {
        state = state.copyWith(loading: false, error: _friendly(error));
      }
    }
  }

  Future<void> _reconnect() async {
    final client = _client;
    if (client == null) {
      return;
    }
    try {
      final handle = await client.resume(state.handle!.storedId);
      if (!mounted) {
        return;
      }
      state = state.copyWith(handle: handle, clearError: true);
      final page = await client.history(handle.liveId, limit: 40);
      if (mounted) {
        state = state.copyWith(
          entries:
              _mergeHistory(state.entries, _entriesFromHistory(page.messages)),
          hasOlder: page.hasOlder,
        );
      }
    } catch (_) {
      // The connection banner in Home already explains the outage.
    }
  }

  void _onEvent(AliceEvent event) {
    if (event.sessionId.isEmpty || event.sessionId != _liveId) {
      return;
    }
    switch (event.type) {
      case 'message.delta':
        _appendDelta((event.payload['text'] ?? '').toString());
      case 'message.complete':
        _finishTurn(event.payload);
      case 'tool.start':
        _startTool(event.payload);
      case 'tool.complete':
        _finishTool(event.payload);
      case 'approval.request':
        _setApproval(event.payload);
      case 'clarify.request':
        _setPrompt(PromptRequest.fromJson('clarify', event.payload));
      case 'sudo.request':
        _setPrompt(PromptRequest.fromJson('sudo', event.payload));
      case 'secret.request':
        _setPrompt(PromptRequest.fromJson('secret', event.payload));
      case 'session.info':
        _applyInfo(event.payload);
      case 'status.update':
        state = state.copyWith(
          statusText: (event.payload['text'] ?? '').toString(),
        );
      case 'subagent.start':
        _subagentStarted(event.payload);
      case 'subagent.complete':
        _subagentFinished(event.payload);
      case 'error':
        state = state.copyWith(
            error: (event.payload['message'] ?? 'Agent error').toString());
    }
  }

  // ── Streaming ─────────────────────────────────────────────────────────

  void _appendDelta(String text) {
    if (text.isEmpty) {
      return;
    }
    _pendingDeltas.add(
        ChatEntry(id: 'stream', kind: ChatEntryKind.assistant, text: text));
    if (state.running == false) {
      state = state.copyWith(running: true);
    }
    _flushTimer ??= Timer(const Duration(milliseconds: 40), _flushDeltas);
  }

  void _flushDeltas() {
    _flushTimer = null;
    if (_pendingDeltas.isEmpty) {
      return;
    }
    final buffer = StringBuffer(state.streamingText);
    for (final entry in _pendingDeltas) {
      buffer.write(entry.text);
    }
    _pendingDeltas.clear();
    state = state.copyWith(streamingText: buffer.toString(), statusText: null);
  }

  void _finishTurn(Map<String, dynamic> payload) {
    _flushDeltas();
    final text = (payload['text'] ?? state.streamingText).toString();
    final usage = payload['usage'];
    final entries = List<ChatEntry>.of(state.entries);
    if (text.trim().isNotEmpty) {
      entries.add(ChatEntry(
        id: 'assistant-${_localId++}',
        kind: ChatEntryKind.assistant,
        text: text,
      ));
    }
    state = state.copyWith(
      entries: entries,
      streamingText: '',
      running: false,
      statusText: null,
      hasOlder: state.hasOlder,
      usage: usage is Map ? usage.cast<String, dynamic>() : state.usage,
    );
    if (payload['status'] == 'error') {
      state = state.copyWith(error: text.isEmpty ? 'The turn failed.' : text);
    }
    unawaited(_cacheTranscript());
  }

  Future<void> _cacheTranscript() async {
    final client = _client;
    final handle = state.handle;
    if (client == null || handle == null) {
      return;
    }
    try {
      final page = await client.history(handle.liveId, limit: 40);
      await _ref
          .read(sessionCacheProvider)
          .saveMessages(client.server.id, handle.storedId, page.messages);
    } catch (_) {}
  }

  // ── Tools / approvals / prompts ───────────────────────────────────────

  void _startTool(Map<String, dynamic> payload) {
    final tool = ToolActivity(
      id: (payload['tool_id'] ?? '').toString(),
      name: (payload['name'] ?? 'tool').toString(),
      context: (payload['context'] ?? '').toString(),
    );
    state = state.copyWith(
      entries: [
        ...state.entries,
        ChatEntry(
          id: 'tool-${tool.id}-${_localId++}',
          kind: ChatEntryKind.tool,
          text: tool.label,
          tool: tool,
        ),
      ],
    );
  }

  void _finishTool(Map<String, dynamic> payload) {
    final id = (payload['tool_id'] ?? '').toString();
    final entries = List<ChatEntry>.of(state.entries);
    final index = entries.indexWhere((e) => e.tool?.id == id);
    if (index == -1) {
      return;
    }
    final entry = entries[index];
    entry.tool?.complete(payload);
    entry.text = entry.tool?.label ?? entry.text;
    entries[index] = entry;
    state = state.copyWith(entries: entries);
  }

  void _setApproval(Map<String, dynamic> payload) {
    final request = ApprovalRequest.fromJson(payload);
    state = state.copyWith(approval: request);
    _ref
        .read(pendingRequestsProvider.notifier)
        .setFor(_liveId, request.command);
    if (!_ref.read(appVisibilityProvider)) {
      unawaited(Notifications.instance.approval(state.title, request.command));
    }
  }

  void _setPrompt(PromptRequest prompt) {
    state = state.copyWith(prompt: prompt);
    _ref.read(pendingRequestsProvider.notifier).setFor(
          _liveId,
          prompt.kind == 'secret' ? 'Needs ${prompt.envVar}' : prompt.kind,
        );
    if (!_ref.read(appVisibilityProvider)) {
      unawaited(Notifications.instance.approval(state.title, prompt.question));
    }
  }

  void _applyInfo(Map<String, dynamic> payload) {
    final usage = payload['usage'];
    state = state.copyWith(
      title: (payload['title'] ?? state.title).toString(),
      usage: usage is Map ? usage.cast<String, dynamic>() : state.usage,
      running: payload['running'] == true || state.running,
    );
  }

  void _subagentStarted(Map<String, dynamic> payload) {
    final id =
        (payload['subagent_id'] ?? payload['id'] ?? '${_localId++}').toString();
    final title =
        (payload['text'] ?? payload['goal'] ?? payload['name'] ?? 'Subagent')
            .toString();
    state = state.copyWith(
        subagents: [...state.subagents, SubagentInfo(id: id, title: title)]);
  }

  void _subagentFinished(Map<String, dynamic> payload) {
    final id = (payload['subagent_id'] ?? payload['id'] ?? '').toString();
    state = state.copyWith(
      subagents: [
        for (final sub in state.subagents)
          sub.id == id
              ? (SubagentInfo(id: sub.id, title: sub.title, running: false))
              : sub,
      ],
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────

  Future<void> send(String text,
      {List<MapEntry<String, List<int>>> attachments = const []}) async {
    final client = _client;
    final handle = state.handle;
    final trimmed = text.trim();
    if (client == null ||
        handle == null ||
        (trimmed.isEmpty && attachments.isEmpty)) {
      return;
    }
    state = state.copyWith(
      entries: [
        ...state.entries,
        ChatEntry(
          id: 'user-${_localId++}',
          kind: ChatEntryKind.user,
          text: trimmed.isEmpty ? '[image]' : trimmed,
        ),
      ],
      running: true,
      clearError: true,
      clearStatus: true,
    );
    try {
      for (final attachment in attachments) {
        final path = await client.upload(
          Uint8List.fromList(attachment.value),
          attachment.key,
        );
        await client.attachImage(handle.liveId, path);
      }
      await client.prompt(handle.liveId, trimmed.isEmpty ? '[image]' : trimmed);
    } catch (error) {
      if (mounted) {
        state = state.copyWith(running: false, error: _friendly(error));
      }
    }
  }

  Future<void> loadOlder() async {
    final client = _client;
    final handle = state.handle;
    if (client == null || handle == null || !state.hasOlder) {
      return;
    }
    final firstSeq = state.entries
        .where((e) => e.seq != null)
        .map((e) => e.seq!)
        .fold<int?>(null, (min, seq) => min == null || seq < min ? seq : min);
    if (firstSeq == null) {
      return;
    }
    try {
      final page =
          await client.history(handle.liveId, limit: 30, beforeSeq: firstSeq);
      if (mounted) {
        state = state.copyWith(
          entries:
              _mergeHistory(state.entries, _entriesFromHistory(page.messages)),
          hasOlder: page.hasOlder,
        );
      }
    } catch (_) {}
  }

  Future<void> approve(String choice) async {
    final client = _client;
    if (client == null) {
      return;
    }
    try {
      await client.approve(_liveId, choice);
    } finally {
      state = state.copyWith(clearApproval: true);
      _ref.read(pendingRequestsProvider.notifier).clear(_liveId);
    }
  }

  Future<void> answerPrompt(String value) async {
    final client = _client;
    final prompt = state.prompt;
    if (client == null || prompt == null) {
      return;
    }
    try {
      switch (prompt.kind) {
        case 'clarify':
          await client.answerClarify(_liveId, prompt.requestId, value);
        case 'sudo':
          await client.answerSudo(_liveId, prompt.requestId, value);
        case 'secret':
          await client.answerSecret(_liveId, prompt.requestId, value);
      }
    } finally {
      state = state.copyWith(clearPrompt: true);
      _ref.read(pendingRequestsProvider.notifier).clear(_liveId);
    }
  }

  Future<void> interrupt() async {
    final client = _client;
    if (client != null) {
      await client.interrupt(_liveId);
    }
  }

  Future<void> compress() async {
    final client = _client;
    if (client != null) {
      await client.compress(_liveId);
    }
  }

  Future<void> branch() async {
    final client = _client;
    if (client != null) {
      await client.branch(_liveId);
    }
  }

  Future<void> rename(String title) async {
    final client = _client;
    if (client != null && title.trim().isNotEmpty) {
      await client.setTitle(_liveId, title.trim());
      state = state.copyWith(title: title.trim());
    }
  }

  Future<void> deleteSession() async {
    final client = _client;
    if (client != null) {
      await client.deleteSession(_liveId);
    }
  }

  // ── History mapping ───────────────────────────────────────────────────

  List<ChatEntry> _entriesFromHistory(List<HistoryMessage> messages) {
    final entries = <ChatEntry>[];
    for (final message in messages) {
      switch (message.role) {
        case 'user':
          entries.add(ChatEntry(
            id: 'h-${message.seq}',
            kind: ChatEntryKind.user,
            text: message.text,
            seq: message.seq,
          ));
        case 'assistant':
          if (message.text.trim().isNotEmpty) {
            entries.add(ChatEntry(
              id: 'h-${message.seq}',
              kind: ChatEntryKind.assistant,
              text: message.text,
              seq: message.seq,
            ));
          }
        case 'tool':
          entries.add(ChatEntry(
            id: 'h-${message.seq}',
            kind: ChatEntryKind.tool,
            text: message.name ?? 'tool',
            seq: message.seq,
            tool: ToolActivity(
              id: 'h-${message.seq}',
              name: message.name ?? 'tool',
              context: message.context ?? '',
            )..status = 'done',
          ));
        default:
          entries.add(ChatEntry(
            id: 'h-${message.seq}',
            kind: ChatEntryKind.notice,
            text: message.text,
            seq: message.seq,
          ));
      }
    }
    return entries;
  }

  List<ChatEntry> _mergeHistory(
      List<ChatEntry> current, List<ChatEntry> incoming) {
    final byId = <String, ChatEntry>{};
    for (final entry in [...incoming, ...current]) {
      byId.putIfAbsent(entry.id, () => entry);
    }
    final merged = byId.values.toList()
      ..sort((a, b) {
        if (a.seq == null && b.seq == null) {
          return 0;
        }
        if (a.seq == null) {
          return 1;
        }
        if (b.seq == null) {
          return -1;
        }
        return a.seq!.compareTo(b.seq!);
      });
    return merged;
  }

  String _friendly(Object error) {
    if (error is TimeoutException) {
      return 'The computer did not answer in time.';
    }
    return error.toString().replaceFirst('Exception: ', '');
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _events?.cancel();
    final live = _liveId;
    if (live.isNotEmpty) {
      try {
        _ref.read(pendingRequestsProvider.notifier).clear(live);
      } catch (_) {
        // The container may already be disposing (app teardown).
      }
    }
    super.dispose();
  }
}

final chatControllerProvider = StateNotifierProvider.autoDispose
    .family<ChatController, ChatState, ChatArgs>(
  (ref, args) => ChatController(ref, args),
);
