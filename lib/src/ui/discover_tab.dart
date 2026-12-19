import 'package:flutter/material.dart';

import '../api/xm_client.dart';
import '../models/models.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Discover tab: 10 curated Ximalaya categories with popular/newest sorting
/// and responsive album grid.
class DiscoverTab extends StatefulWidget {
  const DiscoverTab({
    super.key,
    required this.client,
    required this.strings,
    required this.onOpenAlbum,
    this.initialAlbums,
  });

  final XmClient client;
  final XmStrings strings;
  final ValueChanged<XmAlbum> onOpenAlbum;
  final Map<int, List<XmAlbum>>? initialAlbums;

  @override
  State<DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<DiscoverTab> {
  int _categoryIdx = 0;
  int _sort = 1; // 1 = hot, 2 = newest
  int _page = 1;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  List<XmAlbum> _albums = const [];

  @override
  void initState() {
    super.initState();
    final catId = kDiscoverCategories[_categoryIdx].id;
    final seeded = widget.initialAlbums?[catId];
    if (seeded != null && seeded.isNotEmpty) {
      _albums = seeded;
      _hasMore = true;
    } else {
      _fetch(reset: true);
    }
  }

  Future<void> _fetch({required bool reset}) async {
    if (_loading) return;
    final cat = kDiscoverCategories[_categoryIdx];
    final targetPage = reset ? 1 : _page + 1;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _albums = const [];
        _page = 1;
      }
    });
    try {
      final res = await widget.client.discoverCategory(
        cat.id,
        page: targetPage,
        pageSize: 24,
        sort: _sort,
      );
      if (!mounted) return;
      setState(() {
        _albums = reset ? res.albums : [..._albums, ...res.albums];
        _page = res.page;
        _hasMore = res.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _selectCategory(int index) {
    if (_categoryIdx == index && _albums.isNotEmpty) return;
    setState(() => _categoryIdx = index);
    _fetch(reset: true);
  }

  void _toggleSort() {
    setState(() => _sort = _sort == 1 ? 2 : 1);
    _fetch(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 900 ? 3 : 2;

    return Column(
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: const BoxDecoration(
            color: XmPalette.rail,
            border: Border(bottom: BorderSide(color: XmPalette.outline)),
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  itemCount: kDiscoverCategories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) {
                    final cat = kDiscoverCategories[i];
                    final selected = i == _categoryIdx;
                    return HandheldFocusCard(
                      autofocus: i == 0,
                      onActivate: () => _selectCategory(i),
                      radius: 7,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      color: selected ? XmPalette.coralTint : XmPalette.card,
                      focusColor: selected ? XmPalette.coral : XmPalette.cardFocus,
                      unfocusedBorderColor:
                          selected ? XmPalette.coral : XmPalette.outline,
                      child: Center(
                        child: Text(
                          cat.label(zh: s.zh),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? XmPalette.ink : XmPalette.inkSub,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              HandheldFocusCard(
                onActivate: _toggleSort,
                radius: 7,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                color: XmPalette.amberTint,
                focusColor: XmPalette.cardFocus,
                unfocusedBorderColor: XmPalette.amber.withValues(alpha: 0.5),
                child: Text(
                  _sort == 1 ? s.sortHot : s.sortNewest,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: XmPalette.amber,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading && _albums.isEmpty
              ? const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: XmPalette.coral,
                  ),
                )
              : _error != null && _albums.isEmpty
                  ? Center(
                      child: HandheldFocusCard(
                        onActivate: () => _fetch(reset: true),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Text('${s.networkError} · ${s.retry}'),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      children: [
                        for (var i = 0; i < _albums.length; i += cols) ...[
                          Row(
                            children: [
                              for (var c = 0; c < cols; c++) ...[
                                if (c > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: i + c < _albums.length
                                      ? _DiscoverAlbumCard(
                                          album: _albums[i + c],
                                          strings: s,
                                          onOpen: () =>
                                              widget.onOpenAlbum(_albums[i + c]),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (_hasMore)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Center(
                              child: HandheldFocusCard(
                                onActivate: () => _fetch(reset: false),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 8,
                                ),
                                child: Text(
                                  _loading ? s.loading : s.loadMore,
                                  style: const TextStyle(
                                    fontSize: 12,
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
      ],
    );
  }
}

class _DiscoverAlbumCard extends StatelessWidget {
  const _DiscoverAlbumCard({
    required this.album,
    required this.strings,
    required this.onOpen,
  });

  final XmAlbum album;
  final XmStrings strings;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final plays = formatPlayCount(album.playCount, zh: strings.zh);
    return HandheldFocusCard(
      onActivate: onOpen,
      padding: const EdgeInsets.all(8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CoverArt(url: album.cover, title: album.title, size: 58),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                Text(
                  album.anchorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: XmPalette.inkSub,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (album.isPaid) ...[
                      StatusTag(strings.vipBadge),
                      const SizedBox(width: 5),
                    ],
                    if (plays.isNotEmpty)
                      Text(
                        plays,
                        style: const TextStyle(
                          fontSize: 10,
                          color: XmPalette.inkMuted,
                        ),
                      ),
                    if (album.trackCount > 0) ...[
                      if (plays.isNotEmpty)
                        const Text(
                          ' · ',
                          style: TextStyle(fontSize: 10, color: XmPalette.inkMuted),
                        ),
                      Flexible(
                        child: Text(
                          '${album.trackCount}${strings.episodes}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            color: XmPalette.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
