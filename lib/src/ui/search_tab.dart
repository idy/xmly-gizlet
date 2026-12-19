import 'dart:async';

import 'package:flutter/material.dart';

import '../api/xm_client.dart';
import '../environment.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import 'handheld.dart';
import 'input.dart';
import 'strings.dart';
import 'theme.dart';

/// Shown when the live trending words cannot be loaded.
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
  '盗墓笔记',
];

const List<List<String>> _keyboardRows = [
  ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
  ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
  ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', '⌫'],
  ['z', 'x', 'c', 'v', 'b', 'n', 'm', '␣', '⌧', '⏎'],
];

/// Search tab.
///
/// Typing Chinese on a D-pad is slow, so the on-screen keyboard is Latin and
/// every keystroke asks Ximalaya for suggestions, which understand full
/// pinyin (`santi` → 三体) and initials (`gdg` → 郭德纲). Phone search is the
/// other fast path. The text field takes desktop typing and clicks only; it is
/// left out of D-pad traversal so arrow keys never get stuck inside it.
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

  /// A keyword pushed from the phone companion; each new value runs a search.
  final ({String keyword, int serial})? externalKeyword;
  final ValueChanged<XmAlbum> onOpenAlbum;
  final ValueChanged<XmTrack> onPlayTrack;
  final VoidCallback onOpenPhoneSearch;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final TextEditingController _controller = TextEditingController();
  late final FocusNode _fieldNode = FocusNode(
    debugLabel: 'search field',
    skipTraversal: true,
    canRequestFocus: !isGizletDevice(),
  );
  final FocusNode _firstKeyNode = FocusNode(debugLabel: 'keyboard q');
  final FocusNode _toggleNode = FocusNode(debugLabel: 'keyboard toggle');
  final FocusNode _firstResultNode = FocusNode(debugLabel: 'first result');

  bool _tracksMode = false;
  bool _showKeyboard = false;
  bool _loading = false;
  String? _error;
  List<XmAlbum> _albums = const [];
  List<XmTrack> _tracks = const [];
  String _lastQuery = '';

  List<String> _hotWords = kHotKeywords;
  XmSuggestions _suggestions = const XmSuggestions();
  String _suggestedFor = '';
  Timer? _suggestTimer;
  int _searchGen = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _loadHotWords();
    final ext = widget.externalKeyword;
    if (ext != null) _runSearch(ext.keyword);
  }

  @override
  void didUpdateWidget(SearchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ext = widget.externalKeyword;
    if (ext != null && ext.serial != oldWidget.externalKeyword?.serial) {
      _runSearch(ext.keyword);
    }
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _controller.dispose();
    _fieldNode.dispose();
    _firstKeyNode.dispose();
    _toggleNode.dispose();
    _firstResultNode.dispose();
    super.dispose();
  }

  Future<void> _loadHotWords() async {
    try {
      final words = await widget.client.hotWords();
      if (!mounted || words.isEmpty) return;
      setState(() => _hotWords = words.take(12).toList());
    } catch (_) {
      // Keep the built-in list.
    }
  }

  String get _text => _controller.text.trim();

  /// Suggestions are shown while the typed text differs from the last search.
  bool get _showingSuggestions =>
      _text.isNotEmpty && _text != _lastQuery && !_loading;

  void _onTextChanged() {
    setState(() {});
    _suggestTimer?.cancel();
    final q = _text;
    if (q.isEmpty || q == _lastQuery) return;
    _suggestTimer = Timer(const Duration(milliseconds: 280), () async {
      try {
        final res = await widget.client.suggest(q);
        if (!mounted || _text != q) return;
        setState(() {
          _suggestions = res;
          _suggestedFor = q;
        });
      } catch (_) {
        // Suggestions are best effort.
      }
    });
  }

  Future<void> _runSearch(String raw) async {
    final kw = raw.trim();
    if (kw.isEmpty) return;
    final gen = ++_searchGen;
    _suggestTimer?.cancel();
    _controller.value = TextEditingValue(
      text: kw,
      selection: TextSelection.collapsed(offset: kw.length),
    );
    _fieldNode.unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = kw;
      _showKeyboard = false;
    });
    unawaited(widget.store.addSearchHistory(kw));
    try {
      if (_tracksMode) {
        final res = await widget.client.searchTracks(kw, page: 1, rows: 30);
        if (!mounted || gen != _searchGen) return;
        setState(() {
          _tracks = res.tracks;
          _loading = false;
        });
      } else {
        final res = await widget.client.searchAlbums(kw, page: 1, rows: 30);
        if (!mounted || gen != _searchGen) return;
        setState(() {
          _albums = res.albums;
          _loading = false;
        });
      }
      _focusFirstResult();
    } catch (e) {
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _focusFirstResult() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_firstResultNode.context != null && _firstResultNode.canRequestFocus) {
        _firstResultNode.requestFocus();
      }
    });
  }

  void _toggleKeyboard() {
    setState(() => _showKeyboard = !_showKeyboard);
    final target = _showKeyboard ? _firstKeyNode : _toggleNode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (target.context != null) target.requestFocus();
    });
  }

  void _pressKey(String key) {
    final text = _controller.text;
    switch (key) {
      case '⌫':
        if (text.isNotEmpty) _setText(text.substring(0, text.length - 1));
      case '⌧':
        _setText('');
        setState(() {
          _lastQuery = '';
          _suggestions = const XmSuggestions();
        });
      case '⏎':
        _runSearch(text);
      case '␣':
        _setText('$text ');
      default:
        _setText('$text$key');
    }
  }

  void _setText(String value) {
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;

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
                    border: Border.all(
                      color: _showKeyboard
                          ? XmPalette.coral
                          : XmPalette.outlineBright,
                    ),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      const Icon(Icons.search, size: 15, color: XmPalette.inkMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _fieldNode,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: XmPalette.ink,
                          ),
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
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              HandheldFocusCard(
                focusNode: _toggleNode,
                autofocus: true,
                onActivate: _toggleKeyboard,
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                color: _showKeyboard ? XmPalette.coralTint : XmPalette.card,
                unfocusedBorderColor:
                    _showKeyboard ? XmPalette.coral : XmPalette.outline,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.keyboard, size: 14, color: XmPalette.ink),
                    const SizedBox(width: 4),
                    Text(
                      s.keyboardToggle,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              HandheldFocusCard(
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
        if (_showKeyboard) _buildKeyboard(),
        Expanded(child: _buildBody(s)),
      ],
    );
  }

  Widget _buildKeyboard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: XmPalette.rail,
        border: Border(bottom: BorderSide(color: XmPalette.outline)),
      ),
      // On the keyboard, B deletes a letter, and closes the keyboard once the
      // text is empty, as on a phone keyboard.
      child: ButtonHandlers(
        handlers: {
          GizletButton.b: () {
            if (_controller.text.isNotEmpty) {
              _pressKey('⌫');
            } else {
              _toggleKeyboard();
            }
            return true;
          },
        },
        child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Column(
          children: [
            for (var r = 0; r < _keyboardRows.length; r++) ...[
              if (r > 0) const SizedBox(height: 3),
              Row(
                children: [
                  for (var i = 0; i < _keyboardRows[r].length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      child: _KeyCap(
                        label: _keyboardRows[r][i],
                        focusNode: r == 1 && i == 0 ? _firstKeyNode : null,
                        onPress: () => _pressKey(_keyboardRows[r][i]),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildBody(XmStrings s) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(strokeWidth: 2.5, color: XmPalette.coral),
      );
    }
    if (_showingSuggestions) return _buildSuggestions(s);
    if (_error != null && _lastQuery.isNotEmpty) {
      return Center(
        child: HandheldFocusCard(
          onActivate: () => _runSearch(_lastQuery),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text('${s.networkError} · ${s.retry}'),
        ),
      );
    }
    if (_lastQuery.isEmpty) return _buildStart(s);
    return _tracksMode ? _buildTracksList(s) : _buildAlbumsList(s);
  }

  Widget _buildSuggestions(XmStrings s) {
    final ready = _suggestedFor == _text;
    final kws = ready ? _suggestions.keywords : const <String>[];
    final albums = ready ? _suggestions.albums : const <XmAlbum>[];
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      children: [
        HandheldFocusCard(
          onActivate: () => _runSearch(_text),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          color: XmPalette.coralTint,
          child: Row(
            children: [
              const Icon(Icons.search, size: 14, color: XmPalette.coral),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${s.searchBtn} “$_text”',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: XmPalette.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final album in albums) ...[
          const SizedBox(height: 6),
          HandheldFocusCard(
            onActivate: () => widget.onOpenAlbum(album),
            padding: const EdgeInsets.all(7),
            child: Row(
              children: [
                CoverArt(url: album.cover, title: album.title, size: 38),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: XmPalette.ink,
                    ),
                  ),
                ),
                if (album.isPaid) ...[
                  const SizedBox(width: 6),
                  StatusTag(s.vipBadge),
                ],
                if (album.trackCount > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '${album.trackCount}${s.episodes}',
                    style: const TextStyle(fontSize: 10.5, color: XmPalette.inkMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (kws.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kw in kws.take(10))
                HandheldFocusCard(
                  onActivate: () => _runSearch(kw),
                  radius: 8,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Text(
                    kw,
                    style: const TextStyle(fontSize: 12, color: XmPalette.ink),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildStart(XmStrings s) {
    final history = widget.store.searchHistory;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          s.pinyinHint,
          style: const TextStyle(fontSize: 11, color: XmPalette.inkMuted),
        ),
        const SizedBox(height: 12),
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(
                  s.clearHistory,
                  style: const TextStyle(fontSize: 10.5, color: XmPalette.inkMuted),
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Text(
                    item,
                    style: const TextStyle(fontSize: 12, color: XmPalette.ink),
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
            for (var i = 0; i < _hotWords.length; i++)
              HandheldFocusCard(
                onActivate: () => _runSearch(_hotWords[i]),
                radius: 8,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (i < 3) ...[
                      Text(
                        '${i + 1}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: XmPalette.coral,
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      _hotWords[i],
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: XmPalette.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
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
          focusNode: i == 0 ? _firstResultNode : null,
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
          focusNode: i == 0 ? _firstResultNode : null,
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
              if (track.isPaid) ...[
                const SizedBox(width: 6),
                StatusTag(s.vipBadge),
              ],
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

class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.label, required this.onPress, this.focusNode});

  final String label;
  final VoidCallback onPress;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final action = label == '⏎';
    return HandheldFocusCard(
      focusNode: focusNode,
      onActivate: onPress,
      radius: 5,
      height: 27,
      padding: EdgeInsets.zero,
      ensureVisibleOnFocus: false,
      color: action ? XmPalette.coralTint : XmPalette.card,
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: action ? XmPalette.coral : XmPalette.ink,
          ),
        ),
      ),
    );
  }
}
