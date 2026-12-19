import 'package:flutter/material.dart';

import '../api/xm_client.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

const List<String> kHotKeywords = [
  '三体',
  '郭德纲',
  '单田芳',
  '明朝那些事儿',
  '凡人修仙传',
  '半拿铁',
  '红楼梦',
  '睡前故事',
  '夜色钢琴曲',
  '商业财经',
];

const List<List<String>> _keyboardRows = [
  ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'],
  ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', '⌫'],
  ['Z', 'X', 'C', 'V', 'B', 'N', 'M', ' ', '清空', '搜索'],
];

/// Search tab: direct desktop input, D-pad trending chips, toggleable on-screen
/// keyboard, and one-click Phone QR Search for effortless Chinese input.
class SearchTab extends StatefulWidget {
  const SearchTab({
    super.key,
    required this.client,
    required this.store,
    required this.strings,
    required this.externalKeyword,
    required this.onOpenAlbum,
    required this.onPlayTrack,
    required this.onOpenPhoneSearch,
  });

  final XmClient client;
  final AppStore store;
  final XmStrings strings;
  final String? externalKeyword;
  final ValueChanged<XmAlbum> onOpenAlbum;
  final ValueChanged<XmTrack> onPlayTrack;
  final VoidCallback onOpenPhoneSearch;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final TextEditingController _controller = TextEditingController();
  bool _tracksMode = false;
  bool _showKeyboard = false;
  bool _loading = false;
  String? _error;
  List<XmAlbum> _albums = const [];
  List<XmTrack> _tracks = const [];
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    final ext = widget.externalKeyword;
    if (ext != null && ext.isNotEmpty) {
      _controller.text = ext;
      _runSearch(ext);
    }
  }

  @override
  void didUpdateWidget(SearchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ext = widget.externalKeyword;
    if (ext != null && ext.isNotEmpty && ext != oldWidget.externalKeyword) {
      _controller.text = ext;
      _runSearch(ext);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String raw) async {
    final kw = raw.trim();
    if (kw.isEmpty) return;
    _controller.text = kw;
    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = kw;
      _showKeyboard = false;
    });
    await widget.store.addSearchHistory(kw);
    try {
      if (_tracksMode) {
        final res = await widget.client.searchTracks(kw, page: 1, rows: 24);
        if (!mounted) return;
        setState(() {
          _tracks = res.tracks;
          _loading = false;
        });
      } else {
        final res = await widget.client.searchAlbums(kw, page: 1, rows: 24);
        if (!mounted) return;
        setState(() {
          _albums = res.albums;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _pressKey(String key) {
    if (key == '⌫') {
      final text = _controller.text;
      if (text.isNotEmpty) {
        _controller.text = text.substring(0, text.length - 1);
        setState(() {});
      }
    } else if (key == '清空') {
      _controller.clear();
      setState(() {});
    } else if (key == '搜索') {
      _runSearch(_controller.text);
    } else {
      _controller.text = '${_controller.text}${key.toLowerCase()}';
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final history = widget.store.searchHistory;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: const BoxDecoration(
            color: XmPalette.rail,
            border: Border(bottom: BorderSide(color: XmPalette.outline)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: XmPalette.card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: XmPalette.outlineBright),
                  ),
                  alignment: Alignment.centerLeft,
                  child: TextField(
                    controller: _controller,
                    style: const TextStyle(fontSize: 12.5, color: XmPalette.ink),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: s.searchPlaceholder,
                      hintStyle: const TextStyle(
                        fontSize: 12,
                        color: XmPalette.inkMuted,
                      ),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: _runSearch,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              HandheldFocusCard(
                autofocus: true,
                onActivate: widget.onOpenPhoneSearch,
                color: XmPalette.coral,
                focusColor: const Color(0xFFFF7A5C),
                borderColor: Colors.white,
                unfocusedBorderColor: Colors.transparent,
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.qr_code_2, size: 14, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      s.phoneSearch,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              HandheldFocusCard(
                onActivate: () => setState(() => _showKeyboard = !_showKeyboard),
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                color: _showKeyboard ? XmPalette.coralTint : XmPalette.card,
                child: Text(
                  s.keyboardToggle,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: XmPalette.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              HandheldFocusCard(
                onActivate: () {
                  setState(() => _tracksMode = !_tracksMode);
                  if (_lastQuery.isNotEmpty) _runSearch(_lastQuery);
                },
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                color: XmPalette.amberTint,
                unfocusedBorderColor: XmPalette.amber.withValues(alpha: 0.5),
                child: Text(
                  _tracksMode ? s.searchTracks : s.searchAlbums,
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
        if (_showKeyboard)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: XmPalette.rail,
              border: Border(bottom: BorderSide(color: XmPalette.outline)),
            ),
            child: Column(
              children: [
                for (final row in _keyboardRows) ...[
                  Row(
                    children: [
                      for (var i = 0; i < row.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          flex: row[i].length > 1 ? 2 : 1,
                          child: HandheldFocusCard(
                            onActivate: () => _pressKey(row[i]),
                            radius: 6,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            color: row[i] == '搜索'
                                ? XmPalette.coralTint
                                : XmPalette.card,
                            child: Center(
                              child: Text(
                                row[i] == ' ' ? '␣' : row[i],
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: row[i] == '搜索'
                                      ? XmPalette.coral
                                      : XmPalette.ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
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
                        onActivate: () => _runSearch(_lastQuery),
                        child: Text('${s.networkError} · ${s.retry}'),
                      ),
                    )
                  : _lastQuery.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(14),
                          children: [
                            if (history.isNotEmpty) ...[
                              Row(
                                children: [
                                  Text(
                                    s.recentSearches,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: XmPalette.inkSub,
                                    ),
                                  ),
                                  const Spacer(),
                                  HandheldFocusCard(
                                    onActivate: widget.store.clearSearchHistory,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      s.clearHistory,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: XmPalette.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: [
                                  for (final item in history)
                                    HandheldFocusCard(
                                      onActivate: () => _runSearch(item),
                                      radius: 8,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      child: Text(
                                        item,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: XmPalette.ink,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                            ],
                            Text(
                              s.hotKeywords,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: XmPalette.inkSub,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: [
                                for (final kw in kHotKeywords)
                                  HandheldFocusCard(
                                    onActivate: () => _runSearch(kw),
                                    radius: 8,
                                    color: XmPalette.card,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 7,
                                    ),
                                    child: Text(
                                      kw,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: XmPalette.ink,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        )
                      : _tracksMode
                          ? _buildTracksList(s)
                          : _buildAlbumsList(s),
        ),
      ],
    );
  }

  Widget _buildAlbumsList(XmStrings s) {
    if (_albums.isEmpty) {
      return Center(
        child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      itemCount: _albums.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final album = _albums[i];
        return HandheldFocusCard(
          onActivate: () => widget.onOpenAlbum(album),
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              CoverArt(url: album.cover, title: album.title, size: 50),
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
                          StatusTag(s.vipBadge),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            [
                              if (album.anchorName.isNotEmpty) album.anchorName,
                              if (album.trackCount > 0)
                                '${album.trackCount}${s.episodes}',
                              if (album.playCount > 0)
                                formatPlayCount(album.playCount, zh: s.zh),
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

  Widget _buildTracksList(XmStrings s) {
    if (_tracks.isEmpty) {
      return Center(
        child: Text(s.emptyList, style: const TextStyle(color: XmPalette.inkSub)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      itemCount: _tracks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 7),
      itemBuilder: (context, i) {
        final track = _tracks[i];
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
                      [
                        if (track.albumTitle.isNotEmpty) track.albumTitle,
                        if (track.anchorName.isNotEmpty) track.anchorName,
                      ].join(' · '),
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
              if (track.durationSec > 0) ...[
                const SizedBox(width: 8),
                Text(
                  formatDuration(Duration(seconds: track.durationSec)),
                  style: const TextStyle(
                    fontSize: 11,
                    color: XmPalette.inkMuted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
