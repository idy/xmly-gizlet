import 'dart:async';

import 'package:flutter/services.dart';

import 'audio_backend.dart';

/// Direct `xyz.luan/audioplayers` channel backend for `gizlet/flutter-pi`.
///
/// Talks straight to flutter-pi's GStreamer `audioplayers` plugin so audio-only
/// M4A/MP3 streams play with zero video texture overhead, hardware/system
/// volume integration, headphone/Bluetooth route switching, and background play.
class GizletAudioBackend implements AudioBackend {
  GizletAudioBackend();

  static const _channel = MethodChannel('xyz.luan/audioplayers');
  static int _nextId = 0;

  final _posController = StreamController<Duration>.broadcast();
  final _durController = StreamController<Duration>.broadcast();
  final _completeController = StreamController<void>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  String? _playerId;
  StreamSubscription<Object?>? _events;
  bool _disposed = false;
  bool _seekReady = false;

  @override
  Stream<Duration> get onPosition => _posController.stream;

  @override
  Stream<Duration> get onDuration => _durController.stream;

  @override
  Stream<void> get onComplete => _completeController.stream;

  @override
  Stream<String> get onError => _errorController.stream;

  Map<String, Object?> _args([Map<String, Object?> extra = const {}]) => {
    'playerId': _playerId,
    ...extra,
  };

  Future<void> _releaseCurrent() async {
    final sub = _events;
    _events = null;
    await sub?.cancel();
    final id = _playerId;
    _playerId = null;
    _seekReady = false;
    if (id != null) {
      try {
        await _channel.invokeMethod<void>('dispose', {'playerId': id});
      } catch (_) {}
    }
  }

  @override
  Future<void> playUrl(
    String url, {
    Duration startPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    if (_disposed) return;
    await _releaseCurrent();

    final id = 'xmly-${_nextId++}';
    _playerId = id;
    _seekReady = false;
    final prepared = Completer<void>();
    final seekReady = Completer<void>();

    await _channel.invokeMethod<void>('create', {'playerId': id});
    _events = EventChannel('xyz.luan/audioplayers/events/$id')
        .receiveBroadcastStream()
        .listen(
          (event) {
            if (_playerId != id || event is! Map) return;
            final name = event['event'];
            final value = event['value'];
            switch (name) {
              case 'audio.onPrepared':
                if (value == true && !prepared.isCompleted) {
                  prepared.complete();
                }
              case 'audio.onSeekComplete':
                _seekReady = true;
                if (!seekReady.isCompleted) seekReady.complete();
              case 'audio.onCurrentPosition':
                if (value is num && value >= 0) {
                  _posController.add(Duration(milliseconds: value.toInt()));
                }
              case 'audio.onDuration':
                if (value is num && value > 0) {
                  _durController.add(Duration(milliseconds: value.toInt()));
                }
              case 'audio.onComplete':
                _completeController.add(null);
            }
          },
          onError: (Object error) {
            if (_playerId != id) return;
            final message = error is PlatformException
                ? (error.message ?? error.code)
                : error.toString();
            if (!prepared.isCompleted) {
              prepared.completeError(error);
            } else {
              _errorController.add(message);
            }
          },
        );

    await _channel.invokeMethod<void>(
      'setSourceUrl',
      _args({'url': url, 'isLocal': false}),
    );
    await _channel.invokeMethod<void>('resume', _args());
    await prepared.future.timeout(const Duration(seconds: 20));
    if (_playerId != id || _disposed) return;

    // Query initial duration immediately after prepare.
    try {
      final durMs = await _channel.invokeMethod<int>('getDuration', _args());
      if (durMs != null && durMs > 0) {
        _durController.add(Duration(milliseconds: durMs));
      }
    } catch (_) {}

    // Wait briefly for GStreamer ASYNC_DONE so seek/rate changes aren't dropped.
    if (!_seekReady) {
      await seekReady.future.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
    }
    if (_playerId != id || _disposed) return;

    if (startPosition > const Duration(seconds: 1)) {
      await seek(startPosition);
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    if ((speed - 1.0).abs() > 0.01 && _playerId == id && !_disposed) {
      await setSpeed(speed);
    }
  }

  @override
  Future<void> pause() async {
    if (_playerId == null) return;
    await _channel.invokeMethod<void>('pause', _args());
  }

  @override
  Future<void> resume() async {
    if (_playerId == null) return;
    await _channel.invokeMethod<void>('resume', _args());
  }

  @override
  Future<void> stop() async {
    await _releaseCurrent();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_playerId == null) return;
    final ms = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    await _channel.invokeMethod<void>('seek', _args({'position': ms}));
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_playerId == null) return;
    await _channel.invokeMethod<void>(
      'setPlaybackRate',
      _args({'playbackRate': speed}),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _releaseCurrent();
    await _posController.close();
    await _durController.close();
    await _completeController.close();
    await _errorController.close();
  }
}
