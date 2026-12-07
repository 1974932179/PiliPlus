import 'dart:async' show FutureOr;

import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

typedef EndVideoSource = ({String bvid, int cid});

/// Decide whether EOF stays on this video. Wait for auto-related to resolve;
/// starting a query is not proof that there is a next video.
Future<bool> stopsOnCurrentVideo(
  PlayRepeat mode, {
  required void Function() replay,
  required FutureOr<bool> Function() next,
}) async {
  switch (mode) {
    case PlayRepeat.singleCycle:
      replay();
      return false;
    case PlayRepeat.listOrder:
    case PlayRepeat.listCycle:
    case PlayRepeat.autoPlayRelated:
      return !await next();
    case PlayRepeat.pause:
      return true;
  }
}

/// One terminal decision per playback of a part. An in-flight related-video
/// lookup must not take over after replay, leaving the page, or switching part.
final class VideoEndSession extends ValueNotifier<EndVideoSource?> {
  VideoEndSession() : super(null);

  EndVideoSource? _completed;
  int _generation = 0;
  bool get hasCompletion => _completed != null;

  int? begin(EndVideoSource source) {
    if (_completed == source) return null;
    _completed = source;
    value = null;
    return ++_generation;
  }

  bool accepts(int ticket, EndVideoSource current) =>
      ticket == _generation && _completed == current;

  void finish(int ticket, EndVideoSource current) {
    if (accepts(ticket, current)) value = current;
  }

  void dismiss() {
    ++_generation;
    value = null;
  }

  void restart() {
    if (_completed == null) return;
    _completed = null;
    dismiss();
  }
}
