import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_gizlet/media.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import 'api/xm_client.dart';
import 'audio/audio_backend.dart';
import 'audio/media_session_bridge.dart';
import 'audio/player_controller.dart';
import 'desktop_input.dart';
import 'environment.dart';
import 'models/models.dart';
import 'storage/app_store.dart';
import 'ui/shell.dart';
import 'ui/strings.dart';
import 'ui/theme.dart';

/// Root widget for Ximalaya FM (`dev.idy.xmly`).
///
/// Adapts cleanly to 640×480 (R36S), 1024×768 (R36MAX2), and resized desktop
/// windows, routes all gamepad/keyboard input through [GizletInputScope], and
/// connects playback to [GizletMediaSession] for Gizlet OS background audio.
class XmlyGizletApp extends StatefulWidget {
  const XmlyGizletApp({
    super.key,
    this.client,
    this.store,
    this.backend,
    this.input,
    this.mediaSession,
    this.strings,
    this.initialTab = 0,
    this.initialFeatured,
    this.initialSubscriptions,
    this.initialAlbumOverlay,
    this.initialAlbumTracks,
    this.startInPlayer = false,
  });

  final XmClient? client;
  final AppStore? store;
  final AudioBackend? backend;
  final GizletInput? input;
  final GizletMediaSession? mediaSession;
  final XmStrings? strings;
  final int initialTab;
  final List<XmAlbum>? initialFeatured;
  final List<XmAlbum>? initialSubscriptions;
  final XmAlbum? initialAlbumOverlay;
  final List<XmTrack>? initialAlbumTracks;
  final bool startInPlayer;

  @override
  State<XmlyGizletApp> createState() => _XmlyGizletAppState();
}

class _XmlyGizletAppState extends State<XmlyGizletApp>
    with WidgetsBindingObserver {
  StreamSubscription<ProcessSignal>? _sigterm;
  late final bool _ownsClient = widget.client == null;
  late final bool _ownsStore = widget.store == null;
  late final XmClient _client = widget.client ?? XmClient();
  late final AppStore _store = widget.store ?? AppStore();
  late final XmStrings _strings = widget.strings ?? XmStrings.fromEnvironment();
  late final XmPlayerController _player = XmPlayerController(
    client: _client,
    store: _store,
    backend: widget.backend,
  );
  late final XmMediaSessionBridge _mediaBridge = XmMediaSessionBridge(
    player: _player,
    store: _store,
    queueHeading: () => _strings.queueTitle,
    session: widget.mediaSession,
  );

  DesktopGizletInput? _desktopInput;
  late final GizletInput _input = _resolveInput();
  bool _ready = false;

  GizletInput _resolveInput() {
    if (widget.input != null) return widget.input!;
    if (hasGizletInput()) return GizletInput.instance;
    final desktop = DesktopGizletInput();
    _desktopInput = desktop;
    return desktop.input;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Gizlet OS ends an app with SIGTERM (then SIGKILL after 3 s): when a
    // background app is replaced, after 10 idle minutes, or on Quit. Save the
    // listening position first so the next launch resumes to the second.
    if (isGizletDevice()) {
      try {
        _sigterm = ProcessSignal.sigterm.watch().listen((_) async {
          try {
            await _player.persistNow().timeout(const Duration(seconds: 1));
            await _store.flush().timeout(const Duration(seconds: 1));
          } catch (_) {}
          exit(0);
        });
      } catch (_) {
        // Signals unsupported on this platform.
      }
    }
    if (_store.loaded) {
      _ready = true;
      _player.syncInitialSpeed();
      _mediaBridge.start();
    } else {
      _init();
    }
  }

  Future<void> _init() async {
    await _store.load();
    if (!mounted) return;
    _player.syncInitialSpeed();
    _mediaBridge.start();
    setState(() => _ready = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_player.persistNow());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sigterm?.cancel();
    _desktopInput?.dispose();
    _mediaBridge.dispose();
    _player.dispose();
    if (_ownsStore) _store.dispose();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: _strings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: xmTheme(),
      shortcuts: const <ShortcutActivator, Intent>{},
      home: GizletInputScope(
        input: _input,
        child: Scaffold(
          backgroundColor: XmPalette.bg,
          body: !_ready
              ? const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: XmPalette.coral,
                  ),
                )
              : XmShell(
                  client: _client,
                  store: _store,
                  player: _player,
                  strings: _strings,
                  initialTab: widget.initialTab,
                  initialFeatured: widget.initialFeatured,
                  initialSubscriptions: widget.initialSubscriptions,
                  initialAlbumOverlay: widget.initialAlbumOverlay,
                  initialAlbumTracks: widget.initialAlbumTracks,
                  startInPlayer: widget.startInPlayer,
                ),
        ),
      ),
    );
  }
}
