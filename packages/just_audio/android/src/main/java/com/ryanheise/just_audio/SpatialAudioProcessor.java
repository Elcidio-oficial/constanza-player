package com.ryanheise.just_audio;

import androidx.media3.common.C;
import androidx.media3.common.audio.BaseAudioProcessor;
import java.nio.ByteBuffer;

/**
 * Renderização binaural em tempo real (Constanza): 3D e 8D.
 *
 * <p>Cada canal da música vira um altifalante virtual numa posição à volta da
 * cabeça. Para cada ouvido aplica-se o modelo esférico de cabeça de Brown e
 * Duda (1998), a aproximação clássica de uma HRTF:
 * <ul>
 *   <li>ITD — atraso interaural (até ~0,65 ms), com atraso fracionário;</li>
 *   <li>ILD — sombra da cabeça: filtro de 1.ª ordem cujo zero depende do
 *       ângulo de incidência (o ouvido do lado oposto perde os agudos);</li>
 *   <li>pista de trás — os agudos caem quando a fonte passa atrás da cabeça,
 *       o que ajuda a distinguir frente e trás;</li>
 *   <li>sala — reverberação estéreo (Freeverb reduzido) para "externalizar"
 *       o som, que deixa de parecer dentro da cabeça.</li>
 * </ul>
 * 3D: os dois altifalantes ficam à frente (±30°…±60°), como um par de
 * colunas numa sala. 8D: o par gira 360° à volta da cabeça.
 *
 * <p>As mudanças de posição são suavizadas a cada 32 amostras e a entrada e
 * saída dos modos faz-se com uma mistura gradual, sem cliques. Desligado, o
 * áudio passa sem alterações.
 */
public final class SpatialAudioProcessor extends BaseAudioProcessor {

    // Parâmetros vêm de SpatialAudio (controlado pelo app).
    private static final int MODE_OFF = SpatialAudio.MODE_OFF;
    private static final int MODE_3D = SpatialAudio.MODE_3D;
    private static final int MODE_8D = SpatialAudio.MODE_8D;

    // ── Constantes do modelo ────────────────────────────────
    private static final double HEAD_RADIUS = 0.0875; // m
    private static final double SOUND_SPEED = 343.0;  // m/s
    private static final double ALPHA_MIN = 0.1;
    private static final double THETA_MIN = Math.toRadians(150);
    private static final int BLOCK = 32;
    private static final int DELAY_SIZE = 256;        // potência de 2 > ITD máximo (~127 amostras a 192 kHz)
    private static final float CLIP_KNEE = 0.89f;

    private int sampleRate;
    private int inChannels;

    // Estado por fonte (0 = esquerda, 1 = direita).
    private float[][] delay;          // linha de atraso de cada fonte
    private int delayPos;
    private final double[] azimuth = new double[2];   // posição atual (rad)
    private double phase;                              // rotação do 8D
    // Estado por fonte × ouvido: [fonte][ouvido]
    private final double[][] dPrev = new double[2][2], dNext = new double[2][2];
    private final double[][] b0 = new double[2][2], b1 = new double[2][2], a1 = new double[2][2];
    private final double[][] sx1 = new double[2][2], sy1 = new double[2][2];
    private final double[][] lp = new double[2][2];
    private final double[] rear = new double[2];
    private double lpCoef;

    private double mix;       // 0 = seco, 1 = binaural
    private double wet;       // nível da sala
    private boolean primed;

    private final Reverb reverb = new Reverb();

    @Override
    protected AudioFormat onConfigure(AudioFormat in) {
        if (in.encoding != C.ENCODING_PCM_16BIT || in.channelCount < 1 || in.channelCount > 2) {
            return AudioFormat.NOT_SET; // formato não suportado: fica fora da cadeia
        }
        return new AudioFormat(in.sampleRate, 2, C.ENCODING_PCM_16BIT);
    }

    @Override
    protected void onFlush() {
        AudioFormat f = inputAudioFormat;
        if (f == AudioFormat.NOT_SET) return;
        if (delay == null || f.sampleRate != sampleRate) {
            sampleRate = f.sampleRate;
            delay = new float[2][DELAY_SIZE];
            reverb.init(sampleRate);
            lpCoef = Math.exp(-2 * Math.PI * 5000.0 / sampleRate);
        } else {
            for (float[] d : delay) java.util.Arrays.fill(d, 0f);
            reverb.clear();
        }
        inChannels = f.channelCount;
        delayPos = 0;
        for (double[] r : sx1) java.util.Arrays.fill(r, 0);
        for (double[] r : sy1) java.util.Arrays.fill(r, 0);
        for (double[] r : lp) java.util.Arrays.fill(r, 0);
        primed = false;
    }

    @Override
    protected void onReset() {
        delay = null;
        sampleRate = 0;
        mix = 0;
        primed = false;
    }

