// ignore_for_file: deprecated_member_use, unused_local_variable, curly_braces_in_flow_control_structures, unused_element_parameter
part of '../now_playing_page.dart';

class _ProgressBar extends ConsumerWidget {
  const _ProgressBar({
    required this.theme,
    required this.colors,
    required this.accentColor,
  });
  final ThemeData theme;
  final ColorScheme colors;
  final Color accentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(playerProvider.select((s) => s.progress));
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final positionFormatted = ref.watch(
      playerProvider.select((s) => s.positionFormatted),
    );
    final mediaBarStyle = ref.watch(
      themeProvider.select((s) => s.mediaBarStyle),
    );
    final songId = ref.watch(playerProvider.select((s) => s.currentSong?.id));
    final songUri = ref.watch(
      playerProvider.select((s) => s.currentSong?.uri ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final waveform = ref.watch(waveformProvider(songUri));
    // Remaining time as negative
    final remaining = duration - position;
    final remMin = remaining.inMinutes;
    final remSec = remaining.inSeconds.remainder(60).abs();
    final remStr = '-$remMin:${remSec.toString().padLeft(2, '0')}';
    final ab = ref.watch(abRepeatProvider);
    final abHere = ab.active && ab.songId == songId && songId != null;
    final editing = abHere && ref.watch(abEditingProvider);

    final seekBar = MediaSeekBar(
            progress: progress.clamp(0.0, 1.0),
            style: mediaBarStyle,
            seed: songId.hashCode,
            waveform: waveform,
            position: position,
            animate: isPlaying,
            activeColor: accentColor,
            inactiveColor: colors.onSurface.withValues(alpha: 0.18),
            neutralColor: colors.onSurface,
            secondaryColor: colors.secondary,
            tertiaryColor: colors.tertiary,
            onSeek: (value) {
              ref
                  .read(playerProvider.notifier)
                  .seek(
                    Duration(
                      milliseconds: (value * duration.inMilliseconds).round(),
                    ),
                  );
            },
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Column(
        children: [
          if (!abHere)
            seekBar
          else
            _AbTimeline(
              bar: seekBar,
              ab: ab,
              duration: duration,
              accent: accentColor,
              editing: editing,
              inset: MediaSeekBar.trackInset(mediaBarStyle),
              onChanged: (a, b) => ref
                  .read(abRepeatProvider.notifier)
                  .setPoints(songId, a, b),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  positionFormatted,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.fadedText(0.4),
                    fontWeight: FontWeight.w500,
                    fontSize: 11,
                  ),
                ),
                // Com o A-B ligado: "A-B" abre o ajuste na linha; durante o
                // ajuste vira "Concluído".
                if (abHere && ab.active)
                  _AbButton(
                    ab: ab,
                    editing: editing,
                    accent: accentColor,
                    colors: colors,
                    onTap: () =>
                        ref.read(abEditingProvider.notifier).state = !editing,
                  ),
                Text(
                  remStr,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.fadedText(0.4),
                    fontWeight: FontWeight.w500,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Botão entre os tempos da barra, visível com o A-B ligado:
/// "A-B" abre o ajuste na linha; durante o ajuste mostra "Concluído".
class _AbButton extends StatelessWidget {
  const _AbButton({
    required this.ab,
    required this.editing,
    required this.accent,
    required this.colors,
    required this.onTap,
  });

  final AbRepeat ab;
  final bool editing;
  final Color accent;
  final ColorScheme colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onAccent = accent.computeLuminance() > 0.179
        ? Colors.black
        : Colors.white;
    return Semantics(
      button: true,
      label: l10n.abRepeatLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          // Área de toque ≥ 44 px de altura.
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: editing ? Colors.transparent : accent,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accent),
            ),
            child: Text(
              editing ? l10n.abDone : 'A-B',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: editing ? accent : onAccent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A barra do A tocar com o trecho A-B por cima. Em ajuste, as pegas A e B
/// arrastam-se na própria linha (área de toque de 44 px por pega); fora do
/// ajuste só se veem as marcas e a barra continua a servir para saltar.
class _AbTimeline extends StatefulWidget {
  const _AbTimeline({
    required this.bar,
    required this.ab,
    required this.duration,
    required this.accent,
    required this.editing,
    required this.onChanged,
    this.inset = 0,
  });

  /// Margem da barra até ao início da linha (ver MediaSeekBar.trackInset).
  final double inset;

  final Widget bar;
  final AbRepeat ab;
  final Duration duration;
  final Color accent;
  final bool editing;
  final void Function(Duration a, Duration b) onChanged;

  @override
  State<_AbTimeline> createState() => _AbTimelineState();
}

class _AbTimelineState extends State<_AbTimeline> {
  /// Pontos durante o arrasto (só gravados ao largar).
  Duration? _a;
  Duration? _b;

  static const _handle = 44.0;

  @override
  Widget build(BuildContext context) {
    final durMs = widget.duration.inMilliseconds;
    final a = _a ?? widget.ab.a!;
    final b = _b ?? widget.ab.b!;
    double frac(Duration d) =>
        durMs == 0 ? 0 : (d.inMilliseconds / durMs).clamp(0.0, 1.0);
    final accent = widget.accent;
    final onAccent = accent.computeLuminance() > 0.179
        ? Colors.black
        : Colors.white;

    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final inset = widget.inset;
        final track = (w - inset * 2).clamp(1.0, w);
        Duration at(double x) => Duration(
          milliseconds: (((x - inset) / track).clamp(0.0, 1.0) * durMs).round(),
        );
        final xa = inset + frac(a) * track;
        final xb = inset + frac(b) * track;

        Widget handle(String label, double x, bool isA) {
          // Como num editor de vídeo: o A agarra-se do lado esquerdo da sua
          // linha e o B do direito — as áreas nunca se sobrepõem, mesmo com
          // os pontos colados.
          final pin = Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: isA
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: widget.editing ? 24 : 18,
                height: widget.editing ? 20 : 16,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent,
                  // Canto reto junto à linha: a etiqueta "pendura-se" nela.
                  borderRadius: isA
                      ? const BorderRadius.only(
                          topLeft: Radius.circular(5),
                          bottomLeft: Radius.circular(5),
                          topRight: Radius.circular(5),
                        )
                      : const BorderRadius.only(
                          topLeft: Radius.circular(5),
                          topRight: Radius.circular(5),
                          bottomRight: Radius.circular(5),
                        ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: widget.editing ? 12 : 10,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: onAccent,
                  ),
                ),
              ),
              Container(width: 2, height: 16, color: accent),
            ],
          );
          return Positioned(
            // A: caixa termina na linha (+1 px da própria linha de 2 px);
            // B: caixa começa nela.
            left: isA ? x - _handle + 1 : x - 1,
            top: 0,
            bottom: 0,
            width: _handle,
            child: !widget.editing
                ? IgnorePointer(child: pin)
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) =>
                        HapticFeedback.selectionClick(),
                    onHorizontalDragUpdate: (d) {
                      final nx = (isA ? xa : xb) + d.delta.dx;
                      final t = at(nx);
                      setState(() {
                        const gap = AbRepeatNotifier.minLength;
                        if (isA) {
                          _a = t > b - gap ? b - gap : t;
                          _b ??= b;
                        } else {
                          _b = t < a + gap ? a + gap : t;
                          _a ??= a;
                        }
                      });
                    },
                    onHorizontalDragEnd: (_) {
                      widget.onChanged(_a ?? a, _b ?? b);
                      setState(() {
                        _a = null;
                        _b = null;
                      });
                    },
                    child: pin,
                  ),
          );
        }

        return Stack(
          clipBehavior: Clip.none,
          children: [
            widget.bar,
            Positioned(
              left: xa,
              width: (xb - xa).clamp(0.0, w),
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: ColoredBox(
                  color: accent.withValues(alpha: widget.editing ? 0.22 : 0.14),
                ),
              ),
            ),
            handle('A', xa, true),
            handle('B', xb, false),
          ],
        );
      },
    );
  }
}

