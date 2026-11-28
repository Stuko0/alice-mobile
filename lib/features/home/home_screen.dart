import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../auth/server_store.dart';
import '../../design/theme.dart';
import '../../design/widgets.dart';
import '../../net/connection.dart';
import '../../net/server_config.dart';
import '../../protocol/models.dart';
import '../chat/pending_store.dart';
import '../connections/connections_screen.dart';
import 'sessions_controller.dart';

final _autoConnectAttempted = StateProvider<bool>((ref) => false);

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _searching = false;
  String _query = '';
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!mounted || ref.read(_autoConnectAttempted)) {
      return;
    }
    final servers = ref.read(serversProvider);
    if (servers.isEmpty) {
      return;
    }
    ref.read(_autoConnectAttempted.notifier).state = true;
    final connection = ref.read(connectionProvider);
    if (connection.isConnected) {
      await ref.read(sessionsProvider.notifier).refresh();
      return;
    }
    final activeId = ref.read(activeServerIdProvider);
    final server = servers.firstWhere(
      (s) => s.id == activeId,
      orElse: () => servers.first,
    );
    ref.read(activeServerIdProvider.notifier).state = server.id;
    await ref.read(connectionProvider.notifier).connect(server);
    if (mounted) {
      await ref.read(sessionsProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final servers = ref.watch(serversProvider);
    final connection = ref.watch(connectionProvider);
    final sessions = ref.watch(sessionsProvider);
    final pending = ref.watch(pendingRequestsProvider);

    ref.listen(connectionProvider, (previous, next) {
      if (next.isConnected && (previous == null || !previous.isConnected)) {
        ref.read(sessionsProvider.notifier).refresh();
      }
    });
    ref.listen(serversProvider, (previous, next) {
      if ((previous == null || previous.isEmpty) && next.isNotEmpty) {
        _bootstrap();
      }
    });

    if (servers.isEmpty) {
      return const ConnectionsScreen();
    }

    final rows = sessions.valueOrNull ?? const <SessionRow>[];
    final visible = _query.isEmpty
        ? rows
        : rows.where((s) {
            final needle = _query.toLowerCase();
            return s.title.toLowerCase().contains(needle) ||
                s.preview.toLowerCase().contains(needle) ||
                s.cwd.toLowerCase().contains(needle);
          }).toList();

    return Scaffold(
      drawer: _HomeDrawer(server: connection.server),
      appBar: AppBar(
        titleSpacing: 0,
        title: _searching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search sessions',
                  filled: false,
                  border: InputBorder.none,
                ),
                onChanged: (value) => setState(() => _query = value),
              )
            : InkWell(
                onTap: () => _showServerPicker(context, ref),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          connection.server?.label ?? servers.first.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.keyboard_arrow_down,
                          size: 20, color: kMuted),
                    ],
                  ),
                ),
              ),
        actions: [
          if (_searching)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _searching = false;
                  _query = '';
                });
              },
            )
          else ...[
            IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => _searching = true),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                switch (value) {
                  case 'projects':
                    context.push('/projects');
                  case 'settings':
                    context.push('/settings');
                  case 'servers':
                    context.push('/servers');
                  case 'pair':
                    context.push('/pair');
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'projects', child: Text('Projects')),
                PopupMenuItem(value: 'settings', child: Text('Settings')),
                PopupMenuItem(value: 'servers', child: Text('Computers')),
                PopupMenuItem(value: 'pair', child: Text('Pair new computer')),
              ],
            ),
          ],
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(sessionsProvider.notifier).refresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (connection.status == ConnectionStatus.error)
              SliverToBoxAdapter(
                child: _ErrorBanner(
                  message: connection.error ?? 'Disconnected',
                  onRetry: () =>
                      ref.read(connectionProvider.notifier).retryNow(),
                ),
              ),
            if (pending.isNotEmpty)
              SliverToBoxAdapter(
                child: _CatchUpCard(count: pending.length),
              ),
            SliverToBoxAdapter(
              child: SectionHeader(
                'Recents',
                trailing: sessions.isLoading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
              ),
            ),
            if (visible.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.chat_bubble_outline,
                  title: _query.isEmpty ? 'No sessions yet' : 'Nothing matches',
                  body: _query.isEmpty
                      ? 'Start one and it will show up here — on this phone and on the computer.'
                      : 'Try another title, project or preview.',
                  action: _query.isEmpty
                      ? FilledButton.icon(
                          onPressed: () => context.push('/chat/new'),
                          icon: const Icon(Icons.add),
                          label: const Text('New session'),
                        )
                      : null,
                ),
              )
            else
              SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final session = visible[index];
                  return _SessionTile(
                    session: session,
                    onTap: () => context.push(
                      '/chat/${Uri.encodeComponent(session.id)}'
                      '?title=${Uri.encodeComponent(session.displayTitle)}',
                    ),
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/chat/new'),
        backgroundColor: const Color(0xFFEDEDEF),
        foregroundColor: Colors.black,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('New session'),
      ),
    );
  }

  Future<void> _showServerPicker(BuildContext context, WidgetRef ref) async {
    final servers = ref.read(serversProvider);
    final current = ref.read(connectionProvider).server;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: [
                  Text('Computers',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            for (final server in servers)
              ListTile(
                leading: ProjectBadge(label: server.label, size: 30),
                title: Text(server.label),
                subtitle: Text(
                  '${server.host}:${server.port}',
                  style: const TextStyle(color: kMuted, fontSize: 12),
                ),
                trailing: current?.id == server.id
                    ? const Icon(Icons.check, color: kAccent)
                    : null,
                onTap: () async {
                  Navigator.pop(sheetContext);
                  ref.read(activeServerIdProvider.notifier).state = server.id;
                  await ref.read(connectionProvider.notifier).connect(server);
                },
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Pair another computer'),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push('/pair');
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _CatchUpCard extends StatelessWidget {
  const _CatchUpCard({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kSurfaceHigh,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kOutline),
        ),
        child: Row(
          children: [
            const Icon(Icons.layers_outlined, color: kAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Catch up',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    count == 1
                        ? '1 session is waiting on you'
                        : '$count sessions are waiting on you',
                    style: const TextStyle(color: kMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: kMuted),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: const Color(0x22FF6B6B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x55FF6B6B)),
        ),
        child: Row(
          children: [
            Expanded(
                child: Text(message, style: const TextStyle(fontSize: 12.5))),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.onTap});

  final SessionRow session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final project =
        session.cwd.isEmpty ? 'No workspace' : p.basename(session.cwd);
    final subtitle = session.preview.trim().isNotEmpty
        ? session.preview.trim()
        : (session.messageCount > 0
            ? '${session.messageCount} messages'
            : 'Empty session');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ProjectBadge(label: project),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          session.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        relativeTime(session.updatedAt),
                        style: const TextStyle(color: kMuted, fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kMuted, fontSize: 12.5),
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

class _HomeDrawer extends ConsumerWidget {
  const _HomeDrawer({required this.server});

  final ServerConfig? server;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(connectionProvider);
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Row(
                children: [
                  ProjectBadge(label: server?.label ?? 'A', size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          server?.label ?? 'No computer',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          connection.isConnected ? 'Connected' : 'Disconnected',
                          style: TextStyle(
                            color: connection.isConnected
                                ? const Color(0xFF5BD6A2)
                                : kMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Projects'),
              onTap: () {
                Navigator.pop(context);
                context.push('/projects');
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Settings'),
              onTap: () {
                Navigator.pop(context);
                context.push('/settings');
              },
            ),
            ListTile(
              leading: const Icon(Icons.computer),
              title: const Text('Computers'),
              onTap: () {
                Navigator.pop(context);
                context.push('/servers');
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Pair a computer'),
              onTap: () {
                Navigator.pop(context);
                context.push('/pair');
              },
            ),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Sessions run on your computer.\nThis app is the remote.',
                style: TextStyle(color: kMuted, fontSize: 12, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
