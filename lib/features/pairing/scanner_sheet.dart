import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../design/theme.dart';
import '../../platform/app_settings.dart';

/// What to tell the user when the camera cannot start, plus which recovery
/// actions make sense for that failure.
class ScannerFailure {
  const ScannerFailure({
    required this.title,
    required this.body,
    this.details = '',
    this.needsSettings = false,
  });

  final String title;
  final String body;

  /// Native code + message, shown small so a report can quote it. Empty when
  /// the platform gave us nothing useful.
  final String details;

  /// The camera permission was refused and only the system settings can fix it.
  final bool needsSettings;
}

/// Map a scanner exception to copy.
///
/// [MobileScanner] hides the real error in release builds (`kDebugMode` gates
/// the message), which is why a denied permission and a busy camera both read
/// as "An unexpected error occurred". Translating the code ourselves keeps the
/// reason visible and decides whether "Open settings" is the right action.
ScannerFailure scannerFailureFor(MobileScannerException? error) {
  final code = error?.errorCode;
  final native = error?.errorDetails;
  final details = <String>[
    if (code != null) code.name,
    if ((native?.code ?? '').isNotEmpty) native!.code!,
    if ((native?.message ?? '').isNotEmpty) native!.message!,
  ].join(' · ');

  switch (code) {
    case MobileScannerErrorCode.permissionDenied:
      return ScannerFailure(
        title: 'Camera permission is off',
        body: 'Alice needs the camera to read the QR code. Allow camera access '
            'for Alice in Android settings, then try again — or type the code '
            'shown on your computer.',
        details: details,
        needsSettings: true,
      );
    case MobileScannerErrorCode.unsupported:
    case MobileScannerErrorCode.controllerUninitialized:
      return ScannerFailure(
        title: 'No usable camera',
        body: 'This device did not report a camera Alice can open. You can '
            'pick the QR from a photo, or type the code shown on your computer.',
        details: details,
      );
    case MobileScannerErrorCode.controllerAlreadyInitialized:
      return ScannerFailure(
        title: 'The camera is already running',
        body: 'Close this sheet and open the scanner again.',
        details: details,
      );
    case MobileScannerErrorCode.controllerInitializing:
    case MobileScannerErrorCode.controllerNotAttached:
      return ScannerFailure(
        title: 'The camera is still starting',
        body: 'Give it a moment and try again. If it keeps happening, pick the '
            'QR from a photo or type the code.',
        details: details,
      );
    case MobileScannerErrorCode.controllerDisposed:
    case MobileScannerErrorCode.genericError:
    case null:
      return ScannerFailure(
        title: 'The camera could not start',
        body: 'Something on this device blocked the camera. Try again, pick the '
            'QR from a photo, or type the code shown on your computer.',
        details: details,
      );
  }
}

/// Full-screen-ish scanner: live camera, gallery fallback and a manual exit.
class ScannerSheet extends StatefulWidget {
  const ScannerSheet({super.key});

  @override
  State<ScannerSheet> createState() => _ScannerSheetState();
}