// ============================================================
// MAIN CONTROLS — with colored prev/next
// ============================================================

class _MainControls extends ConsumerWidget {
  const _MainControls({required this.colors, required this.accentColor});
  final ColorScheme colors;
  final Color accentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final shuffleEnabled = ref.watch(
      playerProvider.select((s) => s.shuffleEnabled),
    );
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    final n = ref.read(playerProvider.notifier);
    final style = ref.watch(controlStyleProvider);
    final styled = style != ControlStyle.classic;
    final cc = ControlColors.of(accentColor, colors.onSurface);
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _accentIcon(
            Icons.shuffle_rounded,
            22,
            active: shuffleEnabled,
            onTap: n.toggleShuffle,
            activeColor: accentColor,
          ),
          if (styled) ...[
            StyledControlButton(
              style: style,
              glyph: ControlGlyph.previous,
              colors: cc,
              size: 56,
              onTap: n.previous,
              semanticLabel: l10n.controlPrevious,
            ),
            StyledControlButton(
              style: style,
              glyph: isPlaying ? ControlGlyph.pause : ControlGlyph.play,
              colors: cc,
              size: 80,
              onTap: n.togglePlayPause,
              semanticLabel: l10n.controlPlayPause,
            ),
            StyledControlButton(
              style: style,
              glyph: ControlGlyph.next,
              colors: cc,
              size: 56,
              onTap: n.next,
              semanticLabel: l10n.controlNext,
            ),
          ] else ...[
            _TapScaleWidget(
              onTap: n.previous,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Icon(
                  Icons.skip_previous_rounded,
                  size: AppSpacing.iconXl,
                  color: accentColor.withValues(alpha: 0.85),
                ),
              ),
            ),
            _PlayPauseBtn(
              isPlaying: isPlaying,
              onTap: n.togglePlayPause,
              colors: colors,
              accentColor: accentColor,
            ),
            _TapScaleWidget(
              onTap: n.next,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Icon(
                  Icons.skip_next_rounded,
                  size: AppSpacing.iconXl,
                  color: accentColor.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
          _accentIcon(
            repeatMode == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            22,
            active: repeatMode != RepeatMode.off,
            onTap: n.cycleRepeatMode,
            activeColor: accentColor,
          ),
        ],
      ),
    );
  }

  Widget _accentIcon(
    IconData icon,
    double size, {
    required bool active,
    VoidCallback? onTap,
    Color? activeColor,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Icon(
          icon,
          size: size,
          color: active ? (activeColor ?? accentColor) : colors.fadedText(0.35),
        ),
      ),
    );
  }
}

