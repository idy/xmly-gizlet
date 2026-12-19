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

class RecordingBackend implements AudioBackend {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  final _err = StreamController<String>.broadcast();

  int plays = 0;
  int pauses = 0;
  int resumes = 0;
  final List<Duration> seeks = [];

  @override
  Stream<Duration> get onPosition => _pos.stream;
  @override
  Stream<Duration> get onDuration => _dur.stream;
  @override
  Stream<void> get onComplete => _done.stream;
  @override
  Stream<String> get onError => _err.stream;

  @override
  Future<void> playUrl(String url, {Duration startPosition = Duration.zero, double speed = 1.0}) async =>
      plays++;
  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> resume() async => resumes++;
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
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

class StubClient extends XmClient {
  static const sampleAlbums = [
    XmAlbum(
      id: 40121646,
      title: '三体 | 有声书全本无删减',
      anchorName: '王明军',
      trackCount: 90,
      playCount: 751476058,
      isPaid: true,
    ),
    XmAlbum(
      id: 260744,
      title: '晚安妈妈睡前故事',
      anchorName: '晚安妈妈',
      trackCount: 420,
      playCount: 120500000,
    ),
  ];

  final List<String> suggested = [];

  @override
  Future<XmPagedAlbums> discoverCategory(int categoryId, {int page = 1, int pageSize = 24, int sort = 1}) async =>
      const XmPagedAlbums(albums: sampleAlbums, page: 1, total: 2, hasMore: false);

  @override
  Future<XmPagedAlbums> searchAlbums(String keyword, {int page = 1, int rows = 24}) async =>
      const XmPagedAlbums(albums: sampleAlbums, page: 1, total: 2, hasMore: false);

  @override
  Future<XmSuggestions> suggest(String keyword) async {
    suggested.add(keyword);
    return XmSuggestions(keywords: const ['三体', '三体广播剧'], albums: [sampleAlbums.first]);
  }

  @override
  Future<List<String>> hotWords() async => const ['明朝那些事儿', '盗墓笔记'];

  @override
  Future<XmAlbum> albumDetail(int albumId, {String? cookie}) async =>
      sampleAlbums.firstWhere((a) => a.id == albumId, orElse: () => sampleAlbums.first);

  @override
  Future<XmPagedTracks> albumTracks(
    int albumId, {
    int page = 1,
    int pageSize = kEpisodePageSize,
    bool ascending = true,
    String? cookie,
  }) async {
    final start = (page - 1) * pageSize;
    return XmPagedTracks(
      tracks: [
        for (var i = start; i < start + pageSize && i < 90; i++)
          XmTrack(
            id: 5000 + i + 1,
            title: '第${i + 1}集 科学边界',
            albumId: albumId,
            durationSec: 1200,
            orderNo: i + 1,
          ),
      ],
      page: page,
      total: 90,
      hasMore: start + pageSize < 90,
    );
  }

  @override
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async =>
      const XmPlayStream(
        url: 'https://a.xmcdn.com/mock/demo.m4a',
        qualityLabel: '128k M4A',
        source: 'baseInfo',
        durationSec: 1200,
      );
}

class Harness {
  Harness(this.tester, this.input, this.backend, this.client);

  final WidgetTester tester;
  final StreamController<GizletInputState> input;
  final RecordingBackend backend;
  final StubClient client;

  Future<void> press(GizletButton button) async {
    input.add(GizletInputState(buttons: button.bit, presses: button.bit));
    await tester.pump();
    input.add(GizletInputState.idle);
    await settle();
  }

