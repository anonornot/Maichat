import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// Screen-owned clock for one incoming reply. Only the live bubble listens;
/// recycling list children never starts a timer or replays history.
class TextingPlayback extends ChangeNotifier {
  final _random = Random();
  Object? _token;
  Timer? _timer;
  int? _total;
  int? _progress;
  bool _held = false;

  /// Null means fully visible. Zero shows typing dots even while the provider
  /// is still composing the answer.
  int? visibleLines;

  /// Called during the screen's build, before it builds the target row. A
  /// skipped token is consumed: subsequent rebuilds cannot start it again.
  void sync({
    required Object? token,
    required bool skip,
    required bool hold,
    required bool complete,
    required int Function() countLines,
    required int minMs,
    required int maxMs,
  }) {
    if (!identical(_token, token)) {
      _timer?.cancel();
      _timer = null;
      _token = token;
      _total = null;
      _progress = token == null ? null : 0;
      visibleLines = _progress;
    }
    _held = hold;
    if (skip || token == null) {
      _timer?.cancel();
      _timer = null;
      _progress = null;
    } else if (complete && _progress != null && _total == null) {
      _total = countLines();
      if (_total == 0 || maxMs == 0) {
        _progress = null;
      } else {
        void schedule() {
          final ms = minMs + _random.nextInt(maxMs - minMs + 1);
          _timer = Timer(Duration(milliseconds: ms), () {
            final next = _progress! + 1;
            if (next == _total) {
              _progress = null;
              _timer = null;
            } else {
              _progress = next;
              schedule();
            }
            if (!_held) {
              visibleLines = _progress;
              notifyListeners();
            }
          });
        }

        schedule();
      }
    }
    // Hold the actual row height while reading older turns in the reverse
    // list. Time still passes; returning to the bottom catches it up at once.
    if (!hold || skip || visibleLines == null) visibleLines = _progress;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
