import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import '../api/xm_client.dart';
import '../audio/player_controller.dart';
import '../companion/phone_companion.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'album_screen.dart';
import 'anchor_screen.dart';
import 'discover_tab.dart';
import 'handheld.dart';
import 'home_tab.dart';
import 'input.dart';
import 'library_tab.dart';
import 'phone_search_dialog.dart';
import 'player_screen.dart';
import 'qr_login_dialog.dart';
import 'search_tab.dart';
import 'strings.dart';
import 'theme.dart';

enum _Screen { album, player, qrLogin, phoneSearch, anchor }

/// A screen pushed above the tabs. Lower screens stay alive (offstage) so
/// going back returns to the same scroll position, page and focused row.
class _Layer {
  _Layer(
    this.screen, {
    this.album,
    this.tracks,
    this.page = 1,
    this.ascending = true,
    this.anchor,
  });

  static int _nextId = 0;

  final int id = _nextId++;
  final _Screen screen;
  final XmAlbum? album;
  final List<XmTrack>? tracks;
  final int page;
  final bool ascending;
  final XmAnchor? anchor;
  final FocusScopeNode scope = FocusScopeNode();

  /// What had focus below this layer when it opened, restored when it closes.
  FocusNode? returnFocus;
}

/// The app shell: four tabs, a stack of screens above them, the mini player,
/// global buttons (L1/R1 tabs, Y play/pause, Start Now Playing, X speed,
/// Select sleep timer) and the phone companion's events.
class XmShell extends StatefulWidget {
  const XmShell({
    super.key,
    required this.client,
    required this.store,
    required this.player,
    required this.strings,
    this.initialTab = 0,
    this.initialFeatured,
    this.initialSubscriptions,
    this.initialAlbumOverlay,
    this.initialAlbumTracks,
    this.startInPlayer = false,
  });

  final XmClient client;
  final AppStore store;
  final XmPlayerController player;
  final XmStrings strings;
  final int initialTab;
  final List<XmAlbum>? initialFeatured;
  final List<XmAlbum>? initialSubscriptions;
  final XmAlbum? initialAlbumOverlay;
  final List<XmTrack>? initialAlbumTracks;
  final bool startInPlayer;

  @override
  State<XmShell> createState() => _XmShellState();
}

class _XmShellState extends State<XmShell> {
  late int _tab = widget.initialTab;
  final List<_Layer> _stack = [];
  final FocusScopeNode _tabsScope = FocusScopeNode(debugLabel: 'tabs');
  final List<FocusScopeNode> _tabScopes = List.generate(
    4,
    (i) => FocusScopeNode(debugLabel: 'tab $i'),
  );

  ({String keyword, int serial})? _phoneKeyword;
  int _phoneSerial = 0;

  List<XmAlbum> _featured = const [];
  bool _loadingFeatured = false;
  String? _featuredError;

  List<XmAlbum> _subscriptions = const [];
  List<XmTrack> _likedTracks = const [];
  List<XmAnchor> _anchors = const [];
  bool _loadingCloud = false;
  String? _cloudError;

  String? _toastText;
  Timer? _toastTimer;

  late final PhoneCompanionServer _companion = PhoneCompanionServer(
    client: widget.client,
    onSearchKeyword: (kw) {
      if (!mounted) return;
      _popAll();
      setState(() {
        _tab = 2;
        _phoneKeyword = (keyword: kw, serial: ++_phoneSerial);
      });
      _showToast(widget.strings.zh ? '已收到手机搜索：$kw' : 'Search: $kw');
    },
    onOpenAlbum: (album) {
      if (!mounted) return;
      _popAll();
      _openAlbum(album);
    },
    onPlayTrack: (track) {
      if (!mounted) return;
      _popAll();
      _playSingleTrack(track);
    },
  );

