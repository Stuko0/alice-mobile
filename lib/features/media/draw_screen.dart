import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../design/theme.dart';

/// Draw on a screenshot to point at the exact change, then return the saved
/// annotated PNG. Matches the "show, don't tell" flow of the official client.
class DrawScreen extends StatefulWidget {
  const DrawScreen({super.key, required this.imagePath});

  final String imagePath;

  @override
  State<DrawScreen> createState() => _DrawScreenState();
}

class _DrawScreenState extends State<DrawScreen> {
  final _strokes = <_Stroke>[];
  final _boundary = GlobalKey();
  Color _color = const Color(0xFFFF3B30);
  _Stroke? _current;

  Future<void> _save() async {
    final boundary = _boundary.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) {
      return;
    }
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return;
    }
    final dir = await getTemporaryDirectory();
    final target = p.join(
        dir.path, 'annotated-${DateTime.now().millisecondsSinceEpoch}.png');
    await File(target).writeAsBytes(bytes.buffer.asUint8List());
    if (mounted) {
      Navigator.of(context).pop(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Draw on image'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo),
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.removeLast()),
          ),
          TextButton(onPressed: _save, child: const Text('Add')),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RepaintBoundary(
              key: _boundary,
              child: Container(
                color: Colors.black,
                child: GestureDetector(
                  onPanStart: (details) {
                    setState(() {
                      _current = _Stroke(_color)
                        ..points.add(details.localPosition);
                      _strokes.add(_current!);
                    });
                  },
                  onPanUpdate: (details) {
                    setState(() => _current?.points.add(details.localPosition));
                  },
                  onPanEnd: (_) => setState(() => _current = null),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(File(widget.imagePath), fit: BoxFit.contain),
                      CustomPaint(painter: _StrokePainter(_strokes)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final color in const [
                    Colors.white,
                    Colors.black,
                    Color(0xFFFF3B30),
                    Color(0xFFFFCC00),
                    Color(0xFF34C759),
                    Color(0xFF0A84FF),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: GestureDetector(
                        onTap: () => setState(() => _color = color),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _color == color ? kAccent : Colors.white24,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stroke {
  _Stroke(this.color);

  final Color color;
  final List<Offset> points = [];
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes);

  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) {
        continue;
      }
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (final point in stroke.points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_StrokePainter oldDelegate) => true;
}
