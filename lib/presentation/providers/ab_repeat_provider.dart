import 'package:flutter_riverpod/legacy.dart';

/// Repetição A-B: repete o trecho entre [a] e [b] da música [songId].
/// Primeiro toque marca A, segundo marca B (e liga), terceiro desliga.
class AbRepeat {
  const AbRepeat({this.songId, this.a, this.b});

  final String? songId;
  final Duration? a;
  final Duration? b;

  bool get hasA => a != null;
  bool get active => a != null && b != null;

  static const off = AbRepeat();
}

class AbRepeatNotifier extends StateNotifier<AbRepeat> {
  AbRepeatNotifier() : super(AbRepeat.off);

  /// Trecho mínimo: menos de 1 s soaria a gaguejo.
  static const minLength = Duration(seconds: 1);

  /// Avança o ciclo A → B → desligado. Devolve o novo estado.
  AbRepeat cycle(String songId, Duration position) {
    final s = state;
    if (s.songId != songId || !s.hasA) {
      state = AbRepeat(songId: songId, a: position);
    } else if (!s.active) {
      var a = s.a!;
      var b = position;
      if (b < a) (a, b) = (b, a);
      if (b - a < minLength) b = a + minLength;
      state = AbRepeat(songId: songId, a: a, b: b);
    } else {
      state = AbRepeat.off;
    }
    return state;
  }

  void setPoints(String songId, Duration a, Duration b) {
    if (b - a < minLength) return;
    state = AbRepeat(songId: songId, a: a, b: b);
  }

  void clear() => state = AbRepeat.off;
}

final abRepeatProvider = StateNotifierProvider<AbRepeatNotifier, AbRepeat>(
  (ref) => AbRepeatNotifier(),
);

/// A barra do A tocar está em modo de ajuste: as pegas A e B arrastam-se.
final abEditingProvider = StateProvider<bool>((ref) => false);

/// Pontos iniciais ao ligar o A-B: de agora até 15 s depois (ou ao fim).
(Duration, Duration) abDefaultRange(Duration pos, Duration dur) {
  var a = pos;
  var b = pos + const Duration(seconds: 15);
  if (b > dur) {
    b = dur;
    a = dur - const Duration(seconds: 15);
    if (a < Duration.zero) a = Duration.zero;
  }
  return (a, b);
}
