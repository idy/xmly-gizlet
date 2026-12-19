import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'xm_crypto.dart';

class XmApiException implements Exception {
  const XmApiException(this.message, {this.code = 'error'});

  final String message;
  final String code;

  @override
  String toString() => 'XmApiException($code): $message';
}

/// Pure-Dart HTTP client for Ximalaya Web & H5 endpoints.
class XmClient {
  XmClient({HttpClient? httpClient})
    : _client = httpClient ?? _defaultHttpClient();

  static const String uaWeb =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
  static const String uaTing = 'ting_6.7.9(GM1900,Android29)';

  static const String _base = 'https://www.ximalaya.com';
  static const String _baseM = 'https://m.ximalaya.com';
  static const String _basePassport = 'https://passport.ximalaya.com';
  static const Duration _timeout = Duration(seconds: 15);

  final HttpClient _client;

  static HttpClient _defaultHttpClient() {
    final c = HttpClient();
    c.connectionTimeout = const Duration(seconds: 12);
    c.idleTimeout = const Duration(seconds: 30);
    return c;
  }

  void close() => _client.close(force: true);

  /// Normalizes bare Ximalaya CDN paths (`storages/...`, `group...`, `//...`)
  /// into clean HTTPS image URLs.
  static String normalizeCoverUrl(String? raw) {
    if (raw == null) return '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    String url;
    if (trimmed.startsWith('https://')) {
      url = trimmed;
    } else if (trimmed.startsWith('http://')) {
      url = 'https://${trimmed.substring(7)}';
    } else if (trimmed.startsWith('//')) {
      url = 'https:$trimmed';
    } else {
      final path = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
      url = 'https://imagev2.xmcdn.com/$path';
    }
    final bang = url.indexOf('!');
    return bang > 0 ? url.substring(0, bang) : url;
  }

  static String joinCookies(Map<String, String> cookies) {
    final keys = cookies.keys.where((k) => k.trim().isNotEmpty).toList()
      ..sort();
    return keys
        .where((k) => (cookies[k] ?? '').trim().isNotEmpty)
        .map((k) => '$k=${cookies[k]}')
        .join('; ');
  }