class _ScannerSheetState extends State<ScannerSheet>
    with WidgetsBindingObserver {
  // autoStart is off on purpose: we start after the first frame and only while
  // the app is resumed. Auto-starting during the permission dialog is what
  // races mobile_scanner's own lifecycle handling and surfaces as
  // "An unexpected error occurred".
  late final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  bool _handled = false;
  bool _starting = false;
  bool _galleryBusy = false;
  String? _galleryMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_startCamera()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _startCamera() async {
    if (_starting || _handled || !mounted) {
      return;
    }
    setState(() {
      _starting = true;
      _galleryMessage = null;
    });
    try {
      await _controller.start();
    } catch (_) {
      // The controller stores the failure in `value.error`; the panel renders
      // it from there. Swallowing here avoids an unhandled async error.
    } finally {
      if (mounted) {
        setState(() => _starting = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The permission dialog pauses the activity before the controller is
    // ready; acting on those transitions is what double-starts the camera.
    if (!_controller.value.hasCameraPermission) {
      return;
    }
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_controller.start());
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_controller.stop());
    }
  }

  void _close([String? value]) {
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(value);
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) {
      return;
    }
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.trim().isNotEmpty) {
        _handled = true;
        _close(value);
        return;
      }
    }
  }

  Future<void> _scanFromPhoto() async {
    if (_galleryBusy) {
      return;
    }
    setState(() {
      _galleryBusy = true;
      _galleryMessage = null;
    });
    try {
      final file = await ImagePicker()
          .pickImage(source: ImageSource.gallery, imageQuality: 100);
      if (file == null || !mounted) {
        return;
      }
      final capture = await _controller.analyzeImage(
        file.path,
        formats: const [BarcodeFormat.qrCode],
      );
      String? value;
      for (final barcode in capture?.barcodes ?? const <Barcode>[]) {
        final raw = barcode.rawValue;
        if (raw != null && raw.trim().isNotEmpty) {
          value = raw;
          break;
        }
      }
      if (!mounted) {
        return;
      }
      if (value == null) {
        setState(() => _galleryMessage = 'No QR code found in that photo.');
        return;
      }
      _handled = true;
      _close(value);
    } catch (error) {
      if (mounted) {
        setState(() => _galleryMessage = 'Could not read that photo: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _galleryBusy = false);
      }
    }
  }

  Future<void> _openSettings() async {
    final opened = await openAppSettings();
    if (!opened && mounted) {
      setState(() => _galleryMessage =
          'Open Android Settings → Apps → Alice → Permissions → Camera.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;

    return SafeArea(
      top: false,
      child: SizedBox(
        height: height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Point the camera at the QR code',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _close(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close scanner',
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                    placeholderBuilder: (context) => const ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                    errorBuilder: (context, error) => ScannerErrorPanel(
                      failure: scannerFailureFor(error),
                      onOpenSettings: _openSettings,
                      onPickPhoto: _scanFromPhoto,
                      onRetry: _startCamera,
                      photoBusy: _galleryBusy,
                      retrying: _starting,
                    ),
                    overlayBuilder: (context, constraints) => const _ScanFrame(),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _galleryBusy ? null : _scanFromPhoto,
                      icon: _galleryBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Scan from a photo'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: () => _close(),
                    child: const Text('Type the code'),
                  ),
                ],
              ),
            ),
            if (_galleryMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  _galleryMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kMuted, fontSize: 12.5),
                ),
              )
            else
              const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}

/// Error state for the preview area: what failed, why it matters and the two
/// ways out that always work (settings for permissions, photo for everything).
class ScannerErrorPanel extends StatelessWidget {
  const ScannerErrorPanel({
    super.key,
    required this.failure,
    required this.onRetry,
    required this.onPickPhoto,
    this.onOpenSettings,
    this.photoBusy = false,
    this.retrying = false,
  });

  final ScannerFailure failure;
  final VoidCallback onRetry;
  final VoidCallback onPickPhoto;
  final Future<void> Function()? onOpenSettings;
  final bool photoBusy;
  final bool retrying;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                failure.needsSettings
                    ? Icons.no_photography_outlined
                    : Icons.videocam_off_outlined,
                color: Colors.white70,
                size: 34,
              ),
              const SizedBox(height: 12),
              Text(
                failure.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                failure.body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              if (failure.details.isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(
                  failure.details,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: retrying ? null : onRetry,
                    icon: retrying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh, size: 18),
                    label: const Text('Try again'),
                  ),
                  if (failure.needsSettings && onOpenSettings != null)
                    OutlinedButton.icon(
                      onPressed: () => unawaited(onOpenSettings!()),
                      icon: const Icon(Icons.settings, size: 18),
                      label: const Text('Open settings'),
                    ),
                  OutlinedButton.icon(
                    onPressed: photoBusy ? null : onPickPhoto,
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Use a photo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanFrame extends StatelessWidget {
  const _ScanFrame();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.68,
          child: AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white70, width: 2),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
