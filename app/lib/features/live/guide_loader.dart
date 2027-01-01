import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../core/constants.dart';
import '../../data/models/models.dart';

/// Fetches the guide for the channel cards on screen, one request at a time.
///
/// A panel answers for one channel per request, and a wall of cards shows a
/// dozen at once. So a card asks when it appears and withdraws when it leaves:
/// scrolling past a channel costs nothing, and what is left is asked for slowly,
/// [gap] apart. The repository answers from its own cache where it can, and
/// those answers do not wait.
class GuideLoader {
  GuideLoader(
    this._load, {
    this.settle = const Duration(milliseconds: 500),
    this.gap = epgPrefetchGap,
  });

  final Future<List<EpgProgram>> Function(int streamId) _load;

  /// How long a card has to stay on screen before its guide is asked for.
  final Duration settle;
  final Duration gap;

  final Map<int, ValueNotifier<List<EpgProgram>?>> _guides = {};
  final LinkedHashMap<int, int> _wanted = LinkedHashMap();
  Timer? _timer;
  bool _busy = false;
  bool _disposed = false;

  /// The guide of a channel: null until it is known, empty when it has none.
  ValueListenable<List<EpgProgram>?> guide(int streamId) =>
      _guides.putIfAbsent(streamId, () => ValueNotifier(null));

  void want(int streamId) {
    if (_disposed) return;
    guide(streamId);
    if (_guides[streamId]!.value != null) return;
    _wanted.update(streamId, (count) => count + 1, ifAbsent: () => 1);
    _schedule(settle);
  }

  void release(int streamId) {
    final count = _wanted[streamId];
    if (count == null) return;
    if (count > 1) {
      _wanted[streamId] = count - 1;
    } else {
      _wanted.remove(streamId);
    }
  }

  void _schedule(Duration delay) {
    if (_disposed || _busy || _wanted.isEmpty) return;
    _timer ??= Timer(delay, _next);
  }

  Future<void> _next() async {
    _timer = null;
    if (_disposed || _wanted.isEmpty) return;
    _busy = true;
    final streamId = _wanted.keys.first;
    final watch = Stopwatch()..start();
    List<EpgProgram> programs;
    try {
      programs = await _load(streamId);
    } catch (_) {
      programs = const [];
    }
    _busy = false;
    if (_disposed) return;
    _wanted.remove(streamId);
    _guides[streamId]!.value = programs;
    _schedule(watch.elapsedMilliseconds < 25 ? Duration.zero : gap);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _wanted.clear();
    for (final guide in _guides.values) {
      guide.dispose();
    }
  }
}
