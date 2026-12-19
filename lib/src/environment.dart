import 'dart:io';

/// Returns the device language from `GIZLET_LANG`, if set.
String? gizletLanguage() {
  final lang = Platform.environment['GIZLET_LANG'];
  if (lang == null || lang.trim().isEmpty) return null;
  return lang.trim();
}

/// True when running under Gizlet OS (ARM64 Linux with `GIZLET_APP_DIR`).
bool isGizletDevice() =>
    Platform.isLinux &&
    (Platform.environment['GIZLET_APP_DIR']?.isNotEmpty ?? false);

/// True when `flutter-pi`'s `gizlet/input` channel is active.
bool hasGizletInput() => isGizletDevice();

/// Resolves the persistent save directory for this app.
String resolveSaveDir() {
  final env = Platform.environment;
  final gizlet = env['GIZLET_SAVE_DIR'];
  if (gizlet != null && gizlet.isNotEmpty) return gizlet;
  final home = env['HOME'] ?? Directory.systemTemp.path;
  if (Platform.isMacOS) {
    return '$home/Library/Application Support/dev.idy.xmly';
  }
  final data = env['XDG_DATA_HOME'];
  final base = (data != null && data.isNotEmpty) ? data : '$home/.local/share';
  return '$base/dev.idy.xmly';
}
