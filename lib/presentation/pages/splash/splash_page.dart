import 'package:material_ui/material_ui.dart';

/// Rota inicial sem animação. O ecrã de arranque é o NATIVO (logótipo sobre o
/// fundo `launch_bg`): o primeiro frame do Flutter fica adiado até a rota de
/// destino (Home ou Onboarding) estar decidida, por isso o Android mantém o
/// splash nativo à vista e passa direto para o app — sem ecrã intermédio.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key, required this.onComplete});

  /// Decide e navega para a rota de destino.
  final Future<void> Function() onComplete;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    () async {
      try {
        await widget.onComplete();
      } finally {
        // A rota de destino é construída no próximo frame — esse é o primeiro
        // a ser desenhado, substituindo o splash nativo.
        binding.allowFirstFrame();
      }
    }();
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(backgroundColor: Theme.of(context).colorScheme.surface);
}
