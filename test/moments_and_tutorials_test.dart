import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/presentation/providers/moments_provider.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial.dart';
import 'package:constanza_player/services/settings_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _song = Song(
  id: '10',
  title: 'Canção',
  artist: 'Artista',
  album: '',
  duration: Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsStorageService.init();
    await SettingsStorageService.safePrefs.clear();
  });

  group('Momentos', () {
    test('nome persiste e sobrevive a recarregar', () async {
      final n = MomentsNotifier();
      final m = n.add(_song, ' Uma linha ', const Duration(seconds: 12));
      n.rename(m.id, '  O nosso casamento ');
      await Future<void>.delayed(Duration.zero);
      final again = MomentsNotifier();
      expect(again.state.single.name, 'O nosso casamento');
      expect(again.state.single.text, 'Uma linha');
      expect(again.state.single.position, const Duration(seconds: 12));
    });

    test('nome vazio tira o nome', () {
      final n = MomentsNotifier();
      final m = n.add(_song, 'linha', null);
      n.rename(m.id, 'Algo');
      n.rename(m.id, '   ');
      expect(n.state.single.hasName, isFalse);
      expect(n.state.single.toJson().containsKey('name'), isFalse);
    });

    test('apagar vários e desfazer repõe a ordem original', () {
      final n = MomentsNotifier();
      final a = n.add(_song, 'a', null);
      final b = n.add(_song, 'b', null);
      final c = n.add(_song, 'c', null);
      final order = n.state.map((m) => m.id).toList(); // c, b, a
      final removed = n.removeAll({a.id, c.id});
      expect(n.state.map((m) => m.id), [b.id]);
      n.restoreAll(removed);
      expect(n.state.map((m) => m.id).toList(), order);
    });

    test('não duplica a mesma linha da mesma música', () {
      final n = MomentsNotifier();
      n.add(_song, 'igual', null);
      n.add(_song, 'igual', null);
      expect(n.state, hasLength(1));
    });
  });

  group('Tutoriais', () {
    test('marcar, desmarcar e repor', () async {
      expect(TutorialProgress.isSeen(TutorialModule.home), isFalse);
      await TutorialProgress.markSeen(TutorialModule.home);
      await TutorialProgress.markSeen(TutorialModule.moments);
      expect(TutorialProgress.isSeen(TutorialModule.home), isTrue);
      expect(TutorialProgress.seenCount(), 2);
      await TutorialProgress.unmark(TutorialModule.home);
      expect(TutorialProgress.isSeen(TutorialModule.home), isFalse);
      await TutorialProgress.resetAll();
      expect(TutorialProgress.seenCount(), 0);
    });
  });
}
