// Égaliseur : 10 bandes réglables ou mode simple (graves, médiums, aigus), avec des préréglages.
// Mêmes réglages et préréglages que Player Mac et iPhone (Equalizer.swift).
// Android : égaliseur du système (5 bandes le plus souvent), réglé d'après nos 10 bandes.
// Linux : filtres « equalizer » de mpv (une octave de large, comme sur Mac).
// Windows : le moteur de lecture actuel n'a pas d'égaliseur.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'l10n/l10n.dart';
import 'mpv_audio.dart';
import 'stores.dart';

class EqPreset {
  const EqPreset(this.id, this.name, this.gains);

  /// Nom affiché, dans la langue de Player (name reste le nom français de référence).
  String get label => switch (id) {
        'flat' => tr.eqFlat,
        'voice' => tr.eqVoice,
        'classical' => tr.eqClassical,
        'electro' => tr.eqElectro,
        'bass' => tr.eqBass,
        'soft' => tr.eqSoft,
        'small' => tr.eqSmall,
        'night' => tr.eqNight,
        _ => name,
      };
  final String id, name;
  final List<double> gains;
}

enum EqMode { simple, bands }

/// Égaliseur du système, branché sur le lecteur (Android seulement).
final androidEqualizer = Platform.isAndroid ? AndroidEqualizer() : null;

final equalizer = Equalizer();

class Equalizer extends ChangeNotifier {
  Equalizer() {
    enabled = prefs.getBool('eq-enabled') ?? false;
    mode = prefs.getString('eq-mode') == 'bands' ? EqMode.bands : EqMode.simple;
    final saved = (prefs.getStringList('eq-bands') ?? []).map(double.tryParse).toList();
    bands = saved.length == 10 && saved.every((g) => g != null) ? saved.cast<double>() : List.filled(10, 0.0);
    bass = prefs.getDouble('eq-bass') ?? 0;
    mid = prefs.getDouble('eq-mid') ?? 0;
    treble = prefs.getDouble('eq-treble') ?? 0;
    final p = prefs.getString('eq-preset') ?? 'flat';
    presetId = p == 'custom' ? null : p;
  }

  static const min = -12.0, max = 12.0;

