import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/xm_client.dart';
import '../environment.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'audio_backend.dart';
import 'desktop_audio_backend.dart';
import 'gizlet_audio_backend.dart';

enum PlaybackPhase { idle, loading, playing, paused, error }

enum SleepTimerMode {
  off,
  endOfEpisode,
  min15,
  min30,
  min60;

  Duration? get duration => switch (this) {
    off || endOfEpisode => null,
    min15 => const Duration(minutes: 15),
    min30 => const Duration(minutes: 30),
    min60 => const Duration(minutes: 60),
  };
}

const List<double> kPlaybackSpeeds = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

/// High-level audiobook & podcast player controller.
///
/// Manages stream resolution, episode queue, resume bookmarks, playback speed,
/// sleep timer, auto-advance, and emits state changes for both the UI and
/// [GizletMediaSession].
class XmPlayerController extends ChangeNotifier {
  XmPlayerController({
    required this.client,
    required this.store,
    AudioBackend? backend,
  }) : _backend =
           backend ??
           (isGizletDevice() ? GizletAudioBackend() : DesktopAudioBackend()) {
    _speed = store.playbackSpeed;
    _subs.add(_backend.onPosition.listen(_onPosition));
    _subs.add(_backend.onDuration.listen(_onDuration));
    _subs.add(_backend.onComplete.listen((_) => _onComplete()));
    _subs.add(_backend.onError.listen(_onError));
  }

  final XmClient client;
  final AppStore store;
  final AudioBackend _backend;
  final List<StreamSubscription<Object?>> _subs = [];

  XmAlbum? _album;
  XmTrack? _track;
  List<XmTrack> _queue = const [];
  int _queueIndex = -1;

  PlaybackPhase _phase = PlaybackPhase.idle;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String _qualityLabel = '';
  String? _errorMessage;
  String? _errorCode;
  double _speed = 1.0;

  SleepTimerMode _sleepMode = SleepTimerMode.off;
  DateTime? _sleepDeadline;
  Timer? _sleepTicker;

  int _generation = 0;
  DateTime _lastBookmarkSave = DateTime.fromMillisecondsSinceEpoch(0);

  XmAlbum? get album => _album;
  XmTrack? get track => _track;
  List<XmTrack> get queue => _queue;
  int get queueIndex => _queueIndex;
  PlaybackPhase get phase => _phase;
  Duration get position => _position;
  Duration get duration => _duration;
  String get qualityLabel => _qualityLabel;
  String? get errorMessage => _errorMessage;
  String? get errorCode => _errorCode;
  double get speed => _speed;
  SleepTimerMode get sleepMode => _sleepMode;

  bool get hasTrack => _track != null;
  bool get isPlaying => _phase == PlaybackPhase.playing;
  bool get isLoading => _phase == PlaybackPhase.loading;
  bool get isPaused => _phase == PlaybackPhase.paused;
  bool get hasNext => _queueIndex >= 0 && _queueIndex + 1 < _queue.length;
  bool get hasPrevious => _queueIndex > 0 && _queue.isNotEmpty;

  Duration? get sleepRemaining {
    final d = _sleepDeadline;
    if (d == null) return null;
    final rem = d.difference(DateTime.now());
    return rem.isNegative ? Duration.zero : rem;
  }

  double get progress {
    if (_duration.inMilliseconds <= 0) return 0;
    return (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0);
  }

  void syncInitialSpeed() {
    _speed = store.playbackSpeed;
  }

