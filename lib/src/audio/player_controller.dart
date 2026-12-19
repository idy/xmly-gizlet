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

/// How a queue maps onto an album's episode pages, so finishing the last
/// loaded episode loads the next page instead of stopping.
class _Paging {
  _Paging({
    required this.albumId,
    required this.ascending,
    required this.firstPage,
    required this.lastPage,
    required this.hasMore,
  });

  final int albumId;
  final bool ascending;
  int firstPage;
  int lastPage;
  bool hasMore;
}

/// High-level audiobook & podcast player controller.
///
/// Owns the episode queue (paged through the whole album), resume bookmarks,
/// playback speed, sleep timer, auto-advance and stream recovery, and
/// notifies the UI and the Gizlet media session of every change.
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
  _Paging? _paging;
  Future<bool>? _pageLoad;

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
  int _recoveries = 0;
  bool _streamReady = false;
  bool _disposed = false;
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

  /// Whether the queue continues past the loaded episodes.
  bool get canLoadMore => _paging?.hasMore ?? false;

  bool get hasNext =>
      (_queueIndex >= 0 && _queueIndex + 1 < _queue.length) || canLoadMore;
  bool get hasPrevious =>
      _queueIndex > 0 || (_paging != null && _paging!.firstPage > 1);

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

  /// The album page the current track belongs to (0 when not paged). Every
  /// loaded page but the last is full, so this is exact.
  int get currentPage {
    final p = _paging;
    if (p == null || _queueIndex < 0) return 0;
    return p.firstPage + _queueIndex ~/ kEpisodePageSize;
  }

  void syncInitialSpeed() {
    _speed = store.playbackSpeed;
  }

  String? get _cookie => store.isSignedIn ? store.cookieHeader : null;

  XmTrack _normalize(XmTrack t, XmAlbum album) => t.copyWith(
    albumId: album.id,
    albumTitle: t.albumTitle.isNotEmpty ? t.albumTitle : album.title,
    anchorName: t.anchorName.isNotEmpty ? t.anchorName : album.anchorName,
    cover: t.cover.isNotEmpty ? t.cover : album.cover,
  );

  /// Plays [track] of [album].
  ///
  /// [queue] is the list it was picked from; with [page] the player keeps
  /// loading the album's following (and preceding) pages as episodes end.
  /// Resumes from the saved bookmark unless [fromStart] is true or the
  /// episode was already finished.
  Future<void> playTrack({
    required XmAlbum album,
    required XmTrack track,
    List<XmTrack>? queue,
    QueuePage? page,
    bool fromStart = false,
  }) async {
    final gen = ++_generation;
    await _persistBookmarkNow();
    if (gen != _generation) return;

    if (queue != null && queue.isNotEmpty) {
      _queue = List<XmTrack>.unmodifiable([
        for (final t in queue) _normalize(t, album),
      ]);
      _paging = page == null
          ? null
          : _Paging(
              albumId: album.id,
              ascending: page.ascending,
              firstPage: page.page,
              lastPage: page.page,
              hasMore: page.hasMore,
            );
    } else if (!(_album?.id == album.id && _queue.any((t) => t.id == track.id))) {
      _queue = List<XmTrack>.unmodifiable([_normalize(track, album)]);
      _paging = null;
    }
    var idx = _queue.indexWhere((t) => t.id == track.id);
    if (idx < 0) {
      _queue = List<XmTrack>.unmodifiable([_normalize(track, album), ..._queue]);
      idx = 0;
    }

    _album = album;
    _queueIndex = idx;
    _track = _queue[idx];
    _phase = PlaybackPhase.loading;
    _streamReady = false;
    _errorMessage = null;
    _errorCode = null;
    _qualityLabel = '';
    _recoveries = 0;
    _duration = _track!.durationSec > 0
        ? Duration(seconds: _track!.durationSec)
        : Duration.zero;

    var resumeAt = Duration.zero;
    if (!fromStart) {
      final bm = store.bookmarkFor(_track!.id);
      if (bm != null && bm.positionMs > 3000 && !bm.finished) {
        resumeAt = Duration(milliseconds: bm.positionMs);
      }
    }
    _position = resumeAt;
    notifyListeners();

    await _startStream(gen, resumeAt);
    if (gen == _generation && _phase == PlaybackPhase.playing) {
      _prefetchIfNearEnd();
    }
  }

  Future<void> _startStream(int gen, Duration at) async {
    final track = _track;
    if (track == null) return;
    try {
      final stream = await client.resolvePlay(track.id, cookie: _cookie);
      if (gen != _generation || _disposed) return;
      _qualityLabel = stream.qualityLabel;
      if (_duration == Duration.zero && stream.durationSec > 0) {
        _duration = Duration(seconds: stream.durationSec);
      }
      await _backend.playUrl(stream.url, startPosition: at, speed: _speed);
      if (gen != _generation || _disposed) return;
      _streamReady = true;
      _phase = PlaybackPhase.playing;
      await _persistBookmarkNow();
      notifyListeners();
    } on XmApiException catch (e) {
      if (gen != _generation || _disposed) return;
      _fail(e.code, e.message);
    } catch (e) {
      if (gen != _generation || _disposed) return;
      _fail('playback', e.toString());
    }
  }

  void _fail(String code, String message) {
    _phase = PlaybackPhase.error;
    _streamReady = false;
    _errorCode = code;
    _errorMessage = message;
    notifyListeners();
  }

  /// Resumes a saved [ListeningEntry] in its album context, so next and
  /// previous episode keep working even deep into a long audiobook.
  Future<void> resumeEntry(ListeningEntry entry) async {
    final gen = _generation;
    final page = entry.resumePage;
    if (page > 0) {
      // Show the episode as loading right away while its page is fetched.
      _album = entry.album;
      if (_track?.id != entry.track.id) {
        _queue = List<XmTrack>.unmodifiable([_normalize(entry.track, entry.album)]);
        _queueIndex = 0;
        _paging = null;
        _track = _queue.first;
        _position = Duration(milliseconds: entry.positionMs);
        _duration = Duration(milliseconds: entry.durationMs);
      }
      _phase = PlaybackPhase.loading;
      notifyListeners();
      try {
        final res = await client
            .albumTracks(
              entry.album.id,
              page: page,
              ascending: entry.ascending,
              cookie: _cookie,
            )
            .timeout(const Duration(seconds: 8));
        if (gen != _generation) return;
        if (res.tracks.any((t) => t.id == entry.track.id)) {
          await playTrack(
            album: entry.album,
            track: entry.track,
            queue: res.tracks,
            page: QueuePage(
              page: page,
              ascending: entry.ascending,
              hasMore: res.hasMore,
            ),
          );
          return;
        }
      } catch (_) {
        // Fall back to playing the single episode.
      }
      if (gen != _generation) return;
    }
    await playTrack(album: entry.album, track: entry.track, queue: [entry.track]);
  }

  /// Loads the album page after the last loaded one. Returns whether
  /// episodes were added.
  Future<bool> _loadNextPage() => _loadPage(forward: true);

  Future<bool> _loadPreviousPage() => _loadPage(forward: false);

  Future<bool> _loadPage({required bool forward}) {
    final running = _pageLoad;
    if (running != null) {
      return running.then((_) => forward ? _loadAgainIfNeeded() : false);
    }
    final future = _doLoadPage(forward: forward);
    _pageLoad = future;
    future.whenComplete(() => _pageLoad = null);
    return future;
  }

  Future<bool> _loadAgainIfNeeded() async =>
      _queueIndex + 1 < _queue.length || await _doLoadPage(forward: true);

  Future<bool> _doLoadPage({required bool forward}) async {
    final p = _paging;
    final album = _album;
    if (p == null || album == null) return false;
    if (forward && !p.hasMore) return false;
    if (!forward && p.firstPage <= 1) return false;
    final target = forward ? p.lastPage + 1 : p.firstPage - 1;
    try {
      final res = await client.albumTracks(
        p.albumId,
        page: target,
        ascending: p.ascending,
        cookie: _cookie,
      );
      if (_paging != p || _album?.id != album.id) return false;
      final known = {for (final t in _queue) t.id};
      final fresh = [
        for (final t in res.tracks)
          if (!known.contains(t.id)) _normalize(t, album),
      ];
      if (forward) {
        p.lastPage = target;
        p.hasMore = res.hasMore && fresh.isNotEmpty;
        _queue = List<XmTrack>.unmodifiable([..._queue, ...fresh]);
      } else {
        p.firstPage = target;
        _queue = List<XmTrack>.unmodifiable([...fresh, ..._queue]);
        _queueIndex += fresh.length;
      }
      notifyListeners();
      return fresh.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void _prefetchIfNearEnd() {
    if (canLoadMore && _queueIndex >= _queue.length - 3) {
      unawaited(_loadNextPage());
    }
  }

  /// Loads more episodes for the queue view.
  Future<void> loadMoreQueue() => _loadNextPage();

  Future<void> pause() async {
    if (_phase == PlaybackPhase.loading) {
      // Cancel the stream that is still starting; play starts it again.
      _generation++;
      _streamReady = false;
      await _backend.stop();
      _phase = PlaybackPhase.paused;
      notifyListeners();
      return;
    }
    if (_phase != PlaybackPhase.playing) return;
    await _backend.pause();
    _phase = PlaybackPhase.paused;
    await _persistBookmarkNow();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_phase == PlaybackPhase.paused && _streamReady) {
      await _backend.resume();
      _phase = PlaybackPhase.playing;
      notifyListeners();
      return;
    }
    if (_phase != PlaybackPhase.playing &&
        _phase != PlaybackPhase.loading &&
        _album != null &&
        _track != null) {
      final gen = ++_generation;
      _phase = PlaybackPhase.loading;
      _errorCode = null;
      _errorMessage = null;
      _recoveries = 0;
      notifyListeners();
      await _startStream(gen, _position);
    }
  }

  Future<void> togglePlayPause() async {
    if (_phase == PlaybackPhase.playing || _phase == PlaybackPhase.loading) {
      await pause();
    } else if (_track != null) {
      await resume();
    } else if (store.lastListening != null) {
      await resumeEntry(store.lastListening!);
    }
  }

  Future<void> stop() async {
    await _persistBookmarkNow();
    _generation++;
    _streamReady = false;
    await _backend.stop();
    _phase = PlaybackPhase.idle;
    _cancelSleepTimer();
    notifyListeners();
  }

  Future<void> seek(Duration target) async {
    if (_track == null) return;
    var clamped = target;
    if (clamped < Duration.zero) clamped = Duration.zero;
    if (_duration > const Duration(seconds: 2) && clamped > _duration) {
      clamped = _duration - const Duration(seconds: 2);
    }
    _position = clamped;
    notifyListeners();
    if (_streamReady &&
        (_phase == PlaybackPhase.playing || _phase == PlaybackPhase.paused)) {
      await _backend.seek(clamped);
    }
    await _persistBookmarkNow();
  }

  Future<void> skipRelative(Duration delta) => seek(_position + delta);

  Future<void> nextEpisode() async {
    final album = _album;
    if (album == null) return;
    if (_queueIndex + 1 >= _queue.length) {
      if (!await _loadNextPage()) return;
    }
    if (_queueIndex + 1 < _queue.length) {
      await playTrack(album: album, track: _queue[_queueIndex + 1]);
    }
  }

  Future<void> previousEpisode() async {
    final album = _album;
    if (album == null) return;
    if (_queueIndex <= 0) {
      if (!await _loadPreviousPage()) {
        await seek(Duration.zero);
        return;
      }
    }
    if (_queueIndex > 0) {
      await playTrack(album: album, track: _queue[_queueIndex - 1]);
    }
  }

  Future<void> jumpToQueueIndex(int index) async {
    final album = _album;
    if (album == null || index < 0 || index >= _queue.length) return;
    await playTrack(album: album, track: _queue[index]);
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
    if (_streamReady &&
        (_phase == PlaybackPhase.playing || _phase == PlaybackPhase.paused)) {
      await _backend.setSpeed(next);
    }
  }

  void cycleSleepTimer() {
    final values = SleepTimerMode.values;
    setSleepTimer(values[(_sleepMode.index + 1) % values.length]);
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
        }
        notifyListeners();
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
    if (!_streamReady ||
        (_phase != PlaybackPhase.playing && _phase != PlaybackPhase.paused)) {
      return;
    }
    _position = pos;
    if (pos > const Duration(seconds: 20)) _recoveries = 0;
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
    if (a == null || t == null || !_streamReady) return;
    // Record the episode as finished so its row shows a check and resuming
    // it starts over instead of at the very end.
    final durMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : t.durationSec * 1000;
    _position = Duration(milliseconds: durMs);
    await store.recordProgress(
      album: a,
      track: t,
      positionMs: durMs,
      durationMs: durMs,
      page: currentPage,
      ascending: _paging?.ascending ?? true,
    );
    if (_disposed || _track?.id != t.id) return;
    if (_sleepMode == SleepTimerMode.endOfEpisode) {
      _cancelSleepTimer();
      _streamReady = false;
      _phase = PlaybackPhase.paused;
      _position = Duration.zero;
      notifyListeners();
      return;
    }
    if (hasNext) {
      await nextEpisode();
      if (_disposed) return;
      if (_track?.id == t.id) {
        // The next page could not be loaded (offline): stop at the end.
        _streamReady = false;
        _phase = PlaybackPhase.paused;
        _position = Duration.zero;
        notifyListeners();
      }
    } else {
      _streamReady = false;
      _phase = PlaybackPhase.paused;
      _position = Duration.zero;
      notifyListeners();
    }
  }

  /// A stream error mid-episode is usually an expired signed CDN URL (after a
  /// long pause) or a network drop: fetch a fresh URL and continue from the
  /// same position, up to twice before showing the error.
  void _onError(String message) {
    if (_track == null ||
        _phase == PlaybackPhase.idle ||
        _phase == PlaybackPhase.error) {
      return;
    }
    if (_recoveries < 2) {
      _recoveries++;
      final gen = ++_generation;
      final wasPaused = _phase == PlaybackPhase.paused;
      _streamReady = false;
      if (wasPaused) {
        // Nothing is audible; reconnect when the listener presses play.
        notifyListeners();
        return;
      }
      _phase = PlaybackPhase.loading;
      notifyListeners();
      unawaited(() async {
        await Future<void>.delayed(Duration(milliseconds: 600 * _recoveries));
        if (gen != _generation || _disposed) return;
        await _startStream(gen, _position);
      }());
      return;
    }
    _fail('playback', message);
  }

  /// Saves the current position now; called on pause, seek, episode change
  /// and when Gizlet OS ends the app.
  Future<void> persistNow() => _persistBookmarkNow();

  Future<void> _persistBookmarkNow() async {
    final a = _album;
    final t = _track;
    if (a == null || t == null) return;
    if (_phase == PlaybackPhase.idle || _phase == PlaybackPhase.error) return;
    if (_phase == PlaybackPhase.loading && _position == Duration.zero) return;
    _lastBookmarkSave = DateTime.now();
    await store.recordProgress(
      album: a,
      track: t,
      positionMs: _position.inMilliseconds,
      durationMs: _duration.inMilliseconds,
      page: currentPage,
      ascending: _paging?.ascending ?? true,
    );
  }

  /// Async work (stream starts, page loads, disk writes) can finish after the
  /// app is torn down; drop its notifications then.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancelSleepTimer();
    for (final s in _subs) {
      s.cancel();
    }
    _backend.dispose();
    super.dispose();
  }
}