  /// Étiquettes des 10 bandes (31 Hz à 16 kHz) ; centres à 31,25 Hz × 2ⁿ.
  static const labels = ['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];
  static double frequency(int band) => 31.25 * math.pow(2, band);

  /// Android, Linux et Windows (ces deux-là lisent par mpv).
  static bool get supported => Platform.isAndroid || Platform.isLinux || Platform.isWindows;

  static const presets = [
    EqPreset('flat', 'Neutre', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    EqPreset('voice', 'Voix (podcasts, radio parlée)', [-6, -4, -2, 0, 1, 3, 4, 3, 1, -1]),
    EqPreset('jazz', 'Jazz', [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
    EqPreset('classical', 'Classique', [3, 2, 1, 0, 0, 0, -1, 0, 2, 3]),
    EqPreset('rock', 'Rock', [4, 3, 1, -1, -2, -1, 1, 3, 4, 4]),
    EqPreset('pop', 'Pop', [-1, 0, 2, 3, 3, 1, 0, -1, -1, -1]),
    EqPreset('electro', 'Électro', [5, 4, 1, 0, -1, 1, 0, 1, 3, 4]),
    EqPreset('bass', 'Graves renforcés', [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]),
    EqPreset('soft', 'Aigus adoucis', [0, 0, 0, 0, 0, 0, -1, -3, -5, -6]),
    EqPreset('small', 'Petites enceintes', [-8, -4, 3, 3, 1, 0, 1, 2, 1, 0]),
    EqPreset('night', 'Écoute à faible volume', [5, 4, 2, 0, 0, 0, 0, 1, 3, 4]),
  ];

  /// Part de chaque bande prise par les curseurs du mode simple.
  static const _bassWeights = [1.0, 1, 0.8, 0.4, 0.1, 0, 0, 0, 0, 0];
  static const _midWeights = [0.0, 0, 0.1, 0.4, 0.8, 1, 0.8, 0.4, 0.1, 0];
  static const _trebleWeights = [0.0, 0, 0, 0, 0, 0.1, 0.4, 0.8, 1, 1];

  late bool enabled;
  late EqMode mode;
  late List<double> bands;
  late double bass, mid, treble;

  /// Préréglage choisi (null = réglage personnel).
  String? presetId;

  Timer? _pending;

  /// Ce qui est vraiment appliqué, bande par bande.
  List<double> get effectiveGains {
    if (mode == EqMode.bands) return bands;
    return [
      for (var i = 0; i < 10; i++)
        (bass * _bassWeights[i] + mid * _midWeights[i] + treble * _trebleWeights[i]).clamp(min, max).toDouble(),
    ];
  }

  /// L'égaliseur change le son : allumé et pas à plat.
  bool get active => enabled && effectiveGains.any((g) => g.abs() >= 0.05);

  void setEnabled(bool on) {
    enabled = on;
    _save();
  }

  void setMode(EqMode m) {
    mode = m;
    _save();
  }

  void choose(EqPreset p) {
    bands = [...p.gains];
    // En mode simple, les trois curseurs prennent la couleur du préréglage.
    bass = (p.gains[0] + p.gains[1] + p.gains[2]) / 3;
    mid = (p.gains[4] + p.gains[5] + p.gains[6]) / 3;
    treble = (p.gains[7] + p.gains[8] + p.gains[9]) / 3;
    presetId = p.id;
    if (!enabled && p.id != 'flat') enabled = true;
    _save();
  }

  void setBand(int i, double value) {
    bands = [...bands]..[i] = value.roundToDouble();
    presetId = null;
    _save();
  }

  void setSimple({double? bass, double? mid, double? treble}) {
    if (bass != null) this.bass = bass.roundToDouble();
    if (mid != null) this.mid = mid.roundToDouble();
    if (treble != null) this.treble = treble.roundToDouble();
    presetId = null;
    _save();
  }

  void reset() => choose(presets.first);

  void _save() {
    prefs.setBool('eq-enabled', enabled);
    prefs.setString('eq-mode', mode.name);
    prefs.setStringList('eq-bands', [for (final g in bands) '$g']);
    prefs.setDouble('eq-bass', bass);
    prefs.setDouble('eq-mid', mid);
    prefs.setDouble('eq-treble', treble);
    prefs.setString('eq-preset', presetId ?? 'custom');
    notifyListeners();
    // Pendant qu'on fait glisser un curseur, le son n'est mis à jour qu'à la pause du geste :
    // mpv reconstruit ses filtres à chaque changement.
    _pending?.cancel();
    _pending = Timer(const Duration(milliseconds: 120), apply);
  }

  // MARK: Application au son

  /// Envoie les réglages au moteur de lecture. Appelé au lancement, puis à chaque changement.
  Future<void> apply() async {
    try {
      if (Platform.isLinux || Platform.isWindows) {
        await MpvAudio.setAudioFilter(mpvFilter(active ? effectiveGains : null));
      } else if (androidEqualizer != null) {
        await _applyAndroid(androidEqualizer!);
      }
    } catch (_) {
      // Lecteur pas encore prêt : les réglages seront repris au prochain appel.
    }
  }

  /// Gain le plus haut : on baisse d'autant l'ensemble, pour que les bandes remontées ne saturent pas.
  static double headroom(List<double> gains) => gains.fold(0.0, math.max);

  /// Chaîne de filtres de mpv : pré-atténuation puis un filtre en cloche d'une octave par bande.
  static String mpvFilter(List<double>? gains) {
    if (gains == null || gains.every((g) => g.abs() < 0.05)) return '';
    final parts = <String>[];
    final pre = headroom(gains);
    if (pre > 0) parts.add('volume=volume=-${pre.toStringAsFixed(1)}dB');
    for (var i = 0; i < gains.length; i++) {
      if (gains[i].abs() < 0.05) continue;
      parts.add('equalizer=f=${frequency(i)}:t=o:w=1:g=${gains[i].toStringAsFixed(1)}');
    }
    return 'lavfi=[${parts.join(',')}]';
  }

  /// Gain de nos 10 bandes à une fréquence donnée (interpolé sur une échelle d'octaves).
  static double gainAt(List<double> gains, double hz) {
    final x = (math.log(hz / 31.25) / math.ln2).clamp(0.0, gains.length - 1.0);
    final i = x.floor();
    if (i >= gains.length - 1) return gains.last;
    final t = x - i;
    return gains[i] * (1 - t) + gains[i + 1] * t;
  }

  Future<void> _applyAndroid(AndroidEqualizer eq) async {
    if (!active) {
      await eq.setEnabled(false);
      return;
    }
    final gains = effectiveGains;
    final pre = headroom(gains);
    final p = await eq.parameters;
    for (final band in p.bands) {
      final g = (gainAt(gains, band.centerFrequency) - pre).clamp(p.minDecibels, p.maxDecibels);
      await band.setGain(g.toDouble());
    }
    await eq.setEnabled(true);
  }
}

// MARK: Écran

class EqualizerPage extends StatelessWidget {
  const EqualizerPage({super.key});

  static String db(double v) {
    final n = v.round();
    return n > 0 ? '+$n dB' : '$n dB';
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr.equalizer)),
      body: ListenableBuilder(
        listenable: equalizer,
        builder: (context, _) {
          final eq = equalizer;
          if (!Equalizer.supported) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(tr.eqNotOnWindows, textAlign: TextAlign.center),
              ),
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
                SwitchListTile(title: Text(tr.equalizer), value: eq.enabled, onChanged: eq.setEnabled),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: eq.presetId ?? 'custom',
                        decoration: InputDecoration(labelText: tr.eqPreset, border: OutlineInputBorder(), isDense: true),
                        items: [
                          for (final p in Equalizer.presets) DropdownMenuItem(value: p.id, child: Text(p.label)),
                          if (eq.presetId == null) DropdownMenuItem(value: 'custom', child: Text(tr.eqCustom)),
                        ],
                        onChanged: (id) {
                          final p = Equalizer.presets.where((p) => p.id == id).firstOrNull;
                          if (p != null) eq.choose(p);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    TextButton(onPressed: eq.reset, child: Text(tr.reset)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: SegmentedButton<EqMode>(
                    segments: [
                      ButtonSegment(value: EqMode.simple, label: Text(tr.eqSimple)),
                      ButtonSegment(value: EqMode.bands, label: Text(tr.eqTenBands)),
                    ],
                    selected: {eq.mode},
                    onSelectionChanged: (s) => eq.setMode(s.first),
                  ),
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: eq.enabled ? 1 : 0.5,
                  child: IgnorePointer(
                    ignoring: !eq.enabled,
                    child: eq.mode == EqMode.simple ? _simple(eq) : _bands(context, eq),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                      Platform.isAndroid
                          ? tr.eqAndroidHelp + tr.eqVolumeHelp
                          : tr.eqVolumeHelp,
                      style: muted),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _simple(Equalizer eq) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(children: [
          _row(tr.eqBassBand, eq.bass, (v) => eq.setSimple(bass: v)),
          _row(tr.eqMids, eq.mid, (v) => eq.setSimple(mid: v)),
          _row(tr.eqTreble, eq.treble, (v) => eq.setSimple(treble: v)),
        ]),
      );

  Widget _row(String title, double value, ValueChanged<double> onChanged) => Row(children: [
        SizedBox(width: 88, child: Padding(padding: const EdgeInsets.only(left: 8), child: Text(title))),
        Expanded(
          child: Slider(
            value: value.clamp(Equalizer.min, Equalizer.max),
            min: Equalizer.min,
            max: Equalizer.max,
            divisions: 24,
            label: db(value),
            semanticFormatterCallback: db,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 60, child: Text(db(value), textAlign: TextAlign.end, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]))),
        const SizedBox(width: 8),
      ]);

  /// Dix curseurs verticaux, de 31 Hz à 16 kHz.
  Widget _bands(BuildContext context, Equalizer eq) {
    final small = Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(children: [
        for (var i = 0; i < 10; i++)
          Expanded(
            child: Column(children: [
              Text(db(eq.bands[i]).replaceAll(' dB', ''), style: small),
              SizedBox(
                height: 200,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Semantics(
                    label: '${Equalizer.labels[i]} Hz',
                    child: Slider(
                      value: eq.bands[i].clamp(Equalizer.min, Equalizer.max),
                      min: Equalizer.min,
                      max: Equalizer.max,
                      divisions: 24,
                      semanticFormatterCallback: db,
                      onChanged: (v) => eq.setBand(i, v),
                    ),
                  ),
                ),
              ),
              Text(Equalizer.labels[i], style: small),
            ]),
          ),
      ]),
    );
  }
}
