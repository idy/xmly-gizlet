// Data models for Ximalaya albums, tracks, anchors, user sessions, and local
// playback state.

class XmCategory {
  const XmCategory({
    required this.id,
    required this.zhName,
    required this.enName,
  });

  final int id;
  final String zhName;
  final String enName;

  String label({required bool zh}) => zh ? zhName : enName;
}

/// Live-verified Ximalaya Discover categories (`revision/category/v2/albums`).
const List<XmCategory> kDiscoverCategories = [
  XmCategory(id: 3, zhName: '有声书', enName: 'Audiobooks'),
  XmCategory(id: 12, zhName: '相声评书', enName: 'Crosstalk'),
  XmCategory(id: 9, zhName: '历史', enName: 'History'),
  XmCategory(id: 8, zhName: '商业财经', enName: 'Business'),
  XmCategory(id: 15, zhName: '广播剧', enName: 'Drama'),
  XmCategory(id: 13, zhName: '成长人文', enName: 'Humanities'),
  XmCategory(id: 4, zhName: '娱乐故事', enName: 'Stories'),
  XmCategory(id: 2, zhName: '音乐助眠', enName: 'Sleep & Music'),
  XmCategory(id: 5, zhName: '外语', enName: 'Languages'),
  XmCategory(id: 6, zhName: '儿童', enName: 'Kids'),
];

class XmAlbum {
  const XmAlbum({
    required this.id,
    required this.title,
    this.cover = '',
    this.anchorName = '',
    this.anchorUid = 0,
    this.category = '',
    this.intro = '',
    this.trackCount = 0,
    this.playCount = 0,
    this.isPaid = false,
    this.isFinished = false,
    this.isSubscribed = false,
    this.lastTrackTitle = '',
  });

  final int id;
  final String title;
  final String cover;
  final String anchorName;
  final int anchorUid;
  final String category;
  final String intro;
  final int trackCount;
  final int playCount;
  final bool isPaid;
  final bool isFinished;
  final bool isSubscribed;
  final String lastTrackTitle;

  XmAlbum copyWith({
    String? title,
    String? cover,
    String? anchorName,
    int? anchorUid,
    String? category,
    String? intro,
    int? trackCount,
    int? playCount,
    bool? isPaid,
    bool? isFinished,
    bool? isSubscribed,
    String? lastTrackTitle,
  }) => XmAlbum(
    id: id,
    title: title ?? this.title,
    cover: cover ?? this.cover,
    anchorName: anchorName ?? this.anchorName,
    anchorUid: anchorUid ?? this.anchorUid,
    category: category ?? this.category,
    intro: intro ?? this.intro,
    trackCount: trackCount ?? this.trackCount,
    playCount: playCount ?? this.playCount,
    isPaid: isPaid ?? this.isPaid,
    isFinished: isFinished ?? this.isFinished,
    isSubscribed: isSubscribed ?? this.isSubscribed,
    lastTrackTitle: lastTrackTitle ?? this.lastTrackTitle,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'cover': cover,
    'anchorName': anchorName,
    'anchorUid': anchorUid,
    'category': category,
    'intro': intro,
    'trackCount': trackCount,
    'playCount': playCount,
    'isPaid': isPaid,
    'isFinished': isFinished,
    'isSubscribed': isSubscribed,
    'lastTrackTitle': lastTrackTitle,
  };

  factory XmAlbum.fromJson(Map<String, Object?> json) => XmAlbum(
    id: _asInt(json['id']),
    title: _asString(json['title']),
    cover: _asString(json['cover']),
    anchorName: _asString(json['anchorName']),
    anchorUid: _asInt(json['anchorUid']),
    category: _asString(json['category']),
    intro: _asString(json['intro']),
    trackCount: _asInt(json['trackCount']),
    playCount: _asInt(json['playCount']),
    isPaid: json['isPaid'] == true,
    isFinished: json['isFinished'] == true,
    isSubscribed: json['isSubscribed'] == true,
    lastTrackTitle: _asString(json['lastTrackTitle']),
  );
}

class XmTrack {
  const XmTrack({
    required this.id,
    required this.title,
    this.albumId = 0,
    this.albumTitle = '',
    this.anchorName = '',
    this.cover = '',
    this.durationSec = 0,
    this.orderNo = 0,
    this.playCount = 0,
    this.isPaid = false,
    this.isFree = true,
  });

