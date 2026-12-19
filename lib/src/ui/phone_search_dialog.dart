import 'package:flutter/material.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import '../companion/phone_companion.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Displays a crisp QR code + LAN URL for the embedded [PhoneCompanionServer]
/// so users can search Ximalaya with their phone's Chinese keyboard.
class PhoneSearchDialog extends StatefulWidget {
  const PhoneSearchDialog({
    super.key,
    required this.companion,
    required this.strings,
    required this.onClose,
  });

  final PhoneCompanionServer companion;
  final XmStrings strings;
  final VoidCallback onClose;

  @override
  State<PhoneSearchDialog> createState() => _PhoneSearchDialogState();
}

class _PhoneSearchDialogState extends State<PhoneSearchDialog> {
  String? _url;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final url = await widget.companion.start();
    if (!mounted) return;
    setState(() {
      _url = url;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return Actions(
      actions: <Type, Action<Intent>>{
        GizletButtonIntent: CallbackAction<GizletButtonIntent>(
          onInvoke: (intent) {
            if (intent.button == GizletButton.b) {
              widget.onClose();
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
                    if (_loading)
                      const SizedBox(
                        width: 170,
                        height: 170,
                        child: Center(
                          child: CircularProgressIndicator(
                            color: XmPalette.coral,
                            strokeWidth: 2.5,
                          ),
                        ),
                      )
                    else if (_url != null)
                      QrMatrixView(data: _url!, size: 170)
                    else
                      Container(
                        width: 170,
                        height: 170,
                        color: XmPalette.rail,
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.wifi_off,
                          size: 42,
                          color: XmPalette.inkMuted,
                        ),
                      ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.phoneSearchTitle,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: XmPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _url != null ? s.phoneSearchTip : s.phoneSearchOffline,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: XmPalette.inkSub,
                              height: 1.45,
                            ),
                          ),
                          if (_url != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: XmPalette.rail,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: XmPalette.outline),
                              ),
                              child: Text(
                                _url!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: XmPalette.amber,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          HandheldFocusCard(
                            autofocus: true,
                            onActivate: widget.onClose,
                            color: XmPalette.coralTint,
                            focusColor: XmPalette.coral,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              s.close,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: XmPalette.ink,
                              ),
                            ),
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
