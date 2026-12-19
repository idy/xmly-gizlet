import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../api/xm_client.dart';
import '../models/models.dart';

/// Embedded LAN HTTP companion server for phone-assisted Chinese search.
///
/// Binds an ephemeral local port on all IPv4 interfaces, serves a sleek
/// mobile web UI where the user types Chinese on their phone to search
/// Ximalaya, and dispatches chosen keywords or albums straight to the
/// handheld app.
class PhoneCompanionServer {
  PhoneCompanionServer({
    required this.client,
    required this.onSearchKeyword,
    required this.onOpenAlbum,
    required this.onPlayTrack,
  });

  final XmClient client;
  final void Function(String keyword) onSearchKeyword;
  final void Function(XmAlbum album) onOpenAlbum;
  final void Function(XmTrack track) onPlayTrack;

  HttpServer? _server;
  String? _url;
  String? _token;
  Timer? _idleTimer;
  DateTime _lastActivity = DateTime.now();

  /// The server stops itself after this long without a request.
  static const idleTimeout = Duration(minutes: 10);

  String? get url => _url;
  bool get isRunning => _server != null;

  Future<String?> start() async {
    if (_server != null) {
      _lastActivity = DateTime.now();
      return _url;
    }
    try {
      final ip = await _findLanIpv4();
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server = server;
      // A fresh random token per session: only the phone that scanned the QR
      // code shown on the handheld can search or start playback.
      final rng = Random.secure();
      _token = List.generate(
        16,
        (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      _url = 'http://${ip ?? '127.0.0.1'}:${server.port}/?t=$_token';
      _lastActivity = DateTime.now();
      _idleTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (DateTime.now().difference(_lastActivity) >= idleTimeout) {
          unawaited(stop());
        }
      });
      unawaited(_serveLoop(server));
      return _url;
    } catch (_) {
      return null;
    }
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _url = null;
    _token = null;
    _idleTimer?.cancel();
    _idleTimer = null;
    if (s != null) {
      await s.close(force: true);
    }
  }

  Future<void> _serveLoop(HttpServer server) async {
    await for (final req in server) {
      unawaited(_handle(req));
    }
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      _lastActivity = DateTime.now();
      final path = req.uri.path;
      final token = _token;
      final given = req.uri.queryParameters['t'] ?? req.headers.value('x-token');
      if (token == null || given != token) {
        req.response.statusCode = HttpStatus.forbidden;
        req.response.headers.contentType = ContentType.text;
        req.response.write('Scan the QR code on the handheld again.');
        await req.response.close();
        return;
      }
      if (req.method == 'GET' && path == '/') {
        req.response.headers.contentType = ContentType.html;
        req.response.write(_companionHtml);
        await req.response.close();
        return;
      }
      if (req.method == 'GET' && path == '/api/search') {
        final kw = req.uri.queryParameters['kw']?.trim() ?? '';
        final type = req.uri.queryParameters['type'] ?? 'album';
        if (kw.isEmpty) {
          await _json(req, {'items': <Object>[]});
          return;
        }
        if (type == 'track') {
          final res = await client.searchTracks(kw, page: 1, rows: 15);
          await _json(req, {
            'type': 'track',
            'items': [for (final t in res.tracks) t.toJson()],
          });
        } else {
          final res = await client.searchAlbums(kw, page: 1, rows: 15);
          await _json(req, {
            'type': 'album',
            'items': [for (final a in res.albums) a.toJson()],
          });
        }
        return;
      }
      if (req.method == 'POST' && path == '/api/send') {
        final raw = await utf8.decoder.bind(req).join();
        final data = (jsonDecode(raw) as Map).cast<String, Object?>();
        final action = data['action']?.toString() ?? '';
        if (action == 'keyword') {
          final kw = data['keyword']?.toString().trim() ?? '';
          if (kw.isNotEmpty) onSearchKeyword(kw);
        } else if (action == 'album' && data['album'] is Map) {
          onOpenAlbum(
            XmAlbum.fromJson((data['album'] as Map).cast<String, Object?>()),
          );
        } else if (action == 'track' && data['track'] is Map) {
          onPlayTrack(
            XmTrack.fromJson((data['track'] as Map).cast<String, Object?>()),
          );
        }
        await _json(req, {'ok': true});
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (e) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'error': e.toString()}));
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _json(HttpRequest req, Map<String, Object?> payload) async {
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(payload));
    await req.response.close();
  }

  static Future<String?> _findLanIpv4() async {
    try {
      final ifaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      String? fallback;
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') || ip.startsWith('10.')) return ip;
          if (ip.startsWith('172.')) {
            final second = int.tryParse(ip.split('.')[1]) ?? 0;
            if (second >= 16 && second <= 31) return ip;
          }
          fallback ??= ip;
        }
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }
}