    @Override
    public void queueInput(ByteBuffer input) {
        final int ch = inChannels;
        final int frames = input.remaining() / (2 * ch);
        if (frames == 0) return;
        ByteBuffer out = replaceOutputBuffer(frames * 4);
        final int mode = SpatialAudio.mode;
        final double targetMix = mode == MODE_OFF ? 0 : 1;

        // Desligado e já sem cauda de mistura: passa direto.
        if (mode == MODE_OFF && mix == 0) {
            int pos = input.position();
            for (int i = 0; i < frames; i++) {
                short l = input.getShort(pos);
                short r = ch == 2 ? input.getShort(pos + 2) : l;
                pos += 2 * ch;
                out.putShort(l);
                out.putShort(r);
            }
            input.position(input.limit());
            out.flip();
            return;
        }

        final double intensity = SpatialAudio.intensity;
        final double mixStep = 1.0 / (0.08 * sampleRate); // 80 ms de transição
        int pos = input.position();
        int done = 0;
        while (done < frames) {
            int n = Math.min(BLOCK, frames - done);
            updateGeometry(mode, intensity, n);
            double invN = 1.0 / n;
            for (int k = 0; k < n; k++) {
                float inL = input.getShort(pos) / 32768f;
                float inR = ch == 2 ? input.getShort(pos + 2) / 32768f : inL;
                pos += 2 * ch;

                delay[0][delayPos] = inL;
                delay[1][delayPos] = inR;

                double t = k * invN;
                double earL = 0, earR = 0;
                for (int s = 0; s < 2; s++) {
                    double g = 1.0 - 0.15 * rear[s]; // um pouco mais distante atrás
                    for (int e = 0; e < 2; e++) {
                        double d = dPrev[s][e] + (dNext[s][e] - dPrev[s][e]) * t;
                        double x = readDelay(delay[s], d);
                        // Sombra da cabeça (Brown–Duda, transformada bilinear).
                        double y = b0[s][e] * x + b1[s][e] * sx1[s][e] - a1[s][e] * sy1[s][e];
                        sx1[s][e] = x;
                        sy1[s][e] = y;
                        // Pista de trás: passa-baixo a 5 kHz misturado pelo "atrás".
                        double l = lp[s][e] = (1 - lpCoef) * y + lpCoef * lp[s][e];
                        y += rear[s] * 0.6 * (l - y);
                        if (e == 0) earL += y * g; else earR += y * g;
                    }
                }
                earL *= 0.62;
                earR *= 0.62;

                float[] rv = reverb.process((float) ((inL + inR) * 0.5));
                earL += rv[0] * wet;
                earR += rv[1] * wet;

                // Mistura gradual entre seco e binaural.
                if (mix < targetMix) mix = Math.min(targetMix, mix + mixStep);
                else if (mix > targetMix) mix = Math.max(targetMix, mix - mixStep);
                double outL = inL + (earL - inL) * mix;
                double outR = inR + (earR - inR) * mix;

                out.putShort(toPcm(outL));
                out.putShort(toPcm(outR));
                delayPos = (delayPos + 1) & (DELAY_SIZE - 1);
            }
            done += n;
        }
        input.position(input.limit());
        out.flip();
    }

    /** Recalcula posições, filtros e atrasos para o próximo bloco. */
    private final double[] target = new double[2]; // reutilizado: nada de alocações no áudio

    private void updateGeometry(int mode, double intensity, int n) {
        double targetWet;
        if (mode == MODE_8D) {
            phase += 2 * Math.PI * n / (sampleRate * (double) SpatialAudio.rotationSeconds);
            if (phase > 2 * Math.PI) phase -= 2 * Math.PI;
            double spread = Math.toRadians(18 + 14 * intensity);
            target[0] = phase - spread;
            target[1] = phase + spread;
            targetWet = 0.16 + 0.18 * intensity;
        } else {
            double w = Math.toRadians(30 + 30 * intensity);
            target[0] = -w;
            target[1] = w;
            targetWet = mode == MODE_3D ? 0.08 + 0.12 * intensity : 0;
        }
        double follow = primed ? (mode == MODE_8D ? 0.35 : 0.02) : 1.0;
        primed = true;
        wet += (targetWet - wet) * 0.02;

        for (int s = 0; s < 2; s++) {
            azimuth[s] += wrap(target[s] - azimuth[s]) * follow;
            double az = azimuth[s];
            rear[s] = Math.max(0, -Math.cos(az));
            for (int e = 0; e < 2; e++) {
                // Ouvido esquerdo a −90°, direito a +90°.
                double ear = e == 0 ? -Math.PI / 2 : Math.PI / 2;
                double theta = Math.abs(wrap(az - ear)); // 0 = de frente para o ouvido
                dPrev[s][e] = dNext[s][e];
                dNext[s][e] = itdSamples(theta);
                if (!(dPrev[s][e] > 0)) dPrev[s][e] = dNext[s][e];
                headShadow(theta, s, e);
            }
        }
    }

