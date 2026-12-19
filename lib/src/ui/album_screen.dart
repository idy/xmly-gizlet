import 'package:flutter/material.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import '../api/xm_client.dart';
import '../audio/player_controller.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'handheld.dart';
import 'input.dart';
import 'strings.dart';
import 'theme.dart';

/// Album detail & paged episode list.
///
/// Left column shows cover art, intro, Resume/Play, Subscribe/Save, sort order,
/// and pagination (`L1` / `R1` also turn pages). Right column lists episodes
/// with saved resume progress bars.
class AlbumScreen extends StatefulWidget {
  const AlbumScreen({
    super.key,
    required this.album,
    required this.client,
    required this.store,
    required this.player,
    required this.strings,
    required this.onPlayEpisode,
    required this.onResume,
    required this.onBack,
    required this.onOpenQrLogin,
    this.initialTracks,
    this.initialPage = 1,
    this.initialAscending = true,
  });

  final XmAlbum album;
  final XmClient client;
  final AppStore store;
  final XmPlayerController player;
  final XmStrings strings;
  final void Function(
    XmAlbum album,
    XmTrack track,
    List<XmTrack> queue,
    QueuePage page,
  )
  onPlayEpisode;

  /// Resumes the album's last-played episode in its own page context.
  final ValueChanged<ListeningEntry> onResume;
  final VoidCallback onBack;
  final VoidCallback onOpenQrLogin;
  final List<XmTrack>? initialTracks;
  final int initialPage;
  final bool initialAscending;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  static const int _pageSize = kEpisodePageSize;

  /// Approximate height of an episode row plus its gap, for scrolling to it.
  static const double _estimatedRowExtent = 42;

