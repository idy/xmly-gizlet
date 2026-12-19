import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';
import 'package:xmly_gizlet/src/api/xm_client.dart';
import 'package:xmly_gizlet/src/app.dart';
import 'package:xmly_gizlet/src/audio/audio_backend.dart';
import 'package:xmly_gizlet/src/audio/player_controller.dart';
import 'package:xmly_gizlet/src/models/models.dart';
import 'package:xmly_gizlet/src/storage/app_store.dart';
import 'package:xmly_gizlet/src/ui/player_screen.dart';
import 'package:xmly_gizlet/src/ui/strings.dart';
import 'package:xmly_gizlet/src/ui/theme.dart';

class _CaptureBackend implements AudioBackend {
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
  Future<void> playUrl(
    String url, {
    Duration startPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    _dur.add(const Duration(minutes: 28, seconds: 42));
    _pos.add(startPosition);
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async => _pos.add(position);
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

class _CaptureClient extends XmClient {
  static const demoAlbums = [
    XmAlbum(
      id: 1001,
      title: '红楼梦 | 全本精讲有声剧',
      anchorName: '回响剧场',
      category: '有声书',
      intro: '古典文学巅峰巨著全本演播，全景还原大观园世态风华，配乐考究，适合日常与睡前静心收听。',
      trackCount: 120,
      playCount: 482000000,
      isPaid: false,
      isSubscribed: true,
      lastTrackTitle: '第18回 皇恩重元妃省父母',
    ),
    XmAlbum(
      id: 1002,
      title: '传统相声经典精选集',
      anchorName: '曲艺茶馆',
      category: '相声评书',
      intro: '收录数十段脍炙人口的传统名段，捧逗默契，笑声不断。',
      trackCount: 240,
      playCount: 315000000,
      isPaid: false,
      isSubscribed: true,
      lastTrackTitle: '第42集 报菜名（高清修复版）',
    ),
    XmAlbum(
      id: 1003,
      title: '三国演义 | 评书全集',
      anchorName: '评书名家',
      category: '历史',
      intro: '滚滚长江东逝水，浪花淘尽英雄。从桃园结义到三国归晋，百余回荡气回肠。',
      trackCount: 365,
      playCount: 629000000,
      isPaid: true,
      isSubscribed: true,
      lastTrackTitle: '第64回 赤壁之战·草船借箭',
    ),
    XmAlbum(
      id: 1004,
      title: '半夜商业观察 · 科技与产业',
      anchorName: '深度播客',
      category: '商业财经',
      intro: '每期 40 分钟深度拆解科技公司兴衰、芯片与开源生态故事。',
      trackCount: 186,
      playCount: 92400000,
      isPaid: false,
      lastTrackTitle: 'Vol.186 掌机与独立硬件的十年复兴',
    ),
    XmAlbum(
      id: 1005,
      title: '夜色钢琴曲 · 轻音乐助眠',
      anchorName: '午夜电台',
      category: '音乐助眠',
      intro: '舒缓钢琴与细雨白噪音，陪你安心入梦。',
      trackCount: 96,
      playCount: 218000000,
      isPaid: false,
    ),
    XmAlbum(
      id: 1006,
      title: '世界历史讲堂 · 文明的脉络',
      anchorName: '人文书院',
      category: '成长人文',
      intro: '串联古希腊、丝绸之路与大航海时代，用声音漫步人类文明史。',
      trackCount: 152,
      playCount: 145000000,
      isPaid: true,
    ),
  ];

  static const demoTracks = [
    XmTrack(id: 2001, title: '第01回 甄士隐梦幻识通灵 贾雨村风尘怀闺秀', albumId: 1001, durationSec: 1722, orderNo: 1),
    XmTrack(id: 2002, title: '第02回 贾夫人仙逝扬州城 冷子兴演说荣国府', albumId: 1001, durationSec: 1640, orderNo: 2),
    XmTrack(id: 2003, title: '第03回 托内兄如海荐西宾 接外孙贾母惜孤女', albumId: 1001, durationSec: 1895, orderNo: 3),
    XmTrack(id: 2004, title: '第04回 薄命女偏逢薄命郎 葫芦僧乱判葫芦案', albumId: 1001, durationSec: 1580, orderNo: 4),
    XmTrack(id: 2005, title: '第05回 游幻境指迷十二钗 饮仙醪曲演红楼梦', albumId: 1001, durationSec: 1940, orderNo: 5),
    XmTrack(id: 2006, title: '第06回 贾宝玉初试云雨情 刘姥姥一进荣国府', albumId: 1001, durationSec: 1612, orderNo: 6),
    XmTrack(id: 2007, title: '第07回 送宫花贾琏戏熙凤 宴宁府宝玉会秦钟', albumId: 1001, durationSec: 1705, orderNo: 7),
  ];

  @override
  Future<XmPagedAlbums> discoverCategory(int categoryId, {int page = 1, int pageSize = 24, int sort = 1}) async =>
      const XmPagedAlbums(albums: demoAlbums, page: 1, total: 6, hasMore: true);

  @override
  Future<XmAlbum> albumDetail(int albumId, {String? cookie}) async => demoAlbums.first;

  @override
  Future<XmPagedTracks> albumTracks(int albumId, {int page = 1, int pageSize = 30, bool ascending = true, String? cookie}) async =>
      const XmPagedTracks(tracks: demoTracks, page: 1, total: 120, hasMore: true);

  @override
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async =>
      const XmPlayStream(
        url: 'https://a.xmcdn.com/mock/demo.m4a',
        qualityLabel: '128k M4A',
        source: 'baseInfo',
        durationSec: 1722,
      );
}

Future<void> _loadBundledFonts() async {
  Future<void> loadFont(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final bytes = await File(p).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await loadFont('Inter', [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
  ]);
  await loadFont('DroidSansFallback', ['assets/fonts/DroidSansFallbackFull.ttf']);

  // Also load Flutter SDK's MaterialIcons so Icons.* render crisply in screenshots.
  final candidates = <String>[
    if (Platform.environment['FLUTTER_ROOT'] != null)
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    candidates.add('${dir.path}/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    candidates.add('${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    dir = dir.parent;
  }
  for (final path in candidates) {
    final f = File(path);
    if (await f.exists()) {
      final loader = FontLoader('MaterialIcons');
      final bytes = await f.readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String outPath) async {
  await tester.pump(const Duration(milliseconds: 60));
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.6);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File(outPath).writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('capture four 1024x768 Store screenshots', (tester) async {
    await tester.runAsync(_loadBundledFonts);

    // 640x480 logical * 1.6 dpr = exact 1024x768 physical (matches R36MAX2 scaling).
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.6;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final store = AppStore.inMemory();
    await store.saveAuth(
      {'1&_token': 'demo'},
      const XmUser(uid: 8888, nickname: '夜听电台', isVip: true),
    );
    await store.setPlaybackSpeed(1.25);
    await store.recordProgress(
      album: _CaptureClient.demoAlbums[3],
      track: const XmTrack(id: 3003, title: 'Vol.186 掌机与独立硬件的十年复兴', albumId: 1004, durationSec: 2420),
      positionMs: 1180000,
      durationMs: 2420000,
    );
    await store.recordProgress(
      album: _CaptureClient.demoAlbums[2],
      track: const XmTrack(id: 3001, title: '第64回 赤壁之战·草船借箭', albumId: 1003, durationSec: 1860),
      positionMs: 742000,
      durationMs: 1860000,
    );
    await store.recordProgress(
      album: _CaptureClient.demoAlbums[1],
      track: const XmTrack(id: 3002, title: '第42集 报菜名（高清修复版）', albumId: 1002, durationSec: 1280),
      positionMs: 520000,
      durationMs: 1280000,
    );
    await store.recordProgress(
      album: _CaptureClient.demoAlbums[0],
      track: _CaptureClient.demoTracks[2],
      positionMs: 845000,
      durationMs: 1895000,
    );
    await store.recordProgress(
      album: _CaptureClient.demoAlbums[0],
      track: _CaptureClient.demoTracks[0],
      positionMs: 682000,
      durationMs: 1722000,
    );

    final inputCtrl = StreamController<GizletInputState>.broadcast();
    addTearDown(inputCtrl.close);
    final key = GlobalKey();

    // 1. Home screenshot
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: XmlyGizletApp(
          client: _CaptureClient(),
          store: store,
          backend: _CaptureBackend(),
          input: GizletInput(inputCtrl.stream),
          strings: const XmStrings(zh: true),
          initialTab: 0,
          initialFeatured: _CaptureClient.demoAlbums,
          initialSubscriptions: _CaptureClient.demoAlbums.take(4).toList(),
        ),
      ),
    );
    await _capture(tester, key, 'store/screen-home.png');

    // 2. Discover screenshot
    final key2 = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key2,
        child: XmlyGizletApp(
          client: _CaptureClient(),
          store: store,
          backend: _CaptureBackend(),
          input: GizletInput(inputCtrl.stream),
          strings: const XmStrings(zh: true),
          initialTab: 1,
          initialFeatured: _CaptureClient.demoAlbums,
        ),
      ),
    );
    await _capture(tester, key2, 'store/screen-discover.png');

    // 3. Album detail screenshot
    final key3 = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key3,
        child: XmlyGizletApp(
          client: _CaptureClient(),
          store: store,
          backend: _CaptureBackend(),
          input: GizletInput(inputCtrl.stream),
          strings: const XmStrings(zh: true),
          initialAlbumOverlay: _CaptureClient.demoAlbums.first,
          initialAlbumTracks: _CaptureClient.demoTracks,
        ),
      ),
    );
    await _capture(tester, key3, 'store/screen-album.png');

    // 4. Full-screen Now Playing screenshot
    final key4 = GlobalKey();
    final backend = _CaptureBackend();
    final client = _CaptureClient();
    final player = XmPlayerController(client: client, store: store, backend: backend);
    addTearDown(() {
      player.dispose();
      client.close();
    });
    await player.playTrack(
      album: _CaptureClient.demoAlbums.first,
      track: _CaptureClient.demoTracks.first,
      queue: _CaptureClient.demoTracks,
    );
    player.setSleepTimer(SleepTimerMode.min30);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key4,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: xmTheme(),
          home: GizletInputScope(
            input: GizletInput(inputCtrl.stream),
            child: Scaffold(
              backgroundColor: XmPalette.bg,
              body: PlayerScreen(
                player: player,
                strings: const XmStrings(zh: true),
                onBack: () {},
                onOpenQrLogin: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await _capture(tester, key4, 'store/screen-player.png');
  });
}
