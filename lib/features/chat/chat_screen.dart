import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../design/theme.dart';
import '../../protocol/models.dart';
import '../activity/activity_sheet.dart';
import '../media/draw_screen.dart';
import '../media/media_viewer.dart';
import '../voice/voice_service.dart';
import 'chat_controller.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.storedId,
    this.cwd,
    this.initialTitle,
  });

  final String storedId;
  final String? cwd;
  final String? initialTitle;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _PendingAttachment {
  _PendingAttachment({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _composer = TextEditingController();
  final _scroll = ScrollController();
  final _attachments = <_PendingAttachment>[];
  bool _sending = false;
  bool _dictating = false;

  ChatArgs get _args =>
      ChatArgs(widget.storedId, cwd: widget.cwd, title: widget.initialTitle);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _composer.dispose();
    _scroll.dispose();
    VoiceService.instance.stop();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.pixels <= 80 && !_sending) {
      ref.read(chatControllerProvider(_args).notifier).loadOlder();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send(ChatState state) async {
    final text = _composer.text;
    if (text.trim().isEmpty && _attachments.isEmpty) {
      return;
    }
    setState(() => _sending = true);
    await ref.read(chatControllerProvider(_args).notifier).send(
      text,
      attachments: [
        for (final attachment in _attachments)
          MapEntry(attachment.name, attachment.bytes),
      ],
    );
    if (mounted) {
      setState(() {
        _sending = false;
        _composer.clear();
        _attachments.clear();
      });
      _scrollToBottom();
    }
  }

  Future<void> _pickAttachment() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Photo library'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Camera'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) {
      return;
    }
    final picked =
        await ImagePicker().pickImage(source: source, maxWidth: 2400);
    if (picked == null) {
      return;
    }
    var path = picked.path;
    if (mounted) {
      final annotate = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Annotate image?'),
          content:
              const Text('Draw on it to point at the exact change you want.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Skip')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Draw')),
          ],
        ),
      );
      if (annotate == true && mounted) {
        final annotated = await Navigator.of(context).push<String>(
          MaterialPageRoute(
              builder: (context) => DrawScreen(imagePath: picked.path)),
        );
        if (annotated != null) {
          path = annotated;
        }
      }
    }
    Uint8List? bytes;
    try {
      bytes = await FlutterImageCompress.compressWithFile(
        path,
        minWidth: 1568,
        minHeight: 1568,
        quality: 80,
      );
    } catch (_) {
      bytes = await XFile(path).readAsBytes();
    }
    if (bytes == null || !mounted) {
      return;
    }
    final name = '${p.basenameWithoutExtension(path)}.jpg';
    setState(
        () => _attachments.add(_PendingAttachment(name: name, bytes: bytes!)));
  }

  Future<void> _toggleDictation() async {
    if (_dictating) {
      await VoiceService.instance.stop();
      setState(() => _dictating = false);
      return;
    }
    setState(() => _dictating = true);
    await VoiceService.instance.start((text, isFinal) {
      if (!mounted) {
        return;
      }
      _composer.text = text;
      _composer.selection = TextSelection.collapsed(offset: text.length);
      if (isFinal) {
        setState(() => _dictating = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatControllerProvider(_args));
    final controller = ref.read(chatControllerProvider(_args).notifier);

    ref.listen(chatControllerProvider(_args).select((s) => s.entries.length),
        (previous, next) {
      if (previous != null && next > previous) {
        _scrollToBottom();
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.title.trim().isEmpty ? 'Session' : state.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            Text(
              [
                if (state.model.isNotEmpty) state.model,
                if (state.contextPercent != null)
                  '${state.contextPercent}% ctx',
              ].join(' · '),
              style: const TextStyle(color: kMuted, fontSize: 11.5),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Activity',
            icon: Badge(
              isLabelVisible: state.subagents.any((s) => s.running),
              child: const Icon(Icons.hub_outlined),
            ),
            onPressed: () => showActivitySheet(
              context,
              ref,
              liveId: state.handle?.liveId ?? '',
              subagents: state.subagents,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) => _onMenu(value, state, controller),
            icon: const Icon(Icons.more_vert),
            itemBuilder: (context) => [
              PopupMenuItem(
                  value: 'interrupt',
                  enabled: state.running,
                  child: const Text('Stop turn')),
              const PopupMenuItem(
                  value: 'compress', child: Text('Compress context')),
              const PopupMenuItem(
                  value: 'branch', child: Text('Branch session')),
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(
                  value: 'share', child: Text('Share transcript')),
              const PopupMenuItem(
                  value: 'delete', child: Text('Delete session')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (state.error != null)
            Container(
              width: double.infinity,
              color: const Color(0x22FF6B6B),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                state.error!,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          Expanded(
            child: state.loading && state.entries.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    itemCount: state.entries.length +
                        (state.streamingText.isEmpty ? 0 : 1),
                    itemBuilder: (context, index) {
                      if (index >= state.entries.length) {
                        return _AssistantMessage(
                          text: state.streamingText,
                          streaming: true,
                        );
                      }
                      return _EntryView(entry: state.entries[index]);
                    },
                  ),
          ),
          if (state.running)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    state.statusText?.isNotEmpty == true
                        ? state.statusText!
                        : 'Working…',
                    style: const TextStyle(color: kMuted, fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: controller.interrupt,
                    child: const Text('Stop', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          if (state.approval != null)
            _ApprovalCard(request: state.approval!, controller: controller),
          if (state.prompt != null)
            _PromptCard(prompt: state.prompt!, controller: controller),
          _Composer(
            textController: _composer,
            attachments: _attachments,
            dictating: _dictating,
            sending: _sending,
            onSend: () => _send(state),
            onAttach: _pickAttachment,
            onDictate: _toggleDictation,
            onRemoveAttachment: (index) =>
                setState(() => _attachments.removeAt(index)),
          ),
        ],
      ),
    );
  }

  Future<void> _onMenu(
      String value, ChatState state, ChatController controller) async {
    switch (value) {
      case 'interrupt':
        await controller.interrupt();
      case 'compress':
        await controller.compress();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Compressing context…')),
          );
        }
      case 'branch':
        await controller.branch();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content:
                    Text('Branch created. Reopen the session list to see it.')),
          );
        }
      case 'rename':
        final name = await _askText(context, 'Rename session', state.title);
        if (name != null) {
          await controller.rename(name);
        }
      case 'share':
        final transcript = state.entries
            .where((e) =>
                e.kind == ChatEntryKind.user ||
                e.kind == ChatEntryKind.assistant)
            .map((e) =>
                '${e.kind == ChatEntryKind.user ? 'You' : 'Alice'}: ${e.text}')
            .join('\n\n');
        if (transcript.isNotEmpty) {
          await Share.share(transcript);
        }
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete session?'),
            content:
                const Text('The transcript will be removed from the computer.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel')),
              TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Delete')),
            ],
          ),
        );
        if (confirmed == true) {
          await controller.deleteSession();
          if (mounted) {
            context.pop();
          }
        }
    }
  }

  Future<String?> _askText(BuildContext context, String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _EntryView extends StatelessWidget {
  const _EntryView({required this.entry});

  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    switch (entry.kind) {
      case ChatEntryKind.user:
        return _UserBubble(text: entry.text);
      case ChatEntryKind.assistant:
        return _AssistantMessage(text: entry.text);
      case ChatEntryKind.tool:
        return _ToolCard(tool: entry.tool!);
      case ChatEntryKind.notice:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(entry.text,
              style: const TextStyle(color: kMuted, fontSize: 12)),
        );
    }
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(left: 48, top: 8, bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: kSurfaceHigh,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kOutline),
        ),
        child: SelectableText(text,
            style: const TextStyle(fontSize: 15, height: 1.4)),
      ),
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({required this.text, this.streaming = false});

  final String text;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MarkdownBody(
            data: text,
            selectable: true,
            styleSheet: MarkdownStyleSheet(
              p: const TextStyle(
                  fontSize: 15, height: 1.5, color: Color(0xFFEDEDEF)),
              code: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                backgroundColor: kSurfaceHigh,
              ),
              codeblockDecoration: BoxDecoration(
                color: kSurfaceHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kOutline),
              ),
              blockquoteDecoration: const BoxDecoration(
                border: Border(left: BorderSide(color: kAccent, width: 3)),
              ),
            ),
          ),
          if (!streaming && text.trim().isNotEmpty)
            Row(
              children: [
                _MessageAction(
                  icon: Icons.copy,
                  label: 'Copy',
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied')),
                    );
                  },
                ),
                _MessageAction(
                  icon: Icons.volume_up_outlined,
                  label: 'Speak',
                  onTap: () => VoiceService.instance.speak(text),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MessageAction extends StatelessWidget {
  const _MessageAction(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: label,
      icon: Icon(icon, size: 16, color: kMuted),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ToolCard extends StatefulWidget {
  const _ToolCard({required this.tool});

  final ToolActivity tool;

  @override
  State<_ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends State<_ToolCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    final running = tool.status == 'running';
    final failed = tool.status == 'error';
    final color = failed
        ? const Color(0xFFFF6B6B)
        : running
            ? kAccent
            : kMuted;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      failed ? Icons.error_outline : Icons.bolt,
                      size: 15,
                      color: color,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tool.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (running)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else if (tool.durationS != null)
                      Text(
                        '${tool.durationS!.toStringAsFixed(1)}s',
                        style: const TextStyle(color: kMuted, fontSize: 11),
                      ),
                  ],
                ),
                if (tool.summary != null &&
                    tool.summary!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    tool.summary!,
                    maxLines: _open ? null : 2,
                    overflow: _open ? null : TextOverflow.ellipsis,
                    style: const TextStyle(color: kMuted, fontSize: 12),
                  ),
                ],
                if (_open && tool.inlineDiff != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        tool.inlineDiff!,
                        style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            height: 1.35),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({required this.request, required this.controller});

  final ApprovalRequest request;
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0x1AFF6B6B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x55FF6B6B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.shield_outlined, size: 16, color: Color(0xFFFF6B6B)),
              SizedBox(width: 6),
              Text('Approval needed',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            ],
          ),
          if (request.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(request.description, style: const TextStyle(fontSize: 12.5)),
          ],
          if (request.command.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                request.command,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => controller.approve('deny'),
                  child: const Text('Deny'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => controller.approve('session'),
                  child: const Text('Allow session'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => controller.approve('once'),
                  child: const Text('Allow'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PromptCard extends StatefulWidget {
  const _PromptCard({required this.prompt, required this.controller});

  final PromptRequest prompt;
  final ChatController controller;

  @override
  State<_PromptCard> createState() => _PromptCardState();
}

class _PromptCardState extends State<_PromptCard> {
  final _answer = TextEditingController();

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    final isClarify = prompt.kind == 'clarify';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kOutline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isClarify ? Icons.help_outline : Icons.lock_outline,
                size: 16,
                color: kAccent,
              ),
              const SizedBox(width: 6),
              Text(
                isClarify ? 'Alice has a question' : 'Credentials needed',
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(prompt.question, style: const TextStyle(fontSize: 12.5)),
          if (prompt.choices.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final choice in prompt.choices)
                  ActionChip(
                    label: Text(choice),
                    onPressed: () => widget.controller.answerPrompt(choice),
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            TextField(
              controller: _answer,
              obscureText: !isClarify,
              decoration: InputDecoration(
                hintText:
                    prompt.kind == 'secret' ? prompt.envVar : 'Your answer',
              ),
              onSubmitted: widget.controller.answerPrompt,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => widget.controller.answerPrompt(_answer.text),
                child: const Text('Send'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.textController,
    required this.attachments,
    required this.dictating,
    required this.sending,
    required this.onSend,
    required this.onAttach,
    required this.onDictate,
    required this.onRemoveAttachment,
  });

  final TextEditingController textController;
  final List<_PendingAttachment> attachments;
  final bool dictating;
  final bool sending;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final VoidCallback onDictate;
  final void Function(int index) onRemoveAttachment;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (attachments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < attachments.length; i++)
                      InputChip(
                        label: Text(
                          attachments[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onDeleted: () => onRemoveAttachment(i),
                      ),
                  ],
                ),
              ),
            Container(
              decoration: BoxDecoration(
                color: kSurfaceHigh,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: kOutline),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const Icon(Icons.add),
                    color: kMuted,
                    onPressed: sending ? null : onAttach,
                  ),
                  Expanded(
                    child: TextField(
                      controller: textController,
                      minLines: 1,
                      maxLines: 6,
                      textInputAction: TextInputAction.newline,
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        filled: false,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(dictating ? Icons.mic : Icons.mic_none,
                        color: dictating ? kAccent : kMuted),
                    onPressed: onDictate,
                  ),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          shape: const CircleBorder(),
                          backgroundColor: const Color(0xFFEDEDEF),
                        ),
                        onPressed: sending ? null : onSend,
                        child: sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.arrow_upward,
                                size: 20, color: Colors.black),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen image viewer; tapping an image in the transcript opens it.
void openImage(BuildContext context, String path) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (context) => MediaViewer(path: path)),
  );
}
