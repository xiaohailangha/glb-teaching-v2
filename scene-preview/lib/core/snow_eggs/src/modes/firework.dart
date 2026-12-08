// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 4 (NEW) 答对烟花 — line-by-line port of prototype script lines 716-1019.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';
import '../js_compat.dart';

class FwRocket {
  FwRocket(this.x, this.y, this.tx, this.ty, this.age, this.dur, this.scale, this.isSilver, this.wobblePhase);
  double x, y, tx, ty, age, dur, scale;
  bool isSilver;
  double wobblePhase;
}

class FwFlash {
  FwFlash(this.x, this.y, this.r, this.age, this.life);
  double x, y, r, age, life;
}

class FwSpark {
  double x = 0, y = 0, vx = 0, vy = 0;
  List<List<double>> hist = [];
  int maxHist = 0;
  double r = 0, age = 0, life = 0, drag = 0, gravity = 0, depthAlpha = 0;
  bool isSilver = false, isPistil = false, isSubBurst = false;
  bool willSplit = false; // undefined (falsy) for pistil sparks
  double? splitAt;
  bool splitDone = false;
  double twPhase = 0, twFreq = 0;
}

class FwGlitter {
  FwGlitter(this.x, this.y, this.vx, this.vy, this.r, this.isSilver, this.age, this.life, this.twPhase);
  double x, y, vx, vy, r;
  bool isSilver;
  double age, life, twPhase;
}

