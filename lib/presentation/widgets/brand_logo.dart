import 'package:material_ui/material_ui.dart';

/// Símbolo da marca (nota dentro do "C", com o anel). Preto no tema claro,
/// branco no escuro — os PNG são transparentes, sem fundo próprio.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 80});
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark ? 'assets/icon/logo_white.png' : 'assets/icon/logo_black.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.high,
      semanticLabel: 'Constanza',
    );
  }
}
