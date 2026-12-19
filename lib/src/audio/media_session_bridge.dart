import 'dart:async';

import 'package:flutter_gizlet/media.dart';

import '../storage/app_store.dart';
import 'player_controller.dart';

/// Connects [XmPlayerController] to Gizlet OS's system media session
/// (`background = ["audio"]`) for the FN menu, Now Playing dock, headphone
/// controls, and Bluetooth remotes.
class XmMediaSessionBridge {
  XmMediaSessionBridge({
    required this.player,
    required this.store,
    required this.queueHeading,
    GizletMediaSession? session,
  }) : session = session ?? GizletMediaSession();

  final XmPlayerController player;
  final AppStore store;
  final String Function() queueHeading;
  final GizletMediaSession session;

  static const Set<MediaAction> supportedActions = {
    MediaAction.play,
    MediaAction.pause,
    MediaAction.next,
    MediaAction.previous,
    MediaAction.seek,
    MediaAction.skipTo,
    MediaAction.stop,
  };

  StreamSubscription<MediaCommand>? _commandSub;
  bool _started = false;
  Future<void> _syncChain = Future.value();

  String? _lastInfoKey;
  String? _lastListKey;

  /// Queue index of the first item of the list sent to the system, which
  /// shows at most 200 items: a window around the current episode.
  int _windowStart = 0;
  int? _lastIndex;
  MediaState? _lastState;
  int _lastSentPositionSec = -999;

  void start() {
    if (_started) return;
    _started = true;
    player.addListener(_onChanged);
    _commandSub = session.commands.listen(_handleCommand);
    _onChanged();
  }

  Future<void> dispose() async {
    if (!_started) return;
    _started = false;
    player.removeListener(_onChanged);
    await _commandSub?.cancel();
    _commandSub = null;
    await _syncChain;
    if (_lastState != null) {
      await session.end();
    }
  }

  Future<void> _handleCommand(MediaCommand command) async {
    switch (command) {
      case MediaPlay():
        await player.resume();
      case MediaPause():
        await player.pause();
      case MediaNext():
        await player.nextEpisode();
      case MediaPrevious():
        await player.previousEpisode();
      case MediaSeek():
        await player.seek(command.position);
      case MediaSkipTo(:final index):
        await player.jumpToQueueIndex(_windowStart + index);
      case MediaStop():
        await player.stop();
    }
    _onChanged();
  }

  void _onChanged() {
    if (!_started) return;
    _syncChain = _syncChain.then((_) => _sync()).catchError((Object _) {});
  }

  Future<void> _sync() async {
    if (!_started) return;
    final track = player.track;
    final album = player.album;

    final state = switch (player.phase) {
      PlaybackPhase.loading || PlaybackPhase.playing => MediaState.playing,
      PlaybackPhase.paused => MediaState.paused,
      PlaybackPhase.idle || PlaybackPhase.error => MediaState.stopped,
    };

    if (track == null || album == null) {
      if (_lastState != null && _lastState != MediaState.stopped) {
        _lastState = MediaState.stopped;
        await session.setState(MediaState.stopped);
      }
      return;
    }

    if (_lastState == null) {
      await session.setActions(supportedActions);
    }

    final durationSec = player.duration.inSeconds;
    final infoKey = '${track.id}|${track.title}|${album.title}|$durationSec';
    if (infoKey != _lastInfoKey) {
      _lastInfoKey = infoKey;
      final coverUrl = track.cover.isNotEmpty ? track.cover : album.cover;
      final artPath = await store.cacheCoverArt(coverUrl, album.id);
      if (!_started) return;
      await session.setInfo(
        MediaInfo(
          title: track.title,
          artist: album.anchorName.isNotEmpty ? album.anchorName : album.title,
          album: album.title,
          artPath: artPath,
          duration: durationSec > 0 ? Duration(seconds: durationSec) : null,
        ),
      );
    }

    // Gizlet OS media session caps list items at 200.
    final full = player.queue;
    var start = 0;
    if (full.length > 200) {
      start = (player.queueIndex - 100).clamp(0, full.length - 200);
      // Keep the window steady while the current episode stays well inside.
      final keep = _windowStart <= full.length - 200 &&
          player.queueIndex >= _windowStart + 20 &&
          player.queueIndex < _windowStart + 180;
      if (keep) start = _windowStart;
    }
    final queue = full.length > 200 ? full.sublist(start, start + 200) : full;
    final listKey =
        '${album.id}|$start|${queue.length}|${queue.isNotEmpty ? queue.first.id : 0}';
    if (listKey != _lastListKey) {
      _lastListKey = listKey;
      _windowStart = start;
      _lastIndex = null;
      await session.setList(queueHeading(), [
        for (final item in queue)
          MediaItem(
            title: item.title,
            subtitle: item.durationSec > 0
                ? '${item.durationSec ~/ 60}:${(item.durationSec % 60).toString().padLeft(2, '0')}'
                : null,
          ),
      ]);
    }

    final relative = player.queueIndex - _windowStart;
    final currentIdx = relative >= 0 && relative < queue.length ? relative : null;
    if (currentIdx != _lastIndex) {
      _lastIndex = currentIdx;
      await session.setCurrent(currentIdx);
    }

    final posSec = player.position.inSeconds;
    final jumped = (posSec - _lastSentPositionSec).abs() >= 3;
    if (state != _lastState || jumped) {
      _lastState = state;
      _lastSentPositionSec = posSec;
      await session.setState(state, position: player.position);
    }
  }
}
