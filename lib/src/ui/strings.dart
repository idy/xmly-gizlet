import '../audio/player_controller.dart';
import '../environment.dart';

/// Bilingual UI strings following `GIZLET_LANG` (defaults to Simplified Chinese
/// unless an explicit non-Chinese `GIZLET_LANG` is configured).
class XmStrings {
  const XmStrings({required this.zh});

  factory XmStrings.fromEnvironment() {
    final env = gizletLanguage();
    if (env != null && env.isNotEmpty) {
      final lower = env.toLowerCase();
      return XmStrings(zh: lower.startsWith('zh'));
    }
    return const XmStrings(zh: true);
  }

  final bool zh;

  String get appTitle => zh ? '喜马拉雅 FM' : 'Ximalaya FM';
  String get tabHome => zh ? '首页' : 'Home';
  String get tabDiscover => zh ? '发现' : 'Discover';
  String get tabSearch => zh ? '搜索' : 'Search';
  String get tabLibrary => zh ? '我的' : 'Library';

  String get continueListening => zh ? '继续收听' : 'Continue Listening';
  String get resumeNow => zh ? '立即续播' : 'Resume';
  String get startListening => zh ? '开始收听' : 'Play Now';
  String get recentAlbums => zh ? '最近收听' : 'Recently Played';
  String get mySubscriptions => zh ? '我的订阅' : 'Subscriptions';
  String get featuredPicks => zh ? '今日精选' : 'Featured Picks';
  String get welcomeTitle => zh ? '把好声音装进口袋' : 'Pocket Audio Studio';
  String get welcomeSubtitle => zh
      ? '扫码登录同步你的喜马拉雅订阅与 VIP，或先逛逛今日精选好书。'
      : 'Sign in with QR to sync your subscriptions and VIP, or browse featured audiobooks.';
  String get openQrLogin => zh ? '手机扫码登录' : 'QR Sign In';
  String get openDiscover => zh ? '去发现好书' : 'Explore Now';

  String get sortHot => zh ? '最热' : 'Popular';
  String get sortNewest => zh ? '最新' : 'Newest';
  String get loadMore => zh ? '加载更多' : 'Load More';
  String get retry => zh ? '重试' : 'Retry';
  String get loading => zh ? '加载中…' : 'Loading…';
  String get emptyList => zh ? '暂时没有内容' : 'Nothing here yet';
  String get networkError => zh ? '网络加载失败，请检查 Wi-Fi 后重试' : 'Network error. Check Wi-Fi and retry.';

  String get searchPlaceholder => zh ? '输入关键词搜专辑或声音…' : 'Search albums or episodes…';
  String get searchBtn => zh ? '搜索' : 'Search';
  String get searchAlbums => zh ? '专辑' : 'Albums';
  String get searchTracks => zh ? '声音' : 'Tracks';
  String get phoneSearch => zh ? '手机扫码搜书' : 'Phone Search';
  String get keyboardToggle => zh ? '屏幕键盘' : 'Keyboard';
  String get hotKeywords => zh ? '热门搜索' : 'Trending';
  String get recentSearches => zh ? '搜索历史' : 'Recent';
  String get clearHistory => zh ? '清空' : 'Clear';

  String get likedTracks => zh ? '喜欢的声音' : 'Liked';
  String get followedAnchors => zh ? '关注的主播' : 'Anchors';
  String get localBookmarks => zh ? '本地收藏' : 'Saved';
  String get signOut => zh ? '退出登录' : 'Sign Out';
  String get refresh => zh ? '刷新' : 'Refresh';
  String get vipBadge => 'VIP';
  String get freeBadge => zh ? '免费' : 'FREE';
  String get notSignedIn => zh ? '未登录喜马拉雅账号' : 'Not signed in';
  String get signInHint => zh
      ? '用手机喜马拉雅 App 扫码，即可同步「我的订阅」「喜欢的声音」并畅听已购 / VIP 内容。'
      : 'Scan with the Ximalaya app to sync subscriptions, liked tracks, and VIP/purchased access.';

  String get episodes => zh ? '集' : 'eps';
  String get subscribe => zh ? '订阅专辑' : 'Subscribe';
  String get subscribed => zh ? '已订阅' : 'Subscribed';
  String get saveLocal => zh ? '加入收藏' : 'Save';
  String get savedLocal => zh ? '已收藏' : 'Saved';
  String get orderAsc => zh ? '正序' : 'Asc';
  String get orderDesc => zh ? '倒序' : 'Desc';
  String get prevPage => zh ? '上一页' : 'Prev';
  String get nextPage => zh ? '下一页' : 'Next';
  String get noIntro => zh ? '暂无简介' : 'No description available.';

