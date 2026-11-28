import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../auth/pairing_service.dart';
import '../../auth/server_store.dart';
import '../../core/notifications.dart';
import '../../design/theme.dart';
import '../../design/widgets.dart';
import '../../net/connection.dart';
import '../../storage/session_cache.dart';
import '../pairing/pair_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _version = '';
  DeviceInfo? _device;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => _version = '${info.version}+${info.buildNumber}');
      }
    } catch (_) {}
    final server = ref.read(connectionProvider).server;
    if (server != null) {
      final device = await ref.read(pairingServiceProvider).me(server);
      if (mounted) {
        setState(() => _device = device);
      }
    }
  }

  Future<void> _revoke() async {
    final server = ref.read(connectionProvider).server;
    if (server == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke this device?'),
        content: const Text(
            'The token will stop working immediately. Pair again to reconnect.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Revoke')),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await ref.read(pairingServiceProvider).revoke(server);
    await ref.read(connectionProvider.notifier).disconnect();
    await ref.read(serversProvider.notifier).remove(server.id);
    if (mounted) {
      context.go('/servers');
    }
  }

  Future<void> _clearCache() async {
    await ref.read(sessionCacheProvider).clear();
    if (mounted) {
      setState(() => _notice = 'Cached sessions cleared.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = ref.watch(connectionProvider);
    final server = connection.server;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const SectionHeader('Computer'),
          ListTile(
            leading: ProjectBadge(label: server?.label ?? 'A', size: 34),
            title: Text(server?.label ?? 'Not connected'),
            subtitle: Text(
              server == null
                  ? 'Pair a computer to get started'
                  : '${server.host}:${server.port}',
              style: const TextStyle(color: kMuted, fontSize: 12),
            ),
            trailing: TextButton(
              onPressed: () => context.push('/servers'),
              child: const Text('Manage'),
            ),
          ),
          if (_device != null)
            ListTile(
              leading: const Icon(Icons.phone_android, size: 18),
              title: Text(_device!.name),
              subtitle: Text(
                '${_device!.id} · ${_device!.scopes.join(', ')}',
                style: const TextStyle(color: kMuted, fontSize: 11.5),
              ),
              trailing:
                  TextButton(onPressed: _revoke, child: const Text('Revoke')),
            ),
          const Divider(),
          const SectionHeader('Notifications'),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Enable notifications'),
            subtitle: const Text(
              'Get pinged when Alice needs an approval or an answer.',
              style: TextStyle(color: kMuted, fontSize: 12),
            ),
            trailing: FilledButton.tonal(
              onPressed: () async {
                await Notifications.instance.init();
                if (mounted) {
                  setState(() => _notice =
                      'Notifications enabled (if the system allows them).');
                }
              },
              child: const Text('Enable'),
            ),
          ),
          const Divider(),
          const SectionHeader('Storage'),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Clear cached sessions'),
            subtitle: const Text(
              'Removes the offline copy. Your sessions stay on the computer.',
              style: TextStyle(color: kMuted, fontSize: 12),
            ),
            onTap: _clearCache,
          ),
          const Divider(),
          const SectionHeader('About'),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Alice Mobile'),
            subtitle: Text(
              'Version ${_version.isEmpty ? '—' : _version}\nMIT licensed. Sessions run on your computer; this app is the remote.',
              style: const TextStyle(color: kMuted, fontSize: 12, height: 1.4),
            ),
          ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Text(_notice!,
                  style: const TextStyle(color: kAccent, fontSize: 12.5)),
            ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
