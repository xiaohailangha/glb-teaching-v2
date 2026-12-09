// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 6 (NEW) 看小花 — line-by-line port of prototype script lines 1392-1818.
// 🌷 看小花 v4（水墨白描渐细 S 形藤蔓 + 真实心形缺口薄纱花瓣 + 零椭圆零廉价感）
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';

class _Pt {
  _Pt(this.x, this.y);
  final double x, y;
}

class _BloomPalette {
  const _BloomPalette({
    required this.inner,
    required this.outer,
    required this.rim,
    required this.glow,
    required this.pFill,
  });
  final String inner, outer, rim, glow, pFill;
}

class _Bud {
  _Bud(this.at, this.side, this.size, this.shedDone);
  double at, side, size;
  bool shedDone;
}

class _Vine {
  late List<double> p0, p1, p2, p3;
  double baseW = 0, size = 0;
  late _BloomPalette pal;
  double rot0 = 0, swayPhase = 0, bend = 0, bendVel = 0, stiffness = 0, damping = 0, curlDir = 0;
  double age = 0, growDur = 0, bloomDur = 0, holdDur = 0, shedDur = 0;
  bool pollenDone = false, shedDone = false;
  late List<_Bud> buds;
}

class _ShedPetal {
  double x = 0, y = 0, vx = 0, vy = 0, len = 0, wid = 0, rot = 0, rotSpd = 0, flipPhase = 0, flipFreq = 0;
  String fill = '', rim = '';
  double age = 0, life = 0;
}

class _Pollen {
  double x = 0, y = 0, vx = 0, vy = 0, r = 0, phase = 0, age = 0, life = 0;
}

class _Layer {
  const _Layer(this.count, this.delay, this.lenMul, this.widMul, this.angleOff, this.alphaMul);
  final int count;
  final double delay, lenMul, widMul, angleOff, alphaMul;
}

