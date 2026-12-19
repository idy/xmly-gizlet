// Renders the Store screenshots at 1024x768 from the app's own widgets, with
// real Ximalaya content fetched beforehand by tool/capture_data.dart:
//
//   dart --packages=.dart_tool/package_config.json tool/capture_data.dart
//   flutter test --no-pub tool/capture_screenshots.dart
import 'dart:async';
import 'dart:convert';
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
import 'package:xmly_gizlet/src/ui/handheld.dart';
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
  }) async {}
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

class _Data {
  _Data(Map<String, Object?> json)
    : featured = _albums(json['featured']),
      subscriptions = _albums(json['subscriptions']),
      album = XmAlbum.fromJson((json['album'] as Map).cast()),
      tracks = [
        for (final t in json['tracks'] as List) XmTrack.fromJson((t as Map).cast()),
      ],
      suggestKeywords = (json['suggestKeywords'] as List).cast<String>(),
      suggestAlbums = _albums(json['suggestAlbums']),
      hotWords = (json['hotWords'] as List).cast<String>(),
      covers = (json['covers'] as Map).cast<String, String>();

  static List<XmAlbum> _albums(Object? list) => [
    for (final a in list as List) XmAlbum.fromJson((a as Map).cast()),
  ];

  final List<XmAlbum> featured;
  final List<XmAlbum> subscriptions;
  final XmAlbum album;
  final List<XmTrack> tracks;
  final List<String> suggestKeywords;
  final List<XmAlbum> suggestAlbums;
  final List<String> hotWords;
  final Map<String, String> covers;
}

class _CaptureClient extends XmClient {
  _CaptureClient(this.data);

  final _Data data;

  @override
  Future<XmPagedAlbums> discoverCategory(int categoryId, {int page = 1, int pageSize = 24, int sort = 1}) async =>
      XmPagedAlbums(albums: data.featured, page: 1, total: 3000, hasMore: true);

  @override
  Future<XmAlbum> albumDetail(int albumId, {String? cookie}) async => data.album;

  @override
  Future<XmPagedTracks> albumTracks(
    int albumId, {
    int page = 1,
    int pageSize = kEpisodePageSize,
    bool ascending = true,
    String? cookie,
  }) async =>
      XmPagedTracks(tracks: data.tracks, page: 1, total: data.album.trackCount, hasMore: true);

  @override
  Future<XmSuggestions> suggest(String keyword) async =>
      XmSuggestions(keywords: data.suggestKeywords, albums: data.suggestAlbums);

  @override
  Future<List<String>> hotWords() async => data.hotWords;

  @override
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async =>
      const XmPlayStream(url: 'https://a.xmcdn.com/capture.m4a', qualityLabel: '128k M4A', source: 'baseInfo');
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final bytes = await File(p).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
  await load('DroidSansFallback', ['assets/fonts/DroidSansFallbackFull.ttf']);