  String get nowPlaying => zh ? '正在播放' : 'Now Playing';
  String get queueTitle => zh ? '播放队列' : 'Episode Queue';
  String get buffering => zh ? '缓冲中…' : 'Buffering…';
  String get paused => zh ? '已暂停' : 'Paused';
  String get speedLabel => zh ? '倍速' : 'Speed';
  String get sleepLabel => zh ? '定时' : 'Sleep';
  String get needAuthHint => zh
      ? '本集需要登录喜马拉雅账号或 VIP/已购权限，请前往「我的」扫码登录。'
      : 'This episode requires sign-in or VIP/purchased access. Sign in from Library.';

  String sleepModeText(SleepTimerMode mode, Duration? remaining) {
    if (remaining != null) {
      final mins = remaining.inMinutes;
      final secs = remaining.inSeconds % 60;
      return '$mins:${secs.toString().padLeft(2, '0')}';
    }
    return switch (mode) {
      SleepTimerMode.off => zh ? '关闭' : 'Off',
      SleepTimerMode.endOfEpisode => zh ? '播完本集' : 'End of Ep',
      SleepTimerMode.min15 => zh ? '15分钟' : '15m',
      SleepTimerMode.min30 => zh ? '30分钟' : '30m',
      SleepTimerMode.min60 => zh ? '60分钟' : '60m',
    };
  }

  String get qrLoginTitle => zh ? '喜马拉雅 App 扫码登录' : 'Scan with Ximalaya App';
  String get qrLoginTip => zh
      ? '打开手机「喜马拉雅」App → 扫一扫，确认登录即可同步订阅与 VIP 权益。'
      : 'Open Ximalaya on your phone, scan this QR code, and confirm sign-in.';
  String get qrWaiting => zh ? '等待扫码…' : 'Waiting for scan…';
  String get qrScanned => zh ? '已扫码，请在手机上点确认' : 'Scanned — confirm on phone';
  String get qrExpired => zh ? '二维码已过期，按 A 刷新' : 'QR expired — press A to refresh';
  String get qrSuccess => zh ? '登录成功！' : 'Signed in!';
  String get refreshQr => zh ? '刷新二维码' : 'Refresh QR';

  String get phoneSearchTitle => zh ? '手机扫码搜书' : 'Phone-Assisted Search';
  String get phoneSearchTip => zh
      ? '确保手机与掌机在同一 Wi-Fi 下，用微信或相机扫码，在手机上打中文搜专辑，一点即可在掌机播放。'
      : 'On the same Wi-Fi, scan with your phone to search with your phone keyboard and play on Gizlet.';
  String get phoneSearchOffline => zh
      ? '未能启动局域网服务，请确认 Wi-Fi 已连接。'
      : 'Could not start local server. Check your Wi-Fi connection.';
  String get close => zh ? '返回' : 'Close';

  String get anchorAlbumsTitle => zh ? '主播全部专辑' : 'Anchor Albums';

  String episodeNo(int n) => zh ? '第 $n 集' : 'Ep $n';
  String get vipAlbumHint => zh
      ? 'VIP / 付费专辑：未登录只能听免费集。在「我的」扫码登录后按你的账号权限播放。'
      : 'VIP / paid album: only free episodes play until you sign in from Library.';
  String get suggestionsTitle => zh ? '联想' : 'Suggestions';
  String get pinyinHint => zh
      ? '可以直接打拼音或首字母：santi → 三体，gdg → 郭德纲'
      : 'Type pinyin or initials: santi → 三体, gdg → 郭德纲';
  String get historyTitle => zh ? '收听历史' : 'History';
  String get removeFromHistory => zh ? '从历史中移除' : 'Remove from history';
  String get finishedLabel => zh ? '已听完' : 'Finished';
  String get offlineBanner => zh
      ? '网络不可用，已显示本地记录。连上 Wi-Fi 后按 A 重试。'
      : 'Offline. Showing what is saved on this device. Press A to retry.';
  String get signedInToast => zh ? '登录成功，已同步你的订阅' : 'Signed in. Subscriptions synced.';
  String get sessionExpired => zh ? '登录已过期，请重新扫码' : 'Session expired. Sign in again.';
  String get hintJump10 => zh ? '±10 页' : '±10 pages';
  String get hintSort => zh ? '排序' : 'Sort';
  String get hintDelete => zh ? '删除' : 'Delete';

  String get hintMove => zh ? '移动' : 'Move';
  String get hintSelect => zh ? '确认' : 'Open';
  String get hintBack => zh ? '返回' : 'Back';
  String get hintTabs => zh ? '切页' : 'Tabs';
  String get hintPlayPause => zh ? '播/停' : 'Play';
  String get hintPlayer => zh ? '播放页' : 'Player';
  String get hintSeek => zh ? '快退/快进' : 'Seek';
  String get hintPrevNext => zh ? '上/下集' : 'Prev/Next';
  String get hintQueue => zh ? '队列' : 'Queue';
}
