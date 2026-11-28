import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/server_store.dart';
import '../../design/theme.dart';
import '../../design/widgets.dart';
import '../../net/connection.dart';
import '../../net/server_config.dart';

class ConnectionsScreen extends ConsumerWidget {
  const ConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(serversProvider);
    final connection = ref.watch(connectionProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alice'),
        actions: [
          IconButton(
            tooltip: 'Pair a computer',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => context.push('/pair'),
          ),
        ],
      ),
      body: servers.isEmpty
          ? EmptyState(
              icon: Icons.computer,
              title: 'No computers yet',
              body:
                  'Run `alice pair --mobile` on the machine running Alice, then '
                  'scan the QR or type the code.',
              action: FilledButton.icon(
                onPressed: () => context.push('/pair'),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Pair a computer'),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: servers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final server = servers[index];
                final isActive = connection.server?.id == server.id;
                final status = isActive
                    ? connection.status
                    : ConnectionStatus.disconnected;
                return _ServerTile(
                  server: server,
                  status: status,
                  error: isActive ? connection.error : null,
                  onTap: () => _connect(context, ref, server),
                  onLongPress: () => _confirmDelete(context, ref, server),
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: FilledButton.tonalIcon(
          onPressed: () => context.push('/pair'),
          icon: const Icon(Icons.add),
          label: const Text('Add computer'),
        ),
      ),
    );
  }

  Future<void> _connect(
      BuildContext context, WidgetRef ref, ServerConfig server) async {
    ref.read(activeServerIdProvider.notifier).state = server.id;
    await ref.read(connectionProvider.notifier).connect(server);
    if (ref.read(connectionProvider).isConnected && context.mounted) {
      context.go('/');
    }
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, ServerConfig server) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove computer?'),
        content:
            Text('${server.label} will be forgotten. The device token stays '
                'valid on the server until you run `alice devices revoke`.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(serversProvider.notifier).remove(server.id);
    }
  }
}

class _ServerTile extends StatelessWidget {
  const _ServerTile({
    required this.server,
    required this.status,
    required this.onTap,
    required this.onLongPress,
    this.error,
  });

  final ServerConfig server;
  final ConnectionStatus status;
  final String? error;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      ConnectionStatus.connected => const Color(0xFF5BD6A2),
      ConnectionStatus.connecting => const Color(0xFFFFC45C),
      ConnectionStatus.error => const Color(0xFFFF6B6B),
      ConnectionStatus.disconnected => kMuted,
    };
    final label = switch (status) {
      ConnectionStatus.connected => 'Connected',
      ConnectionStatus.connecting => 'Connecting…',
      ConnectionStatus.error => error ?? 'Unreachable',
      ConnectionStatus.disconnected => 'Tap to connect',
    };

    return Material(
      color: kSurfaceHigh,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ProjectBadge(label: server.label),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      server.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        StatusDot(color: color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${server.host}:${server.port} · $label',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: kMuted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: kMuted),
            ],
          ),
        ),
      ),
    );
  }
}
