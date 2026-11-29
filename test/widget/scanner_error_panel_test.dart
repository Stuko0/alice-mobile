import 'package:alice_mobile/features/pairing/scanner_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('permission failure offers settings, retry and a photo',
      (tester) async {
    var retried = 0;
    var picked = 0;
    var settings = 0;

    await tester.pumpWidget(
      _app(
        ScannerErrorPanel(
          failure: const ScannerFailure(
            title: 'Camera permission is off',
            body: 'Allow camera access for Alice in Android settings.',
            details: 'permissionDenied · MOBILE_SCANNER_CAMERA_PERMISSION_DENIED',
            needsSettings: true,
          ),
          onOpenSettings: () async => settings++,
          onPickPhoto: () => picked++,
          onRetry: () => retried++,
        ),
      ),
    );

    expect(find.text('Camera permission is off'), findsOneWidget);
    expect(
      find.textContaining('MOBILE_SCANNER_CAMERA_PERMISSION_DENIED'),
      findsOneWidget,
    );

    await tester.tap(find.text('Try again'));
    await tester.tap(find.text('Open settings'));
    await tester.tap(find.text('Use a photo'));
    await tester.pump();

    expect(retried, 1);
    expect(settings, 1);
    expect(picked, 1);
  });

  testWidgets('generic failure hides the settings shortcut', (tester) async {
    await tester.pumpWidget(
      _app(
        ScannerErrorPanel(
          failure: const ScannerFailure(
            title: 'The camera could not start',
            body: 'Try again or type the code.',
          ),
          onPickPhoto: () {},
          onRetry: () {},
        ),
      ),
    );

    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Use a photo'), findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('a retry in flight disables the button', (tester) async {
    await tester.pumpWidget(
      _app(
        ScannerErrorPanel(
          failure: const ScannerFailure(title: 't', body: 'b'),
          onPickPhoto: () {},
          onRetry: () {},
          retrying: true,
        ),
      ),
    );

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Try again'),
    );

    expect(button.onPressed, isNull);
  });
}
