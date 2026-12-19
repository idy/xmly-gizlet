import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/xm_client.dart';
import '../environment.dart';
import '../models/models.dart';

/// Persistent local store under `$GIZLET_SAVE_DIR` (or platform save dir).
///
/// Stores auth cookies & user info, per-track resume bookmarks, recent albums,
/// local favorites, search history, preferred playback speed, and a bounded
/// disk cache of album cover images (also used for Gizlet OS Now Playing art).
class AppStore extends ChangeNotifier {
  AppStore({Directory? directory, this.persistToDisk = true})
    : _dir = directory ?? Directory(resolveSaveDir());

  AppStore.inMemory()
    : _dir = Directory.systemTemp,
      persistToDisk = false,
      _loaded = true;

  final Directory _dir;
  final bool persistToDisk;

  Map<String, String> _cookies = {};
  XmUser? _user;
  final Map<int, TrackBookmark> _bookmarks = {};
  final List<ListeningEntry> _recents = [];
  final List<XmAlbum> _localFavorites = [];
  final List<String> _searchHistory = [];
  double _playbackSpeed = 1.0;

  bool _loaded = false;
  Future<void> _writeChain = Future.value();

  bool get loaded => _loaded;
  XmUser? get user => _user;
  bool get isSignedIn => (_cookies['1&_token'] ?? '').isNotEmpty;
  String get cookieHeader => XmClient.joinCookies(_cookies);
  double get playbackSpeed => _playbackSpeed;

  List<ListeningEntry> get recents => List.unmodifiable(_recents);
  ListeningEntry? get lastListening => _recents.isEmpty ? null : _recents.first;
  List<XmAlbum> get localFavorites => List.unmodifiable(_localFavorites);
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  TrackBookmark? bookmarkFor(int trackId) => _bookmarks[trackId];

  ListeningEntry? recentForAlbum(int albumId) {
    for (final entry in _recents) {
      if (entry.album.id == albumId) return entry;
    }
    return null;
  }

  bool isLocalFavorite(int albumId) =>
      _localFavorites.any((a) => a.id == albumId);

  Future<void> load() async {
    if (_loaded) return;
    await Future.wait([_loadAuth(), _loadState()]);
    _loaded = true;
    notifyListeners();
  }

