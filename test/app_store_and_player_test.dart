import 'dart:async';
import 'dart:io';

import 'package:flutter_gizlet/media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmly_gizlet/src/api/xm_client.dart';
import 'package:xmly_gizlet/src/audio/audio_backend.dart';
import 'package:xmly_gizlet/src/audio/media_session_bridge.dart';
import 'package:xmly_gizlet/src/audio/player_controller.dart';
import 'package:xmly_gizlet/src/models/models.dart';
import 'package:xmly_gizlet/src/storage/app_store.dart';

class FakeBackend implements AudioBackend {
  final posCtrl = StreamController<Duration>.broadcast();
  final durCtrl = StreamController<Duration>.broadcast();
  final completeCtrl = StreamController<void>.broadcast();
  final errorCtrl = StreamController<String>.broadcast();

  final List<String> urls = [];
  Duration? lastStartPosition;
  double lastSpeed = 1.0;
  bool paused = false;
  int stops = 0;
  Duration? lastSeek;

  @override
  Stream<Duration> get onPosition => posCtrl.stream;
  @override
  Stream<Duration> get onDuration => durCtrl.stream;
  @override
  Stream<void> get onComplete => completeCtrl.stream;
  @override
  Stream<String> get onError => errorCtrl.stream;

  @override
  Future<void> playUrl(
    String url, {
    Duration startPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    urls.add(url);
    lastStartPosition = startPosition;
    lastSpeed = speed;
    paused = false;
  }

  @override
  Future<void> pause() async => paused = true;
  @override
  Future<void> resume() async => paused = false;
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
    posCtrl.add(position);
  }

  @override
  Future<void> setSpeed(double speed) async => lastSpeed = speed;

  @override
  Future<void> dispose() async {
    await posCtrl.close();
    await durCtrl.close();
    await completeCtrl.close();
    await errorCtrl.close();
  }
}

/// A fake album of [total] episodes served 30 per page, like
/// `revision/play/v1/show` (orderNo only in ascending order).
class FakeClient extends XmClient {
  FakeClient({
    this.total = 75,
    this.needAuth = const {},
    this.resolveDelay = Duration.zero,
  });

  final int total;
  final Duration resolveDelay;
  final Set<int> needAuth;
  final List<int> pagesLoaded = [];
  int resolves = 0;

  static int trackId(int episode) => 1000 + episode;

  @override
  Future<XmPagedTracks> albumTracks(
    int albumId, {
    int page = 1,
    int pageSize = kEpisodePageSize,
    bool ascending = true,
    String? cookie,
  }) async {
    pagesLoaded.add(page);
    final start = (page - 1) * pageSize;
    final eps = [
      for (var i = start; i < start + pageSize && i < total; i++)
        ascending ? i + 1 : total - i,
    ];
    return XmPagedTracks(
      tracks: [
        for (final ep in eps)
          XmTrack(
            id: trackId(ep),
            title: '第$ep集',
            albumId: albumId,
            durationSec: 600,
            orderNo: ascending ? ep : 0,
          ),
      ],
      page: page,
      total: total,
      hasMore: start + pageSize < total,
    );
  }

  @override
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async {
    resolves++;
    if (resolveDelay > Duration.zero) await Future<void>.delayed(resolveDelay);
    if (needAuth.contains(trackId)) {
      throw const XmApiException('need login', code: 'need_auth');
    }
    return XmPlayStream(
      url: 'https://a.xmcdn.com/mock/$trackId-$resolves.m4a',
      qualityLabel: '128k M4A',
      source: 'baseInfo',
      durationSec: 600,
    );
  }
}

class FakeMediaSession extends GizletMediaSession {
  final commandCtrl = StreamController<MediaCommand>.broadcast();
  MediaState? state;
  MediaInfo? info;
  int? currentIndex;
  List<MediaItem> items = const [];

  @override
  Stream<MediaCommand> get commands => commandCtrl.stream;
  @override
  Future<void> setActions(Set<MediaAction> actions) async {}
  @override
  Future<void> setInfo(MediaInfo info) async => this.info = info;
  @override
  Future<void> setList(String heading, List<MediaItem> items) async =>
      this.items = items;
  @override
  Future<void> setCurrent(int? index) async => currentIndex = index;
  @override
  Future<void> setState(MediaState state, {Duration? position}) async =>
      this.state = state;
  @override
  Future<void> end() async {}
}