  final int id;
  final String title;
  final int albumId;
  final String albumTitle;
  final String anchorName;
  final String cover;
  final int durationSec;
  final int orderNo;
  final int playCount;
  final bool isPaid;
  final bool isFree;

  XmTrack copyWith({
    String? title,
    int? albumId,
    String? albumTitle,
    String? anchorName,
    String? cover,
    int? durationSec,
    int? orderNo,
    int? playCount,
    bool? isPaid,
    bool? isFree,
  }) => XmTrack(
    id: id,
    title: title ?? this.title,
    albumId: albumId ?? this.albumId,
    albumTitle: albumTitle ?? this.albumTitle,
    anchorName: anchorName ?? this.anchorName,
    cover: cover ?? this.cover,
    durationSec: durationSec ?? this.durationSec,
    orderNo: orderNo ?? this.orderNo,
    playCount: playCount ?? this.playCount,
    isPaid: isPaid ?? this.isPaid,
    isFree: isFree ?? this.isFree,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'albumId': albumId,
    'albumTitle': albumTitle,
    'anchorName': anchorName,
    'cover': cover,
    'durationSec': durationSec,
    'orderNo': orderNo,
    'playCount': playCount,
    'isPaid': isPaid,
    'isFree': isFree,
  };

  factory XmTrack.fromJson(Map<String, Object?> json) => XmTrack(
    id: _asInt(json['id']),
    title: _asString(json['title']),
    albumId: _asInt(json['albumId']),
    albumTitle: _asString(json['albumTitle']),
    anchorName: _asString(json['anchorName']),
    cover: _asString(json['cover']),
    durationSec: _asInt(json['durationSec']),
    orderNo: _asInt(json['orderNo']),
    playCount: _asInt(json['playCount']),
    isPaid: json['isPaid'] == true,
    isFree: json['isFree'] != false,
  );
}

class XmAnchor {
  const XmAnchor({
    required this.uid,
    required this.nickname,
    this.cover = '',
    this.description = '',
    this.albumCount = 0,
    this.fansCount = 0,
  });

  final int uid;
  final String nickname;
  final String cover;
  final String description;
  final int albumCount;
  final int fansCount;
}

class XmUser {
  const XmUser({
    required this.uid,
    required this.nickname,
    this.isVip = false,
    this.vipExpireMs = 0,
  });

  final int uid;
  final String nickname;
  final bool isVip;
  final int vipExpireMs;

  Map<String, Object?> toJson() => {
    'uid': uid,
    'nickname': nickname,
    'isVip': isVip,
    'vipExpireMs': vipExpireMs,
  };

  factory XmUser.fromJson(Map<String, Object?> json) => XmUser(
    uid: _asInt(json['uid']),
    nickname: _asString(json['nickname']),
    isVip: json['isVip'] == true,
    vipExpireMs: _asInt(json['vipExpireMs']),
  );
}

class XmPlayStream {
  const XmPlayStream({
    required this.url,
    required this.qualityLabel,
    required this.source,
    this.title = '',
    this.durationSec = 0,
  });

  final String url;
  final String qualityLabel;
  final String source;
  final String title;
  final int durationSec;
}

class XmQrSession {
  const XmQrSession({
    required this.qrId,
    required this.imageBase64,
    required this.expiresAtMs,
  });

  final String qrId;
  final String imageBase64;
  final int expiresAtMs;
}

class XmQrPollResult {
  const XmQrPollResult({required this.status, this.cookies = const {}});

  /// `'waiting'`, `'scanned'`, `'expired'`, or `'success'`.
  final String status;
  final Map<String, String> cookies;
}

class XmPagedAlbums {
  const XmPagedAlbums({
    required this.albums,
    required this.page,
    required this.total,
    required this.hasMore,
  });

  final List<XmAlbum> albums;
  final int page;
  final int total;
  final bool hasMore;
}

class XmPagedTracks {
  const XmPagedTracks({
    required this.tracks,
    required this.page,
    required this.total,
    required this.hasMore,
  });

  final List<XmTrack> tracks;
  final int page;
  final int total;
  final bool hasMore;
}

class TrackBookmark {
  const TrackBookmark({
    required this.trackId,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAtMs,
  });