  @override
  void initState() {
    super.initState();
    if (widget.initialFeatured != null) {
      _featured = widget.initialFeatured!;
    } else {
      _loadFeatured();
    }
    if (widget.initialSubscriptions != null) {
      _subscriptions = widget.initialSubscriptions!;
    } else if (widget.store.isSignedIn) {
      _refreshCloudLibrary();
    }
    if (widget.initialAlbumOverlay != null) {
      _stack.add(
        _Layer(
          _Screen.album,
          album: widget.initialAlbumOverlay,
          tracks: widget.initialAlbumTracks,
        ),
      );
    } else if (widget.startInPlayer) {
      _stack.add(_Layer(_Screen.player));
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _companion.stop();
    _tabsScope.dispose();
    for (final s in _tabScopes) {
      s.dispose();
    }
    for (final l in _stack) {
      l.scope.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- screens

  FocusScopeNode get _topScope => _stack.isEmpty ? _tabsScope : _stack.last.scope;

  void _push(_Layer layer) {
    if (_stack.isNotEmpty && _stack.last.screen == layer.screen &&
        layer.screen != _Screen.album && layer.screen != _Screen.anchor) {
      return;
    }
    layer.returnFocus = FocusManager.instance.primaryFocus;
    setState(() => _stack.add(layer));
  }

  void _pop() {
    if (_stack.isEmpty) return;
    // Closing phone search leaves its server running, so the phone can open
    // more results; it stops itself after ten idle minutes.
    final layer = _stack.removeLast();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      layer.scope.dispose();
    });
    final back = layer.returnFocus;
    if (back != null && back.context != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (back.context != null && back.canRequestFocus) {
          back.requestFocus();
        } else {
          ensureFocusIn(_topScope);
        }
      });
    } else {
      ensureFocusIn(_stack.isEmpty ? _tabScopes[_tab] : _topScope);
    }
  }

  void _popAll() {
    if (_stack.isEmpty) return;
    final layers = List<_Layer>.of(_stack);
    setState(_stack.clear);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final l in layers) {
        l.scope.dispose();
      }
    });
    ensureFocusIn(_tabScopes[_tab]);
  }

  void _setTab(int tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    ensureFocusIn(_tabScopes[tab]);
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastText = msg);
    _toastTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  /// Opens [album] at the page and order its last-played episode came from.
  void _openAlbum(XmAlbum album) {
    final recent = widget.store.recentForAlbum(album.id);
    final page = recent?.resumePage ?? 0;
    _push(
      _Layer(
        _Screen.album,
        album: recent != null && album.title.isEmpty ? recent.album : album,
        page: page > 0 ? page : 1,
        ascending: page > 0 ? recent!.ascending : true,
      ),
    );
  }

  void _openPlayer() {
    if (!widget.player.hasTrack) {
      final last = widget.store.lastListening;
      if (last == null) return;
      unawaited(widget.player.resumeEntry(last));
    }
    if (_stack.isNotEmpty && _stack.last.screen == _Screen.player) return;
    _push(_Layer(_Screen.player));
  }

  void _playEpisode(
    XmAlbum album,
    XmTrack track,
    List<XmTrack> queue,
    QueuePage page,
  ) {
    unawaited(
      widget.player.playTrack(album: album, track: track, queue: queue, page: page),
    );
    _openPlayerScreen();
  }

  void _resumeEntry(ListeningEntry entry) {
    unawaited(widget.player.resumeEntry(entry));
    _openPlayerScreen();
  }

  void _openPlayerScreen() {
    if (_stack.isNotEmpty && _stack.last.screen == _Screen.player) return;
    _push(_Layer(_Screen.player));
  }

  void _playSingleTrack(XmTrack track) {
    final album = XmAlbum(
      id: track.albumId > 0 ? track.albumId : track.id,
      title: track.albumTitle.isNotEmpty ? track.albumTitle : track.title,
      cover: track.cover,
      anchorName: track.anchorName,
    );
    unawaited(widget.player.playTrack(album: album, track: track, queue: [track]));
    _openPlayerScreen();
  }

  // ------------------------------------------------------------------- data

  Future<void> _loadFeatured() async {
    setState(() {
      _loadingFeatured = true;
      _featuredError = null;
    });
    try {
      final res = await widget.client.discoverCategory(3, page: 1, pageSize: 12);
      if (!mounted) return;
      setState(() {
        _featured = res.albums;
        _loadingFeatured = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _featuredError = e.toString();
        _loadingFeatured = false;
      });
    }
  }

  Future<void> _refreshCloudLibrary() async {
    if (!widget.store.isSignedIn) return;
    setState(() {
      _loadingCloud = true;
      _cloudError = null;
    });
    final cookie = widget.store.cookieHeader;
    try {
      final user = await widget.client.getCurrentUser(cookie);
      if (user != null) {
        await widget.store.updateUser(user);
      }
      final subs = await widget.client.mySubscriptions(cookie, page: 1, pageSize: 30);
      var likes = const <XmTrack>[];
      try {
        likes = (await widget.client.myLikedTracks(cookie, page: 1, pageSize: 30)).tracks;
      } catch (_) {}
      var anchors = const <XmAnchor>[];
      final uid = user?.uid ?? widget.store.user?.uid ?? 0;
      if (uid > 0) {
        try {
          anchors = await widget.client.userFollowing(uid, page: 1, pageSize: 30);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _subscriptions = subs.albums;
        _likedTracks = likes;
        _anchors = anchors;
        _loadingCloud = false;
      });
    } on XmApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'need_login') {
        await widget.store.clearAuth();
        _showToast(widget.strings.sessionExpired);
      }
      setState(() {
        _cloudError = e.code == 'need_login' ? null : widget.strings.networkError;
        _loadingCloud = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cloudError = widget.strings.networkError;
        _loadingCloud = false;
      });
    }
  }

  Future<void> _signOut() async {
    await widget.store.clearAuth();
    if (!mounted) return;
    setState(() {
      _subscriptions = const [];
      _likedTracks = const [];
      _anchors = const [];
    });
    _showToast(widget.strings.zh ? '已退出登录' : 'Signed out');
  }

  // ------------------------------------------------------------------ build

  Widget _buildLayer(_Layer layer) {
    final s = widget.strings;
    final p = widget.player;
    switch (layer.screen) {
      case _Screen.album:
        return ListenableBuilder(
          listenable: Listenable.merge([widget.store, p]),
          builder: (context, _) => AlbumScreen(
          album: layer.album!,
          client: widget.client,
          store: widget.store,
          player: p,
          strings: s,
          initialTracks: layer.tracks,
          initialPage: layer.page,
          initialAscending: layer.ascending,
          onPlayEpisode: _playEpisode,
          onResume: _resumeEntry,
          onBack: _pop,
          onOpenQrLogin: () => _push(_Layer(_Screen.qrLogin)),
          ),
        );
      case _Screen.player:
        return PlayerScreen(
          player: p,
          strings: s,
          onBack: _pop,
          onOpenQrLogin: () => _push(_Layer(_Screen.qrLogin)),
        );
      case _Screen.qrLogin:
        return QrLoginDialog(
          client: widget.client,
          store: widget.store,
          strings: s,
          onSignedIn: () {
            _pop();
            _refreshCloudLibrary();
            _showToast(s.signedInToast);
            // Retry an episode that stopped for lack of permission.
            if (p.phase == PlaybackPhase.error && p.errorCode == 'need_auth') {
              unawaited(p.resume());
            }
          },
          onClose: _pop,
        );
      case _Screen.phoneSearch:
        return PhoneSearchDialog(
          companion: _companion,
          strings: s,
          onClose: _pop,
        );
      case _Screen.anchor:
        return AnchorScreen(
          anchor: layer.anchor!,
          client: widget.client,
          strings: s,
          onOpenAlbum: _openAlbum,
          onBack: _pop,
        );
    }
  }

  /// Keeps [child] built but hidden, unfocusable and without tickers when
  /// [hidden].
  Widget _keepAlive({Key? key, required bool hidden, required Widget child}) {
    return Offstage(
      key: key,
      offstage: hidden,
      child: TickerMode(
        enabled: !hidden,
        child: ExcludeFocus(excluding: hidden, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = widget.player;
    final tabs = [s.tabHome, s.tabDiscover, s.tabSearch, s.tabLibrary];

    return ButtonHandlers(
      handlers: {
        GizletButton.l1: () {
          if (_stack.isNotEmpty) return false;
          _setTab((_tab - 1 + tabs.length) % tabs.length);
          return true;
        },
        GizletButton.r1: () {
          if (_stack.isNotEmpty) return false;
          _setTab((_tab + 1) % tabs.length);
          return true;
        },
        GizletButton.b: () {
          if (_stack.isEmpty) return false;
          _pop();
          return true;
        },
        GizletButton.y: () {
          unawaited(p.togglePlayPause());
          return true;
        },
        GizletButton.start: () {
          _openPlayer();
          return true;
        },
        GizletButton.x: () {
          unawaited(p.cycleSpeed());
          // cycleSpeed updates the speed before its first await.
          _showToast('${s.speedLabel} ${p.speed}×');
          return true;
        },
        GizletButton.select: () {
          p.cycleSleepTimer();
          _showToast('${s.sleepLabel}: ${s.sleepModeText(p.sleepMode, null)}');
          return true;
        },
      },
      child: ColoredBox(
        color: XmPalette.bg,
        child: Stack(
          children: [
            _keepAlive(
              hidden: _stack.isNotEmpty,
              child: FocusScope(
                node: _tabsScope,
                autofocus: _stack.isEmpty,
                child: _buildTabs(tabs),
              ),
            ),
            for (var i = 0; i < _stack.length; i++)
              _keepAlive(
                key: ValueKey(_stack[i].id),
                hidden: i != _stack.length - 1,
                child: FocusScope(
                  node: _stack[i].scope,
                  autofocus: i == _stack.length - 1,
                  child: _buildLayer(_stack[i]),
                ),
              ),
            if (_toastText != null)
              Positioned(
                top: 52,
                right: 16,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: XmPalette.cardFocus,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: XmPalette.coral),
                    ),
                    child: Text(
                      _toastText!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabs(List<String> tabs) {
    final s = widget.strings;
    final p = widget.player;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, p]),
      builder: (context, _) {
        final showMini = p.hasTrack || widget.store.lastListening != null;
        return Column(
          children: [
            // Tabs switch with L1 / R1; the header is for touch and mouse.
            ExcludeFocus(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: const BoxDecoration(
                  color: XmPalette.rail,
                  border: Border(bottom: BorderSide(color: XmPalette.outline)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(
                        color: XmPalette.coral,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      s.appTitle,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: XmPalette.ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const ButtonPill('L1', color: XmPalette.inkMuted),
                    const SizedBox(width: 4),
                    for (var i = 0; i < tabs.length; i++) ...[
                      if (i > 0) const SizedBox(width: 2),
                      HandheldFocusCard(
                        onActivate: () => _setTab(i),
                        radius: 7,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        color: _tab == i ? XmPalette.coralTint : Colors.transparent,
                        unfocusedBorderColor:
                            _tab == i ? XmPalette.coral : Colors.transparent,
                        child: Text(
                          tabs[i],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500,
                            color: _tab == i ? XmPalette.ink : XmPalette.inkSub,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    const ButtonPill('R1', color: XmPalette.inkMuted),
                    const Spacer(),
                    if (p.sleepMode != SleepTimerMode.off) ...[
                      StatusTag(
                        s.sleepModeText(p.sleepMode, p.sleepRemaining),
                        color: XmPalette.amber,
                        background: XmPalette.amberTint,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (widget.store.isSignedIn)
                      Flexible(
                        child: StatusTag(
                          widget.store.user?.isVip == true
                              ? s.vipBadge
                              : (widget.store.user?.nickname.isNotEmpty == true
                                  ? widget.store.user!.nickname
                                  : 'OK'),
                          color: widget.store.user?.isVip == true
                              ? XmPalette.amber
                              : XmPalette.jade,
                          background: widget.store.user?.isVip == true
                              ? XmPalette.amberTint
                              : XmPalette.jadeTint,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  for (var i = 0; i < 4; i++)
                    TickerMode(
                      enabled: i == _tab,
                      child: ExcludeFocus(
                        excluding: i != _tab,
                        child: FocusScope(
                          node: _tabScopes[i],
                          child: _buildTab(i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (showMini)
              _MiniPlayerBar(
                player: p,
                store: widget.store,
                strings: s,
                onOpenPlayer: _openPlayer,
              ),
            Container(
              height: 26,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: const BoxDecoration(
                color: XmPalette.rail,
                border: Border(top: BorderSide(color: XmPalette.outline)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    HintItem('A', s.hintSelect),
                    const SizedBox(width: 10),
                    HintItem('L/R', s.hintTabs, color: XmPalette.amber),
                    const SizedBox(width: 10),
                    HintItem('Y', s.hintPlayPause, color: XmPalette.jade),
                    const SizedBox(width: 10),
                    HintItem('START', s.hintPlayer, color: XmPalette.coral),
                    const SizedBox(width: 10),
                    HintItem('X', '${p.speed}×', color: XmPalette.inkSub),
                    const SizedBox(width: 10),
                    HintItem('SEL', s.sleepLabel, color: XmPalette.inkSub),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTab(int i) {
    final s = widget.strings;
    final p = widget.player;
    switch (i) {
      case 0:
        return HomeTab(
          store: widget.store,
          player: p,
          strings: s,
          featuredAlbums: _featured,
          subscriptions: _subscriptions,
          loadingFeatured: _loadingFeatured,
          featuredError: _featuredError,
          onRetryFeatured: _loadFeatured,
          onOpenAlbum: _openAlbum,
          onResumeEntry: _resumeEntry,
          onOpenPlayer: _openPlayerScreen,
          onOpenQrLogin: () => _push(_Layer(_Screen.qrLogin)),
          onGoDiscover: () => _setTab(1),
        );
      case 1:
        return DiscoverTab(
          client: widget.client,
          strings: s,
          onOpenAlbum: _openAlbum,
          initialAlbums: _featured.isNotEmpty ? {3: _featured} : null,
        );
      case 2:
        return SearchTab(
          client: widget.client,
          store: widget.store,
          strings: s,
          externalKeyword: _phoneKeyword,
          onOpenAlbum: _openAlbum,
          onPlayTrack: _playSingleTrack,
          onOpenPhoneSearch: () => _push(_Layer(_Screen.phoneSearch)),
        );
      default:
        return LibraryTab(
          store: widget.store,
          player: p,
          strings: s,
          subscriptions: _subscriptions,
          likedTracks: _likedTracks,
          anchors: _anchors,
          loadingCloud: _loadingCloud,
          cloudError: _cloudError,
          onRefreshCloud: _refreshCloudLibrary,
          onOpenQrLogin: () => _push(_Layer(_Screen.qrLogin)),
          onSignOut: _signOut,
          onOpenAlbum: _openAlbum,
          onPlayTrack: _playSingleTrack,
          onResumeEntry: _resumeEntry,
          onOpenAnchor: (anchor) => _push(_Layer(_Screen.anchor, anchor: anchor)),
        );
    }
  }
}

class _MiniPlayerBar extends StatelessWidget {
  const _MiniPlayerBar({
    required this.player,
    required this.store,
    required this.strings,
    required this.onOpenPlayer,
  });

  final XmPlayerController player;
  final AppStore store;
  final XmStrings strings;
  final VoidCallback onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final active = player.hasTrack;
    final last = store.lastListening;
    final title = active ? player.track!.title : (last?.track.title ?? '');
    final subtitle = active
        ? (player.album?.title ?? '')
        : (last?.album.title ?? '');
    final cover = active
        ? (player.track!.cover.isNotEmpty
            ? player.track!.cover
            : (player.album?.cover ?? ''))
        : (last?.album.cover ?? '');
    final pos = active
        ? player.position
        : Duration(milliseconds: last?.positionMs ?? 0);
    final dur = active
        ? player.duration
        : Duration(milliseconds: last?.durationMs ?? 0);
    final pct = dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 2,
          color: XmPalette.outline,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: pct,
            child: Container(color: XmPalette.coral),
          ),
        ),
        HandheldFocusCard(
          onActivate: onOpenPlayer,
          radius: 0,
          color: const Color(0xFF171923),
          focusColor: XmPalette.cardFocus,
          unfocusedBorderColor: Colors.transparent,
          unfocusedBorderWidth: 0,
          borderWidth: 2,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              CoverArt(
                url: cover,
                title: subtitle.isNotEmpty ? subtitle : title,
                size: 32,
              ),
              const SizedBox(width: 9),
              EqualizerBars(active: player.isPlaying, height: 12, barWidth: 2.5),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: XmPalette.inkSub,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                dur > Duration.zero
                    ? '${formatDuration(pos)} / ${formatDuration(dur)}'
                    : formatDuration(pos),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: XmPalette.inkSub,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                player.isPlaying ? Icons.pause_circle : Icons.play_circle,
                color: XmPalette.coral,
                size: 22,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