/// Waits (in real time) until [condition] holds.
Future<void> waitFor(bool Function() condition, {String? reason}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for ${reason ?? 'condition'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

const album = XmAlbum(id: 40121646, title: '三体全本', anchorName: '王明军', trackCount: 75);

XmTrack ep(int n, {bool ascending = true}) => XmTrack(
  id: FakeClient.trackId(n),
  title: '第$n集',
  albumId: album.id,
  durationSec: 600,
  orderNo: ascending ? n : 0,
);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('xmly_store_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  ({XmPlayerController player, FakeBackend backend, FakeClient client, AppStore store})
  makePlayer({AppStore? store, FakeClient? client}) {
    final s = store ?? AppStore.inMemory();
    final b = FakeBackend();
    final c = client ?? FakeClient();
    final p = XmPlayerController(client: c, store: s, backend: b);
    addTearDown(() {
      p.dispose();
      c.close();
    });
    return (player: p, backend: b, client: c, store: s);
  }

  Future<List<XmTrack>> page(FakeClient c, int n, {bool ascending = true}) async =>
      (await c.albumTracks(album.id, page: n, ascending: ascending)).tracks;

  test('AppStore persists auth, bookmarks, recents with page, and speed', () async {
    final store = AppStore(directory: tempDir);
    await store.load();
    await store.saveAuth(
      {'1&_token': 'abc123'},
      const XmUser(uid: 42, nickname: '听书侠', isVip: true),
    );
    await store.setPlaybackSpeed(1.5);
    await store.recordProgress(
      album: album,
      track: ep(45),
      positionMs: 125000,
      durationMs: 600000,
      page: 2,
      ascending: true,
    );
    await store.toggleLocalFavorite(album);
    await store.addSearchHistory('三体');
    await store.flush();

    final reloaded = AppStore(directory: tempDir);
    await reloaded.load();
    expect(reloaded.isSignedIn, isTrue);
    expect(reloaded.user?.nickname, '听书侠');
    expect(reloaded.playbackSpeed, 1.5);
    expect(reloaded.bookmarkFor(ep(45).id)?.positionMs, 125000);
    expect(reloaded.lastListening?.album.id, album.id);
    expect(reloaded.lastListening?.page, 2);
    expect(reloaded.lastListening?.resumePage, 2);
    expect(reloaded.isLocalFavorite(album.id), isTrue);
    expect(reloaded.searchHistory, contains('三体'));
  });

  test('entries saved by 0.1.x without a page resume from their episode number', () {
    final entry = ListeningEntry.fromJson({
      'album': album.toJson(),
      'track': ep(61).toJson(),
      'positionMs': 1000,
      'durationMs': 600000,
      'updatedAtMs': 1,
    });
    expect(entry.page, 0);
    expect(entry.resumePage, 3);
    expect(entry.ascending, isTrue);
  });

  test('playback continues past the loaded page into the next ones', () async {
    final t = makePlayer();
    final first = await page(t.client, 1);
    await t.player.playTrack(
      album: album,
      track: first[28],
      queue: first,
      page: const QueuePage(page: 1, ascending: true, hasMore: true),
    );
    expect(t.player.track?.orderNo, 29);
    // Near the end of the loaded episodes the next page is fetched ahead.
    await waitFor(() => t.player.queue.length == 60, reason: 'prefetch page 2');
    expect(t.client.pagesLoaded, containsAll([1, 2]));

    t.backend.completeCtrl.add(null);
    await waitFor(() => t.player.track?.orderNo == 30, reason: 'episode 30');
    t.backend.completeCtrl.add(null);
    await waitFor(() => t.player.track?.orderNo == 31, reason: 'episode 31');
    expect(t.player.currentPage, 2);
    expect(t.player.phase, PlaybackPhase.playing);

    // Next across the last page boundary loads page 3 on demand.
    await t.player.jumpToQueueIndex(59);
    await t.player.nextEpisode();
    expect(t.player.track?.orderNo, 61);
    expect(t.player.currentPage, 3);
    expect(t.player.canLoadMore, isFalse);
  });

  test('the last episode of the album pauses instead of stopping on an error', () async {
    final t = makePlayer(client: FakeClient(total: 31));
    final second = await page(t.client, 2);
    await t.player.playTrack(
      album: album,
      track: second.last,
      queue: second,
      page: const QueuePage(page: 2, ascending: true, hasMore: false),
    );
    expect(t.player.hasNext, isFalse);
    t.backend.completeCtrl.add(null);
    await waitFor(() => t.player.phase == PlaybackPhase.paused);
    expect(t.player.track?.orderNo, 31);
    expect(t.store.bookmarkFor(second.last.id)?.finished, isTrue);
  });

  test('previous episode at the top of a page loads the page before it', () async {
    final t = makePlayer();
    final second = await page(t.client, 2);
    await t.player.playTrack(
      album: album,
      track: second.first,
      queue: second,
      page: const QueuePage(page: 2, ascending: true, hasMore: true),
    );
    expect(t.player.track?.orderNo, 31);
    await t.player.previousEpisode();
    expect(t.player.track?.orderNo, 30);
    expect(t.player.queue.length, greaterThanOrEqualTo(60));
    expect(t.player.currentPage, 1);
  });

  test('resuming from history loads the episode in its album page', () async {
    final t = makePlayer();
    await t.store.recordProgress(
      album: album,
      track: ep(45),
      positionMs: 90000,
      durationMs: 600000,
      page: 2,
    );
    await t.player.resumeEntry(t.store.lastListening!);
    expect(t.player.track?.orderNo, 45);
    expect(t.backend.lastStartPosition, const Duration(seconds: 90));
    expect(t.player.queue.length, 30);
    expect(t.player.hasNext, isTrue);
    expect(t.player.hasPrevious, isTrue);
    await t.player.nextEpisode();
    expect(t.player.track?.orderNo, 46);
  });

  test('descending lists keep their order and page context', () async {
    final t = makePlayer();
    final firstDesc = await page(t.client, 1, ascending: false);
    await t.player.playTrack(
      album: album,
      track: firstDesc[29],
      queue: firstDesc,
      page: const QueuePage(page: 1, ascending: false, hasMore: true),
    );
    await t.player.nextEpisode();
    // Descending: after episode 46 comes 45, from page 2.
    expect(t.player.track?.title, '第45集');
    final entry = t.store.lastListening!;
    expect(entry.ascending, isFalse);
    expect(entry.page, 2);
  });

  test('finished episodes start over; speed and sleep timer work', () async {
    final t = makePlayer();
    await t.store.recordProgress(
      album: album,
      track: ep(1),
      positionMs: 598000,
      durationMs: 600000,
    );
    final first = await page(t.client, 1);
    await t.player.playTrack(album: album, track: first[0], queue: first);
    expect(t.backend.lastStartPosition, Duration.zero);

    await t.player.cycleSpeed();
    expect(t.player.speed, 1.25);
    expect(t.backend.lastSpeed, 1.25);

    t.player.setSleepTimer(SleepTimerMode.endOfEpisode);
    t.backend.completeCtrl.add(null);
    await waitFor(() => t.player.phase == PlaybackPhase.paused);
    expect(t.player.track?.id, first[0].id);
    expect(t.player.sleepMode, SleepTimerMode.off);
    // Play after the sleep timer stopped at the end starts the stream again.
    await t.player.togglePlayPause();
    expect(t.player.phase, PlaybackPhase.playing);
  });

  test('a stream error mid-episode reconnects at the same position', () async {
    final t = makePlayer();
    final first = await page(t.client, 1);
    await t.player.playTrack(album: album, track: first[4], queue: first);
    t.backend.posCtrl.add(const Duration(seconds: 321));
    await Future<void>.delayed(Duration.zero);
    final before = t.backend.urls.length;
    t.backend.errorCtrl.add('souphttpsrc: 403 Forbidden');
    await waitFor(() => t.backend.urls.length == before + 1, reason: 'reconnect');
    expect(t.backend.lastStartPosition, const Duration(seconds: 321));
    await waitFor(() => t.player.phase == PlaybackPhase.playing);
    expect(t.player.errorCode, isNull);
  });

  test('pause while connecting cancels the start; play reconnects', () async {
    final t = makePlayer(
      client: FakeClient(resolveDelay: const Duration(milliseconds: 200)),
    );
    final first = await page(t.client, 1);
    final starting = t.player.playTrack(album: album, track: first[2], queue: first);
    await waitFor(() => t.player.phase == PlaybackPhase.loading);
    await t.player.pause();
    await starting;
    expect(t.player.phase, PlaybackPhase.paused);
    expect(t.backend.urls, isEmpty);
    await t.player.togglePlayPause();
    expect(t.player.phase, PlaybackPhase.playing);
  });

  test('episodes that need sign-in report need_auth', () async {
    final t = makePlayer(client: FakeClient(needAuth: {FakeClient.trackId(3)}));
    final first = await page(t.client, 1);
    await t.player.playTrack(album: album, track: first[2], queue: first);
    expect(t.player.phase, PlaybackPhase.error);
    expect(t.player.errorCode, 'need_auth');
  });

  test('media session gets a 200-item window and maps skip-to through it', () async {
    final t = makePlayer(client: FakeClient(total: 400));
    final session = FakeMediaSession();
    final bridge = XmMediaSessionBridge(
      player: t.player,
      store: t.store,
      queueHeading: () => '播放队列',
      session: session,
    );
    bridge.start();
    addTearDown(() async {
      await bridge.dispose();
      await session.commandCtrl.close();
    });

    // Build a 270-episode queue by loading nine pages.
    var queue = <XmTrack>[];
    for (var p = 1; p <= 9; p++) {
      queue = [...queue, ...await page(t.client, p)];
    }
    await t.player.playTrack(
      album: album,
      track: queue[249],
      queue: queue,
      page: const QueuePage(page: 1, ascending: true, hasMore: true),
    );
    await waitFor(() => session.currentIndex != null && session.items.length == 200);
    final windowStart = 250 - 1 - session.currentIndex!;
    expect(session.items[session.currentIndex!].title, '第250集');
    expect(session.info?.title, '第250集');

    session.commandCtrl.add(MediaSkipTo(session.currentIndex! - 10));
    await waitFor(() => t.player.track?.orderNo == 240);
    expect(windowStart, greaterThanOrEqualTo(0));

    session.commandCtrl.add(const MediaPause());
    await waitFor(() => session.state == MediaState.paused);
    session.commandCtrl.add(const MediaSeek(42.0));
    await waitFor(() => t.backend.lastSeek == const Duration(seconds: 42));
    session.commandCtrl.add(const MediaNext());
    await waitFor(() => t.player.track?.orderNo == 241);
  });
}
