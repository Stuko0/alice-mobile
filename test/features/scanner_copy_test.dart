import 'package:alice_mobile/features/pairing/scanner_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

MobileScannerException _error(
  MobileScannerErrorCode code, {
  String? nativeCode,
  String? message,
}) =>
    MobileScannerException(
      errorCode: code,
      errorDetails: MobileScannerErrorDetails(
        code: nativeCode,
        message: message,
      ),
    );

void main() {
  group('scannerFailureFor', () {
    test('a denied permission points at the system settings', () {
      final failure = scannerFailureFor(
        _error(MobileScannerErrorCode.permissionDenied),
      );

      expect(failure.needsSettings, isTrue);
      expect(failure.title, contains('permission'));
      expect(failure.body, contains('settings'));
    });

    test('no camera suggests the photo and manual paths', () {
      final failure = scannerFailureFor(
        _error(MobileScannerErrorCode.unsupported),
      );

      expect(failure.needsSettings, isFalse);
      expect(failure.body, contains('photo'));
      expect(failure.body, contains('type the code'));
    });

    test('a generic camera failure keeps the native details', () {
      final failure = scannerFailureFor(
        _error(
          MobileScannerErrorCode.genericError,
          nativeCode: 'MOBILE_SCANNER_CAMERA_ERROR',
          message: 'Failed to bind to the camera',
        ),
      );

      expect(failure.title, 'The camera could not start');
      expect(failure.details, contains('genericError'));
      expect(failure.details, contains('MOBILE_SCANNER_CAMERA_ERROR'));
      expect(failure.details, contains('Failed to bind to the camera'));
    });

    test('a null error still yields usable copy', () {
      final failure = scannerFailureFor(null);

      expect(failure.title, 'The camera could not start');
      expect(failure.details, isEmpty);
    });

    test('a disposed controller tells the user to reopen the sheet', () {
      final failure = scannerFailureFor(
        _error(MobileScannerErrorCode.controllerAlreadyInitialized),
      );

      expect(failure.title, contains('already running'));
      expect(failure.body, contains('open the scanner again'));
    });
  });
}