  /// Plays [track] within [album] and optional [queue].
  ///
  /// Automatically resumes from the saved bookmark unless [fromStart] is true.
  Future<void> playTrack({
    required XmAlbum album,
    required XmTrack track,
    List<XmTrack>? queue,
    bool fromStart = false,
  }) async {
    final gen = ++_generation;
    await _persistBookmarkNow();

    final effectiveQueue = (queue != null && queue.isNotEmpty)
        ? List<XmTrack>.unmodifiable(queue)
        : (_album?.id == album.id && _queue.any((t) => t.id == track.id))
            ? _queue
            : List<XmTrack>.unmodifiable([track]);
    final idx = effectiveQueue.indexWhere((t) => t.id == track.id);

    _album = album;
    _track = track;
    _queue = effectiveQueue;
    _queueIndex = idx >= 0 ? idx : 0;
    _phase = PlaybackPhase.loading;
    _errorMessage = null;
    _errorCode = null;
    _qualityLabel = '';
    _duration = track.durationSec > 0
        ? Duration(seconds: track.durationSec)
        : Duration.zero;

    Duration resumeAt = Duration.zero;
    if (!fromStart) {
      final bm = store.bookmarkFor(track.id);
      if (bm != null && bm.positionMs > 3000) {
        final durMs = bm.durationMs > 0
            ? bm.durationMs
            : _duration.inMilliseconds;
        if (durMs <= 0 || bm.positionMs < durMs - 10000) {
          resumeAt = Duration(milliseconds: bm.positionMs);
        }
      }
    }
    _position = resumeAt;
    notifyListeners();

    try {
      final stream = await client.resolvePlay(
        track.id,
        cookie: store.isSignedIn ? store.cookieHeader : null,
      );
      if (gen != _generation) return;

      _qualityLabel = stream.qualityLabel;
      if (_duration == Duration.zero && stream.durationSec > 0) {
        _duration = Duration(seconds: stream.durationSec);
      }
      await _backend.playUrl(
        stream.url,
        startPosition: resumeAt,
        speed: _speed,
      );
      if (gen != _generation) return;
      _phase = PlaybackPhase.playing;
      await _persistBookmarkNow();
      notifyListeners();
    } on XmApiException catch (e) {
      if (gen != _generation) return;
      _phase = PlaybackPhase.error;
      _errorCode = e.code;
      _errorMessage = e.message;
      notifyListeners();
    } catch (e) {
      if (gen != _generation) return;
      _phase = PlaybackPhase.error;
      _errorCode = 'playback';
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  /// Resumes a saved [ListeningEntry] directly from Home or Recents.
  Future<void> resumeEntry(ListeningEntry entry) async {
    await playTrack(album: entry.album, track: entry.track);
    // In background, hydrate the album's episode queue so Next/Prev work seamlessly.
    unawaited(_hydrateQueueForAlbum(entry.album, entry.track.id));
  }

  Future<void> _hydrateQueueForAlbum(XmAlbum targetAlbum, int activeTrackId) async {
    try {
      final res = await client.albumTracks(
        targetAlbum.id,
        page: 1,
        pageSize: 30,
        cookie: store.isSignedIn ? store.cookieHeader : null,
      );
      if (_album?.id != targetAlbum.id || _track?.id != activeTrackId) return;
      final idx = res.tracks.indexWhere((t) => t.id == activeTrackId);
      if (idx >= 0) {
        _queue = List<XmTrack>.unmodifiable(res.tracks);
        _queueIndex = idx;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> pause() async {
    if (_phase != PlaybackPhase.playing) return;
    await _backend.pause();
    _phase = PlaybackPhase.paused;
    await _persistBookmarkNow();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_phase == PlaybackPhase.paused) {
      await _backend.resume();
      _phase = PlaybackPhase.playing;
      notifyListeners();
      return;
    }
    if ((_phase == PlaybackPhase.error || _phase == PlaybackPhase.idle) &&
        _album != null &&
        _track != null) {
      await playTrack(album: _album!, track: _track!, queue: _queue);
    }
  }

  Future<void> togglePlayPause() async {
    if (_phase == PlaybackPhase.playing) {
      await pause();
    } else if (_phase == PlaybackPhase.paused || _phase == PlaybackPhase.error) {
      await resume();
    } else if (store.lastListening != null) {
      await resumeEntry(store.lastListening!);
    }
  }

  Future<void> stop() async {
    _generation++;
    await _persistBookmarkNow();
    await _backend.stop();
    _phase = PlaybackPhase.idle;
    _cancelSleepTimer();
    notifyListeners();
  }

  Future<void> seek(Duration target) async {
    if (_track == null) return;
    var clamped = target;
    if (clamped < Duration.zero) clamped = Duration.zero;
    if (_duration > Duration.zero && clamped > _duration) {
      clamped = _duration;
    }
    _position = clamped;
    notifyListeners();
    await _backend.seek(clamped);
    await _persistBookmarkNow();
  }

  Future<void> skipRelative(Duration delta) => seek(_position + delta);

  Future<void> nextEpisode() async {
    if (!hasNext || _album == null) return;
    await playTrack(
      album: _album!,
      track: _queue[_queueIndex + 1],
      queue: _queue,
    );
  }

  Future<void> previousEpisode() async {
    if (_album == null) return;
    // If more than 10 seconds in and no previous track, restart current track.
    if (!hasPrevious) {
      await seek(Duration.zero);
      return;
    }
    await playTrack(
      album: _album!,
      track: _queue[_queueIndex - 1],
      queue: _queue,
    );
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (_album == null || index < 0 || index >= _queue.length) return;
    await playTrack(album: _album!, track: _queue[index], queue: _queue);
  }

  Future<void> cycleSpeed() async {
    final currentIdx = kPlaybackSpeeds.indexWhere(
      (s) => (s - _speed).abs() < 0.01,
    );
    final next = kPlaybackSpeeds[(currentIdx + 1) % kPlaybackSpeeds.length];
    await setSpeed(next);
  }

  Future<void> setSpeed(double next) async {
    _speed = next;
    notifyListeners();
    await store.setPlaybackSpeed(next);
    if (_phase == PlaybackPhase.playing || _phase == PlaybackPhase.paused) {
      await _backend.setSpeed(next);
    }
  }

  void cycleSleepTimer() {
    final values = SleepTimerMode.values;
    final next = values[(_sleepMode.index + 1) % values.length];
    setSleepTimer(next);
  }

  void setSleepTimer(SleepTimerMode mode) {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepMode = mode;
    final dur = mode.duration;
    if (dur != null) {
      _sleepDeadline = DateTime.now().add(dur);
      _sleepTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        final d = _sleepDeadline;
        if (d == null) return;
        if (!DateTime.now().isBefore(d)) {
          _cancelSleepTimer();
          unawaited(pause());
        } else {
          notifyListeners();
        }
      });
    } else {
      _sleepDeadline = null;
    }
    notifyListeners();
  }

  void _cancelSleepTimer() {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepMode = SleepTimerMode.off;
    _sleepDeadline = null;
  }

  void _onPosition(Duration pos) {
    _position = pos;
    final now = DateTime.now();
    if (_phase == PlaybackPhase.playing &&
        now.difference(_lastBookmarkSave) >= const Duration(seconds: 5)) {
      _lastBookmarkSave = now;
      unawaited(_persistBookmarkNow());
    }
    notifyListeners();
  }

  void _onDuration(Duration dur) {
    if (dur <= Duration.zero) return;
    _duration = dur;
    notifyListeners();
  }

  void _onComplete() {
    unawaited(_handleComplete());
  }

  Future<void> _handleComplete() async {
    final a = _album;
    final t = _track;
    if (a != null && t != null) {
      await store.recordProgress(
        album: a,
        track: t,
        positionMs: 0,
        durationMs: _duration.inMilliseconds,
      );
    }
    if (_sleepMode == SleepTimerMode.endOfEpisode) {
      _cancelSleepTimer();
      _phase = PlaybackPhase.paused;
      _position = Duration.zero;
      notifyListeners();
      return;
    }
    if (hasNext) {
      await nextEpisode();
    } else {
      _phase = PlaybackPhase.paused;
      _position = Duration.zero;
      notifyListeners();
    }
  }

  void _onError(String message) {
    _phase = PlaybackPhase.error;
    _errorCode = 'playback';
    _errorMessage = message;
    notifyListeners();
  }

  Future<void> _persistBookmarkNow() async {
    final a = _album;
    final t = _track;
    if (a == null || t == null) return;
    if (_phase == PlaybackPhase.idle || _phase == PlaybackPhase.error) return;
    _lastBookmarkSave = DateTime.now();
    await store.recordProgress(
      album: a,
      track: t,
      positionMs: _position.inMilliseconds,
      durationMs: _duration.inMilliseconds,
    );
  }

  @override
  void dispose() {
    _cancelSleepTimer();
    for (final s in _subs) {
      s.cancel();
    }
    _backend.dispose();
    super.dispose();
  }
}
