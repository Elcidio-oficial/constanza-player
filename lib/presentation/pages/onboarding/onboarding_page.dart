import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/widgets/brand_logo.dart';
import 'package:constanza_player/services/permission_service.dart';

/// Primeira abertura: três passos (apresentação, o que a app faz, acesso
/// às músicas). Editorial: títulos grandes à esquerda, um disco de vinil
/// que roda devagar, listas com filetes em vez de cartões.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, required this.onComplete});

  final VoidCallback onComplete;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with SingleTickerProviderStateMixin {
  final _pages = PageController();
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  )..repeat();
  int _page = 0;
  bool _requesting = false;
  bool _denied = false;

  @override
  void dispose() {
    _pages.dispose();
    _spin.dispose();
    super.dispose();
  }

  void _next() => _pages.animateToPage(
    _page + 1,
    duration: const Duration(milliseconds: 520),
    curve: Curves.easeOutCubic,
  );

  Future<void> _requestPermission() async {
    if (_requesting) return;
    setState(() {
      _requesting = true;
      _denied = false;
    });
    final granted = await PermissionService.requestAudioPermission();
    if (!mounted) return;
    if (granted) {
      widget.onComplete();
      return;
    }
    final permanent = await PermissionService.isPermanentlyDenied();
    if (!mounted) return;
    setState(() {
      _requesting = false;
      _denied = true;
    });
    if (permanent) _showSettingsDialog();
  }

  void _showSettingsDialog() {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.permissionPermanentlyDenied),
        content: Text(l10n.permissionPermanentlyDeniedDesc),
        actions: [
          TextButton(
            onPressed: () => ctx.pop(),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () {
              ctx.pop();
              PermissionService.openSettings();
            },
            child: Text(l10n.permissionOpenSettings),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final last = _page == 2;

    return Scaffold(
      backgroundColor: colors.surface,
      body: Stack(
        children: [
          // Disco: entra cortado no canto e afasta-se ao avançar.
          AnimatedBuilder(
            animation: Listenable.merge([_spin, _pages]),
            builder: (context, _) {
              final p = _pages.hasClients && _pages.position.haveDimensions
                  ? (_pages.page ?? 0)
                  : 0.0;
              final screen = MediaQuery.sizeOf(context);
              // Só no topo: nunca chega ao texto, que está em baixo.
              final d = math.min(screen.width * 0.95, screen.height * 0.5);
              return Positioned(
                top: MediaQuery.paddingOf(context).top + 36 - p * 40,
                right: -d * 0.28 - p * d * 0.3,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: (1 - p).clamp(0.0, 1.0),
                    child: Transform.rotate(
                      angle: _spin.value * 2 * math.pi,
                      child: _Vinyl(size: d),
                    ),
                  ),
                ),
              );
            },
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 16, 28, 0),
                  child: Row(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            height: 3,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(2),
                              color: i <= _page
                                  ? colors.onSurface
                                  : colors.onSurface.withValues(alpha: 0.14),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      _Welcome(l10n: l10n),
                      _WhatItDoes(l10n: l10n),
                      _Access(l10n: l10n, denied: _denied),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
                  child: SizedBox(
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.onSurface,
                        foregroundColor: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: last
                          ? (_requesting ? null : _requestPermission)
                          : _next,
                      child: _requesting
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: colors.surface,
                              ),
                            )
                          : Text(
                              last
                                  ? (_denied
                                        ? l10n.onboardingTryAgain
                                        : l10n.onboardingChooseMusic)
                                  : _page == 0
                                  ? l10n.onboardingStart
                                  : l10n.onboardingNext,
                            ),
                    ),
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

/// Bloco de texto comum às três páginas: título grande e corpo.
class _Statement extends StatelessWidget {
  const _Statement({required this.title, required this.body, this.below});
  final String title;
  final String body;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight - 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.2,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                body,
                style: theme.textTheme.bodyLarge?.copyWith(
                  height: 1.5,
                  color: colors.onSurface.withValues(alpha: 0.7),
                ),
              ),
              if (below != null) ...[const SizedBox(height: 28), below!],
            ],
          ),
        ),
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) =>
      _Statement(title: l10n.onboardingHello, body: l10n.onboardingHelloBody);
}

class _WhatItDoes extends StatelessWidget {
  const _WhatItDoes({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = [
      (l10n.onboardingItemLyrics, l10n.onboardingItemLyricsDesc),
      (l10n.onboardingItemSound, l10n.onboardingItemSoundDesc),
      (l10n.onboardingItemShare, l10n.onboardingItemShareDesc),
      (l10n.onboardingItemSync, l10n.onboardingItemSyncDesc),
      (l10n.onboardingItemTags, l10n.onboardingItemTagsDesc),
      (l10n.onboardingItemStyle, l10n.onboardingItemStyleDesc),
    ];
    return _Statement(
      title: l10n.onboardingWhatTitle,
      body: l10n.onboardingWhatBody,
      below: Column(
        children: [
          for (final (title, desc) in items)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: colors.onSurface.withValues(alpha: 0.12),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface.withValues(alpha: 0.62),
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

class _Access extends StatelessWidget {
  const _Access({required this.l10n, required this.denied});
  final AppLocalizations l10n;
  final bool denied;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _Statement(
      title: l10n.onboardingAccessTitle,
      body: l10n.onboardingAccessBody,
      below: !denied
          ? null
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  denied
                      ? Icons.error_outline_rounded
                      : Icons.lock_outline_rounded,
                  size: 18,
                  color: denied
                      ? colors.error
                      : colors.onSurface.withValues(alpha: 0.6),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    denied ? l10n.onboardingDenied : l10n.onboardingPrivacy,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.45,
                      color: denied
                          ? colors.error
                          : colors.onSurface.withValues(alpha: 0.62),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Disco de vinil desenhado (sulcos e reflexo) com o logótipo no rótulo.
class _Vinyl extends StatelessWidget {
  const _Vinyl({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(size: Size.square(size), painter: const _VinylPainter()),
          ClipOval(
            child: SizedBox.square(
              dimension: size * 0.34,
              child: FittedBox(child: BrandLogo(size: size * 0.34)),
            ),
          ),
        ],
      ),
    );
  }
}

class _VinylPainter extends CustomPainter {
  const _VinylPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF121212));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var rr = r * 0.2; rr < r * 0.97; rr += 4) {
      groove.color = Colors.white.withValues(
        alpha: (rr / 4).floor() % 4 == 0 ? 0.07 : 0.03,
      );
      canvas.drawCircle(c, rr, groove);
    }
    final sheen = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 0.12),
          Colors.transparent,
          Colors.transparent,
          Colors.white.withValues(alpha: 0.08),
          Colors.transparent,
        ],
        stops: const [0.0, 0.07, 0.16, 0.5, 0.57, 0.66],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r * 0.97, sheen);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