    /** ITD de Brown–Duda, com o mínimo deslocado para zero (em amostras). */
    private double itdSamples(double theta) {
        double ac = HEAD_RADIUS / SOUND_SPEED;
        double tau = theta < Math.PI / 2
                ? ac * (1 - Math.cos(theta))
                : ac * (theta - Math.PI / 2 + 1);
        return 1 + tau * sampleRate; // +1: leitura sempre no passado
    }

    /** Coeficientes do filtro de sombra da cabeça para o ângulo de incidência. */
    private void headShadow(double theta, int s, int e) {
        double alpha = (1 + ALPHA_MIN / 2) + (1 - ALPHA_MIN / 2) * Math.cos(theta / THETA_MIN * Math.PI);
        double w0 = SOUND_SPEED / HEAD_RADIUS;
        double tk = (1 / (2 * w0)) * (2.0 * sampleRate); // T·K com K = 2·fs
        double norm = 1 + tk;
        b0[s][e] = (1 + alpha * tk) / norm;
        b1[s][e] = (1 - alpha * tk) / norm;
        a1[s][e] = (1 - tk) / norm;
    }

    private double readDelay(float[] buf, double d) {
        int i = (int) d;
        double frac = d - i;
        float a = buf[(delayPos - i) & (DELAY_SIZE - 1)];
        float b = buf[(delayPos - i - 1) & (DELAY_SIZE - 1)];
        return a + (b - a) * frac;
    }

    private static double wrap(double a) {
        while (a > Math.PI) a -= 2 * Math.PI;
        while (a < -Math.PI) a += 2 * Math.PI;
        return a;
    }

    /** Converte para 16 bits com joelho suave (nunca satura de forma dura). */
    private static short toPcm(double v) {
        double a = Math.abs(v);
        if (a > CLIP_KNEE) {
            double over = (a - CLIP_KNEE) / (1 - CLIP_KNEE);
            a = CLIP_KNEE + (1 - CLIP_KNEE) * Math.tanh(over);
            v = Math.copySign(a, v);
        }
        int s = (int) Math.round(v * 32767);
        if (s > 32767) s = 32767;
        else if (s < -32768) s = -32768;
        return (short) s;
    }

    /** Reverberação estéreo (Freeverb com 4 pentes e 2 passa-tudo por canal). */
    private static final class Reverb {
        private static final int[] COMBS = {1116, 1188, 1277, 1356};
        private static final int[] ALLPASSES = {556, 441};
        private static final int SPREAD = 23;
        private static final float FEEDBACK = 0.80f;
        private static final float DAMP = 0.35f;

        private final float[][][] comb = new float[2][4][];
        private final int[][] combPos = new int[2][4];
        private final float[][] combFilt = new float[2][4];
        private final float[][][] ap = new float[2][2][];
        private final int[][] apPos = new int[2][2];
        private final float[] out = new float[2];

        void init(int sampleRate) {
            double scale = sampleRate / 44100.0;
            for (int c = 0; c < 2; c++) {
                for (int i = 0; i < 4; i++) {
                    comb[c][i] = new float[(int) ((COMBS[i] + c * SPREAD) * scale)];
                }
                for (int i = 0; i < 2; i++) {
                    ap[c][i] = new float[(int) ((ALLPASSES[i] + c * SPREAD) * scale)];
                }
            }
            clear();
        }

        void clear() {
            for (int c = 0; c < 2; c++) {
                for (int i = 0; i < 4; i++) {
                    if (comb[c][i] != null) java.util.Arrays.fill(comb[c][i], 0f);
                    combPos[c][i] = 0;
                    combFilt[c][i] = 0;
                }
                for (int i = 0; i < 2; i++) {
                    if (ap[c][i] != null) java.util.Arrays.fill(ap[c][i], 0f);
                    apPos[c][i] = 0;
                }
            }
        }

        float[] process(float in) {
            float x = in * 0.03f;
            for (int c = 0; c < 2; c++) {
                float acc = 0;
                for (int i = 0; i < 4; i++) {
                    float[] buf = comb[c][i];
                    int p = combPos[c][i];
                    float y = buf[p];
                    combFilt[c][i] = y * (1 - DAMP) + combFilt[c][i] * DAMP;
                    buf[p] = x + combFilt[c][i] * FEEDBACK;
                    combPos[c][i] = (p + 1) % buf.length;
                    acc += y;
                }
                for (int i = 0; i < 2; i++) {
                    float[] buf = ap[c][i];
                    int p = apPos[c][i];
                    float b = buf[p];
                    float y = -acc + b;
                    buf[p] = acc + b * 0.5f;
                    apPos[c][i] = (p + 1) % buf.length;
                    acc = y;
                }
                out[c] = acc;
            }
            return out;
        }
    }
}