mixin FireworkMode on EggEngineBase {
  // const fwRockets = []; const fwSparks = []; const fwFlashes = []; const fwGlitter = [];
  final List<FwRocket> fwRockets = [];
  final List<FwSpark> fwSparks = [];
  final List<FwFlash> fwFlashes = [];
  final List<FwGlitter> fwGlitter = [];
  // let fwAutoTimer = 0.08;
  double fwAutoTimer = 0.08;

  /// Mobile performance mode: keeps the same golden/silver Kamuro willow look
  /// with ~55% spark count and shorter trail history so teaching + egg +
  /// fireworks stay smooth on mobile browsers. Default false preserves 100%
  /// desktop & pixel-gate parity.
  bool fireworkMobileLite = false;

  /// Load-time top-level statements of this section, in source order.
  /// (Lines 718-722 are field initialisers above; no rand() at load time.)
  void initStaticsFirework() {
    cp('L718');
    cp('L722');
  }

  /// This section's lines inside resetModeState() (line 4004), in source order.
  void resetFireworkForModeState() {
    fwRockets.clear();
    fwSparks.clear();
    fwFlashes.clear();
    fwGlitter.clear();
    fwAutoTimer = 0.05;
  }

  // Authentic physical blackbody cooling color ramp: Incandescent White -> Champagne Gold -> Warm Amber-Bronze
  String blackbodyColor(double k, bool isSilverMode, double alpha) {
    double r, g, b;
    if (isSilverMode) {
      // Pure luxury cold-sparkler silver-platinum -> pale ice-silver
      if (k < 0.35) {
        r = 255;
        g = 255;
        b = 255;
      } else {
        final t = (k - 0.35) / 0.65;
        r = jsRound(255 - t * 35);
        g = jsRound(255 - t * 22);
        b = 255;
      }
    } else {
      // Authentic Japanese Kamuro Willow gold: incandescent white -> champagne gold -> warm amber-bronze!
      if (k < 0.22) {
        final t = k / 0.22;
        r = 255;
        g = jsRound(255 - t * 10);
        b = jsRound(255 - t * 38);
      } else if (k < 0.65) {
        final t = (k - 0.22) / 0.43;
        r = 255;
        g = jsRound(245 - t * 38);
        b = jsRound(217 - t * 92);
      } else {
        final t = (k - 0.65) / 0.35;
        r = jsRound(255 - t * 30);
        g = jsRound(207 - t * 62);
        b = jsRound(125 - t * 58);
      }
    }
    return 'rgba(${_jsNum(r)}, ${_jsNum(g)}, ${_jsNum(b)}, ${alpha.toStringAsFixed(3)})';
  }

  /// JS number -> string for the integral values produced by Math.round.
  static String _jsNum(double v) => v == v.truncateToDouble() && v.isFinite ? v.toInt().toString() : v.toString();

  void launchUpgradedFirework([double? cxNorm, double? cyNorm, double scale = 1.0, bool isSilver = false]) {
    final tx = (cxNorm != null ? cxNorm : (0.14 + rand() * 0.72)) * W;
    final ty = (cyNorm != null ? cyNorm : (0.18 + rand() * 0.30)) * H;
    // Object literal fields evaluate in source order.
    final x = tx + (rand() - 0.5) * 28;
    final y = H + 6;
    final dur = 0.46 + rand() * 0.14;
    final wobblePhase = rand() * Math.pi * 2;
    fwRockets.add(FwRocket(x, y, tx, ty, 0, dur, scale, isSilver, wobblePhase));
  }

  void explodeHauteHanabi(double x, double y, double scale, bool isSilver) {
    // Subtle crisp 0.14s ignition core flash (tight, never a huge blurry cloud!)
    fwFlashes.add(FwFlash(x, y, 16 * scale, 0, 0.18));

    // 1. Outer Japanese Kamuro Willow Shell (generous grand bloom -> silky weeping willow canopy!)
    final outerCount = jsRound((fireworkMobileLite ? 64 : 115) * scale);
    for (var i = 0; i < outerCount; i++) {
      final u = rand() * 2 - 1;
      final theta = rand() * Math.pi * 2;
      final sinPhi = Math.sqrt(Math.max(0.0, 1 - u * u));
      final dx3 = sinPhi * Math.cos(theta);
      final dy3 = u;
      final dz3 = sinPhi * Math.sin(theta);

      // Grand initial burst velocity + balanced drag -> majestic 85-115px radius weeping willow!
      final v0 = (210 + rand() * 52) * scale;
      final depthAlpha = 0.62 + 0.38 * (dz3 * 0.5 + 0.5);
      final sp = FwSpark()
        ..x = x
        ..y = y
        ..vx = dx3 * v0
        ..vy = dy3 * v0 - 16 * scale
        ..hist = [
          [x, y]
        ]
        ..maxHist = fireworkMobileLite ? 8 : 13;
      sp.r = (0.48 + rand() * 0.42) * (0.8 + 0.25 * depthAlpha);
      sp.age = 0;
      sp.life = (1.75 + rand() * 0.80) * (0.88 + 0.18 * scale);
      sp.drag = 2.65 + rand() * 0.38;
      sp.gravity = 42 + rand() * 10;
      sp.depthAlpha = depthAlpha;
      sp.isSilver = isSilver;
      sp.isPistil = false;
      sp.isSubBurst = false;
      sp.willSplit = rand() < (fireworkMobileLite ? 0.08 : 0.14); // ~12-14 random willow tips burst into miniature starlets!
      sp.splitAt = 0.48 + rand() * 0.24;
      sp.splitDone = false;
      sp.twPhase = rand() * Math.pi * 2;
      sp.twFreq = 20 + rand() * 18;
      fwSparks.add(sp);
    }

    // 2. Delicate inner silver-pearl pistil ring (tight crisp jewel heart that blooms & fades cleanly)
    final innerCount = jsRound((fireworkMobileLite ? 22 : 38) * scale);
    for (var i = 0; i < innerCount; i++) {
      final u = rand() * 2 - 1;
      final theta = rand() * Math.pi * 2;
      final sinPhi = Math.sqrt(Math.max(0.0, 1 - u * u));
      final v0 = (78 + rand() * 28) * scale;
      final sp = FwSpark()
        ..x = x
        ..y = y
        ..vx = sinPhi * Math.cos(theta) * v0
        ..vy = u * v0 - 8 * scale
        ..hist = [
          [x, y]
        ]
        ..maxHist = 7;
      sp.r = 0.48 + rand() * 0.34;
      sp.age = 0;
      sp.life = 0.82 + rand() * 0.36;
      sp.drag = 3.0 + rand() * 0.35;
      sp.gravity = 26;
      sp.depthAlpha = 0.92;
      sp.isSilver = true;
      sp.isPistil = true;
      sp.twPhase = rand() * Math.pi * 2;
      sp.twFreq = 26 + rand() * 12;
      fwSparks.add(sp);
    }
  }

  // Secondary miniature starlet burst (Senrin-giku / Crossette) right at a weeping willow tip!
  void spawnSecondaryMicroBurst(double x, double y, bool isSilver) {
    fwFlashes.add(FwFlash(x, y, 10.5, 0, 0.14));
    final subCount = 14 + jsFloor(rand() * 6);
    for (var i = 0; i < subCount; i++) {
      final u = rand() * 2 - 1;
      final theta = rand() * Math.pi * 2;
      final sinPhi = Math.sqrt(Math.max(0.0, 1 - u * u));
      final v0 = 64 + rand() * 34;
      final sp = FwSpark()
        ..x = x
        ..y = y
        ..vx = sinPhi * Math.cos(theta) * v0
        ..vy = u * v0 - 6
        ..hist = [
          [x, y]
        ]
        ..maxHist = 8;
      sp.r = 0.42 + rand() * 0.32;
      sp.age = 0;
      sp.life = 0.62 + rand() * 0.36;
      sp.drag = 3.35 + rand() * 0.45;
      sp.gravity = 26;
      sp.depthAlpha = 0.95;
      sp.isSilver = !isSilver && rand() < 0.55 ? true : isSilver; // crisp silver-white or champagne starlets
      sp.isPistil = true;
      sp.isSubBurst = true;
      sp.willSplit = false;
      sp.splitDone = true;
      sp.twPhase = rand() * Math.pi * 2;
      sp.twFreq = 30 + rand() * 16;
      fwSparks.add(sp);
    }
  }

  void drawFireworkMode(double t, double dt) {
    fwAutoTimer -= dt;
    if (fwAutoTimer <= 0) {
      // Full-screen haute choreography: 1 hero Champagne-Gold Kamuro + 1-2 smaller companion Silver/Gold blooms across left/mid/right!
      final slots = [0.22 + rand() * 0.14, 0.48 + rand() * 0.10, 0.72 + rand() * 0.14];
      final heroIdx = jsFloor(rand() * 3);
      launchUpgradedFirework(slots[heroIdx.toInt()], 0.24 + rand() * 0.10, 1.05, false);
      final secondIdx = jsMod(heroIdx + 1, 3);
      setTimeout(() {
        if (mode == 'firework') launchUpgradedFirework(slots[secondIdx.toInt()], 0.28 + rand() * 0.12, 0.74, true);
      }, 320);
      final thirdIdx = jsMod(heroIdx + 2, 3);
      setTimeout(() {
        if (mode == 'firework') launchUpgradedFirework(slots[thirdIdx.toInt()], 0.22 + rand() * 0.12, 0.68, false);
      }, 680);
      fwAutoTimer = 3.2;
    }

    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    ctx.lineCap = 'round';

    // 1. Delicate rising ascent spark (sheds tiny trailing ember dust, zero stiff thick stick!)
    for (var i = fwRockets.length - 1; i >= 0; i--) {
      final rk = fwRockets[i];
      rk.age += dt;
      final k = Math.min(1.0, rk.age / rk.dur);
      final double ease = 1 - Math.pow(1 - k, 2.4).toDouble();
      final wobble = Math.sin(rk.age * 16 + rk.wobblePhase) * (1 - k) * 2.2;
      final x = rk.x + (rk.tx - rk.x) * ease + wobble;
      final y = rk.y + (rk.ty - rk.y) * ease;

      // Shed delicate ascent micro-embers
      if (fwGlitter.length < 180 && rand() < 0.72) {
        final gx = x + (rand() - 0.5) * 1.5;
        final gy = y + 2;
        final gvx = (rand() - 0.5) * 8;
        final gvy = 12 + rand() * 14;
        final gr = 0.35 + rand() * 0.42;
        final gl = 0.28 + rand() * 0.22;
        final gtw = rand() * Math.pi * 2;
        fwGlitter.add(FwGlitter(gx, gy, gvx, gvy, gr, rk.isSilver, 0, gl, gtw));
      }

      // Crisp pinpoint rising spark head
      ctx.fillStyle = 'rgba(255, 250, 236, ${(0.92 * (1 - 0.2 * k)).toStringAsFixed(3)})';
      ctx.beginPath();
      ctx.arc(x, y, 0.95, 0, Math.pi * 2);
      ctx.fill();

      if (k >= 1) {
        explodeHauteHanabi(rk.tx, rk.ty, rk.scale, rk.isSilver);
        fwRockets.removeAt(i);
      }
    }

    // 2. Crisp brief ignition center flash
    for (var i = fwFlashes.length - 1; i >= 0; i--) {
      final fl = fwFlashes[i];
      fl.age += dt;
      if (fl.age >= fl.life) {
        fwFlashes.removeAt(i);
        continue;
      }
      final k = fl.age / fl.life;
      final double a = Math.pow(1 - k, 2.2).toDouble() * 0.55;
      final r = fl.r * (0.4 + 0.8 * k);
      final fg = ctx.createRadialGradient(fl.x, fl.y, 0, fl.x, fl.y, r);
      fg.addColorStop(0.0, 'rgba(255, 253, 245, ${a.toStringAsFixed(3)})');
      fg.addColorStop(0.4, 'rgba(255, 236, 192, ${(a * 0.35).toStringAsFixed(3)})');
      fg.addColorStop(1.0, 'rgba(255, 210, 140, 0)');
      ctx.fillStyle = fg;
      ctx.beginPath();
      ctx.arc(fl.x, fl.y, r, 0, Math.pi * 2);
      ctx.fill();
    }

    // 3. Haute Japanese Kamuro Willow Sparks (hair-thin curved golden-silk trails + blackbody cooling!)
    for (var i = fwSparks.length - 1; i >= 0; i--) {
      final sp = fwSparks[i];
      sp.age += dt;
      if (sp.age >= sp.life) {
        fwSparks.removeAt(i);
        continue;
      }

      final damp = Math.exp(-sp.drag * dt);
      sp.vx *= damp;
      sp.vy = sp.vy * damp + sp.gravity * dt;
      sp.x += sp.vx * dt;
      sp.y += sp.vy * dt;

      sp.hist.add([sp.x, sp.y]);
      if (sp.hist.length > sp.maxHist) sp.hist.removeAt(0);

      final k = sp.age / sp.life;
      if (sp.willSplit && !sp.splitDone && k >= sp.splitAt!) {
        sp.splitDone = true;
        spawnSecondaryMicroBurst(sp.x, sp.y, sp.isSilver);
        fwSparks.removeAt(i);
        continue;
      }
      // Smooth burnout envelope with authentic delicate Japanese Kamuro strobe-crackle in final 45%
      final double fade = k < 0.50 ? 1.0 : Math.pow(1 - (k - 0.50) / 0.50, 1.55).toDouble();
      final double crackle =
          k > 0.52 ? (0.28 + 0.72 * Math.pow(0.5 + 0.5 * Math.sin(t * sp.twFreq + sp.twPhase), 2.4).toDouble()) : 1.0;
      final a = fade * crackle * sp.depthAlpha;
      if (a < 0.02) continue;

      // Hair-thin tapered parabolic willow silk arc (0.55px -> 0.15px, NEVER a stiff thick line!)
      if (sp.hist.length >= 2) {
        final n = sp.hist.length;
        for (var j = 1; j < n; j++) {
          final segFrac = j / (n - 1); // 0 = faint tail tip, 1 = incandescent head
          final segA = a * segFrac * segFrac * (sp.isPistil ? 0.55 : 0.72);
          if (segA < 0.015) continue;
          ctx.strokeStyle = blackbodyColor(k, sp.isSilver, segA);
          ctx.lineWidth = (sp.isPistil ? 0.48 : 0.72) * (0.35 + 0.65 * segFrac);
          ctx.beginPath();
          ctx.moveTo(sp.hist[j - 1][0], sp.hist[j - 1][1]);
          ctx.lineTo(sp.hist[j][0], sp.hist[j][1]);
          ctx.stroke();
        }
      }

      // Razor-sharp pinpoint jewel tip (ZERO big blurry halo!)
      ctx.fillStyle = blackbodyColor(Math.max(0.0, k - 0.15), sp.isSilver, a);
      ctx.beginPath();
      ctx.arc(sp.x, sp.y, sp.r, 0, Math.pi * 2);
      ctx.fill();

      // Shed ultra-fine crackling champagne-gold dust embers along the weeping willow drape!
      if (!sp.isPistil && k > 0.25 && k < 0.85 && fwGlitter.length < 220 && rand() < 0.085) {
        final gx = sp.x + (rand() - 0.5) * 1.5;
        final gy = sp.y + (rand() - 0.5) * 1.5;
        final gvx = sp.vx * 0.12 + (rand() - 0.5) * 5;
        final gvy = 6 + rand() * 12;
        final gr = 0.30 + rand() * 0.40;
        final gl = 0.45 + rand() * 0.55;
        final gtw = rand() * Math.pi * 2;
        fwGlitter.add(FwGlitter(gx, gy, gvx, gvy, gr, sp.isSilver, 0, gl, gtw));
      }
    }

    // 4. Fine crackling gold/silver stardust embers softly raining down & twinkling out
    for (var i = fwGlitter.length - 1; i >= 0; i--) {
      final g = fwGlitter[i];
      g.age += dt;
      if (g.age >= g.life) {
        fwGlitter.removeAt(i);
        continue;
      }
      g.x += g.vx * dt;
      g.y += g.vy * dt;
      final k = g.age / g.life;
      final double tw = 0.35 + 0.65 * Math.pow(0.5 + 0.5 * Math.sin(t * 28 + g.twPhase), 2.0).toDouble();
      final a = (1 - k) * tw * 0.78;
      ctx.fillStyle = blackbodyColor(0.55 + 0.45 * k, g.isSilver, a);
      ctx.beginPath();
      ctx.arc(g.x, g.y, g.r, 0, Math.pi * 2);
      ctx.fill();
    }

    ctx.restore();
  }
}
