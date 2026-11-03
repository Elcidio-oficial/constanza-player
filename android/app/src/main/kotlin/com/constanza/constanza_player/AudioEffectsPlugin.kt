package com.constanza.constanza_player

import android.media.audiofx.BassBoost
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.Virtualizer
import android.os.Build
import com.ryanheise.just_audio.SpatialAudio
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Efeitos de áudio do player.
 *
 * Som espacial (3D/8D): renderização binaural própria dentro do ExoPlayer
 * (SpatialAudio, no just_audio local) — não usa os efeitos do sistema.
 *
 * EQ, Android 9+: DynamicsProcessing com 10 bandas, pré-amplificador e
 * limitador a −1 dBFS (subir bandas não satura). Variante de resolução
 * temporal (baixa latência) e só se reconfigura quando um valor muda de facto:
 * reconfigurar o efeito a cada movimento de slider provocava falhas no som.
 * Antes do Android 9: Equalizer do sistema + BassBoost, com a curva descida
 * pelo maior reforço.
 */
class AudioEffectsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private lateinit var channel: MethodChannel
    private var sessionId = 0

    private var dynamics: DynamicsProcessing? = null
    private var equalizer: Equalizer? = null
    private var bassBoost: BassBoost? = null
    private var virtualizer: Virtualizer? = null

    private var enabled = false
    private var bands = DoubleArray(FREQS.size)
    private var preampDb = 0.0
    private var bass = 0.0          // 0–10
    private var virt = 0.0          // 0–10

    // O que está aplicado no DynamicsProcessing (para não reconfigurar à toa).
    private var appliedGains: FloatArray? = null
    private var appliedInputGain = Float.NaN
    private var appliedEnabled: Boolean? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "com.constanza.audio_effects")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        releaseEffects()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> {
                initEffects(call.argument<Int>("sessionId") ?: 0)
                result.success(mapOf("pro" to (dynamics != null)))
            }
            "apply" -> {
                enabled = call.argument<Boolean>("enabled") ?: false
                val list = call.argument<List<Double>>("bands") ?: emptyList()
                bands = DoubleArray(FREQS.size) { list.getOrNull(it) ?: 0.0 }
                preampDb = call.argument<Double>("preamp") ?: 0.0
                bass = call.argument<Double>("bass") ?: 0.0
                virt = call.argument<Double>("virtualizer") ?: 0.0
                val mode = when (call.argument<String>("spatial")) {
                    "3d" -> SpatialAudio.MODE_3D
                    "8d" -> SpatialAudio.MODE_8D
                    else -> SpatialAudio.MODE_OFF
                }
                SpatialAudio.configure(
                    if (enabled) mode else SpatialAudio.MODE_OFF,
                    ((call.argument<Double>("intensity") ?: 6.0) / 10.0).toFloat(),
                    (call.argument<Double>("rotation") ?: 8.0).toFloat(),
                )
                applyAll()
                result.success(null)
            }
            "release" -> {
                releaseEffects()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ── Ciclo de vida ───────────────────────────────────────

    private fun initEffects(id: Int) {
        if (id == sessionId && (dynamics != null || equalizer != null)) return
        releaseEffects()
        sessionId = id
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            dynamics = try { createDynamics(id) } catch (_: Throwable) { null }
        }
        if (dynamics == null) {
            equalizer = try { Equalizer(0, id).apply { enabled = false } } catch (_: Throwable) { null }
            bassBoost = try { BassBoost(0, id).apply { enabled = false } } catch (_: Throwable) { null }
        }
        virtualizer = try { Virtualizer(0, id).apply { enabled = false } } catch (_: Throwable) { null }
        applyAll()
    }

    private fun releaseEffects() {
        listOf(dynamics, equalizer, bassBoost, virtualizer).forEach {
            try { it?.release() } catch (_: Throwable) {}
        }
        dynamics = null; equalizer = null; bassBoost = null; virtualizer = null
        appliedGains = null; appliedInputGain = Float.NaN; appliedEnabled = null
        sessionId = 0
    }

    // ── Aplicação ───────────────────────────────────────────

    private fun applyAll() {
        try {
            if (dynamics != null) applyDynamics() else applyLegacyEq()
            virtualizer?.let {
                val on = enabled && virt > 0
                if (it.enabled != on) it.enabled = on
                if (on) it.setStrength((virt * 100).toInt().coerceIn(0, 1000).toShort())
            }
        } catch (_: Throwable) {}
    }

    /** Ganho final de cada banda: curva + reforço de graves (só nas baixas). */
    private fun bandGain(i: Int): Double {
        val bassShape = when (FREQS[i]) { 31 -> 1.0; 62 -> 0.9; 125 -> 0.55; 250 -> 0.2; else -> 0.0 }
        return bands[i] + bass * 0.8 * bassShape
    }

    private fun applyDynamics() {
        val dp = dynamics ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        if (appliedEnabled != enabled) {
            dp.enabled = enabled
            appliedEnabled = enabled
        }
        if (!enabled) return

        val gains = FloatArray(FREQS.size) { bandGain(it).toFloat() }
        val previous = appliedGains
        if (previous == null) {
            val eq = DynamicsProcessing.Eq(true, true, FREQS.size)
            for (i in FREQS.indices) {
                val band = eq.getBand(i)
                band.isEnabled = true
                band.cutoffFrequency = CUTOFFS[i]
                band.gain = gains[i]
            }
            dp.setPreEqAllChannelsTo(eq)
        } else {
            // Só as bandas que mudaram, uma a uma.
            for (i in FREQS.indices) {
                if (abs(previous[i] - gains[i]) < 0.01f) continue
                dp.setPreEqBandAllChannelsTo(
                    i,
                    DynamicsProcessing.EqBand(true, CUTOFFS[i], gains[i]),
                )
            }
        }
        appliedGains = gains

        // Margem automática: metade do maior reforço (o limitador trata do resto).
        val headroom = gains.maxOf { max(0f, it) } * 0.5f
        val input = (preampDb.toFloat() - headroom)
        if (abs(input - appliedInputGain) >= 0.01f || appliedInputGain.isNaN()) {
            dp.setInputGainAllChannelsTo(input)
            appliedInputGain = input
        }
    }

    private fun applyLegacyEq() {
        val eq = equalizer
        if (eq != null) {
            if (eq.enabled != enabled) eq.enabled = enabled
            if (enabled) {
                val headroom = bands.maxOf { max(0.0, it) } + bass * 0.6
                val range = eq.bandLevelRange
                for (b in 0 until eq.numberOfBands) {
                    val center = eq.getCenterFreq(b.toShort()) / 1000.0
                    val level = (curveAt(center) + preampDb.coerceAtMost(0.0) - headroom) * 100
                    eq.setBandLevel(
                        b.toShort(),
                        level.toInt().coerceIn(range[0].toInt(), range[1].toInt()).toShort(),
                    )
                }
            }
        }
        bassBoost?.let {
            val on = enabled && bass > 0
            if (it.enabled != on) it.enabled = on
            if (on) it.setStrength((bass * 100).toInt().coerceIn(0, 1000).toShort())
        }
    }

    /** Curva das 10 bandas interpolada (em escala log) numa frequência qualquer. */
    private fun curveAt(hz: Double): Double {
        if (hz <= FREQS.first()) return bands.first()
        if (hz >= FREQS.last()) return bands.last()
        val i = FREQS.indexOfLast { it <= hz }
        val f0 = log10(FREQS[i].toDouble()); val f1 = log10(FREQS[i + 1].toDouble())
        val k = (log10(hz) - f0) / (f1 - f0)
        return bands[i] + (bands[i + 1] - bands[i]) * k
    }

    companion object {
        /** Centros das 10 bandas (Hz), como nos equalizadores gráficos de estúdio. */
        val FREQS = intArrayOf(31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)

        /** Limite superior de cada banda (média geométrica entre centros). */
        private val CUTOFFS = FloatArray(FREQS.size) { i ->
            if (i == FREQS.size - 1) 20000f
            else sqrt(FREQS[i].toDouble() * FREQS[i + 1]).toFloat()
        }

        private fun createDynamics(id: Int): DynamicsProcessing? {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
            val config = DynamicsProcessing.Config.Builder(
                // Resolução temporal: menos latência e menos CPU por bloco do
                // que a variante de frequência, que pode causar falhas.
                DynamicsProcessing.VARIANT_FAVOR_TIME_RESOLUTION,
                2,                  // estéreo
                true, FREQS.size,   // pré-EQ: o EQ gráfico
                false, 0,           // compressor multibanda: não
                false, 0,           // pós-EQ: não
                true,               // limitador
            ).build()
            val dp = DynamicsProcessing(0, id, config)
            // Limitador transparente a −1 dBFS: impede a saturação digital.
            dp.setLimiterAllChannelsTo(
                DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -1f, 0f),
            )
            dp.enabled = false
            return dp
        }
    }
}