  /// Lets async loads and post-frame focus moves finish.
  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  String? get focusedLabel {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    final texts = <String>[];
    void visit(Element e) {
      final w = e.widget;
      if (w is Text && w.data != null) texts.add(w.data!);
      e.visitChildren(visit);
    }
    (ctx as Element).visitChildren(visit);
    return texts.join(' | ');
  }
}

Future<Harness> pumpApp(
  WidgetTester tester, {
  Size size = const Size(640, 480),
  AppStore? store,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final input = StreamController<GizletInputState>.broadcast();
  addTearDown(input.close);
  final backend = RecordingBackend();
  final client = StubClient();
  await tester.pumpWidget(
    XmlyGizletApp(
      client: client,
      store: store ?? AppStore.inMemory(),
      backend: backend,
      input: GizletInput(input.stream),
      strings: const XmStrings(zh: true),
      initialFeatured: StubClient.sampleAlbums,
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  return Harness(tester, input, backend, client);
}

Future<AppStore> storeWithHistory() async {
  final store = AppStore.inMemory();
  await store.recordProgress(
    album: StubClient.sampleAlbums.first,
    track: const XmTrack(
      id: 5045,
      title: '第45集 科学边界',
      albumId: 40121646,
      durationSec: 1200,
      orderNo: 45,
    ),
    positionMs: 245000,
    durationMs: 1200000,
    page: 2,
  );
  return store;
}

void main() {
  testWidgets('renders at 640x480, 1024x768 and 1280x720 within Mali-G31 rules', (tester) async {
    for (final size in const [Size(640, 480), Size(1024, 768), Size(1280, 720)]) {
      await pumpApp(tester, size: size, store: await storeWithHistory());
      expect(find.text('喜马拉雅 FM'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final theme = Theme.of(tester.element(find.text('喜马拉雅 FM')));
      expect(theme.splashFactory, NoSplash.splashFactory);
      expect(find.byType(ClipRRect, skipOffstage: false), findsNothing);
      for (final c in tester.widgetList<Container>(find.byType(Container, skipOffstage: false))) {
        final dec = c.decoration;
        if (dec is BoxDecoration) expect(dec.boxShadow, anyOf(isNull, isEmpty));
      }
    }
  });

  testWidgets('L1/R1 switch tabs and land focus inside the new tab', (tester) async {
    final h = await pumpApp(tester, store: await storeWithHistory());
    expect(find.text('继续收听'), findsOneWidget);
    expect(h.focusedLabel, contains('第45集'));

    await h.press(GizletButton.r1);
    expect(find.text('有声书'), findsOneWidget);
    expect(h.focusedLabel, isNotNull);

    await h.press(GizletButton.r1);
    expect(find.text('手机扫码搜书'), findsOneWidget);
    expect(h.focusedLabel, contains('屏幕键盘'));

    await h.press(GizletButton.l1);
    await h.press(GizletButton.l1);
    expect(find.text('继续收听'), findsOneWidget);
    expect(h.focusedLabel, contains('第45集'));
  });

  testWidgets('Now Playing: A toggles exactly once, arrows seek, B returns to the album row', (tester) async {
    final h = await pumpApp(tester);

    // Open the first featured album from Home.
    await tester.tap(find.text('三体 | 有声书全本无删减').first);
    await h.settle();
    expect(find.text('第1集 科学边界'), findsOneWidget);

    // Move into the episode list and pick episode 3.
    await h.press(GizletButton.right);
    await h.press(GizletButton.down);
    await h.press(GizletButton.down);
    final rowLabel = h.focusedLabel;
    expect(rowLabel, contains('第3集'));
    await h.press(GizletButton.a);
    expect(find.text('正在播放'), findsOneWidget);
    expect(h.backend.plays, 1);

    // A pauses once and plays once; it never also activates a focused button.
    await h.press(GizletButton.a);
    expect(h.backend.pauses, 1);
    expect(h.backend.resumes, 0);
    await h.press(GizletButton.a);
    expect(h.backend.pauses, 1);
    expect(h.backend.resumes, 1);

    // The arrows seek and do not move focus anywhere.
    final focusBefore = FocusManager.instance.primaryFocus;
    await h.press(GizletButton.right);
    await h.press(GizletButton.left);
    expect(h.backend.seeks.length, 2);
    expect(h.backend.seeks.first, const Duration(seconds: 30));
    expect(FocusManager.instance.primaryFocus, focusBefore);

    // B goes back to the album, with focus on the episode that was chosen.
    await h.press(GizletButton.b);
    expect(find.text('正在播放'), findsNothing);
    expect(find.text('第1集 科学边界'), findsOneWidget);
    // The row now shows the playing animation instead of its number.
    expect(h.focusedLabel, contains('第3集'));
    expect(rowLabel, contains('第3集'));

    // And B again back to Home.
    await h.press(GizletButton.b);
    expect(find.text('继续收听'), findsOneWidget);
  });

  testWidgets('album pages turn with R1 and focus the first new episode', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('三体 | 有声书全本无删减').first);
    await h.settle();
    expect(find.textContaining('1/3'), findsOneWidget);
    await h.press(GizletButton.r1);
    expect(find.textContaining('2/3'), findsOneWidget);
    expect(find.text('第31集 科学边界'), findsOneWidget);
    expect(h.focusedLabel, contains('第31集'));
    await h.press(GizletButton.l1);
    expect(find.textContaining('1/3'), findsOneWidget);
  });

  testWidgets('resuming from Home opens the right page of the album', (tester) async {
    final h = await pumpApp(tester, store: await storeWithHistory());
    await h.press(GizletButton.a);
    expect(find.text('正在播放'), findsOneWidget);
    expect(find.textContaining('第 45 集'), findsWidgets);
    await h.press(GizletButton.b);
    // The Episodes button next to the hero opens the album on page 2.
    await h.press(GizletButton.right);
    await h.press(GizletButton.a);
    expect(find.textContaining('2/3'), findsOneWidget);
    expect(find.textContaining('立即续播 · 第 45 集'), findsOneWidget);
    // The list is scrolled so the last-played episode is on screen.
    expect(find.text('第45集 科学边界'), findsOneWidget);
    // Right from the album info goes straight to that episode.
    await h.press(GizletButton.right);
    expect(h.focusedLabel, contains('第45集'));
  });

  testWidgets('on-screen keyboard types pinyin and shows live suggestions', (tester) async {
    final h = await pumpApp(tester);
    await h.press(GizletButton.r1);
    await h.press(GizletButton.r1);
    expect(find.text('明朝那些事儿'), findsOneWidget);

    await h.press(GizletButton.a); // open keyboard; focus lands on "q"
    expect(h.focusedLabel, 'q');
    // s, a: down one row is "a"; then type it.
    await h.press(GizletButton.down);
    expect(h.focusedLabel, 'a');
    await h.press(GizletButton.a);
    await h.press(GizletButton.right);
    await h.press(GizletButton.a); // "s"
    expect(find.text('as'), findsOneWidget);
    // B deletes a letter.
    await h.press(GizletButton.b);
    expect(find.text('a'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.client.suggested, contains('a'));
    expect(find.text('三体广播剧'), findsOneWidget);
  });
}
