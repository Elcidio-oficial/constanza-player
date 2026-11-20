import 'package:flutter_test/flutter_test.dart';
import 'package:constanza_player/presentation/providers/ab_repeat_provider.dart';

void main() {
  const s = Duration(seconds: 1);

  test('ciclo A → B → desligado', () {
    final n = AbRepeatNotifier();
    var st = n.cycle('1', s * 10);
    expect(st.hasA, isTrue);
    expect(st.active, isFalse);
    st = n.cycle('1', s * 20);
    expect(st.active, isTrue);
    expect(st.a, s * 10);
    expect(st.b, s * 20);
    st = n.cycle('1', s * 25);
    expect(st.hasA, isFalse);
  });

  test('B antes de A troca os pontos', () {
    final n = AbRepeatNotifier()..cycle('1', s * 30);
    final st = n.cycle('1', s * 12);
    expect(st.a, s * 12);
    expect(st.b, s * 30);
  });

  test('trecho mínimo de 1 s', () {
    final n = AbRepeatNotifier()..cycle('1', s * 5);
    final st = n.cycle('1', s * 5);
    expect(st.b! - st.a!, AbRepeatNotifier.minLength);
  });

  test('outra música recomeça no A', () {
    final n = AbRepeatNotifier()..cycle('1', s * 5);
    final st = n.cycle('2', s * 8);
    expect(st.songId, '2');
    expect(st.active, isFalse);
    expect(st.a, s * 8);
  });
}
