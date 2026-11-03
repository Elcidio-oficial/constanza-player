# just_audio 0.10.6 — cópia local do Constanza

Cópia do pacote do pub.dev com uma única alteração funcional:

- `AudioPlayer.ensurePlayerInitialized()` usa um `DefaultRenderersFactory` cujo
  `AudioSink` inclui `SpatialAudioProcessor` (renderização binaural 3D/8D,
  ver `SpatialAudioProcessor.java`). Com o modo desligado o processador deixa
  o áudio passar sem alterações.

Ao atualizar o just_audio: copiar a nova versão para aqui e reaplicar essa
alteração (procurar por `SpatialAudioProcessor`).
