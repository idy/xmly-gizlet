/// Platform audio backend abstraction:
/// - Gizlet OS uses `GizletAudioBackend` (`xyz.luan/audioplayers` on flutter-pi)
/// - macOS / desktop Linux uses `DesktopAudioBackend` (`video_player`)
/// - Widget tests can inject a lightweight fake backend.
abstract class AudioBackend {
  Stream<Duration> get onPosition;
  Stream<Duration> get onDuration;
  Stream<void> get onComplete;
  Stream<String> get onError;

  Future<void> playUrl(
    String url, {
    Duration startPosition = Duration.zero,
    double speed = 1.0,
  });

  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> dispose();
}
