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

class _FakeBackend implements AudioBackend {
  final posCtrl = StreamController<Duration>.broadcast();
  final durCtrl = StreamController<Duration>.broadcast();
  final completeCtrl = StreamController<void>.broadcast();
  final errorCtrl = StreamController<String>.broadcast();

  String? lastUrl;
  Duration? lastStartPosition;
  double lastSpeed = 1.0;
  bool paused = false;
  bool stopped = false;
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
    lastUrl = url;
    lastStartPosition = startPosition;
    lastSpeed = speed;
    paused = false;
    stopped = false;
  }

  @override
  Future<void> pause() async => paused = true;

  @override
  Future<void> resume() async => paused = false;

  @override
  Future<void> stop() async => stopped = true;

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

class _FakeClient extends XmClient {
  @override
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async =>
      XmPlayStream(
        url: 'https://a.xmcdn.com/mock/$trackId.m4a',
        qualityLabel: '128k M4A',
        source: 'baseInfo',
        title: 'Episode $trackId',
        durationSec: 600,
      );
}

class _FakeMediaSession extends GizletMediaSession {
  final commandCtrl = StreamController<MediaCommand>.broadcast();
  final List<String> log = [];
  MediaState? state;
  MediaInfo? info;
  int? currentIndex;

  @override
  Stream<MediaCommand> get commands => commandCtrl.stream;

  @override
  Future<void> setActions(Set<MediaAction> actions) async {
    log.add('actions:${actions.length}');
  }

  @override
  Future<void> setInfo(MediaInfo info) async {
    this.info = info;
    log.add('info:${info.title}');
  }

  @override
  Future<void> setList(String heading, List<MediaItem> items) async {
    log.add('list:$heading:${items.length}');
  }

  @override
  Future<void> setCurrent(int? index) async {
    currentIndex = index;
    log.add('current:$index');
  }

  @override
  Future<void> setState(MediaState state, {Duration? position}) async {
    this.state = state;
    log.add('state:${state.wireName}');
  }

  @override
  Future<void> end() async {
    log.add('end');
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('xmly_store_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('AppStore persists auth, bookmarks, recents, favorites, and speed', () async {
    final store = AppStore(directory: tempDir);
    await store.load();
    await store.saveAuth(
      {'1&_token': 'abc123'},
      const XmUser(uid: 42, nickname: '听书侠', isVip: true),
    );
    await store.setPlaybackSpeed(1.5);
    const album = XmAlbum(id: 100, title: '三体有声书', anchorName: '王明军');
    const track = XmTrack(id: 1001, title: '第一集 科学边界', albumId: 100, durationSec: 900);
    await store.recordProgress(
      album: album,
      track: track,
      positionMs: 125000,
      durationMs: 900000,
    );
    await store.toggleLocalFavorite(album);
    await store.addSearchHistory('三体');

    // Reload in a brand-new AppStore instance from disk.
    final reloaded = AppStore(directory: tempDir);
    await reloaded.load();
    expect(reloaded.isSignedIn, isTrue);
    expect(reloaded.user?.nickname, equals('听书侠'));
    expect(reloaded.user?.isVip, isTrue);
    expect(reloaded.playbackSpeed, equals(1.5));
    expect(reloaded.bookmarkFor(1001)?.positionMs, equals(125000));
    expect(reloaded.lastListening?.album.id, equals(100));
    expect(reloaded.isLocalFavorite(100), isTrue);
    expect(reloaded.searchHistory, contains('三体'));
  });

  test('XmPlayerController resumes bookmarks, auto-advances, and obeys sleep timer', () async {
    final store = AppStore(directory: tempDir);
    await store.load();
    final backend = _FakeBackend();
    final client = _FakeClient();
    final player = XmPlayerController(
      client: client,
      store: store,
      backend: backend,
    );
    addTearDown(() {
      player.dispose();
      client.close();
    });

    const album = XmAlbum(id: 40121646, title: '三体全本');
    const ep1 = XmTrack(id: 1, title: '第1集', albumId: 40121646, durationSec: 600);
    const ep2 = XmTrack(id: 2, title: '第2集', albumId: 40121646, durationSec: 600);
    const ep3 = XmTrack(id: 3, title: '第3集', albumId: 40121646, durationSec: 600);

    await store.recordProgress(
      album: album,
      track: ep1,
      positionMs: 90000,
      durationMs: 600000,
    );

    await player.playTrack(album: album, track: ep1, queue: const [ep1, ep2, ep3]);
    expect(player.phase, equals(PlaybackPhase.playing));
    expect(backend.lastStartPosition, equals(const Duration(seconds: 90)));

    await player.cycleSpeed();
    expect(player.speed, equals(1.25));
    expect(backend.lastSpeed, equals(1.25));

    // Completing ep1 auto-advances to ep2.
    backend.completeCtrl.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(player.track?.id, equals(2));
    expect(player.queueIndex, equals(1));

    // With SleepTimerMode.endOfEpisode, completing ep2 pauses instead of advancing.
    player.setSleepTimer(SleepTimerMode.endOfEpisode);
    backend.completeCtrl.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(player.track?.id, equals(2));
    expect(player.phase, equals(PlaybackPhase.paused));
    expect(player.sleepMode, equals(SleepTimerMode.off));
  });

  test('XmMediaSessionBridge syncs metadata and handles system commands', () async {
    final store = AppStore(directory: tempDir);
    await store.load();
    final backend = _FakeBackend();
    final client = _FakeClient();
    final player = XmPlayerController(
      client: client,
      store: store,
      backend: backend,
    );
    final session = _FakeMediaSession();
    final bridge = XmMediaSessionBridge(
      player: player,
      store: store,
      queueHeading: () => '播放队列',
      session: session,
    );
    bridge.start();
    addTearDown(() async {
      await bridge.dispose();
      player.dispose();
      client.close();
      await session.commandCtrl.close();
    });

    const album = XmAlbum(id: 260744, title: '晚安故事', anchorName: '晚安妈妈');
    const ep1 = XmTrack(id: 10, title: '第1集 晚安熊', albumId: 260744, durationSec: 300);
    const ep2 = XmTrack(id: 11, title: '第2集 晚安兔', albumId: 260744, durationSec: 320);

    await player.playTrack(album: album, track: ep1, queue: const [ep1, ep2]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(session.state, equals(MediaState.playing));
    expect(session.info?.title, equals('第1集 晚安熊'));
    expect(session.currentIndex, equals(0));

    session.commandCtrl.add(const MediaPause());
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(player.phase, equals(PlaybackPhase.paused));
    expect(session.state, equals(MediaState.paused));

    session.commandCtrl.add(const MediaNext());
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(player.track?.id, equals(11));
    expect(session.currentIndex, equals(1));

    session.commandCtrl.add(const MediaSeek(42.0));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(backend.lastSeek, equals(const Duration(seconds: 42)));
  });
}
