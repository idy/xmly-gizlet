import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import '../api/xm_client.dart';
import '../models/models.dart';
import '../storage/app_store.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Full-screen QR code sign-in overlay using `passport.ximalaya.com/web/qrCode`.
class QrLoginDialog extends StatefulWidget {
  const QrLoginDialog({
    super.key,
    required this.client,
    required this.store,
    required this.strings,
    required this.onSignedIn,
    required this.onClose,
  });

  final XmClient client;
  final AppStore store;
  final XmStrings strings;
  final VoidCallback onSignedIn;
  final VoidCallback onClose;

  @override
  State<QrLoginDialog> createState() => _QrLoginDialogState();
}

class _QrLoginDialogState extends State<QrLoginDialog> {
  XmQrSession? _session;
  Uint8List? _qrBytes;
  String _status = 'loading';
  String? _error;
  Timer? _pollTimer;
  Timer? _countdownTimer;
  int _secondsLeft = 180;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _generate();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _generate() async {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    setState(() {
      _status = 'loading';
      _error = null;
      _qrBytes = null;
      _session = null;
    });
    try {
      final session = await widget.client.qrCreate();
      if (!mounted) return;
      final bytes = base64Decode(session.imageBase64);
      setState(() {
        _session = session;
        _qrBytes = bytes;
        _status = 'waiting';
        _secondsLeft = 180;
      });
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_secondsLeft <= 1) {
          _pollTimer?.cancel();
          _countdownTimer?.cancel();
          setState(() {
            _secondsLeft = 0;
            _status = 'expired';
          });
        } else {
          setState(() => _secondsLeft--);
        }
      });
      _pollTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _poll(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'error';
        _error = e.toString();
      });
    }
  }

  Future<void> _poll() async {
    final session = _session;
    if (session == null || _checking || !mounted) return;
    _checking = true;
    try {
      final res = await widget.client.qrCheck(session.qrId);
      if (!mounted) return;
      if (res.status == 'success') {
        _pollTimer?.cancel();
        _countdownTimer?.cancel();
        final cookie = XmClient.joinCookies(res.cookies);
        final user = await widget.client.getCurrentUser(cookie);
        await widget.store.saveAuth(res.cookies, user);
        if (!mounted) return;
        setState(() => _status = 'success');
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (mounted) widget.onSignedIn();
      } else if (res.status == 'expired') {
        _pollTimer?.cancel();
        _countdownTimer?.cancel();
        setState(() => _status = 'expired');
      } else if (res.status == 'scanned') {
        setState(() => _status = 'scanned');
      }
    } catch (_) {
      // Transient polling errors are retried on the next tick.
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final statusText = switch (_status) {
      'loading' => s.loading,
      'scanned' => s.qrScanned,
      'expired' => s.qrExpired,
      'success' => s.qrSuccess,
      'error' => _error ?? s.networkError,
      _ => '${s.qrWaiting} (${_secondsLeft}s)',
    };
    final statusColor = switch (_status) {
      'success' => XmPalette.jade,
      'scanned' => XmPalette.amber,
      'expired' || 'error' => XmPalette.danger,
      _ => XmPalette.inkSub,
    };

    return Actions(
      actions: <Type, Action<Intent>>{
        GizletButtonIntent: CallbackAction<GizletButtonIntent>(
          onInvoke: (intent) {
            if (intent.button == GizletButton.b) {
              widget.onClose();
              return null;
            }
            if (intent.button == GizletButton.x) {
              _generate();
              return null;
            }
            return null;
          },
        ),
      },
      child: FocusScope(
        autofocus: true,
        child: Container(
          color: XmPalette.bg,
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: XmPalette.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: XmPalette.outlineBright, width: 1),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 176,
                      height: 176,
                      color: Colors.white,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(6),
                      child: _qrBytes != null
                          ? Image.memory(
                              _qrBytes!,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            )
                          : const SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: XmPalette.coral,
                              ),
                            ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.qrLoginTitle,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: XmPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            s.qrLoginTip,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: XmPalette.inkSub,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: statusColor,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              HandheldFocusCard(
                                autofocus: true,
                                onActivate: _generate,
                                color: XmPalette.coralTint,
                                focusColor: XmPalette.coral,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Text(
                                  s.refreshQr,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: XmPalette.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              HandheldFocusCard(
                                onActivate: widget.onClose,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Text(
                                  s.close,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: XmPalette.inkSub,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
