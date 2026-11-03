package com.ryanheise.just_audio;

/**
 * Controlo do som espacial (Constanza), sem dependências do media3 para o app
 * o poder chamar diretamente. O {@link SpatialAudioProcessor} lê estes valores
 * na thread de áudio.
 */
public final class SpatialAudio {
    private SpatialAudio() {}

    public static final int MODE_OFF = 0;
    public static final int MODE_3D = 1;
    public static final int MODE_8D = 2;

    static volatile int mode = MODE_OFF;
    static volatile float intensity = 0.6f;
    static volatile float rotationSeconds = 8f;

    /** Seguro a partir de qualquer thread. */
    public static void configure(int newMode, float newIntensity, float newRotationSeconds) {
        intensity = Math.max(0f, Math.min(1f, newIntensity));
        rotationSeconds = Math.max(2f, Math.min(30f, newRotationSeconds));
        mode = newMode;
    }
}