const String _companionHtml = r'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<title>喜马拉雅 FM · 掌机搜书助手</title>
<style>
  :root { --bg:#0d0e12; --card:#161820; --line:#2a2e3f; --coral:#f86442; --amber:#ffb057; --ink:#f6f4f0; --muted:#9a9ca8; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; background: var(--bg); color: var(--ink); padding: 18px 14px 40px; }
  .wrap { max-width: 540px; margin: 0 auto; }
  h1 { font-size: 20px; margin: 0 0 6px; display:flex; align-items:center; gap:8px; }
  .dot { width:10px; height:10px; border-radius:50%; background:var(--coral); display:inline-block; }
  p.sub { color: var(--muted); font-size: 13px; margin: 0 0 16px; }
  form { display:flex; gap:8px; margin-bottom:12px; }
  input { flex:1; background:var(--card); border:1px solid var(--line); color:var(--ink); border-radius:10px; padding:12px 14px; font-size:16px; outline:none; }
  input:focus { border-color: var(--coral); }
  button { background:var(--coral); color:#fff; border:0; border-radius:10px; padding:0 16px; font-weight:700; font-size:15px; cursor:pointer; }
  button.sec { background:var(--card); border:1px solid var(--line); color:var(--ink); padding:8px 12px; font-size:13px; }
  .tabs { display:flex; gap:8px; margin-bottom:14px; }
  .tabs button.active { background: var(--coral); border-color: var(--coral); color:#fff; }
  .toast { position:fixed; left:50%; bottom:20px; transform:translateX(-50%); background:#222533; border:1px solid var(--coral); color:#fff; padding:10px 18px; border-radius:999px; font-size:14px; display:none; z-index:9; }
  .list { display:flex; flex-direction:column; gap:10px; }
  .item { display:flex; gap:12px; align-items:center; background:var(--card); border:1px solid var(--line); border-radius:12px; padding:10px; }
  .item img { width:54px; height:54px; border-radius:8px; object-fit:cover; background:#222533; flex-shrink:0; }
  .meta { flex:1; min-width:0; }
  .title { font-size:15px; font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .desc { font-size:12px; color:var(--muted); margin-top:4px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .act { background:rgba(248,100,66,.16); color:var(--amber); border:1px solid rgba(248,100,66,.5); border-radius:8px; padding:7px 11px; font-size:13px; font-weight:600; flex-shrink:0; }
</style>
</head>
<body>
<div class="wrap">
  <h1><span class="dot"></span>喜马拉雅 FM · 掌机搜书</h1>
  <p class="sub">在手机上输入中文搜索，点击即可在 Gizlet 掌机上打开或播放。</p>
  <form id="f">
    <input id="kw" placeholder="搜索有声书、相声、播客…" autocomplete="off" autofocus>
    <button type="submit">搜索</button>
  </form>
  <div class="tabs">
    <button type="button" class="sec active" id="t-album">搜专辑</button>
    <button type="button" class="sec" id="t-track">搜声音</button>
    <button type="button" class="sec" id="push-kw">仅推送关键词</button>
  </div>
  <div id="status" style="color:var(--muted);font-size:13px;margin-bottom:10px;"></div>
  <div class="list" id="list"></div>
</div>
<div class="toast" id="toast"></div>
<script>
let mode = 'album';
const T = encodeURIComponent(new URLSearchParams(location.search).get('t') || '');
const $ = (id) => document.getElementById(id);
function toast(msg) {
  const el = $('toast');
  el.textContent = msg;
  el.style.display = 'block';
  clearTimeout(window._t);
  window._t = setTimeout(() => el.style.display = 'none', 2200);
}
$('t-album').onclick = () => { mode='album'; $('t-album').classList.add('active'); $('t-track').classList.remove('active'); if ($('kw').value.trim()) search(); };
$('t-track').onclick = () => { mode='track'; $('t-track').classList.add('active'); $('t-album').classList.remove('active'); if ($('kw').value.trim()) search(); };
$('push-kw').onclick = async () => {
  const kw = $('kw').value.trim();
  if (!kw) return;
  await fetch('/api/send?t=' + T, { method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify({action:'keyword', keyword: kw}) });
  toast('已推送搜索词到掌机');
};
$('f').onsubmit = (e) => { e.preventDefault(); search(); };
async function search() {
  const kw = $('kw').value.trim();
  if (!kw) return;
  $('status').textContent = '搜索中…';
  $('list').innerHTML = '';
  try {
    const r = await fetch('/api/search?t=' + T + '&type=' + mode + '&kw=' + encodeURIComponent(kw));
    const d = await r.json();
    const items = d.items || [];
    $('status').textContent = items.length ? ('找到 ' + items.length + ' 条结果') : '没有找到匹配内容';
    for (const item of items) {
      const row = document.createElement('div');
      row.className = 'item';
      const img = document.createElement('img');
      if (item.cover) img.src = item.cover;
      const meta = document.createElement('div');
      meta.className = 'meta';
      const title = document.createElement('div');
      title.className = 'title';
      title.textContent = item.title || '';
      const desc = document.createElement('div');
      desc.className = 'desc';
      desc.textContent = mode === 'album'
        ? ((item.anchorName || '') + (item.trackCount ? (' · ' + item.trackCount + ' 集') : ''))
        : ((item.albumTitle || item.anchorName || ''));
      meta.append(title, desc);
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'act';
      btn.textContent = mode === 'album' ? '在掌机打开' : '立即播放';
      btn.onclick = async () => {
        const body = mode === 'album' ? {action:'album', album: item} : {action:'track', track: item};
        await fetch('/api/send?t=' + T, { method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify(body) });
        toast(mode === 'album' ? '已在掌机打开专辑' : '已在掌机开始播放');
      };
      row.append(img, meta, btn);
      $('list').append(row);
    }
  } catch (e) {
    $('status').textContent = '搜索失败：' + e;
  }
}
</script>
</body>
</html>''';
