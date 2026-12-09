// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 5: 🏮 孔明灯 — line-by-line port of prototype script lines 1300-1391.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';

class _Lantern {
  double x = 0, y = 0, z = 0, w = 0, h = 0, vy = 0, swayAmp = 0, swayFreq = 0, phase = 0, flickerFreq = 0;
}

class _EmberDust {
  _EmberDust(this.x, this.y, this.vy, this.vx, this.r, this.phase, this.freq, this.a);
  double x, y, vy, vx, r, phase, freq, a;
}

mixin LanternMode on EggEngineBase {
  final List<_Lantern> lanterns = [];
  final List<_EmberDust> emberDust = [];

  _Lantern makeLantern(bool randomY) {
    // Power curve: lots of poetic distant tiny lanterns, fewer mid, a few sculpted near lanterns
    final z = 0.12 + Math.pow(rand(), 1.75).toDouble() * 0.88;
    // Object literal fields evaluate in source order.
    final l = _Lantern();
    l.x = (0.04 + rand() * 0.92) * W;
    l.y = randomY ? (0.06 + rand() * 0.92) * H : H + 16 + rand() * 42;
    l.z = z;
    l.w = 3.0 + z * 8.2;
    l.h = 4.0 + z * 10.8;
    l.vy = -(6.5 + z * 12.0);
    l.swayAmp = 3.5 + (1 - z) * 5.0;
    l.swayFreq = 0.32 + rand() * 0.35;
    l.phase = rand() * Math.pi * 2;
    l.flickerFreq = 5.0 + rand() * 4.5;
    return l;
  }

  /// Load-time top-level statements of this section, in source order.
  void initStaticsLantern() {
    cp('L1314');
    lanterns.clear();
    for (var i = 0; i < 26; i++) {
      lanterns.add(makeLantern(true));
    }
    // .sort((a, b) => a.z - b.z) — JS sort is stable: stable insertion sort.
    for (var i = 1; i < lanterns.length; i++) {
      final cur = lanterns[i];
      var j = i - 1;
      while (j >= 0 && lanterns[j].z - cur.z > 0) {
        lanterns[j + 1] = lanterns[j];
        j--;
      }
      lanterns[j + 1] = cur;
    }

    cp('L1315');
    emberDust.clear();
    for (var i = 0; i < 48; i++) {
      final x = rand() * 844, y = rand() * 390;
      final vy = -(8 + rand() * 16), vx = (rand() - 0.5) * 6;
      final r = 0.38 + rand() * 0.58, phase = rand() * Math.pi * 2, freq = 1.5 + rand() * 2.5;
      final a = 0.25 + rand() * 0.45;
      emberDust.add(_EmberDust(x, y, vy, vx, r, phase, freq, a));
    }
  }

  void drawLanternMode(double t, double dt) {
    // Rising warm-gold thermal embers (pinpoints, zero blur!)
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    for (final e in emberDust) {
      e.y += e.vy * dt;
      e.x += (e.vx - tiltX * 24.0 + Math.sin(t * 0.9 + e.phase) * 4.5) * dt;
      if (e.x < -10) e.x = W + 8;
      if (e.x > W + 10) e.x = -8;
      if (e.y < -8) {
        e.y = H + 6;
        e.x = rand() * W;
      }
      final a = e.a * (0.55 + 0.45 * Math.sin(t * e.freq + e.phase)) * Math.min(1.0, e.y / 60);
      ctx.fillStyle = 'rgba(255, 214, 134, $a)';
      ctx.beginPath();
      ctx.arc(e.x, e.y, e.r, 0, Math.pi * 2);
      ctx.fill();
    }
    ctx.restore();

    for (var i = 0; i < lanterns.length; i++) {
      final l = lanterns[i];
      l.y += l.vy * dt;
      l.x += (-tiltX * (16.0 + l.z * 20.0) + Math.sin(t * l.swayFreq + l.phase) * l.swayAmp) * dt;
      if (l.x < -16) l.x = W + 14;
      if (l.x > W + 16) l.x = -14;
      if (l.y < -22) {
        lanterns[i] = makeLantern(false);
        continue;
      }

      final hNorm = Math.max(0.0, Math.min(1.0, l.y / H));
      final scale = 0.56 + 0.44 * hNorm;
      final fade = Math.min(1.0, hNorm / 0.14) * (0.38 + 0.62 * l.z);
      final w = l.w * scale, h = l.h * scale;
      final flicker = 0.90 + 0.10 * Math.sin(t * l.flickerFreq + l.phase);

      ctx.save();
      ctx.translate(l.x, l.y);
      ctx.rotate(-tiltX * 0.24 + Math.cos(t * l.swayFreq + l.phase) * 0.055);

      // TIGHT warm air-glow hugging lantern body (1.00x h — warm & cozy, NEVER a big blurry ball)
      ctx.save();
      ctx.globalCompositeOperation = 'lighter';
      final auraR = h * 1.00;
      final aura = ctx.createRadialGradient(0, h * 0.14, 0, 0, h * 0.14, auraR);
      aura.addColorStop(0.0, 'rgba(255, 206, 126, ${0.22 * fade * flicker})');
      aura.addColorStop(0.55, 'rgba(255, 166, 82, ${0.07 * fade * flicker})');
      aura.addColorStop(1.0, 'rgba(255, 146, 62, 0.00)');
      ctx.fillStyle = aura;
      ctx.beginPath();
      ctx.arc(0, h * 0.14, auraR, 0, Math.pi * 2);
      ctx.fill();
      ctx.restore();

      // Sculpted paper lantern silhouette
      ctx.beginPath();
      ctx.moveTo(-w * 0.44, -h * 0.44);
      ctx.quadraticCurveTo(0, -h * 0.62, w * 0.44, -h * 0.44);
      ctx.quadraticCurveTo(w * 0.48, 0, w * 0.28, h * 0.46);
      ctx.lineTo(-w * 0.28, h * 0.46);
      ctx.quadraticCurveTo(-w * 0.48, 0, -w * 0.44, -h * 0.44);
      ctx.closePath();

      final bodyG = ctx.createLinearGradient(0, -h * 0.56, 0, h * 0.46);
      bodyG.addColorStop(0.0, 'rgba(214, 118, 50, ${0.78 * fade})');
      bodyG.addColorStop(0.55, 'rgba(246, 174, 92, ${0.90 * fade * flicker})');
      bodyG.addColorStop(1.0, 'rgba(255, 234, 174, ${0.96 * fade * flicker})');
      ctx.fillStyle = bodyG;
      ctx.fill();

      ctx.strokeStyle = 'rgba(176, 92, 42, ${0.28 * fade})';
      ctx.lineWidth = 0.55;
      ctx.stroke();

      if (l.z > 0.52) {
        ctx.strokeStyle = 'rgba(192, 108, 48, ${0.22 * fade})';
        ctx.lineWidth = 0.45;
        ctx.beginPath();
        ctx.moveTo(0, -h * 0.52);
        ctx.lineTo(0, h * 0.44);
        ctx.stroke();
      }

      ctx.strokeStyle = 'rgba(140, 74, 38, ${0.48 * fade})';
      ctx.lineWidth = 0.6;
      ctx.beginPath();
      ctx.moveTo(-w * 0.28, h * 0.46);
      ctx.lineTo(w * 0.28, h * 0.46);
      ctx.stroke();

      // Pinpoint warm flame core inside opening
      ctx.fillStyle = 'rgba(255, 252, 236, ${0.96 * fade * flicker})';
      ctx.beginPath();
      ctx.arc(0, h * 0.34, Math.max(0.55, w * 0.13), 0, Math.pi * 2);
      ctx.fill();
      ctx.restore();
    }
  }
}
