import 'package:flutter/material.dart';

import '../audio/player_controller.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Home tab: Continue Listening hero card, Recently Played shelf, and
/// Subscriptions (when signed in) or Featured Picks.
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.store,
    required this.player,
    required this.strings,
    required this.featuredAlbums,
    required this.subscriptions,
    required this.loadingFeatured,
    required this.featuredError,
    required this.onRetryFeatured,
    required this.onOpenAlbum,
    required this.onResumeEntry,
    required this.onOpenPlayer,
    required this.onOpenQrLogin,
    required this.onGoDiscover,
  });

  final AppStore store;
  final XmPlayerController player;
  final XmStrings strings;
  final List<XmAlbum> featuredAlbums;
  final List<XmAlbum> subscriptions;
  final bool loadingFeatured;
  final String? featuredError;
  final VoidCallback onRetryFeatured;
  final ValueChanged<XmAlbum> onOpenAlbum;
  final ValueChanged<ListeningEntry> onResumeEntry;
  final VoidCallback onOpenPlayer;
  final VoidCallback onOpenQrLogin;
  final VoidCallback onGoDiscover;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 900 ? 3 : 2;
    final last = store.lastListening;
    final recents = store.recents;
    final shelfAlbums =
        store.isSignedIn && subscriptions.isNotEmpty
            ? subscriptions
            : featuredAlbums;
    final shelfTitle =
        store.isSignedIn && subscriptions.isNotEmpty
            ? s.mySubscriptions
            : s.featuredPicks;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        if (last != null)
          _ResumeHero(
            entry: last,
            player: player,
            strings: s,
            onResume: () {
              if (player.track?.id == last.track.id && player.hasTrack) {
                if (!player.isPlaying && !player.isLoading) {
                  player.togglePlayPause();
                }
                onOpenPlayer();
              } else {
                onResumeEntry(last);
              }
            },
            onOpenAlbum: () => onOpenAlbum(last.album),
          )
        else
          _WelcomeHero(
            strings: s,
            isSignedIn: store.isSignedIn,
            onOpenQrLogin: onOpenQrLogin,
            onGoDiscover: onGoDiscover,
          ),
        if (recents.length > 1) ...[
          const SizedBox(height: 14),
          _SectionHeader(title: s.recentAlbums, count: recents.length),
          const SizedBox(height: 8),
          _AlbumGrid(
            columns: cols,
            items: [
              for (final entry in recents.take(cols * 2))
                _GridCardData(
                  album: entry.album,
                  subtitle: entry.track.title,
                  progress: entry.progress,
                ),
            ],
            strings: s,
            onOpenAlbum: onOpenAlbum,
          ),
        ],
        const SizedBox(height: 14),
        _SectionHeader(
          title: shelfTitle,
          count: shelfAlbums.isEmpty ? null : shelfAlbums.length,
        ),
        const SizedBox(height: 8),
        if (loadingFeatured && shelfAlbums.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: XmPalette.coral,
              ),
            ),
          )
        else if (featuredError != null && shelfAlbums.isEmpty)
          HandheldFocusCard(
            onActivate: onRetryFeatured,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.wifi_off, color: XmPalette.amber, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.networkError,
                    style: const TextStyle(color: XmPalette.inkSub, fontSize: 12),
                  ),
                ),
                StatusTag(s.retry, color: XmPalette.coral, background: XmPalette.coralTint),
              ],
            ),
          )
        else
          _AlbumGrid(
            columns: cols,
            items: [
              for (final album in shelfAlbums.take(cols * 4))
                _GridCardData(
                  album: album,
                  subtitle: album.lastTrackTitle.isNotEmpty
                      ? album.lastTrackTitle
                      : album.anchorName,
                ),
            ],
            strings: s,
            onOpenAlbum: onOpenAlbum,
          ),
      ],
    );
  }
}

class _ResumeHero extends StatelessWidget {
  const _ResumeHero({
    required this.entry,
    required this.player,
    required this.strings,
    required this.onResume,
    required this.onOpenAlbum,
  });

  final ListeningEntry entry;
  final XmPlayerController player;
  final XmStrings strings;
  final VoidCallback onResume;
  final VoidCallback onOpenAlbum;