  late XmAlbum _album = widget.album;
  List<XmTrack> _tracks = const [];
  late int _page = widget.initialPage < 1 ? 1 : widget.initialPage;
  int _total = 0;
  bool _hasMore = false;
  late bool _ascending = widget.initialAscending;
  int _loadGeneration = 0;
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'album');
  final ScrollController _listScroll = ScrollController();
  /// One stable focus node per episode row, so focus survives rebuilds (an
  /// episode starting to play) and going back from Now Playing returns to it.
  final Map<int, FocusNode> _rowNodes = {};

  FocusNode _rowNode(int trackId) =>
      _rowNodes.putIfAbsent(trackId, () => FocusNode(debugLabel: 'episode $trackId'));

  FocusNode? get _firstRowNode =>
      _tracks.isEmpty ? null : _rowNode(_tracks.first.id);

  /// The playing (else last-played) episode's row, when it is on this page.
  FocusNode? get _markedRowNode {
    final id = widget.player.track?.id ??
        widget.store.recentForAlbum(_album.id)?.track.id;
    if (id == null || !_tracks.any((t) => t.id == id)) return null;
    return _rowNode(id);
  }
  final FocusNode _leftPaneNode = FocusNode(debugLabel: 'album info');
  bool _loading = true;
  bool _subBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final seeded = widget.initialTracks;
    if (seeded != null && seeded.isNotEmpty) {
      _tracks = seeded;
      _total = widget.album.trackCount > 0 ? widget.album.trackCount : seeded.length;
      _hasMore = _total > seeded.length;
      _loading = false;
    } else {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _scope.dispose();
    _listScroll.dispose();
    for (final n in _rowNodes.values) {
      n.dispose();
    }
    _leftPaneNode.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadDetail(), _loadPage(_page)]);
  }

  QueuePage get _queuePage =>
      QueuePage(page: _page, ascending: _ascending, hasMore: _hasMore);

  Future<void> _loadDetail() async {
    try {
      final detail = await widget.client.albumDetail(
        _album.id,
        cookie: widget.store.isSignedIn ? widget.store.cookieHeader : null,
      );
      if (!mounted) return;
      setState(() {
        _album = detail.copyWith(
          trackCount: detail.trackCount > 0 ? detail.trackCount : _album.trackCount,
          cover: detail.cover.isNotEmpty ? detail.cover : _album.cover,
        );
      });
    } catch (_) {
      // Keep the already-known album summary.
    }
  }

  Future<void> _loadPage(int page, {bool focusList = false}) async {
    final gen = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.client.albumTracks(
        _album.id,
        page: page,
        pageSize: _pageSize,
        ascending: _ascending,
        cookie: widget.store.isSignedIn ? widget.store.cookieHeader : null,
      );
      if (!mounted || gen != _loadGeneration) return;
      final normalized = [
        for (final t in res.tracks)
          t.copyWith(
            albumId: _album.id,
            albumTitle: t.albumTitle.isNotEmpty ? t.albumTitle : _album.title,
            anchorName: t.anchorName.isNotEmpty ? t.anchorName : _album.anchorName,
            cover: t.cover.isNotEmpty ? t.cover : _album.cover,
          ),
      ];
      setState(() {
        _tracks = normalized;
        _page = res.page;
        _total = _album.trackCount > res.total ? _album.trackCount : res.total;
        _hasMore = res.hasMore || (_album.trackCount > _page * _pageSize);
        _loading = false;
      });
      // Drop the focus nodes of rows that left with the old page.
      final keep = {for (final t in _tracks) t.id};
      final stale = [
        for (final e in _rowNodes.entries)
          if (!keep.contains(e.key)) e,
      ];
      for (final e in stale) {
        _rowNodes.remove(e.key);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final e in stale) {
          e.value.dispose();
        }
      });
      // Show the playing (or last-played) episode when it is on this page;
      // otherwise start at the top.
      final markId = widget.player.track?.id ??
          widget.store.recentForAlbum(_album.id)?.track.id;
      final markIndex = _tracks.indexWhere((t) => t.id == markId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_listScroll.hasClients) return;
        final target = markIndex > 2 ? (markIndex - 2) * _estimatedRowExtent : 0.0;
        _listScroll.jumpTo(
          target.clamp(0.0, _listScroll.position.maxScrollExtent),
        );
      });
      // After turning a page, continue from its first episode; on the first
      // load, focus stays on the play button.
      ensureFocusIn(_scope, preferred: focusList ? _firstRowNode : null);
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _toggleSubscribe() async {
    if (_subBusy) return;
    if (!widget.store.isSignedIn) {
      await widget.store.toggleLocalFavorite(_album);
      if (mounted) setState(() {});
      return;
    }
    setState(() => _subBusy = true);
    final next = !_album.isSubscribed;
    try {
      await widget.client.setSubscription(
        _album.id,
        next,
        widget.store.cookieHeader,
      );
      if (!mounted) return;
      setState(() {
        _album = _album.copyWith(isSubscribed: next);
      });
    } catch (_) {
      await widget.store.toggleLocalFavorite(_album);
    } finally {
      if (mounted) setState(() => _subBusy = false);
    }
  }

  void _toggleSort() {
    setState(() => _ascending = !_ascending);
    _loadPage(1, focusList: true);
  }

  void _goToPage(int page) {
    final last = _totalPages;
    final target = page.clamp(1, last < 1 ? 1 : last);
    if (target == _page || _loading) return;
    if (target > _page && !_hasMore && target > last) return;
    _loadPage(target, focusList: true);
  }

  void _playPrimary() {
    final recent = widget.store.recentForAlbum(_album.id);
    if (recent != null) {
      final inList = _tracks.indexWhere((t) => t.id == recent.track.id);
      if (inList >= 0) {
        widget.onPlayEpisode(_album, _tracks[inList], _tracks, _queuePage);
      } else {
        widget.onResume(recent);
      }
      return;
    }
    if (_tracks.isNotEmpty) {
      widget.onPlayEpisode(_album, _tracks.first, _tracks, _queuePage);
    }
  }

  /// The absolute episode number of row [i] on the current page.
  int _episodeNumber(XmTrack track, int i) {
    if (track.orderNo > 0) return track.orderNo;
    final offset = (_page - 1) * _pageSize + i;
    if (!_ascending && _album.trackCount > 0) return _album.trackCount - offset;
    return offset + 1;
  }

  int get _totalPages {
    final count = _album.trackCount > _total ? _album.trackCount : _total;
    if (count <= 0) return _hasMore ? _page + 1 : _page;
    return ((count + _pageSize - 1) ~/ _pageSize).clamp(1, 999);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final isSaved = widget.store.isSignedIn
        ? _album.isSubscribed
        : widget.store.isLocalFavorite(_album.id);
    final recent = widget.store.recentForAlbum(_album.id);
    final plays = formatPlayCount(_album.playCount, zh: s.zh);
    final width = MediaQuery.sizeOf(context).width;
    final leftWidth = (width * 0.36).clamp(218.0, 320.0);

    return ButtonHandlers(
      handlers: {
        GizletButton.b: () {
          widget.onBack();
          return true;
        },
        GizletButton.l1: () {
          _goToPage(_page - 1);
          return true;
        },
        GizletButton.r1: () {
          if (_hasMore) _goToPage(_page + 1);
          return true;
        },
        GizletButton.l2: () {
          _goToPage(_page - 10);
          return true;
        },
        GizletButton.r2: () {
          _goToPage(_page + 10);
          return true;
        },
        GizletButton.x: () {
          _toggleSort();
          return true;
        },
        // From the album info, Right goes to the playing episode (or the
        // first one) instead of whichever row happens to be level with the
        // focused button.
        GizletButton.right: () {
          if (!_leftPaneNode.hasFocus) return false;
          final marked = _markedRowNode;
          final target = marked != null && marked.context != null
              ? marked
              : _firstRowNode;
          if (target == null || target.context == null) return false;
          target.requestFocus();
          return true;
        },
      },
      child: FocusScope(
        node: _scope,
        autofocus: true,
        child: Container(
          color: XmPalette.bg,
          child: Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left showcase pane
                    Focus(
                      focusNode: _leftPaneNode,
                      skipTraversal: true,
                      canRequestFocus: false,
                      child: Container(
                      width: leftWidth,
                      padding: const EdgeInsets.all(12),
                      decoration: const BoxDecoration(
                        color: XmPalette.rail,
                        border: Border(
                          right: BorderSide(color: XmPalette.outline),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CoverArt(
                                url: _album.cover,
                                title: _album.title,
                                size: width >= 900 ? 96 : 74,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (_album.isPaid)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: StatusTag(s.vipBadge),
                                      ),
                                    Text(
                                      _album.anchorName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: XmPalette.amber,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (_album.trackCount > 0)
                                          '${_album.trackCount}${s.episodes}',
                                        if (plays.isNotEmpty) plays,
                                      ].join(' · '),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: XmPalette.inkSub,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _album.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: XmPalette.ink,
                              height: 1.28,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (_album.isPaid && !widget.store.isSignedIn) ...[
                            GestureDetector(
                              onTap: widget.onOpenQrLogin,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: XmPalette.amberTint,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: XmPalette.amber.withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  s.vipAlbumHint,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: XmPalette.amber,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          Expanded(
                            child: Text(
                              _album.intro.isNotEmpty ? _album.intro : s.noIntro,
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: XmPalette.inkSub,
                                height: 1.4,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          HandheldFocusCard(
                            autofocus: true,
                            onActivate: _playPrimary,
                            color: XmPalette.coral,
                            focusColor: const Color(0xFFFF7A5C),
                            borderColor: Colors.white,
                            unfocusedBorderColor: Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.play_arrow,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    recent != null
                                        ? (recent.track.orderNo > 0
                                            ? '${s.resumeNow} · ${s.episodeNo(recent.track.orderNo)}'
                                            : s.resumeNow)
                                        : s.startListening,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: HandheldFocusCard(
                                  onActivate: _toggleSubscribe,
                                  color: isSaved
                                      ? XmPalette.jadeTint
                                      : XmPalette.card,
                                  unfocusedBorderColor: isSaved
                                      ? XmPalette.jade
                                      : XmPalette.outline,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 7,
                                  ),
                                  child: Center(
                                    child: Text(
                                      widget.store.isSignedIn
                                          ? (isSaved ? s.subscribed : s.subscribe)
                                          : (isSaved ? s.savedLocal : s.saveLocal),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isSaved
                                            ? XmPalette.jade
                                            : XmPalette.ink,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              HandheldFocusCard(
                                onActivate: _toggleSort,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 7,
                                ),
                                child: Text(
                                  _ascending ? s.orderAsc : s.orderDesc,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: XmPalette.inkSub,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    ),
                    // Right episode list pane
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: const BoxDecoration(
                              color: XmPalette.rail,
                              border: Border(
                                bottom: BorderSide(color: XmPalette.outline),
                              ),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${s.zh ? '节目列表' : 'Episodes'} · $_page/$_totalPages',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: XmPalette.ink,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const Spacer(),
                                // Page turns are on L1 / R1 (L2 / R2 jump ten
                                // pages); these chips are for touch and mouse.
                                if (_page > 1)
                                  ExcludeFocus(
                                  child: HandheldFocusCard(
                                    onActivate: () => _goToPage(_page - 1),
                                    radius: 6,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '◀ ${s.prevPage}',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: XmPalette.inkSub,
                                      ),
                                    ),
                                  ),
                                  ),
                                if (_hasMore) ...[
                                  const SizedBox(width: 6),
                                  ExcludeFocus(
                                  child: HandheldFocusCard(
                                    onActivate: () => _goToPage(_page + 1),
                                    radius: 6,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '${s.nextPage} ▶',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: XmPalette.amber,
                                      ),
                                    ),
                                  ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Expanded(
                            child: _loading
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: XmPalette.coral,
                                    ),
                                  )
                                : _error != null
                                    ? Center(
                                        child: HandheldFocusCard(
                                          onActivate: () => _loadPage(_page),
                                          child: Text('${s.networkError} · ${s.retry}'),
                                        ),
                                      )
                                    : _tracks.isEmpty
                                        ? Center(
                                            child: Text(
                                              s.emptyList,
                                              style: const TextStyle(
                                                color: XmPalette.inkSub,
                                              ),
                                            ),
                                          )
                                        : ListView.separated(
                                            controller: _listScroll,
                                            padding: const EdgeInsets.all(10),
                                            itemCount: _tracks.length,
                                            separatorBuilder: (_, _) =>
                                                const SizedBox(height: 6),
                                            itemBuilder: (context, i) {
                                              final track = _tracks[i];
                                              final active =
                                                  widget.player.track?.id ==
                                                      track.id;
                                              final bm = widget.store
                                                  .bookmarkFor(track.id);
                                              final numLabel = _episodeNumber(track, i)
                                                  .toString()
                                                  .padLeft(2, '0');
                                              final finished = bm?.finished ?? false;
                                              return HandheldFocusCard(
                                                focusNode: _rowNode(track.id),
                                                onActivate: () =>
                                                    widget.onPlayEpisode(
                                                      _album,
                                                      track,
                                                      _tracks,
                                                      _queuePage,
                                                    ),
                                                color: active
                                                    ? XmPalette.coralTint
                                                    : XmPalette.card,
                                                unfocusedBorderColor: active
                                                    ? XmPalette.coral
                                                        .withValues(alpha: 0.6)
                                                    : XmPalette.outline,
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 8,
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        SizedBox(
                                                          width: 30,
                                                          child: active
                                                              ? EqualizerBars(
                                                                  active: widget
                                                                      .player
                                                                      .isPlaying,
                                                                  height: 11,
                                                                  barWidth: 2.5,
                                                                )
                                                              : Text(
                                                                  numLabel,
                                                                  style: const TextStyle(
                                                                    fontSize: 11,
                                                                    color: XmPalette
                                                                        .inkMuted,
                                                                    fontFeatures: [
                                                                      FontFeature
                                                                          .tabularFigures(),
                                                                    ],
                                                                  ),
                                                                ),
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            track.title,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow.ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight: active
                                                                  ? FontWeight.w700
                                                                  : FontWeight.w500,
                                                              color: active
                                                                  ? XmPalette.coral
                                                                  : (finished
                                                                      ? XmPalette.inkMuted
                                                                      : XmPalette.ink),
                                                            ),
                                                          ),
                                                        ),
                                                        if (finished && !active) ...[
                                                          const SizedBox(width: 6),
                                                          const Icon(
                                                            Icons.check_circle,
                                                            size: 13,
                                                            color: XmPalette.jade,
                                                          ),
                                                        ],
                                                        if (track.isPaid &&
                                                            !track.isFree) ...[
                                                          const SizedBox(width: 6),
                                                          StatusTag(s.vipBadge),
                                                        ],
                                                        if (track.durationSec >
                                                            0) ...[
                                                          const SizedBox(width: 8),
                                                          Text(
                                                            formatDuration(
                                                              Duration(
                                                                seconds: track
                                                                    .durationSec,
                                                              ),
                                                            ),
                                                            style: const TextStyle(
                                                              fontSize: 10.5,
                                                              color: XmPalette
                                                                  .inkMuted,
                                                              fontFeatures: [
                                                                FontFeature
                                                                    .tabularFigures(),
                                                              ],
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    if (bm != null &&
                                                        !finished &&
                                                        bm.progress > 0.02) ...[
                                                      const SizedBox(height: 5),
                                                      Container(
                                                        height: 2.5,
                                                        color: XmPalette.outline,
                                                        alignment:
                                                            Alignment.centerLeft,
                                                        child:
                                                            FractionallySizedBox(
                                                          widthFactor:
                                                              bm.progress,
                                                          child: Container(
                                                            color:
                                                                XmPalette.amber,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: const BoxDecoration(
                  color: XmPalette.rail,
                  border: Border(top: BorderSide(color: XmPalette.outline)),
                ),
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                  children: [
                    HintItem('A', s.hintSelect),
                    const SizedBox(width: 12),
                    HintItem('B', s.hintBack, color: XmPalette.inkSub),
                    const SizedBox(width: 12),
                    HintItem(
                      'L/R',
                      '${s.prevPage}/${s.nextPage}',
                      color: XmPalette.amber,
                    ),
                    const SizedBox(width: 12),
                    HintItem('L2/R2', '±10', color: XmPalette.amber),
                    const SizedBox(width: 12),
                    HintItem(
                      'X',
                      _ascending ? s.orderDesc : s.orderAsc,
                      color: XmPalette.jade,
                    ),
                  ],
                ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
