import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/domain/entities/album.dart';
import 'package:constanza_player/domain/entities/artist.dart';
import 'package:constanza_player/services/audio_scanner_service.dart';
import 'package:constanza_player/services/media_library/media_library_backend.dart';
import 'package:constanza_player/services/permission_service.dart';
import 'package:constanza_player/services/settings_storage_service.dart';

/// Estado da biblioteca.
enum LibraryStatus {
  initial,
  loading,
  loaded,
  noPermission,
  empty,
  error,
  needsFolderSetup,
}

/// Ordenação padrão da biblioteca.
enum SortOrder { title, artist, album, dateAdded, duration }

class LibraryState {
  LibraryState({
    this.status = LibraryStatus.initial,
    this.songs = const [],
    this.albums = const [],
    this.artists = const [],
    this.errorMessage,
    this.sortOrder = SortOrder.title,
    this.minTrackDurationSec = 0,
    this.allFolders = const [],
    this.selectedFolders = const [],
    this.excludedSongIds = const {},
  });

  final LibraryStatus status;
  final List<Song> songs;
  final List<Album> albums;
  final List<Artist> artists;
  final String? errorMessage;
  final SortOrder sortOrder;

  /// Duração mínima (em segundos) para filtrar faixas curtas. 0 = desativado.
  final int minTrackDurationSec;

  /// Todas as pastas descobertas no scan.
  final List<String> allFolders;

  /// Pastas selecionadas pelo usuário para inclusão no scan.
  final List<String> selectedFolders;

  /// IDs de músicas explicitamente excluídas do scan (dentro de pastas selecionadas).
  final Set<String> excludedSongIds;

  // Memoized genres/composers — invalidados junto com _sortedSongsCache
  List<String>? _genresCache;
  List<String>? _composersCache;

  List<String> get genres {
    if (_genresCache != null) return _genresCache!;
    final set = <String>{};
    for (final s in songs) {
      if (s.genre != null && s.genre!.isNotEmpty) set.add(s.genre!);
    }
    _genresCache = set.toList()..sort();
    return _genresCache!;
  }

  List<String> get composers {
    if (_composersCache != null) return _composersCache!;
    final set = <String>{};
    for (final s in songs) {
      if (s.composer != null && s.composer!.isNotEmpty) set.add(s.composer!);
    }
    _composersCache = set.toList()..sort();
    return _composersCache!;
  }

  List<Song> songsByGenre(String genre) =>
      songs.where((s) => s.genre == genre).toList();
  List<Song> songsByComposer(String composer) =>
      songs.where((s) => s.composer == composer).toList();

  bool get isLoaded => status == LibraryStatus.loaded;
  bool get isLoading => status == LibraryStatus.loading;
  bool get hasContent => songs.isNotEmpty;

  /// Label para o tile de pastas.
  String get foldersLabel {
    if (selectedFolders.isEmpty) return 'Nenhuma pasta selecionada';
    return '${selectedFolders.length} pasta${selectedFolders.length == 1 ? '' : 's'} selecionada${selectedFolders.length == 1 ? '' : 's'}';
  }

  /// Músicas ordenadas e filtradas conforme as settings (memoizado).
  List<Song>? _sortedSongsCache;
  List<Song> get sortedSongs {
    if (_sortedSongsCache != null) return _sortedSongsCache!;
    var result = List<Song>.of(songs);

    // Filtrar faixas curtas se ativado (minTrackDurationSec > 0)
    if (minTrackDurationSec > 0) {
      result = result
          .where((s) => s.duration.inSeconds >= minTrackDurationSec)
          .toList();
    }

    // Ordenar
    switch (sortOrder) {
      case SortOrder.title:
        result.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case SortOrder.artist:
        result.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
        );
      case SortOrder.album:
        result.sort(
          (a, b) => a.album.toLowerCase().compareTo(b.album.toLowerCase()),
        );
      case SortOrder.dateAdded:
        result.sort((a, b) {
          final aDate = a.dateAdded ?? DateTime(1970);
          final bDate = b.dateAdded ?? DateTime(1970);
          return bDate.compareTo(aDate); // Mais recente primeiro
        });
      case SortOrder.duration:
        result.sort((a, b) => a.duration.compareTo(b.duration));
    }