  // Material icons come from the Flutter SDK.
  final candidates = <String>[
    if (Platform.environment['FLUTTER_ROOT'] != null)
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    candidates.add('${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    dir = dir.parent;
  }
  for (final path in candidates) {
    if (File(path).existsSync()) {
      await load('MaterialIcons', [path]);
      break;
    }
  }
}

/// Decodes every cover once so the widgets find them in the image cache.
Future<Map<String, ImageProvider>> _loadCovers(Map<String, String> files) async {
  final providers = <String, ImageProvider>{};
  for (final entry in files.entries) {
    final bytes = await File(entry.value).readAsBytes();
    final provider = MemoryImage(bytes);
    final done = Completer<void>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, _) {
        if (!done.isCompleted) done.complete();
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete();
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    await done.future;
    providers[entry.key] = provider;
  }
  return providers;
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String outPath) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  // Covers that are on screen and painted from real image data, against the
  // CoverArt widgets on screen (placeholders have no RawImage).
  final shown = find.byType(CoverArt).evaluate().length;
  final painted = tester
      .widgetList<RawImage>(find.byType(RawImage))
      .where((r) => r.image != null)
      .length;
  // ignore: avoid_print
  print('$outPath: $painted of $shown covers painted');
  expect(painted, greaterThan(0), reason: 'no cover rendered in $outPath');
  expect(tester.takeException(), isNull);
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.6);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File(outPath).writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('capture the Store screenshots at 1024x768', (tester) async {
    final dataFile = File('build/capture/data.json');
    if (!dataFile.existsSync()) {
      fail('Run tool/capture_data.dart first.');
    }
    final data = _Data((jsonDecode(dataFile.readAsStringSync()) as Map).cast());
    await tester.runAsync(_loadFonts);
    final covers = (await tester.runAsync(() => _loadCovers(data.covers)))!;
    CoverArt.debugImageOverride = (url) => covers[url];
    addTearDown(() => CoverArt.debugImageOverride = null);

    // 640x480 logical at 1.6x is exactly 1024x768, the R36MAX2's screen.
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.6;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final album = data.album;
    final eps = [
      for (final t in data.tracks)
        t.copyWith(albumTitle: album.title, anchorName: album.anchorName, cover: album.cover),
    ];

    final store = AppStore.inMemory();
    await store.saveAuth({'1&_token': 'capture'}, const XmUser(uid: 1, nickname: '夜听', isVip: true));
    await store.setPlaybackSpeed(1.25);
    // Episodes 1 and 2 finished, episode 3 under way.
    for (final t in eps.take(2)) {
      await store.recordProgress(album: album, track: t, positionMs: t.durationSec * 1000, durationMs: t.durationSec * 1000, page: 1);
    }
    await store.recordProgress(
      album: album,
      track: eps[2],
      positionMs: (eps[2].durationSec * 1000 * 0.42).round(),
      durationMs: eps[2].durationSec * 1000,
      page: 1,
    );
    await store.addSearchHistory('三体');
    await store.addSearchHistory('郭德纲');
    await store.addSearchHistory('明朝那些事儿');

    final input = StreamController<GizletInputState>.broadcast();
    addTearDown(input.close);

    Future<void> shoot(String file, Widget app, {List<GizletButton> presses = const []}) async {
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: app));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      for (final b in presses) {
        input.add(GizletInputState(buttons: b.bit, presses: b.bit));
        await tester.pump();
        input.add(GizletInputState.idle);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
      }
      await _capture(tester, key, file);
    }

    XmlyGizletApp app({int tab = 0, bool albumOverlay = false}) => XmlyGizletApp(
      key: UniqueKey(),
      client: _CaptureClient(data),
      store: store,
      backend: _CaptureBackend(),
      input: GizletInput(input.stream),
      strings: const XmStrings(zh: true),
      initialTab: tab,
      initialFeatured: data.featured,
      initialSubscriptions: data.subscriptions,
      initialAlbumOverlay: albumOverlay ? album : null,
      initialAlbumTracks: albumOverlay ? eps : null,
    );

    await shoot('store/screen-home.png', app());
    await shoot('store/screen-discover.png', app(tab: 1));
    await shoot('store/screen-album.png', app(albumOverlay: true), presses: [GizletButton.right]);
    await shoot('store/screen-search.png', app(tab: 2), presses: [GizletButton.a]);

    final client = _CaptureClient(data);
    final player = XmPlayerController(client: client, store: store, backend: _CaptureBackend());
    addTearDown(() {
      player.dispose();
      client.close();
    });
    await player.playTrack(
      album: album,
      track: eps[2],
      queue: eps,
      page: const QueuePage(page: 1, ascending: true, hasMore: true),
    );
    player.setSleepTimer(SleepTimerMode.min30);
    await shoot(
      'store/screen-player.png',
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: xmTheme(),
        home: GizletInputScope(
          input: GizletInput(input.stream),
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
    );
    player.setSleepTimer(SleepTimerMode.off);
  });
}
