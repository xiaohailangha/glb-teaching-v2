// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 1: ⛵ 小海浪 — line-by-line port of prototype script lines 44-252.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';

class _SeaSkyStar {
  _SeaSkyStar(this.x, this.y, this.r, this.a, this.f, this.p);
  final double x, y, r, a, f, p;
}

class _OceanPt {
  _OceanPt(this.u0, this.rowNorm, this.jitterR, this.twPhase, this.twFreq);
  final double u0, rowNorm, jitterR, twPhase, twFreq;
}

class _BoatTrail {
  _BoatTrail(this.x, this.y, this.vx, this.vy, this.r, this.age, this.life);
  double x, y, vx, vy, r, age, life;
}

class _OceanSample {
  _OceanSample(this.x, this.y, this.crest, this.persp);
  final double x, y, crest, persp;
}

mixin OceanMode on EggEngineBase {
  final List<_SeaSkyStar> seaSkyStars = [];
  static const OCEAN_COLS = 56;
  static const OCEAN_ROWS = 26;
  final List<_OceanPt> oceanGrid = [];
  final List<_BoatTrail> boatTrail = [];
  double boatTrailT = 0;

  /// Load-time top-level statements of this section, in source order.
  void initStaticsOcean() {
    // L47: const seaSkyStars = Array.from({length: 34}, () => ({...}));
    cp('L47');
    for (var i = 0; i < 34; i++) {
      final x = 0.03 + rand() * 0.94;
      final y = 0.04 + rand() * 0.38;
      final r = 0.35 + rand() * 0.48;
      final a = 0.14 + rand() * 0.32;
      final f = 0.55 + rand() * 1.1;
      final p = rand() * Math.pi * 2;
      seaSkyStars.add(_SeaSkyStar(x, y, r, a, f, p));
    }

    // L60
    cp('L60');
    for (var r = 0; r < OCEAN_ROWS; r++) {
      final rowNorm = r / (OCEAN_ROWS - 1); // 0 = far horizon, 1 = near viewer
      for (var c = 0; c < OCEAN_COLS; c++) {
        final colNorm = (c + 0.5) / OCEAN_COLS;
        final u0 = colNorm + (rand() - 0.5) * 0.011;
        final rn = Math.max(0.0, Math.min(1.0, rowNorm + (rand() - 0.5) * 0.012));
        final jitterR = 0.80 + rand() * 0.36;
        final twPhase = rand() * Math.pi * 2;
        final twFreq = 1.1 + rand() * 1.9;
        oceanGrid.add(_OceanPt(u0, rn, jitterR, twPhase, twFreq));
      }
    }
  }

  /// This section's lines inside resetModeState(), in source order.
  void resetOceanForModeState() {
    boatTrail.clear();
  }

  void draw3DSailboat(double x, double y, double scale, double bob, double t) {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(bob);
    ctx.scale(scale, scale);

    // Soft mirrored reflection on the starlight ocean
    ctx.save();
    ctx.scale(1, -0.40);
    ctx.translate(0, -5);
    ctx.globalAlpha = 0.24;
    ctx.fillStyle = '#E8F7FF';
    ctx.beginPath();
    ctx.moveTo(0, -34);
    ctx.quadraticCurveTo(15, -18, 12, -3);
    ctx.lineTo(-10, -3);
    ctx.quadraticCurveTo(-8, -16, 0, -34);
    ctx.closePath();
    ctx.fill();
    ctx.restore();

    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    final sheenG = ctx.createRadialGradient(0, 3, 1, 0, 3, 24);
    sheenG.addColorStop(0, 'rgba(210, 246, 255, 0.46)');
    sheenG.addColorStop(0.55, 'rgba(150, 222, 255, 0.14)');
    sheenG.addColorStop(1, 'rgba(120, 200, 255, 0)');
    ctx.fillStyle = sheenG;
    ctx.beginPath();
    ctx.ellipse(0, 3, 22, 5.5, -0.05, 0, Math.pi * 2);
    ctx.fill();
    ctx.restore();

    ctx.fillStyle = '#FFFFFF';
    ctx.beginPath();
    ctx.moveTo(-16.5, -0.5);
    ctx.quadraticCurveTo(-4, -3.0, 14.5, -1.8);
    ctx.quadraticCurveTo(11, 3.6, 5.5, 4.4);
    ctx.lineTo(-9.5, 4.4);
    ctx.quadraticCurveTo(-15, 3.2, -16.5, -0.5);
    ctx.closePath();
    ctx.fill();

    ctx.fillStyle = 'rgba(72, 124, 198, 0.48)';
    ctx.beginPath();
    ctx.moveTo(-12.5, 1.8);
    ctx.lineTo(11.5, 1.4);
    ctx.quadraticCurveTo(9, 4.1, 5.5, 4.4);
    ctx.lineTo(-9.5, 4.4);
    ctx.closePath();
    ctx.fill();

    final billow = Math.sin(t * 1.1) * 1.2;
    final mainG = ctx.createLinearGradient(0, -36, 15, -3);
    mainG.addColorStop(0, '#FFFFFF');
    mainG.addColorStop(0.72, '#F4FAFF');
    mainG.addColorStop(1, '#CBE6FF');
    ctx.fillStyle = mainG;
    ctx.beginPath();
    ctx.moveTo(1.2, -36.5);
    ctx.bezierCurveTo(14.5 + billow, -24, 17.5 + billow, -11, 13.0, -3.2);
    ctx.quadraticCurveTo(7.0, -4.2, 1.2, -3.2);
    ctx.closePath();
    ctx.fill();

    final jibG = ctx.createLinearGradient(-13, -29, 0, -3);
    jibG.addColorStop(0, '#EFF8FF');
    jibG.addColorStop(0.65, '#C2E0FC');
    jibG.addColorStop(1, '#92C2F0');
    ctx.fillStyle = jibG;
    ctx.beginPath();
    ctx.moveTo(-0.8, -30.5);
    ctx.bezierCurveTo(-9.5 - billow * 0.5, -20, -13.5 - billow * 0.4, -10, -12.5, -2.8);
    ctx.quadraticCurveTo(-6.5, -3.8, -0.8, -3.0);
    ctx.closePath();
    ctx.fill();

    ctx.strokeStyle = 'rgba(255,255,255,0.95)';
    ctx.lineWidth = 0.9;
    ctx.beginPath();
    ctx.moveTo(0.2, -37.6);
    ctx.lineTo(0.2, -1.5);
    ctx.stroke();
    ctx.strokeStyle = 'rgba(230,244,255,0.52)';
    ctx.lineWidth = 0.5;
    ctx.beginPath();
    ctx.moveTo(0.2, -36.8);
    ctx.lineTo(-15.8, -0.8);
    ctx.stroke();
    ctx.restore();
  }

  // True 3D perspective projection of a rolling Gerstner ocean wave field!
  _OceanSample sample3DOcean(double u, double rowNorm, double t) {
    final persp = Math.pow(rowNorm, 1.55).toDouble();
    final horizonY = H * 0.40;
    final baseY = horizonY + persp * (H * 0.62);

    final spreadX = 0.72 + persp * 0.48;
    final x = W * 0.5 + (u - 0.5) * W * spreadX;
    final tiltY = (u - 0.5) * tiltX * 26.0 * (0.35 + 0.65 * persp);

    final zCoord = rowNorm * 9.5;
    final xCoord = (u - 0.5) * 11.5;
    final p1 = xCoord * 0.68 - zCoord * 0.72 - t * 1.15;
    final p2 = xCoord * 1.15 + zCoord * 0.45 - t * 0.82;
    final p3 = zCoord * 1.25 - t * 1.45;

    final w1 = Math.sin(p1);
    final crestSharp = Math.pow(0.5 + 0.5 * w1, 1.65) * 2.0 - 1.0;
    final waveHeight = crestSharp * 12.5 + Math.sin(p2) * 5.2 + Math.sin(p3) * 4.8;

    final ampScale = 0.16 + 0.84 * persp;
    final y = baseY - waveHeight * ampScale + tiltY;

    final crestNorm = Math.max(0.0, Math.min(1.0, (waveHeight + 18) / 36));
    return _OceanSample(x, y, crestNorm, persp);
  }

  void drawOceanMode(double t, double dt) {
    final introAlpha = 1 - Math.pow(1 - Math.min(1.0, modeTime / 2.0), 2.4);

    ctx.save();
    ctx.globalAlpha = introAlpha;

    // 1. Quiet starry sky above the 3D particle ocean
    for (final s in seaSkyStars) {
      final tw = 0.52 + 0.48 * Math.sin(t * s.f + s.p);
      ctx.fillStyle = 'rgba(236, 246, 255, ${s.a * tw})';
      ctx.beginPath();
      ctx.arc(s.x * W, s.y * H, s.r, 0, Math.pi * 2);
      ctx.fill();
    }

    // 2. Whisper-subtle deep ocean atmospheric depth
    final depthG = ctx.createLinearGradient(0, H * 0.36, 0, H);
    depthG.addColorStop(0.00, 'rgba(30, 62, 108, 0.00)');
    depthG.addColorStop(0.32, 'rgba(26, 56, 102, 0.10)');
    depthG.addColorStop(1.00, 'rgba(18, 42, 82, 0.24)');
    ctx.fillStyle = depthG;
    ctx.fillRect(0, H * 0.36, W, H * 0.64);

    // 3. 1,350-Point 3D Perspective Starlight Particle Ocean
    ctx.globalCompositeOperation = 'lighter';
    const boatRowNorm = 0.64;
    final boatU = 0.70 + Math.sin(t * 0.14) * 0.10;
    var boatDrawn = false;

    for (var i = 0; i < oceanGrid.length; i++) {
      final pt = oceanGrid[i];

      // Insert 3D Sailboat at its exact depth layer
      if (!boatDrawn && pt.rowNorm >= boatRowNorm) {
        boatDrawn = true;
        final bHere = sample3DOcean(boatU, boatRowNorm, t);
        final bNext = sample3DOcean(boatU + 0.02, boatRowNorm, t);
        final slope = Math.atan2(bNext.y - bHere.y, Math.max(1.0, bNext.x - bHere.x)) * 0.58;

        boatTrailT += dt;
        if (boatTrailT > 0.085) {
          boatTrailT = 0;
          for (var k = -1; k <= 1; k += 2) {
            final x = bHere.x + 6;
            final y = bHere.y + 2 + k * 2.2;
            final vx = 12 + rand() * 8;
            final vy = k * 2.8 - 0.5;
            final r = 0.52 + rand() * 0.80;
            boatTrail.add(_BoatTrail(x, y, vx, vy, r, 0, 1.35));
          }
        }
        for (var bi = boatTrail.length - 1; bi >= 0; bi--) {
          final tr = boatTrail[bi];
          tr.age += dt;
          if (tr.age >= tr.life) {
            boatTrail.removeAt(bi);
            continue;
          }
          tr.x += tr.vx * dt;
          tr.y += tr.vy * dt;
          ctx.fillStyle = 'rgba(220, 246, 255, ${(1 - tr.age / tr.life) * 0.68})';
          ctx.beginPath();
          ctx.arc(tr.x, tr.y, tr.r, 0, Math.pi * 2);
          ctx.fill();
        }

        ctx.save();
        ctx.globalCompositeOperation = 'source-over';
        draw3DSailboat(bHere.x, bHere.y, 0.86, slope, t);
        ctx.restore();
      }

      final s = sample3DOcean(pt.u0, pt.rowNorm, t);
      if (s.x < -8 || s.x > W + 8 || s.y < -8 || s.y > H + 8) continue;

      final crestPow = Math.pow(s.crest, 2.15).toDouble();
      final edgeFade = Math.min(1.0, s.x / 68) * Math.min(1.0, (W - s.x) / 68);
      final horizonFade = Math.min(1.0, pt.rowNorm / 0.16);
      final tw = 0.72 + 0.28 * Math.sin(t * pt.twFreq + pt.twPhase);
      final alpha = Math.min(1.0, (0.06 + 0.82 * crestPow) * (0.32 + 0.68 * s.persp) * edgeFade * horizonFade * tw);
      if (alpha < 0.025) continue;

      final rad = (0.38 + 0.88 * s.persp) * (0.68 + 0.62 * crestPow) * pt.jitterR;

      if (crestPow > 0.60 && s.persp > 0.32) {
        ctx.fillStyle = 'rgba(234, 245, 255, ${(alpha * 0.25).toStringAsFixed(3)})';
        ctx.beginPath();
        ctx.arc(s.x, s.y, rad * 1.95, 0, Math.pi * 2);
        ctx.fill();
      }

      ctx.fillStyle = crestPow > 0.55
          ? 'rgba(255, 255, 255, ${alpha.toStringAsFixed(3)})'
          : 'rgba(224, 238, 252, ${alpha.toStringAsFixed(3)})';
      ctx.beginPath();
      ctx.arc(s.x, s.y, rad, 0, Math.pi * 2);
      ctx.fill();
    }

    ctx.restore();
  }
}
