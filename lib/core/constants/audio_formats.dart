/// Formatos de áudio aceites pelo app.
///
/// Android: o ExoPlayer usa os codecs do aparelho e, quando falta algum, o
/// descodificador FFmpeg embutido (ver packages/just_audio). Windows: libmpv
/// toca todos.
abstract final class AudioFormats {
  /// Comprimidos com perdas.
  static const lossy = {
    '.mp3',
    '.mp2',
    '.aac',
    '.m4a',
    '.m4b',
    '.mp4',
    '.3gp',
    '.ogg',
    '.oga',
    '.opus',
    '.webm',
    '.wma',
    '.amr',
    '.awb',
    '.ac3',
    '.eac3',
    '.mpc',
  };

  /// Sem perdas (inclui PCM sem compressão).
  static const lossless = {
    '.flac',
    '.wav',
    '.alac',
    '.aif',
    '.aiff',
    '.aifc',
    '.ape',
    '.wv',
    '.tta',
    '.dsf',
    '.dff',
    '.mka',
  };

  static const all = {...lossy, ...lossless};

  /// Extensão em minúsculas com ponto (".flac"), ou '' se não houver.
  static String extensionOf(String pathOrName) {
    final slash = pathOrName.lastIndexOf(RegExp(r'[/\\]'));
    final name = slash >= 0 ? pathOrName.substring(slash + 1) : pathOrName;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot).toLowerCase() : '';
  }

  static bool isAudio(String pathOrName) =>
      all.contains(extensionOf(pathOrName));

  /// `.m4a` pode ser AAC ou ALAC; sem ler o ficheiro conta como com perdas.
  static bool isLossless(String pathOrName) =>
      lossless.contains(extensionOf(pathOrName));
}