    _sortedSongsCache = result;
    return result;
  }

  String sortOrderLabel(AppLocalizations l10n) => switch (sortOrder) {
    SortOrder.title => l10n.librarySortTitle,
    SortOrder.artist => l10n.librarySortArtist,
    SortOrder.album => l10n.librarySortAlbum,
    SortOrder.dateAdded => l10n.librarySortDateAdded,
    SortOrder.duration => l10n.librarySortDuration,
  };

  LibraryState copyWith({
    LibraryStatus? status,
    List<Song>? songs,
    List<Album>? albums,
    List<Artist>? artists,
    String? errorMessage,
    SortOrder? sortOrder,
    int? minTrackDurationSec,
    List<String>? allFolders,
    List<String>? selectedFolders,
    Set<String>? excludedSongIds,
  }) {
    // Invalidate sorted cache when any input that affects it changes
    final invalidateCache =
        songs != null || sortOrder != null || minTrackDurationSec != null;
    final newState = LibraryState(
      status: status ?? this.status,
      songs: songs ?? this.songs,
      albums: albums ?? this.albums,
      artists: artists ?? this.artists,
      errorMessage: errorMessage ?? this.errorMessage,
      sortOrder: sortOrder ?? this.sortOrder,
      minTrackDurationSec: minTrackDurationSec ?? this.minTrackDurationSec,
      allFolders: allFolders ?? this.allFolders,
      selectedFolders: selectedFolders ?? this.selectedFolders,
      excludedSongIds: excludedSongIds ?? this.excludedSongIds,
    );
    if (!invalidateCache) {
      newState._sortedSongsCache = _sortedSongsCache;
      newState._genresCache = _genresCache;
      newState._composersCache = _composersCache;
    }
    return newState;
  }
}

class LibraryNotifier extends StateNotifier<LibraryState> {
  LibraryNotifier() : super(LibraryState()) {
    _loadSettings();
  }

  final _scanner = AudioScannerService();

  /// Músicas do último scan completo (antes de filtrar por pastas ou exclusões).
  List<Song> _allScannedSongs = [];

  // ── Edições feitas no app ─────────────────────────────────
  // O índice do Android (MediaStore) demora a apanhar as etiquetas novas — e
  // às vezes nem apanha (ficheiro sem permissão de escrita). As edições ficam
  // guardadas aqui e têm prioridade sobre o scan até ele as confirmar.
  static const _kEdits = 'constanza_song_edits_v1';
  Map<String, Map<String, dynamic>> _edits = {};

