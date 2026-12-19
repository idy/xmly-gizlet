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
import 'library_tab.dart';
import 'phone_search_dialog.dart';
import 'player_screen.dart';
import 'qr_login_dialog.dart';
import 'search_tab.dart';
import 'strings.dart';
import 'theme.dart';

enum _OverlayMode { none, album, player, qrLogin, phoneSearch, anchor }

/// Main app shell coordinating tabs, overlay screens, Mini-Player bar, global
/// handheld shortcuts (`L1`/`R1` tabs, `Y` play/pause, `Start` Now Playing,
/// `X` speed, `Select` sleep timer), and LAN Phone Search events.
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
  _OverlayMode _overlay = _OverlayMode.none;
  XmAlbum? _selectedAlbum;
  List<XmTrack>? _selectedAlbumInitialTracks;
  XmAnchor? _selectedAnchor;
  String? _phoneKeyword;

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
      setState(() {
        _overlay = _OverlayMode.none;
        _tab = 2;
        _phoneKeyword = kw;
      });
      _showToast(widget.strings.zh ? '已收到手机搜索：$kw' : 'Search: $kw');
    },
    onOpenAlbum: (album) {
      if (!mounted) return;
      setState(() {
        _selectedAlbum = album;
        _selectedAlbumInitialTracks = null;
        _overlay = _OverlayMode.album;
      });
    },
    onPlayTrack: (track) {
      if (!mounted) return;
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
      _selectedAlbum = widget.initialAlbumOverlay;
      _selectedAlbumInitialTracks = widget.initialAlbumTracks;
      _overlay = _OverlayMode.album;
    } else if (widget.startInPlayer) {
      _overlay = _OverlayMode.player;
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _companion.stop();
    super.dispose();
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastText = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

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
      List<XmTrack> likes = const [];
      try {
        final likedRes = await widget.client.myLikedTracks(cookie, page: 1, pageSize: 30);
        likes = likedRes.tracks;
      } catch (_) {}
      List<XmAnchor> anchors = const [];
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
      }
      setState(() {
        _cloudError = e.message;
        _loadingCloud = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cloudError = e.toString();
        _loadingCloud = false;
      });
    }
  }

  void _openAlbum(XmAlbum album) {
    setState(() {
      _selectedAlbum = album;
      _selectedAlbumInitialTracks = null;
      _overlay = _OverlayMode.album;
    });
  }

  void _playEpisode(XmAlbum album, XmTrack track, List<XmTrack> queue) {
    unawaited(widget.player.playTrack(album: album, track: track, queue: queue));
    setState(() => _overlay = _OverlayMode.player);
  }

  void _playSingleTrack(XmTrack track) {
    final album = XmAlbum(
      id: track.albumId > 0 ? track.albumId : track.id,
      title: track.albumTitle.isNotEmpty ? track.albumTitle : track.title,
      cover: track.cover,
      anchorName: track.anchorName,
    );
    unawaited(widget.player.playTrack(album: album, track: track, queue: [track]));
    setState(() => _overlay = _OverlayMode.player);
  }

  void _openPlayer() {
    if (!widget.player.hasTrack && widget.store.lastListening != null) {
      unawaited(widget.player.resumeEntry(widget.store.lastListening!));
    }
    if (widget.player.hasTrack || widget.store.lastListening != null) {
      setState(() => _overlay = _OverlayMode.player);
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, widget.player]),
      builder: (context, _) {
        final s = widget.strings;
        final p = widget.player;

        if (_overlay == _OverlayMode.player) {
          return PlayerScreen(
            player: p,
            strings: s,
            onBack: () => setState(() => _overlay = _OverlayMode.none),
            onOpenQrLogin: () => setState(() => _overlay = _OverlayMode.qrLogin),
          );
        }
        if (_overlay == _OverlayMode.album && _selectedAlbum != null) {
          return AlbumScreen(
            album: _selectedAlbum!,
            client: widget.client,
            store: widget.store,
            player: p,
            strings: s,
            initialTracks: _selectedAlbumInitialTracks,
            onPlayEpisode: _playEpisode,
            onBack: () => setState(() => _overlay = _OverlayMode.none),
          );
        }
        if (_overlay == _OverlayMode.qrLogin) {
          return QrLoginDialog(
            client: widget.client,
            store: widget.store,
            strings: s,
            onSignedIn: () {
              setState(() => _overlay = _OverlayMode.none);
              _refreshCloudLibrary();
              _showToast(s.qrSuccess);
            },
            onClose: () => setState(() => _overlay = _OverlayMode.none),
          );
        }
        if (_overlay == _OverlayMode.phoneSearch) {
          return PhoneSearchDialog(
            companion: _companion,
            strings: s,
            onClose: () => setState(() => _overlay = _OverlayMode.none),
          );
        }
        if (_overlay == _OverlayMode.anchor && _selectedAnchor != null) {
          return AnchorScreen(
            anchor: _selectedAnchor!,
            client: widget.client,
            strings: s,
            onOpenAlbum: _openAlbum,
            onBack: () => setState(() => _overlay = _OverlayMode.none),
          );
        }

        final tabs = [s.tabHome, s.tabDiscover, s.tabSearch, s.tabLibrary];
        final showMini = p.hasTrack || widget.store.lastListening != null;

        return Actions(
          actions: <Type, Action<Intent>>{
            GizletButtonIntent: CallbackAction<GizletButtonIntent>(
              onInvoke: (intent) {
                switch (intent.button) {
                  case GizletButton.l1:
                    setState(() => _tab = (_tab - 1 + tabs.length) % tabs.length);
                  case GizletButton.r1:
                    setState(() => _tab = (_tab + 1) % tabs.length);
                  case GizletButton.y:
                    unawaited(p.togglePlayPause());
                  case GizletButton.start:
                    _openPlayer();
                  case GizletButton.x:
                    unawaited(p.cycleSpeed());
                    _showToast('${s.speedLabel} ${p.speed}×');
                  case GizletButton.select:
                    p.cycleSleepTimer();
                    _showToast(
                      '${s.sleepLabel}: ${s.sleepModeText(p.sleepMode, p.sleepRemaining)}',
                    );
                  default:
                    return null;
                }
                return null;
              },
            ),
          },
          child: Container(
            color: XmPalette.bg,
            child: Stack(
              children: [
                Column(
                  children: [
                    // Top studio navigation bar
                    Container(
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
                          const SizedBox(width: 14),
                          for (var i = 0; i < tabs.length; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            HandheldFocusCard(
                              onActivate: () => setState(() => _tab = i),
                              radius: 7,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              color: _tab == i
                                  ? XmPalette.coralTint
                                  : Colors.transparent,
                              focusColor: XmPalette.cardFocus,
                              unfocusedBorderColor: _tab == i
                                  ? XmPalette.coral
                                  : Colors.transparent,
                              child: Text(
                                tabs[i],
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _tab == i
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _tab == i
                                      ? XmPalette.ink
                                      : XmPalette.inkSub,
                                ),
                              ),
                            ),
                          ],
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
                            StatusTag(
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
                        ],
                      ),
                    ),
                    // Active tab content
                    Expanded(
                      child: switch (_tab) {
                        0 => HomeTab(
                            store: widget.store,
                            player: p,
                            strings: s,
                            featuredAlbums: _featured,
                            subscriptions: _subscriptions,
                            loadingFeatured: _loadingFeatured,
                            featuredError: _featuredError,
                            onRetryFeatured: _loadFeatured,
                            onOpenAlbum: _openAlbum,
                            onResumeEntry: (entry) => unawaited(p.resumeEntry(entry)),
                            onOpenPlayer: _openPlayer,
                            onOpenQrLogin: () =>
                                setState(() => _overlay = _OverlayMode.qrLogin),
                            onGoDiscover: () => setState(() => _tab = 1),
                          ),
                        1 => DiscoverTab(
                            client: widget.client,
                            strings: s,
                            onOpenAlbum: _openAlbum,
                            initialAlbums: _featured.isNotEmpty
                                ? {3: _featured}
                                : null,
                          ),
                        2 => SearchTab(
                            client: widget.client,
                            store: widget.store,
                            strings: s,
                            externalKeyword: _phoneKeyword,
                            onOpenAlbum: _openAlbum,
                            onPlayTrack: _playSingleTrack,
                            onOpenPhoneSearch: () => setState(
                              () => _overlay = _OverlayMode.phoneSearch,
                            ),
                          ),
                        _ => LibraryTab(
                            store: widget.store,
                            strings: s,
                            subscriptions: _subscriptions,
                            likedTracks: _likedTracks,
                            anchors: _anchors,
                            loadingCloud: _loadingCloud,
                            cloudError: _cloudError,
                            onRefreshCloud: _refreshCloudLibrary,
                            onOpenQrLogin: () =>
                                setState(() => _overlay = _OverlayMode.qrLogin),
                            onSignOut: _signOut,
                            onOpenAlbum: _openAlbum,
                            onPlayTrack: _playSingleTrack,
                            onOpenAnchor: (anchor) => setState(() {
                              _selectedAnchor = anchor;
                              _overlay = _OverlayMode.anchor;
                            }),
                          ),
                      },
                    ),
                    // Persistent Mini-Player bar
                    if (showMini) _MiniPlayerBar(
                      player: p,
                      store: widget.store,
                      strings: s,
                      onOpenPlayer: _openPlayer,
                    ),
                    // Compact bottom gamepad hint bar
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
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (_toastText != null)
                  Positioned(
                    top: 52,
                    right: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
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
              ],
            ),
          ),
        );
      },
    );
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
