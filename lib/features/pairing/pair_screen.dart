import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../auth/pair_link.dart';
import '../../auth/pairing_service.dart';
import '../../auth/server_store.dart';
import '../../design/theme.dart';
import '../../net/connection.dart';

final pairingServiceProvider = Provider<PairingService>(
  (ref) => PairingService(ref.read(httpClientProvider)),
);

class PairScreen extends ConsumerStatefulWidget {
  const PairScreen({super.key});

  @override
  ConsumerState<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends ConsumerState<PairScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '9119');
  final _code = TextEditingController();
  final _name = TextEditingController(text: 'My computer');
  bool _tls = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  void _applyLink(PairLink link) {
    setState(() {
      _host.text = link.host;
      _port.text = '${link.port}';
      _code.text = link.code;
      _tls = link.tls;
      if (link.name.isNotEmpty) {
        _name.text = link.name;
      }
    });
    _pair();
  }

  Future<void> _scan() async {
    final raw = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => const _ScannerSheet(),
    );
    if (raw == null || !mounted) {
      return;
    }
    final link = PairLink.parse(raw);
    if (link == null) {
      setState(() => _error = 'That QR is not an Alice pairing code.');
      return;
    }
    _applyLink(link);
  }

  Future<void> _pair() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 0;
    final code = _code.text.trim();
    if (host.isEmpty || port <= 0 || code.isEmpty) {
      setState(() => _error = 'Host, port and code are required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final server = await ref.read(pairingServiceProvider).redeem(
            host: host,
            port: port,
            code: code,
            deviceName: _name.text.trim(),
            tls: _tls,
          );
      await ref.read(serversProvider.notifier).upsert(server);
      ref.read(activeServerIdProvider.notifier).state = server.id;
      await ref.read(connectionProvider.notifier).connect(server);
      if (!mounted) {
        return;
      }
      final connected = ref.read(connectionProvider).isConnected;
      if (!connected) {
        setState(() => _error =
            ref.read(connectionProvider).error ?? 'Could not connect.');
        return;
      }
      context.go('/');
    } on PairingException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Pairing failed: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pair a computer')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text(
            'On the computer running Alice:',
            style: TextStyle(color: kMuted),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurfaceHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kOutline),
            ),
            child: const SelectableText(
              'alice pair --mobile\n'
              '# then: alice serve --host 0.0.0.0 --insecure\n'
              '# or use a Tailscale / Cloudflare tunnel',
              style: TextStyle(
                  fontFamily: 'monospace', fontSize: 12.5, height: 1.5),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan QR code'),
          ),
          const SizedBox(height: 24),
          const Row(
            children: [
              Expanded(child: Divider()),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text('or enter it',
                    style: TextStyle(color: kMuted, fontSize: 12)),
              ),
              Expanded(child: Divider()),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _host,
                  decoration: const InputDecoration(labelText: 'Host / IP'),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _port,
                  decoration: const InputDecoration(labelText: 'Port'),
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Pairing code'),
            autocorrect: false,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Device name'),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _tls,
            onChanged: (value) => setState(() => _tls = value),
            title: const Text('Use HTTPS / WSS'),
            subtitle: const Text('Required behind a tunnel with TLS',
                style: TextStyle(color: kMuted, fontSize: 12)),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B))),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _pair,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Pair'),
          ),
        ],
      ),
    );
  }
}

class _ScannerSheet extends StatefulWidget {
  const _ScannerSheet();

  @override
  State<_ScannerSheet> createState() => _ScannerSheetState();
}

class _ScannerSheetState extends State<_ScannerSheet> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Point the camera at the QR code'),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: MobileScanner(
                onDetect: (capture) {
                  if (_handled) {
                    return;
                  }
                  for (final barcode in capture.barcodes) {
                    final value = barcode.rawValue;
                    if (value != null && value.isNotEmpty) {
                      _handled = true;
                      Navigator.of(context).pop(value);
                      return;
                    }
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
