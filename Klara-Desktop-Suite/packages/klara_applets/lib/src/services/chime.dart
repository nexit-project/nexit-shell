import 'dart:math' as math;
import 'dart:typed_data';

/// The sound of a notification: two soft bells, the second a fourth higher.
/// Made here rather than read from a file. 16 bit, one channel, [chimeRate].
Int16List chime() {
  const notes = [(at: 0.0, hz: 880.0), (at: 0.11, hz: 1174.66)];
  final out = Int16List((chimeRate * 0.75).round());
  for (var i = 0; i < out.length; i++) {
    final t = i / chimeRate;
    var v = 0.0;
    for (final n in notes) {
      final s = t - n.at;
      if (s < 0) continue;
      // In within 4 ms, so that it does not click; the overtone fades sooner.
      final struck = math.min(1, s / 0.004), turn = 2 * math.pi * n.hz * s;
      v += struck * (math.sin(turn) * math.exp(-7 * s) + 0.25 * math.sin(2 * turn) * math.exp(-14 * s));
    }
    // Out to silence at the end.
    final left = math.min(1, (out.length - i) / (chimeRate * 0.08));
    out[i] = (v * left * 0.25 * 32767).round().clamp(-32768, 32767);
  }
  return out;
}

const chimeRate = 44100;