// ── Play/Pause button with tap scale ──
class _PlayPauseBtn extends StatefulWidget {
  const _PlayPauseBtn({
    required this.isPlaying,
    required this.onTap,
    required this.colors,
    required this.accentColor,
  });
  final bool isPlaying;
  final VoidCallback onTap;
  final ColorScheme colors;
  final Color accentColor;

  @override
  State<_PlayPauseBtn> createState() => _PlayPauseBtnState();
}

class _PlayPauseBtnState extends State<_PlayPauseBtn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      lowerBound: 0.88,
      upperBound: 1.0,
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _c.reverse(),
      onTapUp: (_) {
        _c.forward();
        widget.onTap();
      },
      onTapCancel: () => _c.forward(),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.scale(scale: _c.value, child: child),
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: widget.accentColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: widget.accentColor.withValues(alpha: 0.4),
                blurRadius: 24,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: AppConstants.fast,
            child: Icon(
              widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              key: ValueKey(widget.isPlaying),
              // 0.179 = ponto em que preto e branco têm o mesmo contraste
              // WCAG; 0.5 deixava ícone branco sobre fundos claros.
              color: widget.accentColor.computeLuminance() > 0.179
                  ? Colors.black
                  : Colors.white,
              size: 36,
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// FAVORITE BUTTON
// ============================================================

class _FavoriteBtn extends ConsumerWidget {
  const _FavoriteBtn({required this.colors});
  final ColorScheme colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFav = ref.watch(
      playerProvider.select((s) => s.currentSong?.isFavorite ?? false),
    );
    return GestureDetector(
      onTap: () => ref.read(playerProvider.notifier).toggleFavorite(),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, anim) =>
              ScaleTransition(scale: anim, child: child),
          child: Icon(
            isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            key: ValueKey(isFav),
            size: 26,
            color: isFav ? Colors.redAccent : colors.fadedText(0.4),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// SECONDARY ACTIONS — fila, letras, EQ, velocidade
// ============================================================

class _SecondaryActions extends ConsumerWidget {
  const _SecondaryActions({
    required this.colors,
    required this.theme,
    required this.accentColor,
  });
  final ColorScheme colors;
  final ThemeData theme;
  final Color accentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _action(
            icon: Icons.queue_music_rounded,
            label: AppLocalizations.of(context).npTabQueue,
            onTap: () => Navigator.of(
              context,
            ).push(AppPageRoute(page: const _QueuePage())),
          ),
          _action(
            anchor: 'np.lyrics',
            icon: Icons.lyrics_outlined,
            label: AppLocalizations.of(context).npTabLyrics,
            onTap: () {
              final song = ref.read(playerProvider).currentSong;
              if (song != null) {
                Navigator.of(
                  context,
                ).push(AppPageRoute(page: _lyricsWithTutorial(song)));
              }
            },
          ),
          Consumer(
            builder: (_, ref, __) {
              final s = ref.watch(audioSettingsProvider);
              final active = s.hasSleepTimer;
              return _action(
                icon: active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                label: active
                    ? _formatSleepTimerShort(context, s)
                    : AppLocalizations.of(context).sleepTimer,
                active: active,
                onTap: () => _showSleepSheet(context, ref),
                onLongPress: active
                    ? () => ref
                          .read(audioSettingsProvider.notifier)
                          .cancelSleepTimer()
                    : null,
              );
            },
          ),
          _action(
            icon: Icons.directions_car_rounded,
            label: AppLocalizations.of(context).carModeTitle,
            onTap: () => context.push('/car-mode'),
          ),
          Consumer(
            builder: (_, ref, __) {
              final eqOn = ref.watch(
                audioSettingsProvider.select((s) => s.eqEnabled),
              );
              final speed = ref.watch(
                audioSettingsProvider.select((s) => s.playbackSpeed),
              );
              final speedActive = (speed - 1.0).abs() > 0.01;
              return _action(
                anchor: 'np.more',
                icon: Icons.more_horiz_rounded,
                label: AppLocalizations.of(context).commonMore,
                active: eqOn || speedActive,
                onTap: () => _showMoreSheet(context, ref),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Formata o label do botão quando o timer está ativo (curto, p/ caber).
  String _formatSleepTimerShort(BuildContext context, AudioSettingsState s) {
    final l10n = AppLocalizations.of(context);
    if (s.sleepTimerEndOfTrack) return l10n.sleepTimerEndOfTrackShort;
    final endTime = s.sleepTimerEndTime;
    if (endTime == null) return l10n.sleepTimerOff;
    final remaining = endTime.difference(DateTime.now());
    if (remaining.isNegative) return l10n.sleepTimerOff;
    final m = remaining.inMinutes;
    final sec = remaining.inSeconds.remainder(60);
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  Widget _action({
    String? anchor,
    required IconData icon,
    required String label,
    bool active = false,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) {
    final button = GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: active ? accentColor : colors.fadedText(0.4),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: active ? accentColor : colors.fadedText(0.3),
              ),
            ),
          ],
        ),
      ),
    );
    return anchor == null ? button : TutorialAnchor(id: anchor, child: button);
  }

  // ── Equalizer Bottom Sheet ──
  void _showEqSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => const _EqBottomSheet(),
    );
  }

  // ── Speed Bottom Sheet ──
  void _showSpeedSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _SpeedBottomSheet(),
    );
  }

  // ── Sleep Timer Bottom Sheet ──
  void _showSleepSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => const _SleepTimerBottomSheet(),
    );
  }

  // ── More Sheet (EQ + Velocidade) ──
  void _showMoreSheet(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final themeData = Theme.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusXl),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.npMoreSheetTitle,
                style: themeData.textTheme.titleSmall?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.85),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Consumer(
                builder: (_, cRef, __) {
                  final eqOn = cRef.watch(
                    audioSettingsProvider.select((s) => s.eqEnabled),
                  );
                  return TutorialAnchor(
                    id: 'np.moreEq',
                    child: ListTile(
                      leading: Icon(
                        Icons.equalizer_rounded,
                        color: eqOn
                            ? accentColor
                            : colors.onSurface.withValues(alpha: 0.7),
                      ),
                      title: Text(
                        l10n.npEqualizer,
                        style: TextStyle(color: colors.onSurface),
                      ),
                      trailing: eqOn
                          ? Icon(
                              Icons.check_rounded,
                              color: accentColor,
                              size: 18,
                            )
                          : null,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showEqSheet(context, ref);
                      },
                    ),
                  );
                },
              ),
              Consumer(
                builder: (_, cRef, __) {
                  final speed = cRef.watch(
                    audioSettingsProvider.select((s) => s.playbackSpeed),
                  );
                  final isCustom = (speed - 1.0).abs() > 0.01;
                  return ListTile(
                    leading: Icon(
                      Icons.speed_rounded,
                      color: isCustom
                          ? accentColor
                          : colors.onSurface.withValues(alpha: 0.7),
                    ),
                    title: Text(
                      l10n.npTabSpeed,
                      style: TextStyle(color: colors.onSurface),
                    ),
                    trailing: isCustom
                        ? Text(
                            '${speed.toStringAsFixed(speed == speed.roundToDouble() ? 1 : 2)}x',
                            style: TextStyle(
                              color: accentColor,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _showSpeedSheet(context, ref);
                    },
                  );
                },
              ),
              Consumer(
                builder: (_, cRef, __) {
                  final ab = cRef.watch(abRepeatProvider);
                  final id = cRef.watch(
                    playerProvider.select((s) => s.currentSong?.id),
                  );
                  final on = ab.active && ab.songId == id;
                  return ListTile(
                    leading: Icon(
                      Icons.repeat_one_on_rounded,
                      color: on
                          ? accentColor
                          : colors.onSurface.withValues(alpha: 0.7),
                    ),
                    title: Text(
                      l10n.abRepeatLabel,
                      style: TextStyle(color: colors.onSurface),
                    ),
                    trailing: on
                        ? Text(
                            '${PlayerState.formatTime(ab.a!)} – ${PlayerState.formatTime(ab.b!)}',
                            style: TextStyle(
                              color: accentColor,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          )
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _showAbSheet(context, ref, accentColor);
                    },
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// REPETIÇÃO A-B — folha aberta a partir de "Mais"
// ============================================================

/// Liga ou desliga o A-B. Ao ligar, marca 15 s a partir de agora e põe a
/// barra do A tocar em modo de ajuste: as pegas A e B arrastam-se na linha.
void _showAbSheet(BuildContext context, WidgetRef ref, Color accent) {
  final player = ref.read(playerProvider);
  final song = player.currentSong;
  final ab = ref.read(abRepeatProvider);
  final n = ref.read(abRepeatProvider.notifier);
  if (song == null || player.duration < const Duration(seconds: 3)) return;
  HapticFeedback.selectionClick();
  if (ab.active && ab.songId == song.id) {
    n.clear();
    ref.read(abEditingProvider.notifier).state = false;
    return;
  }
  final (a, b) = abDefaultRange(player.position, player.duration);
  n.setPoints(song.id, a, b);
  ref.read(abEditingProvider.notifier).state = true;
}


// ============================================================
// EQ BOTTOM SHEET — inline mini-EQ premium
// ============================================================
