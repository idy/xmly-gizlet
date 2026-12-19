// Fetches real Ximalaya content and its covers into build/capture/ for the
// Store screenshot tool (tool/capture_screenshots.dart), which renders in
// Flutter's test environment where the network is unavailable.
//
//   dart --packages=.dart_tool/package_config.json tool/capture_data.dart
import 'dart:convert';
import 'dart:io';

import 'package:xmly_gizlet/src/api/xm_client.dart';

Future<void> main() async {
  final out = Directory('build/capture/covers')..createSync(recursive: true);
  final client = XmClient();
  final covers = <String, String>{};

  Future<void> grab(String url) async {
    if (url.isEmpty || covers.containsKey(url)) return;
    final http = HttpClient();
    try {
      final req = await http.getUrl(Uri.parse('$url!op_type=3&columns=320&rows=320'));
      req.headers.set(HttpHeaders.userAgentHeader, XmClient.uaWeb);
      final res = await req.close();
      if (res.statusCode != 200) return;
      final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
      final file = File('${out.path}/${covers.length}.img')..writeAsBytesSync(bytes);
      covers[url] = file.path;
    } catch (_) {
      // Missing covers fall back to the app's placeholder.
    } finally {
      http.close(force: true);
    }
  }

  try {
    final featured = (await client.discoverCategory(3, pageSize: 12)).albums;
    final history = (await client.discoverCategory(9, pageSize: 6)).albums;
    final crosstalk = (await client.discoverCategory(12, pageSize: 6)).albums;
    // The album screen and Now Playing show a free album, so its episodes
    // are the ones anyone can play.
    final freeAlbums = [...history, ...crosstalk].where((a) => !a.isPaid).toList();
    final albumSummary = freeAlbums.isNotEmpty ? freeAlbums.first : history.first;
    final detail = await client.albumDetail(albumSummary.id);
    final album = detail.copyWith(
      trackCount: albumSummary.trackCount,
      cover: detail.cover.isNotEmpty ? detail.cover : albumSummary.cover,
    );
    final page1 = (await client.albumTracks(album.id, page: 1)).tracks;
    final suggestions = await client.suggest('mingchao');
    final hotWords = await client.hotWords();

    final subscriptions = [album, ...crosstalk.take(2), ...history.skip(1).take(3)];
    for (final a in [...featured, ...history, ...crosstalk, album, ...suggestions.albums]) {
      await grab(a.cover);
    }
    for (final t in page1) {
      await grab(t.cover);
    }

    File('build/capture/data.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'featured': [for (final a in featured) a.toJson()],
        'subscriptions': [for (final a in subscriptions) a.toJson()],
        'history': [for (final a in [...crosstalk.take(2), ...history.skip(1).take(2)]) a.toJson()],
        'album': album.toJson(),
        'tracks': [for (final t in page1) t.toJson()],
        'suggestKeywords': suggestions.keywords,
        'suggestAlbums': [for (final a in suggestions.albums) a.toJson()],
        'hotWords': hotWords,
        'covers': covers,
      }),
    );
    stdout.writeln(
      'album "${album.title}" (${page1.length} episodes), '
      '${featured.length} featured, ${covers.length} covers',
    );
  } finally {
    client.close();
  }
}