  void _loadEdits() {
    try {
      final raw = SettingsStorageService.safePrefs.getString(_kEdits);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _edits = m.map(
        (k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)),
      );
    } catch (_) {}
  }

  void _saveEdits() {
    try {
      SettingsStorageService.safePrefs.setString(_kEdits, jsonEncode(_edits));
    } catch (_) {}
  }

  Map<String, dynamic> _editOf(Song s) => {
    'title': s.title,
    'artist': s.artist,
    'album': s.album,
    'genre': s.genre,
    'composer': s.composer,
    'track': s.trackNumber,
  };

  /// Aplica as edições guardadas a uma música do scan. Quando o scan já traz
  /// os mesmos dados, a edição deixa de ser precisa e é esquecida.
  Song _withEdits(Song s) {
    final e = _edits[s.id];
    if (e == null) return s;
    if (mapEquals(_editOf(s), e)) {
      _edits.remove(s.id);
      _saveEdits();
      return s;
    }
    return s.copyWith(
      title: e['title'] as String?,
      artist: e['artist'] as String?,
      album: e['album'] as String?,
      genre: e['genre'] as String?,
      composer: e['composer'] as String?,
      trackNumber: e['track'] as int?,
    );
  }

  /// Assinatura do que se vê na lista — o refresh deteta edições feitas fora
  /// do app, não só músicas novas/apagadas.
  String _sig(Song s) =>
      '${s.id}|${s.title}|${s.artist}|${s.album}|${s.duration.inSeconds}';

  // IDs de favoritos persistidos (carregados antes do scan)
  Set<String> _savedFavoriteIds = {};

  // IDs de músicas explicitamente excluídas do scan
  Set<String> _savedExcludedIds = {};

  /// Exposição somente-leitura das músicas brutas do scan (todas as pastas).
  /// Usado pela FoldersPage para mostrar músicas antes do filtro de exclusões.
  List<Song> get allScannedSongs => List.unmodifiable(_allScannedSongs);

  /// true quando [allScannedSongs] veio de um scan completo do dispositivo.
  /// Após carregar do cache ele contém só as músicas das pastas selecionadas,
  /// então a FoldersPage precisa descobrir as demais pastas.
  bool get hasFullScan => _hasFullScan;
  bool _hasFullScan = false;

  bool _refreshing = false;
  DateTime? _lastRefresh;
  static const _refreshMinInterval = Duration(seconds: 10);

  /// Timer para debounce do cache — evita re-serializar durante operações em lote.
  Timer? _cacheSaveTimer;

  void _loadSettings() {
    final json = SettingsStorageService.loadLibrarySettings();
    if (json != null) {
      state = state.copyWith(
        sortOrder: SortOrder.values[json['sortOrder'] as int? ?? 0],
        minTrackDurationSec:
            json['minTrackDurationSec'] as int? ??
            ((json['filterShortTracks'] as bool? ?? false) ? 30 : 0),
      );
    } else if (autoFolders && !SettingsStorageService.hadDataAtLaunch) {
      // Instalação nova: sem pastas escolhidas à mão, corta também os áudios
      // curtos (toques, mensagens de voz soltas).
      state = state.copyWith(minTrackDurationSec: 30);
    }
    _savedFavoriteIds = SettingsStorageService.loadFavorites();
    _savedExcludedIds = SettingsStorageService.loadExcludedSongs();
    _loadEdits();
    // Carregar pastas selecionadas e exclusões no estado inicial
    final savedFolders = SettingsStorageService.loadMusicFolders();
    if (savedFolders != null) {
      state = state.copyWith(
        selectedFolders: savedFolders,
        excludedSongIds: _savedExcludedIds,
      );
    }
  }

  void _saveSettings() {
    SettingsStorageService.saveLibrarySettings({
      'sortOrder': state.sortOrder.index,
      'minTrackDurationSec': state.minTrackDurationSec,
    });
  }

  /// Inicializa — carrega do cache se existir, senão pede seleção de pastas.
  Future<void> initialize() async {
    state = state.copyWith(status: LibraryStatus.loading);

    // Tentar carregar do cache primeiro
    if (SettingsStorageService.hasLibraryCache) {
      final loaded = _loadFromCache();
      if (loaded) {
        debugPrint('Library: loaded ${state.songs.length} songs from cache');
        // O cache abre a biblioteca na hora; o scan em segundo plano traz
        // músicas adicionadas/removidas desde a última execução.
        unawaited(refreshInBackground());
        return;
      }
    }

    // Sem cache — verificar permissão
    final hasPermission = await PermissionService.hasAudioPermission();
    if (!hasPermission) {
      final granted = await PermissionService.requestAudioPermission();
      if (!granted) {
        state = state.copyWith(status: LibraryStatus.noPermission);
        return;
      }
    }

    // Verificar se pastas foram configuradas anteriormente
    final savedFolders = SettingsStorageService.loadMusicFolders();
    if (autoFolders || (savedFolders != null && savedFolders.isNotEmpty)) {
      await _scanWithFolders(savedFolders ?? const []);
      return;
    }

    // Primeira vez no Windows: começa pela pasta Música do utilizador (e a
    // de Transferências, se tiver áudio) sem pedir nada; o resto ajusta-se
    // nas Configurações › Pastas.
    if (savedFolders == null && !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.windows) {
      final defaults = _windowsDefaultFolders();
      if (defaults.isNotEmpty) {
        await setSelectedFolders(defaults);
        return;
      }
    }

    // Primeira vez (desktop) — precisa selecionar pastas
    state = state.copyWith(status: LibraryStatus.needsFolderSetup);
  }

  /// Re-escaneia a biblioteca (usa pastas selecionadas).
  Future<void> rescan() async {
    state = state.copyWith(status: LibraryStatus.loading);
    final folders = state.selectedFolders;
    if (autoFolders || folders.isNotEmpty) {
      await _scanWithFolders(folders);
    } else {
      state = state.copyWith(status: LibraryStatus.needsFolderSetup);
    }
  }

  /// Sincroniza a biblioteca com o dispositivo sem mostrar carregamento.
  ///
  /// Chamado ao abrir (após o cache) e quando o app volta ao primeiro plano.
  /// Não pede permissão, respeita [_refreshMinInterval] e só reaplica o filtro
  /// (recriando álbuns/artistas e regravando o cache) se as músicas mudaram.
  Future<void> refreshInBackground() async {
    if (_refreshing) return;
    if (state.status != LibraryStatus.loaded &&
        state.status != LibraryStatus.empty) {
      return;
    }
    var folders = state.selectedFolders;
    if (folders.isEmpty && !autoFolders) return;
    final last = _lastRefresh;
    if (last != null && DateTime.now().difference(last) < _refreshMinInterval) {
      return;
    }

    _refreshing = true;
    _lastRefresh = DateTime.now();
    try {
      if (!await PermissionService.hasAudioPermission()) return;
      final scanned = await _scanner.scanSongs();
      // A seleção de pastas pode ter mudado enquanto o scan rodava.
      if (!mounted || !identical(folders, state.selectedFolders)) return;

      _allScannedSongs = scanned;
      _hasFullScan = true;
      // Pastas novas entram sozinhas no modo automático.
      if (autoFolders) folders = _resolveAutoFolders();

      final before = {for (final s in state.songs) _sig(s)};
      final after = {
        for (final s in scanned)
          if (!_savedExcludedIds.contains(s.id) &&
              _isInsideAny(s.folderPath, folders))
            _sig(_withEdits(s)),
      };
      if (before.length == after.length && before.containsAll(after)) {
        // Nada mudou na biblioteca; só atualiza a lista de pastas.
        state = state.copyWith(
          allFolders: _extractFolders(scanned),
          selectedFolders: folders,
        );
        return;
      }
      debugPrint(
        'Library: background refresh ${before.length} → ${after.length} songs',
      );
      await _applyFolderFilter(folders);
    } catch (e) {
      debugPrint('Library background refresh failed: $e');
    } finally {
      _refreshing = false;
    }
  }

  /// Aplica dados restaurados de um backup imediatamente sem reiniciar o app.
  /// Recarrega settings (favoritos, pastas, exclusões) do SharedPreferences e
  /// faz um rescan completo com os novos dados.
  Future<void> reloadFromBackup() async {
    _loadSettings(); // atualiza _savedFavoriteIds, _savedExcludedIds, selectedFolders
    // As exclusões passam a derivar das pastas restauradas.
    await SettingsStorageService.resetFolderModel();
    await rescan(); // reconstrói a biblioteca com as novas configurações
  }

  /// Solicita permissão novamente.
  Future<void> retryPermission() async {
    final isPermanent = await PermissionService.isPermanentlyDenied();
    if (isPermanent) {
      await PermissionService.openSettings();
      return;
    }

    state = state.copyWith(status: LibraryStatus.loading);
    final granted = await PermissionService.requestAudioPermission();
    if (granted) {
      final savedFolders = SettingsStorageService.loadMusicFolders();
      if (autoFolders || (savedFolders != null && savedFolders.isNotEmpty)) {
        await _scanWithFolders(savedFolders ?? const []);
      } else {
        state = state.copyWith(status: LibraryStatus.needsFolderSetup);
      }
    } else {
      state = state.copyWith(status: LibraryStatus.noPermission);
    }
  }

  /// Muda a ordenação padrão.
  void setSortOrder(SortOrder order) {
    state = state.copyWith(sortOrder: order);
    _saveSettings();
  }

  /// Define a duração mínima (segundos) para filtrar faixas curtas. 0 = desativado.
  void setMinTrackDuration(int seconds) {
    final clamped = seconds < 0 ? 0 : seconds;
    if (clamped == state.minTrackDurationSec) return;
    state = state.copyWith(minTrackDurationSec: clamped);
    _saveSettings();
  }

  /// Define as pastas selecionadas, escaneia e filtra músicas.
  Future<void> setSelectedFolders(List<String> folders) async {
    state = state.copyWith(
      selectedFolders: folders,
      status: LibraryStatus.loading,
    );
    await SettingsStorageService.saveMusicFolders(folders);
    // Modo automático: o que ficou desmarcado passa a ser exclusão (e
    // continua assim mesmo quando aparecem pastas novas).
    if (autoFolders && _hasFullScan) {
      final all = _extractFolders(_allScannedSongs);
      final known = SettingsStorageService.loadKnownFolders() ?? <String>{};
      await SettingsStorageService.saveFolderModel(
        known: {...known, ...all},
        excluded: {
          for (final f in all)
            if (!_isInsideAny(f, folders)) f,
        },
      );
    }

    // No Windows/Linux/macOS, as pastas selecionadas SÃO as raízes de scan
    // do filesystem (não há MediaStore para listar tudo previamente).
    // Em Android este chamada é no-op no backend.
    await MediaLibrary.instance.setScanFolders(folders);
    // Invalida cache de scan — força re-leitura com novas raízes.
    _allScannedSongs = const [];
    _hasFullScan = false;

    if (folders.isEmpty) {
      state = state.copyWith(
        status: LibraryStatus.needsFolderSetup,
        songs: [],
        albums: [],
        artists: [],
      );
      return;
    }

    if (_allScannedSongs.isNotEmpty) {
      await _applyFolderFilter(folders);
    } else {
      await _scanWithFolders(folders);
    }
  }

  /// Escaneia o dispositivo para descobrir todas as pastas com músicas.
  /// Retorna contagem de músicas por pasta para o picker UI.
  Future<Map<String, int>> discoverFolders() async {
    final hasPermission = await PermissionService.hasAudioPermission();
    if (!hasPermission) {
      final granted = await PermissionService.requestAudioPermission();
      if (!granted) return {};
    }

    try {
      _allScannedSongs = await _scanner.scanSongs();
      _hasFullScan = true;
      final folders = _extractFolders(_allScannedSongs);
      state = state.copyWith(allFolders: folders);

      final countMap = <String, int>{};
      for (final s in _allScannedSongs) {
        final f = s.folderPath;
        if (f.isNotEmpty) countMap[f] = (countMap[f] ?? 0) + 1;
      }
      return countMap;
    } catch (e) {
      debugPrint('Folder discovery failed: $e');
      return {};
    }
  }

  /// Escaneia uma única pasta para preview (FoldersPage), sem alterar o
  /// estado/cache da biblioteca. Permite mostrar a contagem de músicas
  /// imediatamente ao adicionar uma pasta no desktop.
  Future<List<Song>> scanFolderPreview(String folder) async {
    try {
      return await MediaLibrary.instance.scanFolder(folder);
    } catch (e) {
      debugPrint('Folder preview scan failed: $e');
      return [];
    }
  }

  /// Toggle favorito de uma música (persiste automaticamente).
  void toggleFavorite(String songId) {
    state = state.copyWith(
      songs: state.songs.map((s) {
        if (s.id == songId) return s.copyWith(isFavorite: !s.isFavorite);
        return s;
      }).toList(),
    );
    // Atualiza cache e persiste
    final favoriteIds = state.songs
        .where((s) => s.isFavorite)
        .map((s) => s.id)
        .toSet();
    _savedFavoriteIds = favoriteIds;
    SettingsStorageService.saveFavorites(favoriteIds);
  }

  /// Atualiza metadados de uma música na biblioteca e persiste o cache.
  Future<void> updateSong(Song updated) async {
    final newSongs = state.songs.map((s) {
      if (s.id == updated.id) return updated.copyWith(isFavorite: s.isFavorite);
      return s;
    }).toList();
    // Reconstruir álbuns e artistas para refletir mudanças de artista/álbum
    final albums = _buildAlbumsFromSongs(newSongs);
    final artists = _buildArtistsFromSongs(newSongs);
    state = state.copyWith(songs: newSongs, albums: albums, artists: artists);
    // A cópia do scan também muda — senão o próximo refresh/filtro repunha
    // os dados antigos.
    _allScannedSongs = [
      for (final s in _allScannedSongs) s.id == updated.id ? updated : s,
    ];
    _edits[updated.id] = _editOf(updated);
    _saveEdits();
    // Aguarda persistência do cache para garantir que os dados não sejam perdidos
    await _saveToCache(newSongs, albums, artists, immediate: true);
  }

  void removeSong(String songId) {
    final newSongs = state.songs.where((s) => s.id != songId).toList();
    // Tira-a também da cópia do scan: senão voltava no próximo refresh.
    _allScannedSongs = [
      for (final s in _allScannedSongs)
        if (s.id != songId) s,
    ];
    if (_edits.remove(songId) != null) _saveEdits();
    // Reconstrói álbuns/artistas para que as vistas derivadas (álbuns, artistas,
    // gêneros, pastas) também reflitam a remoção sem precisar de re-escanear.
    final albums = _buildAlbumsFromSongs(newSongs);
    final artists = _buildArtistsFromSongs(newSongs);
    state = state.copyWith(songs: newSongs, albums: albums, artists: artists);
    _saveToCache(newSongs, albums, artists);
  }

  /// Remove múltiplas músicas do dispositivo (usada para duplicadas).
  /// [toDelete] lista de Songs a remover; [toRemoveIds] IDs a remover da biblioteca.
  Future<Map<String, bool>> removeSongs(List<Song> toDelete) async {
    final results = <String, bool>{};
    for (final song in toDelete) {
      if (song.filePath.isEmpty) {
        removeSong(song.id);
        results[song.id] = true;
        continue;
      }
      final deleted = await _deleteSongFromDevice(song);
      if (deleted) removeSong(song.id);
      results[song.id] = deleted;
    }
    return results;
  }

  Future<bool> _deleteSongFromDevice(Song song) async {
    try {
      const channel = MethodChannel('com.constanza.media_tag');
      final result = await channel.invokeMethod<bool>('deleteSong', {
        'filePath': song.filePath,
        'songId': song.numericId,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Detecta grupos de músicas duplicadas na biblioteca.
  ///
  /// Critério principal: título normalizado + artista normalizado são idênticos.
  /// Normalização: lowercase, trim, remove conteúdo parentético (feat., official, etc.).
  List<List<Song>> findDuplicates() {
    final groups = <String, List<Song>>{};

    for (final song in state.songs) {
      final key = _normalizeDuplicateKey(song.title, song.artist);
      groups.putIfAbsent(key, () => []).add(song);
    }

    // Apenas grupos com 2+ músicas
    final duplicates = groups.values
        .where((group) => group.length >= 2)
        .toList();

    // Ordenar cada grupo: primeiro pela duração mais longa (provável melhor qualidade)
    for (final group in duplicates) {
      group.sort((a, b) => b.duration.compareTo(a.duration));
    }

    // Ordenar grupos por título
    duplicates.sort(
      (a, b) =>
          a.first.title.toLowerCase().compareTo(b.first.title.toLowerCase()),
    );

    return duplicates;
  }

  /// Regex pré-compilada para normalização de duplicatas.
  /// Executada uma vez por música — pre-compilar evita ~N compilações por scan.
  static final _duplicateParenRegex = RegExp(
    r'\s*\((?:feat\.?|ft\.?|featuring|official|lyrics?|audio|video|remaster(?:ed)?|live)[^)]*\)',
    caseSensitive: false,
  );
  static final _duplicateSpaceRegex = RegExp(r'\s+');

  /// Normaliza título+artista para chave de deduplicação.
  static String _normalizeDuplicateKey(String title, String artist) {
    String normalize(String s) {
      var n = s.toLowerCase().trim();
      // Remove conteúdo parentético comum: (feat. X), (official video), (lyrics), (audio), etc.
      n = n.replaceAll(_duplicateParenRegex, '');
      // Remove espaços extras
      n = n.replaceAll(_duplicateSpaceRegex, ' ').trim();
      return n;
    }

    return '${normalize(title)}|||${normalize(artist)}';
  }

  /// Carrega biblioteca do cache local.
  bool _loadFromCache() {
    try {
      final cache = SettingsStorageService.loadLibraryCache();
      if (cache == null) return false;

      final songsJson =
          (cache['songs'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final albumsJson =
          (cache['albums'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final artistsJson =
          (cache['artists'] as List?)?.cast<Map<String, dynamic>>() ?? [];

      if (songsJson.isEmpty) return false;

      final songs = songsJson.map(Song.fromJson).toList();
      final albums = albumsJson.map(Album.fromJson).toList();
      final artists = artistsJson.map(Artist.fromJson).toList();

      // Extrair pastas únicas (do cache = apenas pastas selecionadas)
      final folders = _extractFolders(songs);

      // Restaurar favoritos persistidos
      final ids = _savedFavoriteIds;
      final restored = ids.isEmpty
          ? songs
          : songs
                .map(
                  (s) => ids.contains(s.id) ? s.copyWith(isFavorite: true) : s,
                )
                .toList();

      state = state.copyWith(
        status: LibraryStatus.loaded,
        songs: restored,
        albums: albums,
        artists: artists,
        allFolders: folders,
      );
      // Reidrata os mapas id→path do backend Windows (no-op no Android).
      // Sem isto, queryArtwork retorna null após startup-from-cache porque
      // o filesystem nunca foi varrido nesta execução.
      MediaLibrary.instance.indexFromSongs(restored);
      // Também guarda em _allScannedSongs para que setSelectedFolders e
      // discoverFolders tenham um ponto de partida sem precisar re-escanear.
      _allScannedSongs = restored;
      _hasFullScan = false;
      return true;
    } catch (e) {
      debugPrint('Library cache load failed: $e');
      return false;
    }
  }

  /// Salva biblioteca no cache local.
  /// Usa debounce de 500ms para evitar re-serialização durante operações em lote
  /// (ex: removeSongs apaga várias faixas em sequência).
  /// [immediate] força gravação imediata (usado após scan/filter completo).
  Future<void> _saveToCache(
    List<Song> songs,
    List<Album> albums,
    List<Artist> artists, {
    bool immediate = false,
  }) async {
    if (immediate) {
      _cacheSaveTimer?.cancel();
      _cacheSaveTimer = null;
      await _flushCache(songs, albums, artists);
      return;
    }
    // Debounce: agenda persistência para daqui a 500ms
    _cacheSaveTimer?.cancel();
    _cacheSaveTimer = Timer(const Duration(milliseconds: 500), () {
      _flushCache(songs, albums, artists);
    });
  }

  Future<void> _flushCache(
    List<Song> songs,
    List<Album> albums,
    List<Artist> artists,
  ) async {
    try {
      await SettingsStorageService.saveLibraryCache({
        'songs': songs.map((s) => s.toJson()).toList(),
        'albums': albums.map((a) => a.toJson()).toList(),
        'artists': artists.map((a) => a.toJson()).toList(),
      });
    } catch (e) {
      debugPrint('Library cache save failed: $e');
    }
  }

  /// Extrai pastas únicas das músicas, ordenadas por nome.
  List<String> _extractFolders(List<Song> songs) {
    final folders = <String>{};
    for (final s in songs) {
      final f = s.folderPath;
      if (f.isNotEmpty) folders.add(f);
    }
    final sorted = folders.toList()..sort();
    return sorted;
  }

  /// Escaneia e filtra por pastas selecionadas.
  Future<void> _scanWithFolders(List<String> folders) async {
    try {
      final hasPermission = await PermissionService.hasAudioPermission();
      if (!hasPermission) {
        final granted = await PermissionService.requestAudioPermission();
        if (!granted) {
          state = state.copyWith(status: LibraryStatus.noPermission);
          return;
        }
      }

      _allScannedSongs = await _scanner.scanSongs();
      _hasFullScan = true;
      _lastRefresh = DateTime.now();
      await _applyFolderFilter(folders);
    } catch (e) {
      state = state.copyWith(
        status: LibraryStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  /// Persiste o conjunto de músicas excluídas e reaaplica o filtro da biblioteca.
  Future<void> setExcludedSongs(Set<String> ids) async {
    _savedExcludedIds = ids;
    await SettingsStorageService.saveExcludedSongs(ids);
    state = state.copyWith(excludedSongIds: ids);
    final folders = state.selectedFolders;
    if (folders.isNotEmpty) {
      await _applyFolderFilter(folders);
    }
  }

  /// Filtra músicas escaneadas por pastas e atualiza estado + cache.
  /// Match exato + prefixo: no Windows (e Linux/macOS) o usuário pica uma
  /// pasta-raiz esperando varredura recursiva. No Android cada subpasta com
  /// música aparece como item próprio, então o match exato continua sendo
  /// o caminho dominante — o prefixo só é exercido em desktop.
  static bool _isInsideAny(String songFolder, List<String> folders) {
    for (final f in folders) {
      if (songFolder == f) return true;
      // Trata tanto / quanto \\ como separador de subpastas.
      if (songFolder.startsWith('$f/') || songFolder.startsWith('$f\\')) {
        return true;
      }
    }
    return false;
  }

  /// Pastas padrão do Windows: Música (inclui a do OneDrive, se existir).
  static List<String> _windowsDefaultFolders() {
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return const [];
    final candidates = [
      '$home\\Music',
      '$home\\OneDrive\\Music',
      '$home\\OneDrive\\Música',
    ];
    return [
      for (final c in candidates)
        if (Directory(c).existsSync()) c,
    ];
  }

  /// No Android a biblioteca usa todas as pastas com áudio (sem pedir nada
  /// na primeira abertura); quem quiser tira pastas nas Configurações.
  static bool get autoFolders =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Pastas que não guardam música: notas de voz, gravações, toques…
  /// Ficam de fora por padrão (o utilizador pode voltar a marcá-las).
  @visibleForTesting
  static bool isJunkFolder(String path) {
    final p = path.toLowerCase().replaceAll('\\', '/');
    const parts = [
      'whatsapp',
      'telegram',
      '/android/media/',
      '/android/data/',
      'voice notes',
      'voice_notes',
      'recordings',
      'recorder',
      'call_rec',
      'callrecord',
      'call record',
      '/notifications',
      '/ringtones',
      '/alarms',
      '/miui/sound',
      '/system/media/audio',
      'audiorecord',
      'sound_recorder',
    ];
    return parts.any(p.contains);
  }

  /// Seleção efetiva no modo automático: todas as pastas do scan menos as
  /// excluídas. Pastas nunca vistas entram sozinhas (as de lixo não).
  /// Migra quem vinha do modelo antigo (lista de pastas escolhidas).
  List<String> _resolveAutoFolders() {
    final all = _extractFolders(_allScannedSongs);
    final known = SettingsStorageService.loadKnownFolders();
    final excluded = SettingsStorageService.loadExcludedFolders();
    if (known == null) {
      final legacy = SettingsStorageService.loadMusicFolders();
      if (legacy != null && legacy.isNotEmpty) {
        excluded.addAll(all.where((f) => !_isInsideAny(f, legacy)));
      } else {
        excluded.addAll(all.where(isJunkFolder));
      }
    } else {
      excluded.addAll(all.where((f) => !known.contains(f) && isJunkFolder(f)));
    }
    final selected = [
      for (final f in all)
        if (!excluded.contains(f)) f,
    ];
    unawaited(
      SettingsStorageService.saveFolderModel(
        known: {...?known, ...all},
        excluded: excluded,
      ),
    );
    unawaited(SettingsStorageService.saveMusicFolders(selected));
    return selected;
  }

  Future<void> _applyFolderFilter(List<String> folders) async {
    if (autoFolders && _hasFullScan) {
      folders = _resolveAutoFolders();
      state = state.copyWith(selectedFolders: folders);
    }
    final filtered = _allScannedSongs
        .where(
          (s) =>
              _isInsideAny(s.folderPath, folders) &&
              !_savedExcludedIds.contains(s.id),
        )
        .map(_withEdits)
        .toList();

    if (filtered.isEmpty) {
      state = state.copyWith(
        status: LibraryStatus.empty,
        songs: [],
        albums: [],
        artists: [],
        allFolders: _extractFolders(_allScannedSongs),
      );
      return;
    }

    final albums = _buildAlbumsFromSongs(filtered);
    final artists = _buildArtistsFromSongs(filtered);

    // Restaurar favoritos persistidos
    final ids = _savedFavoriteIds;
    final restored = ids.isEmpty
        ? filtered
        : filtered
              .map((s) => ids.contains(s.id) ? s.copyWith(isFavorite: true) : s)
              .toList();

    state = state.copyWith(
      status: LibraryStatus.loaded,
      songs: restored,
      albums: albums,
      artists: artists,
      allFolders: _extractFolders(_allScannedSongs),
      excludedSongIds: _savedExcludedIds,
    );

    await _saveToCache(restored, albums, artists, immediate: true);
    debugPrint(
      'Library: filtered ${restored.length} songs from ${folders.length} folders'
      ' (${_savedExcludedIds.length} songs excluded)',
    );
  }

  /// Constrói lista de álbuns a partir das músicas filtradas.
  List<Album> _buildAlbumsFromSongs(List<Song> songs) {
    final albumMap = <String, List<Song>>{};
    for (final s in songs) {
      final aid = s.albumId;
      if (aid != null && aid.isNotEmpty) {
        albumMap.putIfAbsent(aid, () => []).add(s);
      }
    }
    return albumMap.entries.map((e) {
        final first = e.value.first;
        return Album(
          id: first.albumId!,
          name: first.album,
          artist: first.artist,
          songCount: e.value.length,
        );
      }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Constrói lista de artistas a partir das músicas filtradas.
  ///
  /// Suporta músicas com múltiplos artistas ("feat.", "ft.", "&", ",", etc.):
  /// cada artista individual recebe sua própria entrada, acumulando todas as
  /// músicas em que aparece.
  List<Artist> _buildArtistsFromSongs(List<Song> songs) {
    // nome_lower → lista de músicas
    final artistSongMap = <String, List<Song>>{};
    // nome_lower → artistId (primeiro encontrado, para artwork)
    final artistIdMap = <String, String>{};
    // nome_lower → nome original preservando capitalização
    final artistNameMap = <String, String>{};

    for (final s in songs) {
      final individuals = _parseArtistNames(s.artist);
      for (final name in individuals) {
        final key = name.toLowerCase();
        artistSongMap.putIfAbsent(key, () => []).add(s);
        if (!artistNameMap.containsKey(key)) {
          artistNameMap[key] = name;
        }
        if (!artistIdMap.containsKey(key) &&
            s.artistId != null &&
            s.artistId!.isNotEmpty) {
          artistIdMap[key] = s.artistId!;
        }
      }
    }

    return artistSongMap.entries.map((e) {
        final albumIds = e.value
            .map((s) => s.albumId)
            .whereType<String>()
            .toSet();
        return Artist(
          id: artistIdMap[e.key] ?? e.key,
          name: artistNameMap[e.key] ?? e.key,
          songCount: e.value.length,
          albumCount: albumIds.length,
        );
      }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Regex pré-compilada para parsing de artistas.
  static final _artistFeatParenRegex = RegExp(
    r'\(\s*(?:feat\.?|ft\.?|featuring)\s+([^)]+)\)',
    caseSensitive: false,
  );
  static final _artistSplitRegex = RegExp(
    r'\s*[,;/]\s*'
    r'|\s+(?:feat\.?|ft\.?|featuring)\s+'
    r'|\s+[&×·]\s+'
    r'|\s+x\s+',
    caseSensitive: false,
  );

  /// Separa uma string de artistas nos nomes individuais.
  ///
  /// Reconhece qualquer número de artistas com os separadores:
  ///   ",", ";", "/", "feat.", "ft.", "featuring", "&", "×", "·", " x "
  /// Também suporta feat entre parênteses: "Artist A (feat. B, C)"
  static List<String> _parseArtistNames(String artistField) {
    // Expandir feat. parentético: "A (feat. B, C)" → "A feat. B, C"
    var field = artistField.replaceAllMapped(
      _artistFeatParenRegex,
      (m) => ' feat. ${m.group(1)}',
    );

    final parts = field.split(_artistSplitRegex);
    return parts.map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
  }

  @override
  void dispose() {
    _cacheSaveTimer?.cancel();
    super.dispose();
  }
}

/// Provider global da biblioteca.
final libraryProvider = StateNotifierProvider<LibraryNotifier, LibraryState>(
  (ref) => LibraryNotifier(),
);
