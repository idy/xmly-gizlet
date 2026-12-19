import 'dart:async';

import 'package:video_player/video_player.dart';

import 'audio_backend.dart';

/// Desktop audio playback backend powered by `video_player` (AVFoundation on
/// macOS). Used during local desktop development & testing.
class DesktopAudioBackend implements AudioBackend {
  final _posController = StreamController<Duration>.broadcast();
  final _durController = StreamController<Duration>.broadcast();
  final _completeController = StreamController<void>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  VideoPlayerController? _controller;
  Timer? _pollTimer;
  bool _disposed = false;
  bool _completedEmitted = false;
  int _generation = 0;

  @override
  Stream<Duration> get onPosition => _posController.stream;

  @override
  Stream<Duration> get onDuration => _durController.stream;

  @override
  Stream<void> get onComplete => _completeController.stream;

  @override
  Stream<String> get onError => _errorController.stream;

  Future<void> _releaseCurrent() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    final prev = _controller;
    _controller = null;
    if (prev != null) {
      prev.removeListener(_onValue);
      await prev.dispose();
    }
  }

  @override
  Future<void> playUrl(
    String url, {
    Duration startPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    if (_disposed) return;
    final gen = ++_generation;
    _completedEmitted = false;
    await _releaseCurrent();

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(url),
      videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
    );
    _controller = controller;
    await controller.initialize().timeout(const Duration(seconds: 20));
    if (gen != _generation || _disposed) {
      await controller.dispose();
      return;
    }
    controller.addListener(_onValue);
    final dur = controller.value.duration;
    if (dur > Duration.zero) {
      _durController.add(dur);
    }
    if (startPosition > const Duration(seconds: 1) &&
        (dur == Duration.zero || startPosition < dur)) {
      await controller.seekTo(startPosition);
    }
    if ((speed - 1.0).abs() > 0.01) {
      await controller.setPlaybackSpeed(speed);
    }
    await controller.play();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final c = _controller;
      if (c == null || !c.value.isInitialized) return;
      _posController.add(c.value.position);
      if (c.value.duration > Duration.zero) {
        _durController.add(c.value.duration);
      }
      if (!_completedEmitted &&
          c.value.duration > const Duration(seconds: 1) &&
          !c.value.isPlaying &&
          c.value.position >= c.value.duration - const Duration(milliseconds: 400)) {
        _completedEmitted = true;
        _completeController.add(null);
      }
    });
  }

  void _onValue() {
    final v = _controller?.value;
    if (v == null) return;
    if (v.hasError) {
      _errorController.add(v.errorDescription ?? 'Playback error');
    }
  }

  @override
  Future<void> pause() async {
    await _controller?.pause();
  }

  @override
  Future<void> resume() async {
    _completedEmitted = false;
    await _controller?.play();
  }

  @override
  Future<void> stop() async {
    _generation++;
    await _releaseCurrent();
  }

  @override
  Future<void> seek(Duration position) async {
    _completedEmitted = false;
    final clamped = position < Duration.zero ? Duration.zero : position;
    await _controller?.seekTo(clamped);
    _posController.add(clamped);
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _controller?.setPlaybackSpeed(speed);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    await _releaseCurrent();
    await _posController.close();
    await _durController.close();
    await _completeController.close();
    await _errorController.close();
  }
}
