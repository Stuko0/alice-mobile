import 'package:alice_mobile/auth/secure_store.dart';
import 'package:alice_mobile/auth/server_store.dart';
import 'package:alice_mobile/features/connections/connections_screen.dart';
import 'package:alice_mobile/features/pairing/pair_screen.dart';
import 'package:alice_mobile/net/server_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {SecureStore? store}) => ProviderScope(
      overrides: [
        if (store != null) secureStoreProvider.overrideWithValue(store),
      ],
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('empty state explains how to pair', (tester) async {
    await tester.pumpWidget(
      _app(const ConnectionsScreen(), store: MemorySecureStore()),
    );
    await tester.pumpAndSettle();

    expect(find.text('No computers yet'), findsOneWidget);
    expect(find.text('Pair a computer'), findsWidgets);
  });

  testWidgets('lists saved computers', (tester) async {
    final store = MemorySecureStore();
    await ServerStore(store).save(const [
      ServerConfig(
          id: 'dev_1',
          name: 'Studio',
          host: '192.168.1.10',
          port: 9119,
          token: 't'),
    ]);

    await tester.pumpWidget(_app(const ConnectionsScreen(), store: store));
    await tester.pumpAndSettle();

    expect(find.text('Studio'), findsOneWidget);
    expect(find.textContaining('192.168.1.10:9119'), findsOneWidget);
  });

  testWidgets('pair screen exposes the manual path', (tester) async {
    await tester.pumpWidget(
      _app(const PairScreen(), store: MemorySecureStore()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Scan QR code'), findsOneWidget);
    expect(find.text('Pairing code'), findsOneWidget);
    expect(find.text('Host / IP'), findsOneWidget);
    expect(find.text('Pair'), findsOneWidget);
  });
}
