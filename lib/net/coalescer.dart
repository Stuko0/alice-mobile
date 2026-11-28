import 'dart:async';

/// Batches token deltas before touching the UI.
///
/// The server already coalesces to ~30 fps, but a fast local model can still
/// produce hundreds of `message.delta` frames per second. Rebuilding once per
/// 40 ms keeps the list smooth and the battery happy without a visible delay.
class TextCoalescer {
  TextCoalescer(this._onFlush,
      {this.interval = const Duration(milliseconds: 40)});

  final void Function(String text) _onFlush;
  final Duration interval;
  final StringBuffer _buffer = StringBuffer();
  Timer? _timer;
  bool _disposed = false;

  void add(String chunk) {
    if (_disposed || chunk.isEmpty) {
      return;
    }
    _buffer.write(chunk);
    _timer ??= Timer(interval, flush);
  }

  void flush() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _buffer.isEmpty) {
      return;
    }
    final text = _buffer.toString();
    _buffer.clear();
    _onFlush(text);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _buffer.clear();
  }
}
