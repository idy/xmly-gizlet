import 'package:flutter/material.dart';
import 'package:gizlet_device_input/gizlet_device_input.dart';

import '../audio/player_controller.dart';
import '../models/models.dart';
import 'handheld.dart';
import 'strings.dart';
import 'theme.dart';

/// Full-screen Warm Midnight Studio Now Playing experience.
///
/// Direct handheld shortcuts:
/// - `A`: Play / Pause (when queue drawer is closed)
/// - `Left` / `Right`: Seek `-15s` / `+30s`
/// - `L1` / `R1`: Previous / Next episode
/// - `X`: Cycle speed (`0.75×`–`2.0×`)
/// - `Select`: Cycle sleep timer
/// - `Y` / `Start`: Toggle right-side episode queue panel
/// - `B`: Return to browsing (audio continues playing)
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.player,
    required this.strings,
    required this.onBack,
    required this.onOpenQrLogin,
  });

  final XmPlayerController player;
  final XmStrings strings;
  final VoidCallback onBack;
  final VoidCallback onOpenQrLogin;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  bool _showQueue = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.player,
      builder: (context, _) {
        final s = widget.strings;
        final p = widget.player;
        final album = p.album;
        final track = p.track;
        final width = MediaQuery.sizeOf(context).width;
        final coverSize = width >= 900 ? 250.0 : 176.0;
        final remaining = p.duration > p.position
            ? p.duration - p.position
            : Duration.zero;
        final needAuth = p.phase == PlaybackPhase.error && p.errorCode == 'need_auth';

        return Actions(
          actions: <Type, Action<Intent>>{
            GizletButtonIntent: CallbackAction<GizletButtonIntent>(
              onInvoke: (intent) {
                switch (intent.button) {
                  case GizletButton.b:
                    if (_showQueue) {
                      setState(() => _showQueue = false);
                    } else {
                      widget.onBack();
                    }
                  case GizletButton.y || GizletButton.start:
                    setState(() => _showQueue = !_showQueue);
                  case GizletButton.x:
                    p.cycleSpeed();
                  case GizletButton.select:
                    p.cycleSleepTimer();
                  case GizletButton.l1:
                    p.previousEpisode();
                  case GizletButton.r1:
                    p.nextEpisode();
                  case GizletButton.left:
                    if (!_showQueue) {
                      p.skipRelative(const Duration(seconds: -15));
                    } else {
                      return null;
                    }
                  case GizletButton.right:
                    if (!_showQueue) {
                      p.skipRelative(const Duration(seconds: 30));
                    } else {
                      return null;
                    }
                  case GizletButton.a:
                    if (!_showQueue) {
                      if (needAuth) {
                        widget.onOpenQrLogin();
                      } else {
                        p.togglePlayPause();
                      }
                    } else {
                      return null;
                    }
                  default:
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
              child: Column(
                children: [
                  // Top studio status bar
                  Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: const BoxDecoration(
                      color: XmPalette.rail,
                      border: Border(bottom: BorderSide(color: XmPalette.outline)),
                    ),
                    child: Row(
                      children: [
                        EqualizerBars(active: p.isPlaying, height: 12),
                        const SizedBox(width: 8),
                        Text(
                          s.nowPlaying,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: XmPalette.ink,
                          ),
                        ),
                        if (p.qualityLabel.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          StatusTag(
                            p.qualityLabel,
                            color: XmPalette.jade,
                            background: XmPalette.jadeTint,
                          ),
                        ],
                        const Spacer(),
                        if (p.sleepMode != SleepTimerMode.off) ...[
                          StatusTag(
                            '${s.sleepLabel} ${s.sleepModeText(p.sleepMode, p.sleepRemaining)}',
                            color: XmPalette.amber,
                            background: XmPalette.amberTint,
                          ),
                          const SizedBox(width: 8),
                        ],
                        StatusTag(
                          '${p.speed}×',
                          color: XmPalette.coral,
                          background: XmPalette.coralTint,
                        ),
                      ],
                    ),
                  ),
                  // Main studio stage
                  Expanded(
                    child: _showQueue
                        ? _buildQueueView(p, s)
                        : Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: width >= 900 ? 36 : 20,
                              vertical: 16,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                // Studio cover frame
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: XmPalette.card,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: p.isPlaying
                                          ? XmPalette.coral.withValues(alpha: 0.7)
                                          : XmPalette.outlineBright,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CoverArt(
                                        url: (track?.cover.isNotEmpty ?? false)
                                            ? track!.cover
                                            : (album?.cover ?? ''),
                                        title: (album?.title.isNotEmpty ?? false)
                                            ? album!.title
                                            : (track?.title ?? 'FM'),
                                        size: coverSize,
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: p.isPlaying
                                                  ? XmPalette.jade
                                                  : (p.phase == PlaybackPhase.error
                                                      ? XmPalette.danger
                                                      : XmPalette.amber),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            p.isLoading
                                                ? s.buffering
                                                : (p.isPlaying
                                                    ? (s.zh ? '后台播放就绪' : 'Background Ready')
                                                    : (p.isPaused
                                                        ? s.paused
                                                        : (s.zh ? '待播放' : 'Idle'))),
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: XmPalette.inkSub,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: width >= 900 ? 30 : 18),
                                // Right info & transport
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track?.title ?? s.emptyList,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: width >= 900 ? 22 : 16.5,
                                          fontWeight: FontWeight.w700,
                                          color: XmPalette.ink,
                                          height: 1.3,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        [
                                          if (album != null && album.title.isNotEmpty)
                                            album.title,
                                          if (album != null &&
                                              album.anchorName.isNotEmpty)
                                            album.anchorName,
                                          if (p.queue.length > 1)
                                            '${p.queueIndex + 1} / ${p.queue.length}',
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: XmPalette.inkSub,
                                        ),
                                      ),
                                      if (p.phase == PlaybackPhase.error) ...[
                                        const SizedBox(height: 12),
                                        Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: XmPalette.coralTint,
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: XmPalette.coral,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  needAuth
                                                      ? s.needAuthHint
                                                      : (p.errorMessage ?? s.networkError),
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: XmPalette.ink,
                                                  ),
                                                ),
                                              ),
                                              if (needAuth) ...[
                                                const SizedBox(width: 8),
                                                HandheldFocusCard(
                                                  onActivate: widget.onOpenQrLogin,
                                                  color: XmPalette.coral,
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 6,
                                                  ),
                                                  child: Text(
                                                    s.openQrLogin,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 20),
                                      // Timeline bar
                                      Container(
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: XmPalette.outline,
                                          borderRadius: BorderRadius.circular(3),
                                        ),
                                        alignment: Alignment.centerLeft,
                                        child: FractionallySizedBox(
                                          widthFactor: p.progress,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: XmPalette.coral,
                                              borderRadius: BorderRadius.circular(3),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Text(
                                            formatDuration(p.position),
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: XmPalette.ink,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(
                                            p.duration > Duration.zero
                                                ? '-${formatDuration(remaining)}  /  ${formatDuration(p.duration)}'
                                                : '--:--',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: XmPalette.inkSub,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 18),
                                      // Tactile Transport Row (clickable on desktop too)
                                      Row(
                                        children: [
                                          _TransportButton(
                                            label: '-15s',
                                            icon: Icons.replay_10,
                                            onTap: () => p.skipRelative(
                                              const Duration(seconds: -15),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          _TransportButton(
                                            label: 'L',
                                            icon: Icons.skip_previous,
                                            enabled: p.hasPrevious,
                                            onTap: p.previousEpisode,
                                          ),
                                          const SizedBox(width: 8),
                                          HandheldFocusCard(
                                            autofocus: true,
                                            onActivate: p.togglePlayPause,
                                            color: XmPalette.coral,
                                            focusColor: const Color(0xFFFF7A5C),
                                            borderColor: Colors.white,
                                            unfocusedBorderColor: Colors.transparent,
                                            radius: 10,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 10,
                                            ),
                                            child: p.isLoading
                                                ? const SizedBox(
                                                    width: 20,
                                                    height: 20,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  )
                                                : Icon(
                                                    p.isPlaying
                                                        ? Icons.pause
                                                        : Icons.play_arrow,
                                                    size: 22,
                                                    color: Colors.white,
                                                  ),
                                          ),
                                          const SizedBox(width: 8),
                                          _TransportButton(
                                            label: 'R',
                                            icon: Icons.skip_next,
                                            enabled: p.hasNext,
                                            onTap: p.nextEpisode,
                                          ),
                                          const SizedBox(width: 8),
                                          _TransportButton(
                                            label: '+30s',
                                            icon: Icons.forward_30,
                                            onTap: () => p.skipRelative(
                                              const Duration(seconds: 30),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          HandheldFocusCard(
                                            onActivate: p.cycleSpeed,
                                            radius: 7,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            child: Text(
                                              '${s.speedLabel}: ${p.speed}×',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: XmPalette.ink,
                                              ),
                                            ),
                                          ),
                                          HandheldFocusCard(
                                            onActivate: p.cycleSleepTimer,
                                            radius: 7,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            child: Text(
                                              '${s.sleepLabel}: ${s.sleepModeText(p.sleepMode, p.sleepRemaining)}',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: XmPalette.amber,
                                              ),
                                            ),
                                          ),
                                          HandheldFocusCard(
                                            onActivate: () =>
                                                setState(() => _showQueue = true),
                                            radius: 7,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            child: Text(
                                              '${s.queueTitle} (${p.queue.length})',
                                              style: const TextStyle(
                                                fontSize: 11.5,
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
                  // Bottom control legend
                  Container(
                    height: 30,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: const BoxDecoration(
                      color: XmPalette.rail,
                      border: Border(top: BorderSide(color: XmPalette.outline)),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          HintItem('A', s.hintPlayPause),
                          const SizedBox(width: 11),
                          HintItem('◀▶', s.hintSeek, color: XmPalette.amber),
                          const SizedBox(width: 11),
                          HintItem('L/R', s.hintPrevNext, color: XmPalette.amber),
                          const SizedBox(width: 11),
                          HintItem('X', s.speedLabel, color: XmPalette.jade),
                          const SizedBox(width: 11),
                          HintItem('SEL', s.sleepLabel, color: XmPalette.jade),
                          const SizedBox(width: 11),
                          HintItem('Y', s.hintQueue, color: XmPalette.inkSub),
                          const SizedBox(width: 11),
                          HintItem('B', s.hintBack, color: XmPalette.inkSub),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildQueueView(XmPlayerController p, XmStrings s) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              Text(
                '${s.queueTitle} (${p.queue.length})',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: XmPalette.ink,
                ),
              ),
              const Spacer(),
              HandheldFocusCard(
                onActivate: () => setState(() => _showQueue = false),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Text(
                  s.close,
                  style: const TextStyle(fontSize: 11.5, color: XmPalette.inkSub),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            itemCount: p.queue.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, i) {
              final item = p.queue[i];
              final isCurrent = i == p.queueIndex;
              return HandheldFocusCard(
                autofocus: isCurrent || (p.queueIndex < 0 && i == 0),
                onActivate: () {
                  p.jumpToQueueIndex(i);
                  setState(() => _showQueue = false);
                },
                color: isCurrent ? XmPalette.coralTint : XmPalette.card,
                unfocusedBorderColor: isCurrent
                    ? XmPalette.coral
                    : XmPalette.outline,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: isCurrent
                          ? EqualizerBars(active: p.isPlaying, height: 11)
                          : Text(
                              '${i + 1}'.padLeft(2, '0'),
                              style: const TextStyle(
                                fontSize: 11,
                                color: XmPalette.inkMuted,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                    ),
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                          color: isCurrent ? XmPalette.coral : XmPalette.ink,
                        ),
                      ),
                    ),
                    if (item.durationSec > 0)
                      Text(
                        formatDuration(Duration(seconds: item.durationSec)),
                        style: const TextStyle(
                          fontSize: 11,
                          color: XmPalette.inkMuted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TransportButton extends StatelessWidget {
  const _TransportButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return HandheldFocusCard(
      onActivate: enabled ? onTap : () {},
      radius: 9,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: enabled ? XmPalette.ink : XmPalette.inkMuted,
          ),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: enabled ? XmPalette.inkSub : XmPalette.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}