  Future<void> _loadAuth() async {
    final map = await _readJson('auth.json');
    if (map == null) return;
    final rawCookies = map['cookies'];
    if (rawCookies is Map) {
      _cookies = rawCookies.map(
        (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
      );
    }
    final rawUser = map['user'];
    if (rawUser is Map) {
      final parsed = XmUser.fromJson(rawUser.cast<String, Object?>());
      if (parsed.uid > 0) _user = parsed;
    }
  }

  Future<void> _loadState() async {
    final map = await _readJson('state.json');
    if (map == null) return;
    final speed = map['playbackSpeed'];
    if (speed is num && speed >= 0.5 && speed <= 2.5) {
      _playbackSpeed = speed.toDouble();
    }
    final bm = map['bookmarks'];
    if (bm is Map) {
      for (final entry in bm.entries) {
        if (entry.value is Map) {
          final b = TrackBookmark.fromJson(
            (entry.value as Map).cast<String, Object?>(),
          );
          if (b.trackId > 0) _bookmarks[b.trackId] = b;
        }
      }
    }
    final rec = map['recents'];
    if (rec is List) {
      for (final item in rec) {
        if (item is Map) {
          final e = ListeningEntry.fromJson(item.cast<String, Object?>());
          if (e.album.id > 0 && e.track.id > 0) _recents.add(e);
        }
      }
    }
    final favs = map['localFavorites'];
    if (favs is List) {
      for (final item in favs) {
        if (item is Map) {
          final a = XmAlbum.fromJson(item.cast<String, Object?>());
          if (a.id > 0) _localFavorites.add(a);
        }
      }
    }
    final hist = map['searchHistory'];
    if (hist is List) {
      for (final item in hist) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) _searchHistory.add(s);
      }
    }
  }

  Future<void> saveAuth(Map<String, String> cookies, XmUser? user) async {
    _cookies = Map<String, String>.from(cookies);
    _user = user;
    notifyListeners();
    await _enqueueWrite('auth.json', {
      'cookies': _cookies,
      'user': _user?.toJson(),
    }, restrictPermissions: true);
  }

  Future<void> updateUser(XmUser? user) async {
    _user = user;
    notifyListeners();
    await _enqueueWrite('auth.json', {
      'cookies': _cookies,
      'user': _user?.toJson(),
    }, restrictPermissions: true);
  }

  Future<void> clearAuth() async {
    _cookies = {};
    _user = null;
    notifyListeners();
    await _enqueueWrite('auth.json', {
      'cookies': <String, String>{},
      'user': null,
    }, restrictPermissions: true);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed;
    notifyListeners();
    await _saveState();
  }

  Future<void> recordProgress({
    required XmAlbum album,
    required XmTrack track,
    required int positionMs,
    required int durationMs,
    int page = 0,
    bool ascending = true,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _bookmarks[track.id] = TrackBookmark(
      trackId: track.id,
      positionMs: positionMs,
      durationMs: durationMs,
      updatedAtMs: now,
    );
    // Trim oldest bookmarks beyond 500 entries.
    if (_bookmarks.length > 500) {
      final oldest = _bookmarks.values.toList()
        ..sort((a, b) => a.updatedAtMs.compareTo(b.updatedAtMs));
      for (var i = 0; i < _bookmarks.length - 500; i++) {
        _bookmarks.remove(oldest[i].trackId);
      }
    }
    _recents.removeWhere((e) => e.album.id == album.id);
    _recents.insert(
      0,
      ListeningEntry(
        album: album,
        track: track,
        positionMs: positionMs,
        durationMs: durationMs,
        updatedAtMs: now,
        page: page,
        ascending: ascending,
      ),
    );
    if (_recents.length > 24) {
      _recents.removeRange(24, _recents.length);
    }
    notifyListeners();
    await _saveState();
  }

  /// Removes one album from the listening history (its bookmarks stay).
  Future<void> removeRecent(int albumId) async {
    _recents.removeWhere((e) => e.album.id == albumId);
    notifyListeners();
    await _saveState();
  }

  /// Waits until every queued write has reached the disk.
  Future<void> flush() => _writeChain;

  Future<void> toggleLocalFavorite(XmAlbum album) async {
    final idx = _localFavorites.indexWhere((a) => a.id == album.id);
    if (idx >= 0) {
      _localFavorites.removeAt(idx);
    } else {
      _localFavorites.insert(0, album);
      if (_localFavorites.length > 60) {
        _localFavorites.removeRange(60, _localFavorites.length);
      }
    }
    notifyListeners();
    await _saveState();
  }

  Future<void> addSearchHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    _searchHistory.remove(q);
    _searchHistory.insert(0, q);
    if (_searchHistory.length > 16) {
      _searchHistory.removeRange(16, _searchHistory.length);
    }
    notifyListeners();
    await _saveState();
  }

  Future<void> clearSearchHistory() async {
    _searchHistory.clear();
    notifyListeners();
    await _saveState();
  }

  Future<void> _saveState() => _enqueueWrite('state.json', {
    'playbackSpeed': _playbackSpeed,
    'bookmarks': {
      for (final entry in _bookmarks.entries)
        entry.key.toString(): entry.value.toJson(),
    },
    'recents': [for (final r in _recents) r.toJson()],
    'localFavorites': [for (final a in _localFavorites) a.toJson()],
    'searchHistory': _searchHistory,
  });

  /// Downloads and caches an album cover under `cache/covers/` so
  /// [GizletMediaSession] can pass an absolute local JPEG/PNG path (<= 2 MiB).
  Future<String?> cacheCoverArt(String url, int keyId) async {
    if (url.isEmpty || !url.startsWith('http')) return null;
    try {
      final cacheDir = Directory('${_dir.path}/cache/covers');
      await cacheDir.create(recursive: true);
      final ext = url.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final file = File('${cacheDir.path}/cover_$keyId.$ext');
      if (await file.exists() && await file.length() > 100) {
        return file.path;
      }
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client
            .getUrl(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        req.headers.set(HttpHeaders.userAgentHeader, XmClient.uaWeb);
        final res = await req.close().timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) return null;
        final bytes = await consolidateHttpClientResponseBytes(res);
        // Gizlet OS media session caps art files at 2 MiB.
        if (bytes.isEmpty || bytes.length > 1900 * 1024) return null;
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
        return file.path;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>?> _readJson(String name) async {
    try {
      final file = File('${_dir.path}/$name');
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _enqueueWrite(
    String name,
    Map<String, Object?> payload, {
    bool restrictPermissions = false,
  }) {
    if (!persistToDisk) return Future.value();
    _writeChain = _writeChain.then((_) async {
      try {
        await _dir.create(recursive: true);
        final target = File('${_dir.path}/$name');
        final tmp = File('${target.path}.tmp');
        await tmp.writeAsString(jsonEncode(payload), flush: true);
        if (restrictPermissions && !Platform.isWindows) {
          try {
            await Process.run('chmod', ['600', tmp.path]);
          } catch (_) {}
        }
        await tmp.rename(target.path);
      } catch (_) {
        // Ignore transient write errors on read-only environments.
      }
    });
    return _writeChain;
  }
}