  final int trackId;
  final int positionMs;
  final int durationMs;
  final int updatedAtMs;

  double get progress {
    if (durationMs <= 0) return 0;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  /// Listened to the end (or within the last few seconds).
  bool get finished =>
      durationMs > 0 && positionMs >= durationMs - 8000;

  Map<String, Object?> toJson() => {
    'trackId': trackId,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'updatedAtMs': updatedAtMs,
  };

  factory TrackBookmark.fromJson(Map<String, Object?> json) => TrackBookmark(
    trackId: _asInt(json['trackId']),
    positionMs: _asInt(json['positionMs']),
    durationMs: _asInt(json['durationMs']),
    updatedAtMs: _asInt(json['updatedAtMs']),
  );
}

class ListeningEntry {
  const ListeningEntry({
    required this.album,
    required this.track,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAtMs,
    this.page = 0,
    this.ascending = true,
  });

  final XmAlbum album;
  final XmTrack track;
  final int positionMs;
  final int durationMs;
  final int updatedAtMs;

  /// The album episode page (30 per page) the track was played from; 0 when
  /// unknown (single tracks, or entries saved by 0.1.x).
  final int page;

  /// Whether that page was in ascending (episode 1 first) order.
  final bool ascending;

  /// The page to load to resume [track] in context, or 0 when unknown.
  int get resumePage {
    if (page > 0) return page;
    if (track.orderNo > 0) return (track.orderNo - 1) ~/ kEpisodePageSize + 1;
    return 0;
  }

  double get progress {
    if (durationMs <= 0) return 0;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  Map<String, Object?> toJson() => {
    'album': album.toJson(),
    'track': track.toJson(),
    'positionMs': positionMs,
    'durationMs': durationMs,
    'updatedAtMs': updatedAtMs,
    'page': page,
    'ascending': ascending,
  };

  factory ListeningEntry.fromJson(Map<String, Object?> json) => ListeningEntry(
    album: XmAlbum.fromJson(
      (json['album'] as Map?)?.cast<String, Object?>() ?? const {},
    ),
    track: XmTrack.fromJson(
      (json['track'] as Map?)?.cast<String, Object?>() ?? const {},
    ),
    positionMs: _asInt(json['positionMs']),
    durationMs: _asInt(json['durationMs']),
    updatedAtMs: _asInt(json['updatedAtMs']),
    page: _asInt(json['page']),
    ascending: json['ascending'] != false,
  );
}

/// Number of episodes per album page, used everywhere so page numbers match.
const int kEpisodePageSize = 30;

/// Where an episode list came from, so the player can keep loading the album
/// page by page as episodes finish.
class QueuePage {
  const QueuePage({
    required this.page,
    required this.ascending,
    required this.hasMore,
  });

  final int page;
  final bool ascending;
  final bool hasMore;
}

/// Live search suggestions; accepts Chinese, full pinyin and initials.
class XmSuggestions {
  const XmSuggestions({this.keywords = const [], this.albums = const []});

  final List<String> keywords;
  final List<XmAlbum> albums;

  bool get isEmpty => keywords.isEmpty && albums.isEmpty;
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

String _asString(Object? v) => v == null ? '' : v.toString();

/// Formats play counts like `47.7亿`, `2505万`, or `12.4k`.
String formatPlayCount(int count, {required bool zh}) {
  if (count <= 0) return '';
  if (zh) {
    if (count >= 100000000) {
      return '${(count / 100000000).toStringAsFixed(1)}亿';
    }
    if (count >= 10000) {
      final wan = count / 10000;
      return wan >= 100 ? '${wan.round()}万' : '${wan.toStringAsFixed(1)}万';
    }
    return '$count';
  }
  if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
  if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
  return '$count';
}

/// Formats a [Duration] into `MM:SS` or `H:MM:SS`.
String formatDuration(Duration d) {
  final totalSec = d.inSeconds < 0 ? 0 : d.inSeconds;
  final hours = totalSec ~/ 3600;
  final minutes = (totalSec % 3600) ~/ 60;
  final seconds = totalSec % 60;
  String two(int n) => n < 10 ? '0$n' : '$n';
  if (hours > 0) return '$hours:${two(minutes)}:${two(seconds)}';
  return '${two(minutes)}:${two(seconds)}';
}