  static String _stripHtml(String raw) =>
      raw.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<({Map<String, Object?> json, Map<String, String> setCookies})>
  _requestJson(
    String url, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Object? jsonBody,
  }) async {
    try {
      final uri = Uri.parse(url);
      final req = await _client.openUrl(method, uri).timeout(_timeout);
      req.headers.set(HttpHeaders.userAgentHeader, headers['user-agent'] ?? uaWeb);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      for (final entry in headers.entries) {
        if (entry.key.toLowerCase() == 'user-agent') continue;
        req.headers.set(entry.key, entry.value);
      }
      if (jsonBody != null) {
        final bytes = utf8.encode(jsonEncode(jsonBody));
        req.headers.contentType = ContentType.json;
        req.headers.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close().timeout(_timeout);
      final bodyText = await utf8.decoder.bind(res).join().timeout(_timeout);
      // Parse Set-Cookie headers by hand: dart:io's strict Cookie parser
      // throws on values Ximalaya sends (quotes, commas), which would make the
      // QR login silently never complete.
      final cookieMap = <String, String>{};
      final rawSetCookies = res.headers[HttpHeaders.setCookieHeader] ?? const [];
      for (final line in rawSetCookies) {
        final pair = line.split(';').first;
        final eq = pair.indexOf('=');
        if (eq > 0) {
          cookieMap[pair.substring(0, eq).trim()] = pair.substring(eq + 1).trim();
        }
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw XmApiException(
          'HTTP ${res.statusCode}',
          code: 'http_${res.statusCode}',
        );
      }
      final decoded = jsonDecode(bodyText);
      if (decoded is! Map) {
        throw const XmApiException('Unexpected non-object JSON response', code: 'bad_json');
      }
      return (json: decoded.cast<String, Object?>(), setCookies: cookieMap);
    } on XmApiException {
      rethrow;
    } on TimeoutException {
      throw const XmApiException('Request timed out', code: 'timeout');
    } on SocketException catch (e) {
      throw XmApiException('Network unavailable: ${e.message}', code: 'network');
    } catch (e) {
      throw XmApiException('Request failed: $e', code: 'network');
    }
  }

  /// Discovers popular albums in a curated category (`sort`: 1 hot, 2 newest).
  Future<XmPagedAlbums> discoverCategory(
    int categoryId, {
    int page = 1,
    int pageSize = 24,
    int sort = 1,
  }) async {
    final url =
        '$_base/revision/category/v2/albums?pageNum=$page&pageSize=$pageSize&sort=$sort&categoryId=$categoryId';
    final res = await _requestJson(
      url,
      headers: {'referer': '$_base/', 'xm-sign': generateXmSign()},
    );
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Category request failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final data = _map(body['data']);
    final list = _list(data['albums']);
    final total = _int(data['total']);
    final albums = list.map(_parseCategoryAlbum).where((a) => a.id > 0).toList();
    return XmPagedAlbums(
      albums: albums,
      page: _int(data['pageNum'], fallback: page),
      total: total,
      hasMore: albums.isNotEmpty && page * pageSize < total,
    );
  }

  /// Searches albums anonymously via `revision/search`.
  Future<XmPagedAlbums> searchAlbums(
    String keyword, {
    int page = 1,
    int rows = 24,
  }) async {
    final q = keyword.trim();
    if (q.isEmpty) {
      return const XmPagedAlbums(albums: [], page: 1, total: 0, hasMore: false);
    }
    final url =
        '$_base/revision/search?core=album&kw=${Uri.encodeQueryComponent(q)}'
        '&page=$page&rows=$rows&spellchecker=true&condition=relation&device=web';
    final res = await _requestJson(url, headers: {'referer': '$_base/'});
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Search failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final resp = _map(_map(_map(body['data'])['result'])['response']);
    final docs = _list(resp['docs']);
    final total = _int(resp['numFound'], fallback: docs.length);
    final currentPage = _int(resp['currentPage'], fallback: page);
    final totalPages = _int(resp['totalPage'], fallback: 1);
    final albums = docs.map(_parseSearchAlbum).where((a) => a.id > 0).toList();
    return XmPagedAlbums(
      albums: albums,
      page: currentPage,
      total: total,
      hasMore: currentPage < totalPages,
    );
  }

  /// Searches individual tracks anonymously via `revision/search`.
  Future<XmPagedTracks> searchTracks(
    String keyword, {
    int page = 1,
    int rows = 24,
  }) async {
    final q = keyword.trim();
    if (q.isEmpty) {
      return const XmPagedTracks(tracks: [], page: 1, total: 0, hasMore: false);
    }
    final url =
        '$_base/revision/search?core=track&kw=${Uri.encodeQueryComponent(q)}'
        '&page=$page&rows=$rows&spellchecker=true&condition=relation&device=web';
    final res = await _requestJson(url, headers: {'referer': '$_base/'});
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Track search failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final resp = _map(_map(_map(body['data'])['result'])['response']);
    final docs = _list(resp['docs']);
    final total = _int(resp['numFound'], fallback: docs.length);
    final currentPage = _int(resp['currentPage'], fallback: page);
    final totalPages = _int(resp['totalPage'], fallback: 1);
    final tracks = docs.map(_parseSearchTrack).where((t) => t.id > 0).toList();
    return XmPagedTracks(
      tracks: tracks,
      page: currentPage,
      total: total,
      hasMore: currentPage < totalPages,
    );
  }

  /// Loads album metadata via `revision/album/v1/simple`.
  Future<XmAlbum> albumDetail(int albumId, {String? cookie}) async {
    final headers = <String, String>{'referer': '$_base/album/$albumId'};
    if (cookie != null && cookie.isNotEmpty) headers['cookie'] = cookie;
    final res = await _requestJson(
      '$_base/revision/album/v1/simple?albumId=$albumId',
      headers: headers,
    );
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Album info unavailable (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final data = _map(body['data']);
    final m = _map(data['albumPageMainInfo']);
    final introRaw = _str(m['shortIntro']).isNotEmpty
        ? _str(m['shortIntro'])
        : (_str(m['intro']).isNotEmpty ? _str(m['intro']) : _str(m['richIntro']));
    final cleanIntro = _stripHtml(introRaw);
    return XmAlbum(
      id: albumId,
      title: _str(m['albumTitle']),
      cover: normalizeCoverUrl(_str(m['cover'])),
      anchorName: _str(m['anchorName']),
      anchorUid: _int(m['anchorUid']),
      category: _str(m['categoryTitle']),
      intro: cleanIntro.length > 360 ? cleanIntro.substring(0, 360) : cleanIntro,
      playCount: _int(m['playCount']),
      isPaid: m['isPaid'] == true,
      isFinished: _int(m['isFinished']) == 1 || _int(m['isFinished']) == 2,
      isSubscribed: m['isSubscribe'] == true,
      lastTrackTitle: _str(m['lastTrackTitle']),
    );
  }

  /// Loads one page of an album's episodes through the web player's
  /// `revision/play/v1/show?ptype=0` (signed with `xm-sign`; works for every
  /// album, signed in or not).
  ///
  /// In ascending order its `index` is the absolute episode number, so
  /// [XmTrack.orderNo] is set from it; in descending order it is not.
  Future<XmPagedTracks> albumTracks(
    int albumId, {
    int page = 1,
    int pageSize = kEpisodePageSize,
    bool ascending = true,
    String? cookie,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safeSize = pageSize.clamp(10, 50);
    final sort = ascending ? 0 : 1;

    final url =
        '$_base/revision/play/v1/show?id=$albumId&num=$safePage'
        '&sort=$sort&size=$safeSize&ptype=0';
    final headers = <String, String>{
      'referer': '$_base/album/$albumId',
      'xm-sign': generateXmSign(),
    };
    if (cookie != null && cookie.isNotEmpty) headers['cookie'] = cookie;
    final res = await _requestJson(url, headers: headers);
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Track list unavailable (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final data = _map(body['data']);
    final list = _list(data['tracksAudioPlay']);
    final hasMore = data['hasMore'] == true;
    final tracks = list
        .map((raw) => _parseShowTrack(raw, albumId, ascending: ascending))
        .where((t) => t.id > 0)
        .toList();
    return XmPagedTracks(
      tracks: tracks,
      page: safePage,
      total: hasMore ? (safePage + 1) * safeSize : (safePage - 1) * safeSize + tracks.length,
      hasMore: hasMore,
    );
  }

  /// Resolves a playable audio URL for [trackId].
  ///
  /// Prefers `mobile-playpage/track/v3/baseInfo` (`M4A_128` > `MP3_64` > `MP3_32`,
  /// unlocking VIP/purchased content when [cookie] is supplied), then falls back
  /// to anonymous `m.ximalaya.com/tracks/{id}.json` for free tracks.
  Future<XmPlayStream> resolvePlay(int trackId, {String? cookie}) async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final url =
          '$_base/mobile-playpage/track/v3/baseInfo/$ts'
          '?device=www2&trackQualityLevel=2&trackId=$trackId';
      final headers = <String, String>{
        'user-agent': uaTing,
        'referer': '$_base/sound/$trackId',
        'xm-sign': generateXmSign(nowMs: ts),
      };
      if (cookie != null && cookie.isNotEmpty) headers['cookie'] = cookie;
      final res = await _requestJson(url, headers: headers);
      final body = res.json;
      final ret = _int(body['ret'], fallback: -1);
      if (ret == -3) {
        throw const XmApiException('Track not found', code: 'not_found');
      }
      if (ret == 0) {
        final ti = _map(body['trackInfo']);
        final authorized = ti['isAuthorized'] == true || ti['isFree'] == true;
        final playList = _list(ti['playUrlList']);
        final picked = _pickBestQuality(playList);
        if (authorized && picked != null) {
          final decrypted = decryptPlayUrl(_str(picked['url']));
          if (decrypted.startsWith('http')) {
            final type = _str(picked['type']);
            return XmPlayStream(
              url: decrypted,
              qualityLabel: _qualityLabel(type),
              source: 'baseInfo',
              title: _str(ti['title']),
              durationSec: _int(ti['duration']),
            );
          }
        }
      }
    } on XmApiException catch (e) {
      if (e.code == 'not_found') rethrow;
    } catch (_) {
      // Fallback to m.ximalaya.com/tracks/{id}.json
    }

    try {
      final res = await _requestJson(
        '$_baseM/tracks/$trackId.json',
        headers: {'referer': '$_baseM/sound/$trackId'},
      );
      final body = res.json;
      final p64 = _str(body['play_path_64']);
      final p32 = _str(body['play_path_32']);
      final pAny = _str(body['play_path']);
      final chosen = p64.startsWith('http')
          ? p64
          : (p32.startsWith('http') ? p32 : pAny);
      if (chosen.startsWith('http')) {
        return XmPlayStream(
          url: chosen,
          qualityLabel: p64.startsWith('http') ? '64k M4A' : '32k MP3',
          source: 'trackJson',
          title: _str(body['title']),
          durationSec: _int(body['duration']),
        );
      }
    } catch (_) {
      // Fall through to auth error.
    }

    throw XmApiException(
      (cookie != null && cookie.isNotEmpty)
          ? 'VIP or purchased access required for this episode'
          : 'Sign in with QR code to play VIP or purchased episodes',
      code: 'need_auth',
    );
  }

  /// Live search suggestions. Accepts Chinese, full pinyin (`santi`) and
  /// pinyin initials (`gdg`), which is what makes typing on the handheld's
  /// Latin on-screen keyboard practical.
  Future<XmSuggestions> suggest(String keyword) async {
    final q = keyword.trim();
    if (q.isEmpty) return const XmSuggestions();
    final res = await _requestJson(
      '$_base/revision/suggest?kw=${Uri.encodeQueryComponent(q)}'
      '&paidFilter=false&scope=all',
      headers: {'referer': '$_base/'},
    );
    final body = res.json;
    if (_int(body['ret']) != 200) return const XmSuggestions();
    final result = _map(_map(body['data'])['result']);
    final keywords = <String>[];
    for (final raw in _list(result['queryResultList'])) {
      final kw = _str(_map(raw)['keyword']).trim();
      if (kw.isNotEmpty && !keywords.contains(kw)) keywords.add(kw);
    }
    final albums = [
      for (final raw in _list(result['albumResultList']))
        () {
          final m = _map(raw);
          return XmAlbum(
            id: _int(m['id']),
            title: _str(m['keyword']),
            cover: normalizeCoverUrl(_str(m['imgPath'])),
            category: _str(m['category']),
            trackCount: _int(m['tracks']),
            playCount: _int(m['play']),
            isPaid: m['is_paid'] == true,
          );
        }(),
    ].where((a) => a.id > 0).toList();
    return XmSuggestions(keywords: keywords, albums: albums);
  }

  /// Trending search words from the web search page.
  Future<List<String>> hotWords() async {
    final res = await _requestJson(
      '$_base/revision/search/hotWord',
      headers: {'referer': '$_base/'},
    );
    final body = res.json;
    if (_int(body['ret']) != 200) return const [];
    return [
      for (final raw in _list(_map(body['data'])['hots']))
        if (_str(raw).trim().isNotEmpty) _str(raw).trim(),
    ];
  }

  /// Creates a QR code login session (`passport.ximalaya.com/web/qrCode/gen`).
  Future<XmQrSession> qrCreate() async {
    final res = await _requestJson(
      '$_basePassport/web/qrCode/gen?level=L&source=ximalaya-web',
      headers: {'referer': '$_base/'},
    );
    final body = res.json;
    if (_int(body['ret'], fallback: -1) != 0) {
      throw XmApiException(
        'QR generation failed (${body['msg'] ?? body['ret']})',
        code: 'qr_error',
      );
    }
    final qrId = _str(body['qrId']);
    final img = _str(body['img']);
    if (qrId.isEmpty || img.isEmpty) {
      throw const XmApiException('Invalid QR response', code: 'qr_error');
    }
    return XmQrSession(
      qrId: qrId,
      imageBase64: img,
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + 3 * 60 * 1000,
    );
  }

  /// Polls a QR login session. Returns `'success'` with session cookies once confirmed.
  Future<XmQrPollResult> qrCheck(String qrId) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final res = await _requestJson(
      '$_basePassport/web/qrCode/check/${Uri.encodeComponent(qrId)}/$ts',
      headers: {'referer': '$_base/'},
    );
    final body = res.json;
    final ret = _int(body['ret'], fallback: -1);
    if (ret == 0) {
      final token = res.setCookies['1&_token'] ?? '';
      if (token.isNotEmpty) {
        return XmQrPollResult(status: 'success', cookies: res.setCookies);
      }
    }
    final msg = _str(body['msg']);
    if (ret == 32000 || msg.contains('失效') || msg.contains('过期')) {
      return const XmQrPollResult(status: 'expired');
    }
    if (msg.contains('确认') || msg.contains('已扫')) {
      return const XmQrPollResult(status: 'scanned');
    }
    return const XmQrPollResult(status: 'waiting');
  }

  /// Validates the current session cookie and fetches profile / VIP info.
  Future<XmUser?> getCurrentUser(String cookie) async {
    if (cookie.isEmpty) return null;
    final res = await _requestJson(
      '$_base/revision/main/getCurrentUser',
      headers: {'cookie': cookie, 'referer': '$_base/'},
    );
    final body = res.json;
    if (_int(body['ret']) != 200) return null;
    final d = _map(body['data']);
    final uid = _int(d['uid']);
    if (uid <= 0) return null;
    return XmUser(
      uid: uid,
      nickname: _str(d['nickname']),
      isVip: d['isVip'] == true,
      vipExpireMs: _int(d['vipExpireTime']),
    );
  }

  /// Fetches the signed-in user's subscribed albums.
  Future<XmPagedAlbums> mySubscriptions(
    String cookie, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final res = await _requestJson(
      '$_base/revision/my/getSubscriptionSynthesize?pageNum=$page&pageSize=$pageSize',
      headers: {'cookie': cookie, 'referer': '$_base/my/subscribed'},
    );
    final body = res.json;
    if (_int(body['ret']) == 401) {
      throw const XmApiException('Session expired', code: 'need_login');
    }
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Subscriptions failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final data = _map(body['data']);
    final list = _list(data['albumsInfo']);
    final total = _int(data['totalCount'], fallback: list.length);
    final currentPage = _int(data['page'], fallback: page);
    final albums = list.map(_parseSubAlbum).where((a) => a.id > 0).toList();
    return XmPagedAlbums(
      albums: albums,
      page: currentPage,
      total: total,
      hasMore: albums.isNotEmpty && currentPage * pageSize < total,
    );
  }

  /// Fetches the signed-in user's liked / favorited tracks.
  Future<XmPagedTracks> myLikedTracks(
    String cookie, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final res = await _requestJson(
      '$_base/revision/my/getLikeTracks?pageNum=$page&pageSize=$pageSize',
      headers: {'cookie': cookie, 'referer': '$_base/my/like'},
    );
    final body = res.json;
    if (_int(body['ret']) == 401) {
      throw const XmApiException('Session expired', code: 'need_login');
    }
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Liked tracks failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final data = _map(body['data']);
    final list = _list(data['tracksList']);
    final total = _int(data['totalCount'], fallback: list.length);
    final currentPage = _int(data['pageNum'], fallback: page);
    final tracks = list.map(_parseLikeTrack).where((t) => t.id > 0).toList();
    return XmPagedTracks(
      tracks: tracks,
      page: currentPage,
      total: total,
      hasMore: data['hasMore'] == true ||
          (tracks.isNotEmpty && currentPage * pageSize < total),
    );
  }

  /// Fetches anchors followed by [uid].
  Future<List<XmAnchor>> userFollowing(
    int uid, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final res = await _requestJson(
      '$_base/revision/user/following?uid=$uid&page=$page&pageSize=$pageSize',
      headers: {'referer': '$_base/zhubo/$uid/follow'},
    );
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Following list failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final list = _list(_map(body['data'])['followingsPageInfo']);
    return list
        .map((raw) {
          final m = _map(raw);
          return XmAnchor(
            uid: _int(m['uid']),
            nickname: _str(m['anchorNickName']),
            cover: normalizeCoverUrl(_str(m['coverPath'])),
            description: _str(m['description']),
            albumCount: _int(m['albumCount']),
            fansCount: _int(m['followerCount']),
          );
        })
        .where((a) => a.uid > 0)
        .toList();
  }

  /// Fetches public albums published by an anchor.
  Future<List<XmAlbum>> anchorAlbums(int uid) async {
    final res = await _requestJson(
      '$_base/revision/user?uid=$uid',
      headers: {'referer': '$_base/zhubo/$uid/'},
    );
    final body = res.json;
    if (_int(body['ret']) != 200) {
      throw XmApiException(
        'Anchor albums failed (${body['msg'] ?? body['ret']})',
        code: 'api_ret',
      );
    }
    final list = _list(_map(_map(body['data'])['pubPageInfo'])['pubInfoList']);
    return list
        .map((raw) {
          final m = _map(raw);
          return XmAlbum(
            id: _int(m['id']),
            title: _str(m['title']),
            cover: normalizeCoverUrl(_str(m['coverPath'])),
            anchorName: _str(m['anchorNickName']),
            anchorUid: uid,
            intro: _str(m['description']).isNotEmpty
                ? _str(m['description'])
                : _str(m['subTitle']),
            trackCount: _int(m['trackCount']),
            playCount: _int(m['playCount']),
            isPaid: m['isPaid'] == true,
            isFinished: m['isFinished'] == true || _int(m['isFinished']) == 1,
          );
        })
        .where((a) => a.id > 0)
        .toList();
  }

  /// Subscribes or unsubscribes an album on the signed-in account.
  Future<void> setSubscription(int albumId, bool subscribe, String cookie) async {
    final path = subscribe
        ? '/revision/subscription/setSubscriptionAlbum'
        : '/revision/subscription/cancelSubscriptionAlbum';
    final res = await _requestJson(
      '$_base$path',
      method: 'POST',
      headers: {
        'cookie': cookie,
        'referer': '$_base/album/$albumId',
        'origin': _base,
      },
      jsonBody: {'albumId': albumId},
    );
    final ret = _int(res.json['ret']);
    if (ret == 401) {
      throw const XmApiException('Session expired', code: 'need_login');
    }
    if (ret != 200) {
      throw XmApiException(
        'Subscription update failed (${res.json['msg'] ?? ret})',
        code: 'api_ret',
      );
    }
  }

  static Map<String, Object?>? _pickBestQuality(List<Object?> list) {
    const order = ['M4A_128', 'MP3_64', 'MP3_32'];
    final maps = list.map(_map).where((m) => _str(m['url']).isNotEmpty).toList();
    if (maps.isEmpty) return null;
    for (final want in order) {
      for (final m in maps) {
        if (_str(m['type']) == want) return m;
      }
    }
    return maps.first;
  }

  static String _qualityLabel(String type) => switch (type) {
    'M4A_128' => '128k M4A',
    'MP3_64' => '64k MP3',
    'MP3_32' => '32k MP3',
    _ => type.isEmpty ? 'Audio' : type,
  };

  static XmAlbum _parseCategoryAlbum(Object? raw) {
    final m = _map(raw);
    return XmAlbum(
      id: _int(m['albumId']),
      title: _str(m['albumTitle']),
      cover: normalizeCoverUrl(_str(m['albumCoverPath'])),
      anchorName: _str(m['albumUserNickName']),
      anchorUid: _int(m['anchorId']),
      intro: _str(m['intro']),
      trackCount: _int(m['albumTrackCount']),
      playCount: _int(m['albumPlayCount']),
      isPaid: m['isPaid'] == true,
      isFinished: _int(m['isFinished']) == 1 || _int(m['isFinished']) == 2,
    );
  }

  static XmAlbum _parseSearchAlbum(Object? raw) {
    final m = _map(raw);
    return XmAlbum(
      id: _int(m['id']),
      title: _str(m['title']),
      cover: normalizeCoverUrl(_str(m['cover_path'])),
      anchorName: _str(m['nickname']),
      anchorUid: _int(m['uid']),
      category: _str(m['category_title']),
      intro: _str(m['intro']),
      trackCount: _int(m['tracks']),
      playCount: _int(m['play']),
      isPaid: m['is_paid'] == true,
      isFinished: _int(m['is_finished']) == 1 || _int(m['serialState']) == 1,
    );
  }

  static XmAlbum _parseSubAlbum(Object? raw) {
    final m = _map(raw);
    final anchor = _map(m['anchor']);
    return XmAlbum(
      id: _int(m['id']),
      title: _str(m['title']),
      cover: normalizeCoverUrl(_str(m['coverPath'])),
      anchorName: _str(anchor['anchorNickName']),
      anchorUid: _int(anchor['anchorUid']),
      category: _str(m['categoryTitle']),
      intro: _str(m['description']).isNotEmpty
          ? _str(m['description'])
          : _str(m['subTitle']),
      trackCount: _int(m['trackCount']),
      playCount: _int(m['playCount']),
      isPaid: m['isPaid'] == true,
      isFinished: m['isFinished'] == true,
      isSubscribed: true,
      lastTrackTitle: _str(m['lastUptrackTitle']),
    );
  }

  static XmTrack _parseSearchTrack(Object? raw) {
    final m = _map(raw);
    return XmTrack(
      id: _int(m['id']),
      title: _str(m['title']),
      albumId: _int(m['album_id']),
      albumTitle: _str(m['album_title']),
      anchorName: _str(m['nickname']),
      cover: normalizeCoverUrl(_str(m['cover_path'])),
      durationSec: _int(m['duration']),
      playCount: _int(m['play']),
      isPaid: m['is_paid'] == true,
      isFree: m['is_paid'] != true,
    );
  }

  static XmTrack _parseShowTrack(
    Object? raw,
    int albumId, {
    required bool ascending,
  }) {
    final m = _map(raw);
    return XmTrack(
      id: _int(m['trackId']),
      title: _str(m['trackName']),
      albumId: _int(m['albumId']) > 0 ? _int(m['albumId']) : albumId,
      albumTitle: _str(m['albumName']),
      cover: normalizeCoverUrl(_str(m['trackCoverPath'])),
      durationSec: _int(m['duration']),
      orderNo: ascending ? _int(m['index']) : 0,
      isPaid: false,
      isFree: true,
    );
  }

  static XmTrack _parseLikeTrack(Object? raw) {
    final m = _map(raw);
    var albumId = _int(m['albumId']);
    if (albumId <= 0) {
      final match = RegExp(r'/album/(\d+)').firstMatch(_str(m['albumUrl']));
      albumId = int.tryParse(match?.group(1) ?? '') ?? 0;
    }
    final length = _int(m['length']) > 0 ? _int(m['length']) : _int(m['trackLength']);
    return XmTrack(
      id: _int(m['trackId']),
      title: _str(m['trackTitle']).isNotEmpty ? _str(m['trackTitle']) : _str(m['title']),
      albumId: albumId,
      albumTitle: _str(m['albumName']),
      anchorName: _str(m['anchorName']),
      cover: normalizeCoverUrl(_str(m['trackCoverPath'])),
      durationSec: length > 0 ? length : _parseClock(_str(m['trackDuration'])),
      playCount: _int(m['trackPlayCount']),
      isPaid: m['isPaid'] == true,
      isFree: m['isPaid'] != true,
    );
  }

  /// Parses `"04:18"` / `"1:02:03"` into seconds.
  static int _parseClock(String text) {
    final parts = text.split(':').map((p) => int.tryParse(p.trim())).toList();
    if (parts.isEmpty || parts.any((p) => p == null)) return 0;
    return parts.fold<int>(0, (acc, p) => acc * 60 + p!);
  }

  static Map<String, Object?> _map(Object? v) =>
      v is Map ? v.cast<String, Object?>() : const {};

  static List<Object?> _list(Object? v) => v is List ? v : const [];

  static int _int(Object? v, {int fallback = 0}) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }

  static String _str(Object? v) => v == null ? '' : v.toString();
}
