import 'package:flutter/material.dart';

import '../audio/player_controller.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Library ("我的") tab: QR sign-in account banner, My Subscriptions, Liked
/// Tracks, Followed Anchors, and Local Bookmarks.
class LibraryTab extends StatefulWidget {
  const LibraryTab({
    super.key,
    required this.store,
    required this.player,
    required this.strings,
    required this.subscriptions,
    required this.likedTracks,
    required this.anchors,
    required this.loadingCloud,
    required this.cloudError,
    required this.onRefreshCloud,
    required this.onOpenQrLogin,
    required this.onSignOut,
    required this.onOpenAlbum,
    required this.onPlayTrack,
    required this.onResumeEntry,
    required this.onOpenAnchor,
  });

  final AppStore store;
  final XmStrings strings;
  final List<XmAlbum> subscriptions;
  final List<XmTrack> likedTracks;
  final List<XmAnchor> anchors;
  final bool loadingCloud;
  final String? cloudError;
  final VoidCallback onRefreshCloud;
  final VoidCallback onOpenQrLogin;
  final VoidCallback onSignOut;
  final ValueChanged<XmAlbum> onOpenAlbum;
  final ValueChanged<XmTrack> onPlayTrack;
  final ValueChanged<ListeningEntry> onResumeEntry;
  final ValueChanged<XmAnchor> onOpenAnchor;
  final XmPlayerController player;

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  // 0: subscriptions, 1: liked, 2: anchors, 3: saved, 4: history.
  late int _section = widget.store.isSignedIn ? 0 : 4;

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final user = widget.store.user;
    final signedIn = widget.store.isSignedIn;
    final sections = [
      (s.mySubscriptions, widget.subscriptions.length),
      (s.likedTracks, widget.likedTracks.length),
      (s.followedAnchors, widget.anchors.length),
      (s.localBookmarks, widget.store.localFavorites.length),
      (s.historyTitle, widget.store.recents.length),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: XmPalette.card,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: signedIn
                    ? XmPalette.jade.withValues(alpha: 0.45)
                    : XmPalette.outlineBright,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: signedIn ? XmPalette.jadeTint : XmPalette.coralTint,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: signedIn ? XmPalette.jade : XmPalette.coral,
                    ),
                  ),
                  child: Icon(
                    signedIn ? Icons.headphones : Icons.qr_code_scanner,
                    color: signedIn ? XmPalette.jade : XmPalette.coral,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              signedIn
                                  ? (user?.nickname.isNotEmpty == true
                                      ? user!.nickname
                                      : 'UID ${user?.uid ?? ''}')
                                  : s.notSignedIn,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: XmPalette.ink,
                              ),
                            ),
                          ),
                          if (signedIn && user?.isVip == true) ...[
                            const SizedBox(width: 6),
                            StatusTag(s.vipBadge),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        signedIn
                            ? (user?.isVip == true && (user?.vipExpireMs ?? 0) > 0
                                ? _formatVipDate(user!.vipExpireMs, zh: s.zh)
                                : (s.zh ? '已连接喜马拉雅云端片库' : 'Connected to Ximalaya cloud'))
                            : s.signInHint,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: XmPalette.inkSub,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (signedIn) ...[
                  HandheldFocusCard(
                    autofocus: true,
                    onActivate: widget.onRefreshCloud,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Text(
                      s.refresh,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  HandheldFocusCard(
                    onActivate: widget.onSignOut,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Text(
                      s.signOut,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: XmPalette.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ] else
                  HandheldFocusCard(
                    autofocus: true,
                    onActivate: widget.onOpenQrLogin,
                    color: XmPalette.coral,
                    focusColor: const Color(0xFFFF7A5C),
                    borderColor: Colors.white,
                    unfocusedBorderColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    child: Text(
                      s.openQrLogin,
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
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: HandheldFocusCard(
                    onActivate: () => setState(() => _section = i),
                    radius: 8,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 7,
                    ),
                    color: _section == i ? XmPalette.coralTint : XmPalette.card,
                    unfocusedBorderColor:
                        _section == i ? XmPalette.coral : XmPalette.outline,
                    child: Center(
                      child: Text(
                        '${sections[i].$1} (${sections[i].$2})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight:
                              _section == i ? FontWeight.w700 : FontWeight.w500,
                          color: _section == i ? XmPalette.ink : XmPalette.inkSub,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _buildBody(s, signedIn)),
      ],
    );
  }

  Widget _buildBody(XmStrings s, bool signedIn) {
    if (_section == 4) return _buildHistory(s);
    if (_section == 3) {
      final favs = widget.store.localFavorites;
      if (favs.isEmpty) {
        return Center(
          child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
        );
      }
      return _AlbumList(
        albums: favs,
        strings: s,
        onOpenAlbum: widget.onOpenAlbum,
      );
    }

    if (!signedIn) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            s.signInHint,
            textAlign: TextAlign.center,
            style: const TextStyle(color: XmPalette.inkSub, fontSize: 12.5),
          ),
        ),
      );
    }

    if (widget.loadingCloud &&
        widget.subscriptions.isEmpty &&
        widget.likedTracks.isEmpty &&
        widget.anchors.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: XmPalette.coral,
        ),
      );
    }

    if (widget.cloudError != null && _section == 0 && widget.subscriptions.isEmpty) {
      return Center(
        child: HandheldFocusCard(
          onActivate: widget.onRefreshCloud,
          child: Text('${widget.cloudError} · ${s.retry}'),
        ),
      );
    }

    if (_section == 0) {
      if (widget.subscriptions.isEmpty) {
        return Center(
          child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
        );
      }
      return _AlbumList(
        albums: widget.subscriptions,
        strings: s,
        onOpenAlbum: widget.onOpenAlbum,
      );
    }

    if (_section == 1) {
      if (widget.likedTracks.isEmpty) {
        return Center(
          child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
        itemCount: widget.likedTracks.length,
        separatorBuilder: (_, _) => const SizedBox(height: 7),
        itemBuilder: (context, i) {
          final track = widget.likedTracks[i];
          return HandheldFocusCard(
            onActivate: () => widget.onPlayTrack(track),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                CoverArt(url: track.cover, title: track.title, size: 42),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: XmPalette.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.albumTitle.isNotEmpty
                            ? track.albumTitle
                            : track.anchorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: XmPalette.inkSub,
                        ),
                      ),
                    ],
                  ),
                ),
                if (track.durationSec > 0)
                  Text(
                    formatDuration(Duration(seconds: track.durationSec)),
                    style: const TextStyle(
                      fontSize: 11,
                      color: XmPalette.inkMuted,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          );
        },
      );
    }

    if (widget.anchors.isEmpty) {
      return Center(
        child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      itemCount: widget.anchors.length,
      separatorBuilder: (_, _) => const SizedBox(height: 7),
      itemBuilder: (context, i) {
        final anchor = widget.anchors[i];
        return HandheldFocusCard(
          onActivate: () => widget.onOpenAnchor(anchor),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              CoverArt(url: anchor.cover, title: anchor.nickname, size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      anchor.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      anchor.description.isNotEmpty
                          ? anchor.description
                          : '${anchor.albumCount} 专辑',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: XmPalette.inkSub,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: XmPalette.inkMuted, size: 18),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHistory(XmStrings s) {
    final recents = widget.store.recents;
    if (recents.isEmpty) {
      return Center(
        child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      itemCount: recents.length,
      separatorBuilder: (_, _) => const SizedBox(height: 7),
      itemBuilder: (context, i) {
        final entry = recents[i];
        final playing = widget.player.track?.id == entry.track.id;
        final finished = entry.durationMs > 0 &&
            entry.positionMs >= entry.durationMs - 8000;
        return HandheldFocusCard(
          onActivate: () => widget.onResumeEntry(entry),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          color: playing ? XmPalette.coralTint : XmPalette.card,
          child: Row(
            children: [
              CoverArt(
                url: entry.album.cover,
                title: entry.album.title,
                size: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.album.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: XmPalette.inkSub,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: 2.5,
                      color: XmPalette.outline,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: finished ? 1 : entry.progress,
                        child: Container(
                          color: finished ? XmPalette.jade : XmPalette.coral,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                finished
                    ? s.finishedLabel
                    : formatDuration(Duration(milliseconds: entry.positionMs)),
                style: TextStyle(
                  fontSize: 10.5,
                  color: finished ? XmPalette.jade : XmPalette.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatVipDate(int ms, {required bool zh}) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final date =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    return zh ? 'VIP 有效期至 $date' : 'VIP valid through $date';
  }
}

class _AlbumList extends StatelessWidget {
  const _AlbumList({
    required this.albums,
    required this.strings,
    required this.onOpenAlbum,
  });

  final List<XmAlbum> albums;
  final XmStrings strings;
  final ValueChanged<XmAlbum> onOpenAlbum;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      itemCount: albums.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final album = albums[i];
        return HandheldFocusCard(
          onActivate: () => onOpenAlbum(album),
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              CoverArt(url: album.cover, title: album.title, size: 48),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      album.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (album.isPaid) ...[
                          StatusTag(strings.vipBadge),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            album.lastTrackTitle.isNotEmpty
                                ? album.lastTrackTitle
                                : [
                                    if (album.anchorName.isNotEmpty)
                                      album.anchorName,
                                    if (album.trackCount > 0)
                                      '${album.trackCount}${strings.episodes}',
                                  ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: XmPalette.inkSub,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
