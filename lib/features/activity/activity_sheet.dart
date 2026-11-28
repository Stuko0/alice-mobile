import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../net/connection.dart';
import '../../protocol/models.dart';
import '../chat/chat_controller.dart';

/// Bottom sheet with the session's live subagents and background shells.
Future<void> showActivitySheet(
  BuildContext context,
  WidgetRef ref, {
  required String liveId,
  required List<SubagentInfo> subagents,
}) {
  final client = ref.read(aliceClientProvider);
  Future<List<ProcessInfo>> processes =
      client?.processes(liveId) ?? Future.value(const <ProcessInfo>[]);

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: FutureBuilder<List<ProcessInfo>>(
          future: processes,
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <ProcessInfo>[];
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              children: [
                if (subagents.isNotEmpty) ...[
                  const Text('Subagents',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  for (final sub in subagents)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: sub.running
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check, size: 16, color: kMuted),
                      title: Text(sub.title,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        sub.running ? 'Running' : 'Done',
                        style: const TextStyle(color: kMuted, fontSize: 11.5),
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                const Text('Shells',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No background processes.',
                        style: TextStyle(color: kMuted)),
                  ),
                for (final process in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading:
                        const Icon(Icons.terminal, size: 18, color: kMuted),
                    title: Text(
                      process.command,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 12),
                    ),
                    subtitle: Text(process.status,
                        style: const TextStyle(color: kMuted, fontSize: 11)),
                    trailing: IconButton(
                      tooltip: 'Stop',
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      onPressed: () async {
                        await client?.killProcess(liveId, process.id);
                        if (context.mounted) {
                          Navigator.pop(context);
                        }
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
