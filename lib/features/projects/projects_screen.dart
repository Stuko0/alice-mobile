import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../design/theme.dart';
import '../../design/widgets.dart';
import '../../net/connection.dart';
import '../../protocol/models.dart';

final projectsProvider =
    FutureProvider.autoDispose<List<ProjectInfo>>((ref) async {
  final client = ref.watch(aliceClientProvider);
  if (client == null) {
    return const [];
  }
  return client.projectsTree();
});

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Projects'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(projectsProvider),
          ),
        ],
      ),
      body: projects.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => EmptyState(
          icon: Icons.folder_off_outlined,
          title: 'Could not load projects',
          body: '$error',
          action: FilledButton(
            onPressed: () => ref.invalidate(projectsProvider),
            child: const Text('Retry'),
          ),
        ),
        data: (rows) {
          if (rows.isEmpty) {
            return const EmptyState(
              icon: Icons.folder_outlined,
              title: 'No projects yet',
              body:
                  'Start a session in a folder on your computer and it will show up here.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(projectsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) =>
                  _ProjectCard(project: rows[index]),
            ),
          );
        },
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.project});

  final ProjectInfo project;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kOutline),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProjectBadge(label: project.label, size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                    Text(
                      '${project.sessionCount} sessions · ${p.basename(project.path)}',
                      style: const TextStyle(color: kMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'New session here',
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                onPressed: project.path.isEmpty
                    ? null
                    : () => context.push(
                        '/chat/new?cwd=${Uri.encodeComponent(project.path)}'),
              ),
            ],
          ),
          for (final session in project.previews)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 2, right: 4),
              title: Text(
                session.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5),
              ),
              subtitle: Text(
                relativeTime(session.updatedAt),
                style: const TextStyle(color: kMuted, fontSize: 11),
              ),
              trailing:
                  const Icon(Icons.chevron_right, size: 18, color: kMuted),
              onTap: () => context.push(
                '/chat/${Uri.encodeComponent(session.id)}'
                '?title=${Uri.encodeComponent(session.displayTitle)}',
              ),
            ),
        ],
      ),
    );
  }
}