mixin BloomMode on EggEngineBase {
  _Pt evalCubic(_Pt p0, _Pt p1, _Pt p2, _Pt p3, double u) {
    final iu = 1 - u;
    final iu2 = iu * iu, u2 = u * u;
    return _Pt(
      iu2 * iu * p0.x + 3 * iu2 * u * p1.x + 3 * iu * u2 * p2.x + u2 * u * p3.x,
      iu2 * iu * p0.y + 3 * iu2 * u * p1.y + 3 * iu * u2 * p2.y + u2 * u * p3.y,
    );
  }

  double evalCubicTangent(_Pt p0, _Pt p1, _Pt p2, _Pt p3, double u) {
    final iu = 1 - u;
    final dx = 3 * iu * iu * (p1.x - p0.x) + 6 * iu * u * (p2.x - p1.x) + 3 * u * u * (p3.x - p2.x);
    final dy = 3 * iu * iu * (p1.y - p0.y) + 6 * iu * u * (p2.y - p1.y) + 3 * u * u * (p3.y - p2.y);
    return Math.atan2(dy, dx);
  }

  // Draw a calligraphy-tapered organic S-curve stem (thick supple base -> needle-fine tip!)
  void drawTaperedCubic(_Pt p0, _Pt p1, _Pt p2, _Pt p3, double frac, double baseW, double tipW, double alpha) {
    if (frac <= 0.005 || alpha <= 0.01) return;
    const segs = 28;
    final n = Math.max(2.0, (segs * frac).ceilToDouble());
    ctx.lineCap = 'round';
    for (var i = 0; i < n; i++) {
      final u0 = (i / segs);
      final u1 = Math.min(frac, (i + 1) / segs);
      if (u1 <= u0) break;
      final a = evalCubic(p0, p1, p2, p3, u0);
      final b = evalCubic(p0, p1, p2, p3, u1);
      final w = baseW * (1 - u0) + tipW * u0;
      final segAlpha = alpha * (0.28 + 0.72 * Math.sin(Math.min(1.0, u0 * 1.15) * Math.pi * 0.5));
      ctx.strokeStyle = 'rgba(222, 246, 240, ${_jsNum(segAlpha)})';
      ctx.lineWidth = w;
      ctx.beginPath();
      ctx.moveTo(a.x, a.y);
      ctx.lineTo(b.x, b.y);
      ctx.stroke();
    }
  }

  // Delicate curling botanical tendril spiral at branch nodes
  void drawTendril(double x, double y, double baseAngle, double curlDir, double growK, double alpha) {
    if (growK <= 0.04 || alpha <= 0.01) return;
    const steps = 18;
    final maxT = 1.65 * Math.pi * growK;
    ctx.strokeStyle = 'rgba(218, 244, 238, ${_jsNum(alpha * 0.52)})';
    ctx.lineWidth = 0.55;
    ctx.lineCap = 'round';
    ctx.beginPath();
    var px = x, py = y;
    ctx.moveTo(px, py);
    for (var i = 1; i <= steps; i++) {
      final u = i / steps;
      final th = baseAngle + curlDir * u * maxT;
      final stepLen = 2.4 * (1 - 0.52 * u) * growK;
      px += Math.cos(th) * stepLen;
      py += Math.sin(th) * stepLen;
      ctx.lineTo(px, py);
    }
    ctx.stroke();
  }

  // Sculpted real sakura/notched silk petal path (NEVER a cheap oval/ellipse!)
  void traceRealPetalPath(double len, double wid) {
    ctx.beginPath();
    ctx.moveTo(0, 0);
    // Graceful slender base -> swelling silky mid-cheek -> delicate notched petal tip!
    ctx.bezierCurveTo(-wid * 0.42, -len * 0.24, -wid * 1.02, -len * 0.66, -wid * 0.36, -len * 0.98);
    ctx.quadraticCurveTo(-wid * 0.12, -len * 1.04, 0, -len * 0.88);
    ctx.quadraticCurveTo(wid * 0.12, -len * 1.04, wid * 0.36, -len * 0.98);
    ctx.bezierCurveTo(wid * 1.02, -len * 0.66, wid * 0.42, -len * 0.24, 0, 0);
    ctx.closePath();
  }

  static const BLOOM_PALETTES = [
    _BloomPalette(inner: 'rgba(255, 240, 206, 0.54)', outer: 'rgba(255, 255, 255, 0.18)', rim: 'rgba(255, 252, 240, 0.82)', glow: 'rgba(255, 230, 170, 0.22)', pFill: 'rgba(255, 248, 224, 0.72)'),
    _BloomPalette(inner: 'rgba(255, 212, 228, 0.52)', outer: 'rgba(255, 246, 250, 0.16)', rim: 'rgba(255, 238, 246, 0.80)', glow: 'rgba(255, 198, 220, 0.20)', pFill: 'rgba(255, 228, 238, 0.72)'),
    _BloomPalette(inner: 'rgba(218, 244, 255, 0.50)', outer: 'rgba(255, 255, 255, 0.16)', rim: 'rgba(244, 252, 255, 0.82)', glow: 'rgba(196, 234, 255, 0.20)', pFill: 'rgba(232, 248, 255, 0.72)'),
  ];

  final List<_Vine> livingVines = [];
  final List<_ShedPetal> sheddingPetals = [];
  final List<_Pollen> bloomPollen = [];
  double nextVineTimer = 0.05;
  int vineSpawnCounter = 0;

  /// Load-time top-level statements of this section, in source order.
  /// (Lines 1467-1477: constants/arrays only; no rand() consumed.)
  void initStaticsBloom() {
    cp('L1467');
    cp('L1473');
    livingVines.clear();
    cp('L1474');
    sheddingPetals.clear();
    cp('L1475');
    bloomPollen.clear();
    cp('L1476');
    nextVineTimer = 0.05;
    cp('L1477');
    vineSpawnCounter = 0;
  }

  /// This section's lines inside resetModeState() (prototype line 4006).
  void resetBloomForModeState() {
    livingVines.clear(); sheddingPetals.clear(); bloomPollen.clear(); nextVineTimer = 0.05; vineSpawnCounter = 0;
  }

  void spawnLivingVine() {
    if (livingVines.length >= 8) return;
    vineSpawnCounter++;
    final zone = vineSpawnCounter % 4;
    List<double> p0, p1, p2, p3;
    // Genuine graceful S-curve cubic control points (opposing inflection bends -> fluid Art Nouveau sweep!)
    if (zone == 0) {
      // Bottom-right graceful S-arch sweeping up-left
      final x0 = 0.78 + rand() * 0.20;
      p0 = [x0, 1.04];
      p1 = [x0 + 0.04, 0.82];
      p2 = [x0 - 0.14, 0.72];
      final p3x = x0 - (0.16 + rand() * 0.12);
      p3 = [p3x, 0.36 + rand() * 0.24];
    } else if (zone == 1) {
      // Bottom-left graceful S-arch sweeping up-right
      final x0 = 0.02 + rand() * 0.20;
      p0 = [x0, 1.04];
      p1 = [x0 - 0.04, 0.82];
      p2 = [x0 + 0.14, 0.70];
      final p3x = x0 + (0.16 + rand() * 0.12);
      p3 = [p3x, 0.38 + rand() * 0.24];
    } else if (zone == 2) {
      // Right-side trailing S-branch dipping then lifting into bloom
      final y0 = 0.50 + rand() * 0.36;
      p0 = [1.03, y0];
      p1 = [0.92, y0 + 0.08];
      p2 = [0.84, y0 - 0.14];
      final p3x = 0.70 + rand() * 0.12;
      p3 = [p3x, y0 - (0.14 + rand() * 0.18)];
    } else {
      // Lower foreground slender S-shoot
      final x0 = 0.36 + rand() * 0.30;
      final dir = rand() < 0.5 ? 1 : -1;
      p0 = [x0, 1.04];
      p1 = [x0 - dir * 0.05, 0.90];
      p2 = [x0 + dir * 0.07, 0.82];
      final p3x = x0 + dir * (0.04 + rand() * 0.08);
      p3 = [p3x, 0.64 + rand() * 0.14];
    }

    final pal = BLOOM_PALETTES[(rand() * BLOOM_PALETTES.length).floor()];
    // Object literal fields evaluate in source order (same rand() order).
    final v = _Vine()
      ..p0 = p0
      ..p1 = p1
      ..p2 = p2
      ..p3 = p3;
    v.baseW = 1.55 + rand() * 0.45;
    v.size = 13.0 + rand() * 8.5;
    v.pal = pal;
    v.rot0 = (rand() - 0.5) * 1.4;
    v.swayPhase = rand() * Math.pi * 2;
    v.bend = 0;
    v.bendVel = 0;
    v.stiffness = 11.0 + rand() * 7.0;
    v.damping = 3.4 + rand() * 1.4;
    v.curlDir = rand() < 0.5 ? 1 : -1;
    v.age = 0;
    v.growDur = 1.55 + rand() * 0.50;
    v.bloomDur = 1.65 + rand() * 0.45;
    v.holdDur = 3.4 + rand() * 2.2;
    v.shedDur = 1.7;
    v.pollenDone = false;
    v.shedDone = false;
    // 2 delicate side buds/mini-flowers along the S-stem
    final b0at = 0.48 + rand() * 0.12;
    final b0size = 7.5 + rand() * 4.0;
    final bud0 = _Bud(b0at, -1, b0size, false);
    final b1at = 0.72 + rand() * 0.10;
    final b1size = 9.0 + rand() * 4.5;
    final bud1 = _Bud(b1at, 1, b1size, false);
    v.buds = [bud0, bud1];
    livingVines.add(v);
  }

  void releaseRealShedPetals(double x, double y, double size, _BloomPalette pal, double wind) {
    // Release 7-10 sculpted notched sakura petals drifting & tumbling organically on the breeze!
    const count = 8;
    for (var i = 0; i < count; i++) {
      if (sheddingPetals.length >= 110) break;
      final ang = (i / count) * Math.pi * 2 + (rand() - 0.5) * 0.5;
      final dist = size * (0.18 + rand() * 0.35);
      final p = _ShedPetal();
      p.x = x + Math.cos(ang) * dist;
      p.y = y + Math.sin(ang) * dist;
      p.vx = 14 + rand() * 24 + wind * 0.65 + Math.cos(ang) * 6;
      p.vy = -(2 + rand() * 12) + Math.sin(ang) * 5;
      p.len = size * (0.48 + rand() * 0.24);
      p.wid = size * (0.28 + rand() * 0.14);
      p.rot = ang;
      p.rotSpd = (rand() - 0.5) * 1.9;
      p.flipPhase = rand() * Math.pi * 2;
      p.flipFreq = 1.4 + rand() * 1.6;
      p.fill = pal.pFill;
      p.rim = pal.rim;
      p.age = 0;
      p.life = 2.8 + rand() * 2.2;
      sheddingPetals.add(p);
    }
  }

  static const _layers = [
    _Layer(5, 0.00, 1.15, 0.62, 0.00, 0.90),
    _Layer(5, 0.18, 0.78, 0.44, 0.62, 0.96),
  ];

  void drawRefinedBlossom(
      double x, double y, double maxSize, double openK, double fadeOutK, _BloomPalette pal, double rot0, double t) {
    if (openK <= 0.01 || fadeOutK <= 0.01) return;
    final breath = 1.0 + Math.sin(t * 1.4 + rot0 * 4) * 0.025;
    final s = maxSize * breath;

    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(rot0 + (1 - openK) * -0.68 + Math.sin(t * 0.65 + rot0) * 0.05);
    ctx.globalCompositeOperation = 'lighter';

    // Whisper-tight center glow (no big fog circle)
    final auraR = s * (0.75 + 0.55 * openK);
    final ag = ctx.createRadialGradient(0, 0, 0, 0, 0, auraR);
    ag.addColorStop(0.0, pal.glow);
    ag.addColorStop(1.0, 'rgba(255,255,255,0)');
    ctx.globalAlpha = fadeOutK;
    ctx.fillStyle = ag;
    ctx.beginPath(); ctx.arc(0, 0, auraR, 0, Math.pi * 2); ctx.fill();

    // 2 sculpted botanical layers of 5 real notched translucent silk petals (10 delicate petals!)
    final layers = _layers;

    for (final ly in layers) {
      final lk = Math.max(0.0, Math.min(1.0, (openK - ly.delay) / (1 - ly.delay)));
      if (lk <= 0.01) continue;
      final ease = 1 - Math.pow(1 - lk, 2.3).toDouble();
      final pLen = s * ly.lenMul * (0.24 + 0.76 * ease);
      final pWid = s * ly.widMul * (0.20 + 0.80 * ease);

      for (var i = 0; i < ly.count; i++) {
        final ang = (i / ly.count) * Math.pi * 2 + ly.angleOff + (1 - ease) * 0.28;
        ctx.save();
        ctx.rotate(ang);
        final pg = ctx.createLinearGradient(0, 0, 0, -pLen);
        pg.addColorStop(0.0, pal.inner);
        pg.addColorStop(0.68, pal.outer);
        pg.addColorStop(1.0, 'rgba(255,255,255,0.08)');
        ctx.fillStyle = pg;
        ctx.globalAlpha = ease * ly.alphaMul * fadeOutK;
        traceRealPetalPath(pLen, pWid);
        ctx.fill();

        // Razor-fine luminous petal silhouette edge
        ctx.strokeStyle = pal.rim;
        ctx.lineWidth = 0.52;
        ctx.globalAlpha = ease * 0.68 * fadeOutK;
        ctx.stroke();

        // Whisper-fine petal midrib
        ctx.strokeStyle = 'rgba(255,255,255,0.22)';
        ctx.lineWidth = 0.35;
        ctx.beginPath(); ctx.moveTo(0, -s * 0.06); ctx.lineTo(0, -pLen * 0.72); ctx.stroke();
        ctx.restore();
      }
    }

    // Slender golden stamens + glowing pinpoint anthers
    final stK = Math.max(0.0, Math.min(1.0, (openK - 0.30) / 0.70));
    if (stK > 0.01) {
      final stEase = 1 - Math.pow(1 - stK, 2.0).toDouble();
      for (var i = 0; i < 10; i++) {
        final a = (i / 10) * Math.pi * 2 + Math.sin(t * 1.8 + i) * 0.06;
        final len = s * (0.24 + (i % 2) * 0.14) * stEase;
        final ex = Math.cos(a) * len, ey = Math.sin(a) * len;
        ctx.globalAlpha = stEase * fadeOutK;
        ctx.strokeStyle = 'rgba(255, 238, 178, 0.55)';
        ctx.lineWidth = 0.45;
        ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(ex, ey); ctx.stroke();
        ctx.fillStyle = 'rgba(255, 250, 224, 0.95)';
        ctx.beginPath(); ctx.arc(ex, ey, 0.78, 0, Math.pi * 2); ctx.fill();
      }
    }
    ctx.globalAlpha = 1;
    ctx.restore();
  }

  void drawGracefulLeaf(double x, double y, double angle, double len, double growK, double alpha) {
    if (growK <= 0.03 || alpha <= 0.01) return;
    final s = len * growK;
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(angle);
    ctx.globalCompositeOperation = 'lighter';
    ctx.globalAlpha = alpha;
    // Slender pointed botanical willow/cherry leaf (NEVER a fat oval!)
    final lg = ctx.createLinearGradient(0, 0, s, 0);
    lg.addColorStop(0.0, 'rgba(186, 238, 226, 0.42)');
    lg.addColorStop(1.0, 'rgba(224, 252, 246, 0.08)');
    ctx.fillStyle = lg;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.bezierCurveTo(s * 0.30, -s * 0.24, s * 0.72, -s * 0.18, s, -s * 0.04);
    ctx.bezierCurveTo(s * 0.68, s * 0.20, s * 0.28, s * 0.22, 0, 0);
    ctx.closePath();
    ctx.fill();
    ctx.strokeStyle = 'rgba(226, 252, 246, 0.48)';
    ctx.lineWidth = 0.42;
    ctx.stroke();
    ctx.restore();
  }

  static const _leafSpots = [
    [0.28, -1.0],
    [0.58, 1.0],
  ];

  void drawBloomMode(double t, double dt) {
    final wind = tiltX * 22.0 + Math.sin(t * 0.55) * 7.5;

    nextVineTimer -= dt;
    if (nextVineTimer <= 0) {
      spawnLivingVine();
      nextVineTimer = livingVines.length < 3 ? 0.65 : (1.55 + rand() * 0.85);
    }

    for (var i = livingVines.length - 1; i >= 0; i--) {
      final v = livingVines[i];
      v.age += dt;
      final totalLife = v.growDur + v.bloomDur * 0.5 + v.holdDur + v.shedDur;
      if (v.age >= totalLife) { livingVines.removeAt(i); continue; }

      final growK = 1 - Math.pow(1 - Math.min(1.0, v.age / v.growDur), 2.6).toDouble();
      final openStart = v.growDur * 0.58;
      final openK = 1 - Math.pow(1 - Math.max(0.0, Math.min(1.0, (v.age - openStart) / v.bloomDur)), 2.2).toDouble();
      final shedStart = v.growDur + v.bloomDur * 0.5 + v.holdDur;
      final shedK = Math.max(0.0, Math.min(1.0, (v.age - shedStart) / v.shedDur));
      final fadeOutK = 1 - shedK;

      // Authentic damped spring cantilever physics: each branch flexes elastically with its own inertia!
      final targetBend = Math.sin(t * 0.78 + v.swayPhase) * 7.5 + wind * 0.85;
      final springAcc = (targetBend - v.bend) * v.stiffness - v.bendVel * v.damping;
      v.bendVel += springAcc * dt;
      v.bend += v.bendVel * dt;
      final b = v.bend;
      // Real cantilevered beam deflection (root 0 -> lower 0.08 -> upper 0.48 -> tip 1.0) + natural arc-length y-droop!
      final droop = Math.min(18.0, b * b * 0.015);
      final p0 = _Pt(v.p0[0] * W, v.p0[1] * H);
      final p1 = _Pt(v.p1[0] * W + b * 0.08, v.p1[1] * H + droop * 0.12);
      final p2 = _Pt(v.p2[0] * W + b * 0.48, v.p2[1] * H + droop * 0.52);
      final p3 = _Pt(v.p3[0] * W + b, v.p3[1] * H + droop);

      // 1. Calligraphy-tapered S-curve living stem
      ctx.save(); ctx.globalCompositeOperation = 'lighter';
      drawTaperedCubic(p0, p1, p2, p3, growK, v.baseW, 0.38, fadeOutK * 0.82);
      ctx.restore();

      // 2. Slender pointed leaves + curling botanical tendril along the S-stem
      for (final spot in _leafSpots) {
        final lu = spot[0], side = spot[1];
        final lk = Math.max(0.0, Math.min(1.0, (growK - lu) / 0.22));
        if (lk > 0.02) {
          final pt = evalCubic(p0, p1, p2, p3, lu);
          final tang = evalCubicTangent(p0, p1, p2, p3, lu);
          drawGracefulLeaf(pt.x, pt.y, tang + side * 0.68, 15, lk, fadeOutK);
        }
      }
      final tendrilK = Math.max(0.0, Math.min(1.0, (growK - 0.64) / 0.32));
      if (tendrilK > 0.03) {
        final tPt = evalCubic(p0, p1, p2, p3, 0.64);
        final tAng = evalCubicTangent(p0, p1, p2, p3, 0.64);
        ctx.save(); ctx.globalCompositeOperation = 'lighter';
        drawTendril(tPt.x, tPt.y, tAng - v.curlDir * 0.55, v.curlDir, tendrilK, fadeOutK);
        ctx.restore();
      }

      // 3. Companion side blossoms unfurling naturally on short curved petioles along the vine
      for (var bi = 0; bi < v.buds.length; bi++) {
        final bd = v.buds[bi];
        if (growK < bd.at) continue;
        final bPt = evalCubic(p0, p1, p2, p3, bd.at);
        final bAng = evalCubicTangent(p0, p1, p2, p3, bd.at) + bd.side * 0.85;
        final stemLen = 14 + bi * 5;
        final bx = bPt.x + Math.cos(bAng) * stemLen;
        final by = bPt.y + Math.sin(bAng) * stemLen;
        final bAge = Math.max(0.0, v.age - v.growDur * bd.at);
        final bOpen = 1 - Math.pow(1 - Math.max(0.0, Math.min(1.0, bAge / (v.bloomDur * 0.95))), 2.2).toDouble();

        ctx.save(); ctx.globalCompositeOperation = 'lighter';
        ctx.strokeStyle = 'rgba(222, 246, 240, ${_jsNum(0.58 * fadeOutK)})';
        ctx.lineWidth = 0.65;
        ctx.beginPath(); ctx.moveTo(bPt.x, bPt.y); ctx.lineTo(bx, by); ctx.stroke();
        ctx.restore();

        if (shedK > 0.05 && !bd.shedDone) {
          bd.shedDone = true;
          releaseRealShedPetals(bx, by, bd.size, v.pal, wind);
        }
        drawRefinedBlossom(bx, by, bd.size, bOpen, Math.max(0.0, 1 - shedK * 1.4), v.pal, v.rot0 + bi * 1.2, t);
      }

      // 4. Main sculpted blossom at the S-vine tip
      final tip = evalCubic(p0, p1, p2, p3, growK);
      if (openK > 0.60 && !v.pollenDone) {
        v.pollenDone = true;
        for (var k = 0; k < 8; k++) {
          if (bloomPollen.length < 80) {
            final p = _Pollen();
            p.x = tip.x + (rand() - 0.5) * 10; p.y = tip.y + (rand() - 0.5) * 8;
            p.vx = (rand() - 0.5) * 20 + wind * 0.3; p.vy = -(12 + rand() * 22);
            p.r = 0.42 + rand() * 0.82; p.phase = rand() * Math.pi * 2;
            p.age = 0; p.life = 2.4 + rand() * 2.2;
            bloomPollen.add(p);
          }
        }
      }
      if (shedK > 0.05 && !v.shedDone) {
        v.shedDone = true;
        releaseRealShedPetals(tip.x, tip.y, v.size, v.pal, wind);
      }
      drawRefinedBlossom(tip.x, tip.y, v.size, openK, Math.max(0.0, 1 - shedK * 1.45), v.pal, v.rot0 + b * 0.012, t);
    }

    // 5. Drifting REAL notched sakura silk petals (ZERO cheap ovals!)
    ctx.save(); ctx.globalCompositeOperation = 'lighter';
    for (var i = sheddingPetals.length - 1; i >= 0; i--) {
      final pt = sheddingPetals[i]; pt.age += dt;
      if (pt.age >= pt.life) { sheddingPetals.removeAt(i); continue; }
      final k = pt.age / pt.life;
      pt.x += (pt.vx + Math.sin(t * 1.7 + pt.flipPhase) * 10.0) * dt;
      pt.y += (pt.vy + 14.0 * k + Math.cos(t * 1.3 + pt.flipPhase) * 5.0) * dt;
      pt.rot += pt.rotSpd * dt;
      final a = Math.sin(k * Math.pi) * 0.82;
      final flip = 0.36 + 0.64 * Math.cos(t * pt.flipFreq + pt.flipPhase).abs();

      ctx.save();
      ctx.translate(pt.x, pt.y);
      ctx.rotate(pt.rot);
      ctx.scale(1, flip);
      ctx.globalAlpha = a;
      ctx.fillStyle = pt.fill;
      traceRealPetalPath(pt.len, pt.wid);
      ctx.fill();
      ctx.strokeStyle = pt.rim;
      ctx.lineWidth = 0.42;
      ctx.stroke();
      ctx.restore();
    }

    // 6. Rising spiral life-pollen stardust
    for (var i = bloomPollen.length - 1; i >= 0; i--) {
      final p = bloomPollen[i]; p.age += dt;
      if (p.age >= p.life) { bloomPollen.removeAt(i); continue; }
      final k = p.age / p.life;
      p.x += (p.vx + Math.sin(t * 2.0 + p.phase) * 9.0) * dt;
      p.y += p.vy * (1 - 0.35 * k) * dt;
      ctx.fillStyle = 'rgba(255, 246, 206, ${_jsNum(Math.sin(k * Math.pi) * 0.86)})';
      ctx.beginPath(); ctx.arc(p.x, p.y, p.r, 0, Math.pi * 2); ctx.fill();
    }
    ctx.restore();
  }
}

/// JS template-literal number formatting (`${x}`): integral values print
/// without ".0". Dart and JS both emit the shortest round-trip digits.
String _jsNum(double x) {
  if (x == x.truncateToDouble() && x.abs() < 1e21) return x.toInt().toString();
  return x.toString();
}
