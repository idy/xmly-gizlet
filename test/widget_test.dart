import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';
import 'package:xmly_gizlet/src/api/xm_client.dart';
import 'package:xmly_gizlet/src/app.dart';
import 'package:xmly_gizlet/src/audio/audio_backend.dart';
import 'package:xmly_gizlet/src/models/models.dart';
import 'package:xmly_gizlet/src/storage/app_store.dart';
import 'package:xmly_gizlet/src/ui/strings.dart';

class _NoopBackend implements AudioBackend {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  final _err = StreamController<String>.broadcast();

  @override
  Stream<Duration> get onPosition => _pos.stream;
  @override
  Stream<Duration> get onDuration => _dur.stream;
  @override
  Stream<void> get onComplete => _done.stream;
  @override
  Stream<String> get onError => _err.stream;

  @override
  Future<void> playUrl(String url, {Duration startPosition = Duration.zero, double speed = 1.0}) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> dispose() async {
    await _pos.close();
    await _dur.close();
    await _done.close();
    await _err.close();
  }
}

class _StubClient extends XmClient {
  static const sampleAlbums = [
    XmAlbum(
      id: 40121646,
      title: '三体 | 有声书全本无删减',
      anchorName: '王明军',
      trackCount: 313,
      playCount: 751476058,
      isPaid: true,
    ),
    XmAlbum(
      id: 260744,
      title: '晚安妈妈睡前故事',
      anchorName: '晚安妈妈',
      trackCount: 420,
      playCount: 120500000,
      isPaid: false,
    ),
  ];

  @override
  Future<XmPagedAlbums> discoverCategory(int categoryId, {int page = 1, int pageSize = 24, int sort = 1}) async =>
      const XmPagedAlbums(albums: sampleAlbums, page: 1, total: 2, hasMore: false);

  @override
  Future<XmPagedAlbums> searchAlbums(String keyword, {int page = 1, int rows = 24}) async =>
      const XmPagedAlbums(albums: sampleAlbums, page: 1, total: 2, hasMore: false);

  @override
  Future<XmAlbum> albumDetail(int albumId, {String? cookie}) async =>
      sampleAlbums.first;

  @override
  Future<XmPagedTracks> albumTracks(
    int albumId, {
    int page = 1,
    int pageSize = 30,
    bool ascending = true,
    String? cookie,
  }) async => const XmPagedTracks(
    tracks: [
      XmTrack(
        id: 323320228,
        title: '第01集 科学边界',
        albumId: 40121646,
        durationSec: 1200,
      ),
    ],
    page: 1,
    total: 1,
    hasMore: false,
  );

  @override
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async =>
      const XmPlayStream(
        url: 'https://a.xmcdn.com/mock/demo.m4a',
        qualityLabel: '128k M4A',
        source: 'baseInfo',
        durationSec: 1200,
      );
}

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
    required StreamController<GizletInputState> inputCtrl,
    AppStore? store,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final appStore = store ?? AppStore.inMemory();
    await tester.pumpWidget(
      XmlyGizletApp(
        client: _StubClient(),
        store: appStore,
        backend: _NoopBackend(),
        input: GizletInput(inputCtrl.stream),
        strings: const XmStrings(zh: true),
        initialFeatured: _StubClient.sampleAlbums,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('renders cleanly at 640x480, 1024x768, and 1280x720 with Mali-G31 rules', (tester) async {
    for (final size in const [Size(640, 480), Size(1024, 768), Size(1280, 720)]) {
      final inputCtrl = StreamController<GizletInputState>.broadcast();
      addTearDown(inputCtrl.close);
      await pumpApp(tester, size: size, inputCtrl: inputCtrl);

      expect(find.text('喜马拉雅 FM'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Mali-G31 red lines: NoSplash theme, zero BoxShadows, zero ClipRRects.
      final theme = Theme.of(tester.element(find.text('喜马拉雅 FM')));
      expect(theme.splashFactory, equals(NoSplash.splashFactory));
      expect(find.byType(ClipRRect), findsNothing);
      for (final widget in tester.widgetList<Container>(find.byType(Container))) {
        final dec = widget.decoration;
        if (dec is BoxDecoration) {
          expect(dec.boxShadow, anyOf(isNull, isEmpty));
        }
      }
    }
  });

  testWidgets('L1/R1 switches tabs and Start opens Now Playing on resume history', (tester) async {
    final inputCtrl = StreamController<GizletInputState>.broadcast();
    addTearDown(inputCtrl.close);

    final store = AppStore.inMemory();
    await store.recordProgress(
      album: _StubClient.sampleAlbums.first,
      track: const XmTrack(
        id: 323320228,
        title: '第01集 科学边界',
        albumId: 40121646,
        durationSec: 1200,
      ),
      positionMs: 245000,
      durationMs: 1200000,
    );

    await pumpApp(
      tester,
      size: const Size(640, 480),
      inputCtrl: inputCtrl,
      store: store,
    );

    expect(find.text('继续收听'), findsOneWidget);

    // Press R1 -> Discover tab
    inputCtrl.add(GizletInputState(buttons: GizletButton.r1.bit, presses: GizletButton.r1.bit));
    await tester.pump();
    inputCtrl.add(GizletInputState.idle);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('有声书'), findsOneWidget);

    // Press R1 -> Search tab
    inputCtrl.add(GizletInputState(buttons: GizletButton.r1.bit, presses: GizletButton.r1.bit));
    await tester.pump();
    inputCtrl.add(GizletInputState.idle);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('手机扫码搜书'), findsOneWidget);

    // Press Start -> Full-Screen Now Playing
    inputCtrl.add(GizletInputState(buttons: GizletButton.start.bit, presses: GizletButton.start.bit));
    await tester.pump();
    inputCtrl.add(GizletInputState.idle);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('正在播放'), findsOneWidget);

    // Press B -> Return to browse
    inputCtrl.add(GizletInputState(buttons: GizletButton.b.bit, presses: GizletButton.b.bit));
    await tester.pump();
    inputCtrl.add(GizletInputState.idle);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('手机扫码搜书'), findsOneWidget);
  });
}
