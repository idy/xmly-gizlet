import 'package:flutter/material.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import '../api/xm_client.dart';
import '../models/models.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Displays all public albums published by a followed anchor.
class AnchorScreen extends StatefulWidget {
  const AnchorScreen({
    super.key,
    required this.anchor,
    required this.client,
    required this.strings,
    required this.onOpenAlbum,
    required this.onBack,
  });

  final XmAnchor anchor;
  final XmClient client;
  final XmStrings strings;
  final ValueChanged<XmAlbum> onOpenAlbum;
  final VoidCallback onBack;

  @override
  State<AnchorScreen> createState() => _AnchorScreenState();
}

class _AnchorScreenState extends State<AnchorScreen> {
  List<XmAlbum> _albums = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.client.anchorAlbums(widget.anchor.uid);
      if (!mounted) return;
      setState(() {
        _albums = list;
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

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return Actions(
      actions: <Type, Action<Intent>>{
        GizletButtonIntent: CallbackAction<GizletButtonIntent>(
          onInvoke: (intent) {
            if (intent.button == GizletButton.b) {
              widget.onBack();
            }
            return null;
          },
        ),
      },
      child: FocusScope(
        autofocus: true,
        child: Container(
          color: XmPalette.bg,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: XmPalette.rail,
                  border: Border(bottom: BorderSide(color: XmPalette.outline)),
                ),
                child: Row(
                  children: [
                    CoverArt(
                      url: widget.anchor.cover,
                      title: widget.anchor.nickname,
                      size: 36,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.anchor.nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: XmPalette.ink,
                            ),
                          ),
                          Text(
                            '${s.anchorAlbumsTitle} · ${_albums.length}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: XmPalette.inkSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                    HandheldFocusCard(
                      onActivate: widget.onBack,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        s.hintBack,
                        style: const TextStyle(
                          fontSize: 11,
                          color: XmPalette.inkSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(color: XmPalette.coral),
                      )
                    : _error != null
                        ? Center(
                            child: HandheldFocusCard(
                              autofocus: true,
                              onActivate: _load,
                              child: Text('${s.networkError} (${s.retry})'),
                            ),
                          )
                        : _albums.isEmpty
                            ? Center(
                                child: Text(
                                  s.emptyList,
                                  style: const TextStyle(color: XmPalette.inkSub),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(12),
                                itemCount: _albums.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, i) {
                                  final album = _albums[i];
                                  return HandheldFocusCard(
                                    autofocus: i == 0,
                                    onActivate: () => widget.onOpenAlbum(album),
                                    child: Row(
                                      children: [
                                        CoverArt(
                                          url: album.cover,
                                          title: album.title,
                                          size: 48,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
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
                                                  if (album.trackCount > 0)
                                                    Text(
                                                      '${album.trackCount} ${s.episodes}',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color: XmPalette.inkSub,
                                                      ),
                                                    ),
                                                  if (album.playCount > 0) ...[
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      formatPlayCount(
                                                        album.playCount,
                                                        zh: s.zh,
                                                      ),
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color: XmPalette.inkMuted,
                                                      ),
                                                    ),
                                                  ],
                                                  if (album.isPaid) ...[
                                                    const SizedBox(width: 6),
                                                    StatusTag(s.vipBadge),
                                                  ],
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