  @override
  Widget build(BuildContext context) {
    final isCurrent = player.track?.id == entry.track.id && player.hasTrack;
    final pos = isCurrent ? player.position : Duration(milliseconds: entry.positionMs);
    final dur = isCurrent && player.duration > Duration.zero
        ? player.duration
        : Duration(milliseconds: entry.durationMs);
    final pct = dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final playing = isCurrent && player.isPlaying;

    return Row(
      children: [
        Expanded(
          child: HandheldFocusCard(
            autofocus: true,
            onActivate: onResume,
            color: XmPalette.cardHighlight,
            focusColor: const Color(0xFF332120),
            unfocusedBorderColor: XmPalette.coral.withValues(alpha: 0.45),
            padding: const EdgeInsets.all(11),
            child: Row(
              children: [
                CoverArt(
                  url: entry.track.cover.isNotEmpty
                      ? entry.track.cover
                      : entry.album.cover,
                  title: entry.album.title,
                  size: 74,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          EqualizerBars(active: playing, height: 11, barWidth: 2.5),
                          const SizedBox(width: 6),
                          Text(
                            strings.continueListening,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: XmPalette.coral,
                            ),
                          ),
                          const Spacer(),
                          StatusTag(
                            '${player.speed}×',
                            color: XmPalette.amber,
                            background: XmPalette.amberTint,
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        entry.track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: XmPalette.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entry.album.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: XmPalette.inkSub,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 4,
                              color: XmPalette.outline,
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: pct,
                                child: Container(color: XmPalette.coral),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            dur > Duration.zero
                                ? '${formatDuration(pos)} / ${formatDuration(dur)}'
                                : formatDuration(pos),
                            style: const TextStyle(
                              fontSize: 10,
                              color: XmPalette.inkSub,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        HandheldFocusCard(
          onActivate: onOpenAlbum,
          height: 98,
          width: 78,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.playlist_play, color: XmPalette.amber, size: 24),
              const SizedBox(height: 4),
              Text(
                strings.zh ? '选集' : 'Episodes',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: XmPalette.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WelcomeHero extends StatelessWidget {
  const _WelcomeHero({
    required this.strings,
    required this.isSignedIn,
    required this.onOpenQrLogin,
    required this.onGoDiscover,
  });

  final XmStrings strings;
  final bool isSignedIn;
  final VoidCallback onOpenQrLogin;
  final VoidCallback onGoDiscover;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: XmPalette.cardHighlight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: XmPalette.coral.withValues(alpha: 0.45),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.welcomeTitle,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: XmPalette.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  strings.welcomeSubtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: XmPalette.inkSub,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (!isSignedIn) ...[
            HandheldFocusCard(
              autofocus: true,
              onActivate: onOpenQrLogin,
              color: XmPalette.coral,
              focusColor: const Color(0xFFFF7A5C),
              borderColor: Colors.white,
              unfocusedBorderColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Text(
                strings.openQrLogin,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          HandheldFocusCard(
            autofocus: isSignedIn,
            onActivate: onGoDiscover,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Text(
              strings.openDiscover,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: XmPalette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 13,
          color: XmPalette.coral,
        ),
        const SizedBox(width: 7),
        Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: XmPalette.ink,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 6),
          Text(
            '$count',
            style: const TextStyle(
              fontSize: 11,
              color: XmPalette.inkMuted,
            ),
          ),
        ],
      ],
    );
  }
}

class _GridCardData {
  const _GridCardData({
    required this.album,
    this.subtitle = '',
    this.progress = 0,
  });

  final XmAlbum album;
  final String subtitle;
  final double progress;
}

class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({
    required this.columns,
    required this.items,
    required this.strings,
    required this.onOpenAlbum,
  });

  final int columns;
  final List<_GridCardData> items;
  final XmStrings strings;
  final ValueChanged<XmAlbum> onOpenAlbum;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += columns) {
      final slice = items.sublist(i, (i + columns).clamp(0, items.length));
      rows.add(
        Row(
          children: [
            for (var c = 0; c < columns; c++) ...[
              if (c > 0) const SizedBox(width: 8),
              Expanded(
                child: c < slice.length
                    ? _CompactAlbumCard(
                        data: slice[c],
                        strings: strings,
                        onOpen: () => onOpenAlbum(slice[c].album),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
      if (i + columns < items.length) {
        rows.add(const SizedBox(height: 8));
      }
    }
    return Column(children: rows);
  }
}

class _CompactAlbumCard extends StatelessWidget {
  const _CompactAlbumCard({
    required this.data,
    required this.strings,
    required this.onOpen,
  });

  final _GridCardData data;
  final XmStrings strings;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final album = data.album;
    final plays = formatPlayCount(album.playCount, zh: strings.zh);
    return HandheldFocusCard(
      onActivate: onOpen,
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          CoverArt(url: album.cover, title: album.title, size: 52),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  album.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: XmPalette.ink,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (album.isPaid) ...[
                      StatusTag(strings.vipBadge),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        data.subtitle.isNotEmpty
                            ? data.subtitle
                            : (plays.isNotEmpty
                                ? plays
                                : '${album.trackCount} ${strings.episodes}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: XmPalette.inkSub,
                        ),
                      ),
                    ),
                  ],
                ),
                if (data.progress > 0.01) ...[
                  const SizedBox(height: 4),
                  Container(
                    height: 3,
                    color: XmPalette.outline,
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: data.progress,
                      child: Container(color: XmPalette.coral),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
