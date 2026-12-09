// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 8: 🐶 看小狗 — line-by-line port of prototype script lines 2040-2487.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';
import '../js_compat.dart';

class Breed {
  const Breed({
    required this.name,
    required this.baseScale,
    required this.top,
    required this.mid,
    required this.deep,
    this.belly = '',
    this.white = '',
    required this.ear,
    required this.earTip,
    required this.nose,
    required this.glow,
    required this.earLen,
    required this.earWid,
    required this.tailR,
  });
  final String name, top, mid, deep, belly, white, ear, earTip, nose, glow;
  final double baseScale, earLen, earWid, tailR;
}

class _Pup {
  double x = 0, y = 0, vx = 0, vy = 0, heading = 0, scale = 1;
  late Breed breed;
  double trotPhase = 0, trotFreq = 0, turnPhase = 0, pawT = 0;
  int pawStep = 0;
  bool willAct = false;
  double actAt = 0;
  bool acting = false;
  double actElapsed = 0, actDur = 0;
  bool woofDone = false;
  double age = 0;
}

class _Paw {
  _Paw(this.x, this.y, this.heading, this.age, this.life);
  double x, y, heading, age, life;
}

class _Bubble {
  _Bubble(this.text, this.x, this.y, this.vx, this.vy, this.size, this.rot, this.rotSpd, this.swayPhase, this.age,
      this.life);
  final String text;
  double x, y, vx, vy, size, rot, rotSpd, swayPhase, age, life;
}

mixin PuppyMode on EggEngineBase {
  static const BREEDS_teddy = Breed(
    name: 'teddy',
    baseScale: 0.92,
    top: '#EBA974',
    mid: '#D0834D',
    deep: '#9F592E',
    belly: '#FCE4C4',
    ear: '#C47440',
    earTip: '#AC5E2E',
    nose: '#2C1E18',
    glow: 'rgba(255, 208, 156, ',
    earLen: 7.8,
    earWid: 4.8,
    tailR: 4.5,
  );
  static const BREEDS_cockapoo = Breed(
    name: 'cockapoo',
    baseScale: 1.04,
    top: '#FFF9EC',
    mid: '#F4DFC0',
    deep: '#D6B78D',
    belly: '#FFFFFF',
    ear: '#E7C89E',
    earTip: '#CFA97A',
    nose: '#32241E',
    glow: 'rgba(255, 242, 208, ',
    earLen: 10.6,
    earWid: 5.2,
    tailR: 5.0,
  );
  static const BREEDS_husky = Breed(
    name: 'husky',
    baseScale: 1.12,
    top: '#8C9AB0',
    mid: '#647286',
    deep: '#414C5E',
    white: '#FFFDFB',
    ear: '#4E5A6E',
    earTip: '#384252',
    nose: '#22242A',
    glow: 'rgba(216, 234, 255, ',
    earLen: 6.2,
    earWid: 3.4,
    tailR: 5.4,
  );

  static const WOOF_WORDS = ['汪', '汪~', 'woof'];
  final List<_Pup> puppyPack = [];
  final List<_Paw> pupPaws = [];
  final List<_Bubble> pupBubbles = [];
  double nextPackTimer = 0.25;

  void resetPuppy() {
    puppyPack.clear();
    pupPaws.clear();
    pupBubbles.clear();
    nextPackTimer = 0.25;
  }

  void spawnWoofBurst(double x, double y, double heading, [bool isHusky = false]) {
    final count = 1 + jsFloor(rand() * 2); // crisp 1-2 tiny refined words
    for (var i = 0; i < count; i++) {
      if (pupBubbles.length >= 18) break;
      const huskyWords = ['嗷呜~', '吼~', '汪', 'awoo~'];
      final text = isHusky
          ? huskyWords[jsFloor(rand() * huskyWords.length).toInt()]
          : (i == 0 ? (rand() < 0.7 ? '汪' : '汪~') : WOOF_WORDS[jsFloor(rand() * WOOF_WORDS.length).toInt()]);
      // Object literal fields evaluate in source order (same rand() order).
      final bx = x + Math.cos(heading) * 10 + (rand() - 0.5) * 12;
      final by = y + Math.sin(heading) * 10 + (rand() - 0.5) * 8;
      final bvx = (rand() - 0.5) * 12 - tiltX * 8;
      final bvy = -(13 + rand() * 12);
      final size = text == 'woof' ? (6.8 + rand() * 1.2) : (7.2 + rand() * 1.6);
      final rot = (rand() - 0.5) * 0.28;
      final rotSpd = (rand() - 0.5) * 0.22;
      final swayPhase = rand() * Math.pi * 2;
      final life = 1.9 + rand() * 1.0;
      pupBubbles.add(_Bubble(text, bx, by, bvx, bvy, size, rot, rotSpd, swayPhase, 0, life));
    }
  }

  void spawnPuppyPack() {
    if (puppyPack.length >= 6) return;
    final side = jsFloor(rand() * 4);
    double baseX, baseY, baseAngle;
    if (side == 0) {
      baseX = -52;
      baseY = (0.18 + rand() * 0.64) * H;
      baseAngle = (rand() - 0.5) * 0.48;
    } else if (side == 1) {
      baseX = W + 52;
      baseY = (0.18 + rand() * 0.64) * H;
      baseAngle = Math.pi + (rand() - 0.5) * 0.48;
    } else if (side == 2) {
      baseX = (0.18 + rand() * 0.64) * W;
      baseY = -52;
      baseAngle = Math.pi * 0.5 + (rand() - 0.5) * 0.52;
    } else {
      baseX = (0.18 + rand() * 0.64) * W;
      baseY = H + 52;
      baseAngle = -Math.pi * 0.5 + (rand() - 0.5) * 0.52;
    }

    final allThree = [BREEDS_teddy, BREEDS_cockapoo, BREEDS_husky];
    for (var s = allThree.length - 1; s > 0; s--) {
      final j = jsFloor(rand() * (s + 1)).toInt();
      final tmp = allThree[s];
      allThree[s] = allThree[j];
      allThree[j] = tmp;
    }
    final roster = puppyPack.length <= 3 ? allThree : allThree.sublist(0, 2);

    for (var i = 0; i < roster.length; i++) {
      final breed = roster[i];
      final scale = breed.baseScale * (0.94 + rand() * 0.14);
      final spd = 44 + rand() * 18;
      final ang = baseAngle + (rand() - 0.5) * 0.20;
      final backStep = i * (48 + rand() * 16);
      final sideStep = (i % 2 == 0 ? -1 : 1) * (20 + rand() * 16);
      final p = _Pup()
        ..x = baseX - Math.cos(ang) * backStep - Math.sin(ang) * sideStep
        ..y = baseY - Math.sin(ang) * backStep + Math.cos(ang) * sideStep
        ..vx = Math.cos(ang) * spd
        ..vy = Math.sin(ang) * spd
        ..heading = ang
        ..scale = scale
        ..breed = breed;
      p.trotPhase = rand() * Math.pi * 2;
      p.trotFreq = 8.8 + rand() * 1.8;
      p.turnPhase = rand() * Math.pi * 2;
      p.pawT = 0.16 + rand() * 0.14;
      p.pawStep = 0;
      p.willAct = rand() < 0.65;
      p.actAt = 1.7 + rand() * 2.2;
      p.acting = false;
      p.actElapsed = 0;
      p.actDur = 1.75 + rand() * 0.65;
      p.woofDone = false;
      p.age = 0;
      puppyPack.add(p);
    }
  }

  void drawTopDownPaw(double x, double y, double heading, double alpha) {
    if (alpha <= 0.01) return;
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(heading);
    ctx.globalCompositeOperation = 'lighter';
    ctx.fillStyle = 'rgba(255, 236, 192, ${alpha.toStringAsFixed(3)})';
    ctx.beginPath();
    ctx.ellipse(0, 0, 2.4, 2.0, 0, 0, Math.pi * 2);
    ctx.fill();
    for (final (tx, ty) in const [(2.7, -1.9), (3.7, -0.6), (3.7, 0.8), (2.6, 2.0)]) {
      ctx.beginPath();
      ctx.arc(tx, ty, 0.88, 0, Math.pi * 2);
      ctx.fill();
    }
    ctx.restore();
  }

  void drawFluffyCurlCluster(List<(double, double, double)> puffs, String fill) {
    ctx.fillStyle = fill;
    for (final (px, py, pr) in puffs) {
      ctx.beginPath();
      ctx.arc(px, py, pr, 0, Math.pi * 2);
      ctx.fill();
    }
  }

  void drawTopDownPuppy(_Pup p, double t) {
    final s = p.scale;
    final b = p.breed;
    final tp = p.trotPhase;
    final isShake = p.acting;

    final waddleTilt = isShake ? 0.0 : Math.sin(tp) * 0.075;
    final shakeEnv = isShake ? Math.sin(Math.min(1.0, p.actElapsed / p.actDur) * Math.pi) : 0.0;
    final headShake = isShake ? Math.sin(p.actElapsed * 22.0) * 0.34 * shakeEnv : 0.0;
    final tailWag = isShake ? Math.sin(p.actElapsed * 24.0) * 0.92 : Math.sin(t * 14.0 + tp) * 0.62;
    final pawStride = isShake ? 0.0 : Math.sin(tp) * 3.2;

    ctx.save();
    ctx.translate(p.x, p.y);
    ctx.rotate(p.heading + waddleTilt);
    ctx.scale(s, s);

    // 1. Soft grounded floor shadow
    ctx.fillStyle = 'rgba(10, 12, 20, 0.30)';
    ctx.beginPath();
    ctx.ellipse(-0.5, 2.4, 17.5, 13.0, 0, 0, Math.pi * 2);
    ctx.fill();

    // Warm tight fur glow
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    final ag = ctx.createRadialGradient(0, 0, 2, 0, 0, 26);
    ag.addColorStop(0.0, '${b.glow}0.16)');
    ag.addColorStop(0.6, '${b.glow}0.04)');
    ag.addColorStop(1.0, '${b.glow}0)');
    ctx.fillStyle = ag;
    ctx.beginPath();
    ctx.arc(0, 0, 26, 0, Math.pi * 2);
    ctx.fill();
    ctx.restore();

    final isHusky = b.name == 'husky';

    // 2. Round plush little paws
    ctx.fillStyle = isHusky ? b.white : b.mid;
    ctx.beginPath();
    ctx.arc(5.5 + pawStride, -9.6, 2.7, 0, Math.pi * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(5.5 - pawStride, 9.6, 2.7, 0, Math.pi * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(-6.8 - pawStride, -9.0, 2.6, 0, Math.pi * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(-6.8 + pawStride, 9.0, 2.6, 0, Math.pi * 2);
    ctx.fill();

    // 3. Fluffy tail
    ctx.save();
    ctx.translate(-13.0, 0);
    ctx.rotate(tailWag);
    if (isHusky) {
      ctx.fillStyle = b.deep;
      ctx.beginPath();
      ctx.moveTo(1, 0);
      ctx.bezierCurveTo(-3, -5.2, -11, -4.5, -13.5, 0);
      ctx.bezierCurveTo(-11, 4.5, -3, 5.2, 1, 0);
      ctx.closePath();
      ctx.fill();
      ctx.fillStyle = b.top;
      ctx.beginPath();
      ctx.moveTo(0, -0.5);
      ctx.bezierCurveTo(-3, -3.8, -9.5, -3.2, -11.5, -0.5);
      ctx.bezierCurveTo(-9, 2.2, -3, 2.8, 0, -0.5);
      ctx.closePath();
      ctx.fill();
      ctx.fillStyle = b.white;
      ctx.beginPath();
      ctx.arc(-11.2, 0, 2.8, 0, Math.pi * 2);
      ctx.fill();
    } else {
      ctx.fillStyle = b.deep;
      ctx.beginPath();
      ctx.arc(-2.2, 0.6, b.tailR, 0, Math.pi * 2);
      ctx.fill();
      ctx.fillStyle = b.top;
      ctx.beginPath();
      ctx.arc(-2.5, -0.3, b.tailR * 0.88, 0, Math.pi * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.arc(-4.2, -1.1, b.tailR * 0.52, 0, Math.pi * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.arc(-4.0, 1.3, b.tailR * 0.50, 0, Math.pi * 2);
      ctx.fill();
    }
    ctx.restore();

    // 4. Cohesive, chubby, round plush cloud body
    const bodyPuffs = [
      (-8.2, -4.4, 7.0), (-8.2, 4.4, 7.0), (-9.8, 0.0, 6.6), //
      (-1.6, -6.6, 7.4), (-1.6, 6.6, 7.4), (-1.4, 0.0, 9.0), //
      (4.6, -5.6, 6.8), (4.6, 5.6, 6.8), (4.8, 0.0, 8.2),
    ];
    drawFluffyCurlCluster([for (final (x, y, r) in bodyPuffs) (x - 0.5, y + 1.0, r)], b.deep);
    drawFluffyCurlCluster(bodyPuffs, b.mid);
    drawFluffyCurlCluster(const [
      (-7.2, -2.8, 4.4), (-6.6, 3.0, 4.2), //
      (-1.4, -4.0, 5.2), (-0.8, 3.8, 5.0), //
      (4.2, -3.0, 4.6), (4.4, 2.8, 4.4), (1.0, 0.0, 5.6),
    ], b.top);

    if (isHusky) {
      ctx.fillStyle = b.white;
      ctx.beginPath();
      ctx.ellipse(5.8, 0, 5.2, 7.6, 0, 0, Math.pi * 2);
      ctx.fill();
    }

    // 5. Round plush head + breed-authentic ears
    ctx.save();
    ctx.translate(9.4, 0);
    ctx.rotate(headShake);

    final earFlop = isShake ? Math.sin(p.actElapsed * 22.0 - 0.7) * 0.44 * shakeEnv : Math.sin(tp - 0.5) * 0.12;
    for (final side in const [-1.0, 1.0]) {
      ctx.save();
      if (isHusky) {
        ctx.translate(-1.8, side * 5.2);
        ctx.rotate(side * (-0.38 + earFlop * 0.6));
        ctx.fillStyle = b.ear;
        ctx.beginPath();
        ctx.moveTo(2.4, 0);
        ctx.lineTo(-4.8, side * 4.4);
        ctx.lineTo(-2.2, -side * 1.6);
        ctx.closePath();
        ctx.fill();
        ctx.fillStyle = 'rgba(255, 224, 228, 0.72)';
        ctx.beginPath();
        ctx.moveTo(1.2, side * 0.3);
        ctx.lineTo(-3.2, side * 3.0);
        ctx.lineTo(-1.5, -side * 0.6);
        ctx.closePath();
        ctx.fill();
      } else {
        ctx.translate(-0.6, side * 7.2);
        ctx.rotate(side * (0.26 + earFlop));
        final eL = b.earLen, eW = b.earWid;
        ctx.fillStyle = b.earTip;
        ctx.beginPath();
        ctx.ellipse(-eL * 0.34, side * (eW * 0.32), eL * 0.64, eW * 0.66, side * -0.18, 0, Math.pi * 2);
        ctx.fill();
        ctx.fillStyle = b.ear;
        ctx.beginPath();
        ctx.ellipse(-eL * 0.20, side * (eW * 0.22), eL * 0.58, eW * 0.60, side * -0.15, 0, Math.pi * 2);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(-eL * 0.60, side * (eW * 0.42), eW * 0.54, 0, Math.pi * 2);
        ctx.fill();
        ctx.fillStyle = b.top;
        ctx.beginPath();
        ctx.arc(-eL * 0.10, side * (eW * 0.10), eW * 0.44, 0, Math.pi * 2);
        ctx.fill();
      }
      ctx.restore();
    }

    const headPuffs = [
      (-2.4, -3.6, 6.0), (-2.4, 3.6, 6.0), //
      (2.2, -3.6, 5.8), (2.2, 3.6, 5.8), //
      (4.2, 0.0, 5.2), (0.4, 0.0, 7.6),
    ];
    drawFluffyCurlCluster([for (final (x, y, r) in headPuffs) (x - 0.4, y + 0.9, r)], b.deep);
    drawFluffyCurlCluster(headPuffs, b.mid);
    drawFluffyCurlCluster(const [
      (-1.2, -2.0, 4.4), (-1.0, 2.2, 4.2), //
      (2.0, -1.8, 4.0), (2.2, 1.8, 3.8), (4.2, 0.0, 3.8),
    ], b.top);

    if (isHusky) {
      ctx.fillStyle = b.white;
      ctx.beginPath();
      ctx.ellipse(4.8, 0, 3.8, 4.2, 0, 0, Math.pi * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.ellipse(1.5, 0, 3.2, 1.5, 0, 0, Math.pi * 2);
      ctx.fill();
    }

    // Cute round shiny button nose
    ctx.fillStyle = b.nose;
    ctx.beginPath();
    ctx.ellipse(8.2, 0, 1.4, 1.8, 0, 0, Math.pi * 2);
    ctx.fill();
    ctx.fillStyle = 'rgba(255, 255, 255, 0.72)';
    ctx.beginPath();
    ctx.arc(7.8, -0.5, 0.45, 0, Math.pi * 2);
    ctx.fill();

    ctx.restore();
    ctx.restore();
  }

  void drawPuppyMode(double t, double dt) {
    nextPackTimer -= dt;
    if (nextPackTimer <= 0) {
      spawnPuppyPack();
      nextPackTimer = puppyPack.length < 2 ? (1.4 + rand() * 1.2) : (4.0 + rand() * 3.2);
    }

    // 1. Warm glowing paw prints
    for (var i = pupPaws.length - 1; i >= 0; i--) {
      final pw = pupPaws[i];
      pw.age += dt;
      if (pw.age >= pw.life) {
        pupPaws.removeAt(i);
        continue;
      }
      final k = pw.age / pw.life;
      final a = Math.min(1.0, pw.age / 0.16) * (k > 0.55 ? (1 - (k - 0.55) / 0.45) : 1) * 0.46;
      drawTopDownPaw(pw.x, pw.y, pw.heading, a);
    }

    // 2. Update & draw the pack
    for (var i = puppyPack.length - 1; i >= 0; i--) {
      final p = puppyPack[i];
      p.age += dt;
      p.trotPhase += dt * p.trotFreq;

      if (p.willAct && !p.acting && p.age >= p.actAt && p.x > W * 0.16 && p.x < W * 0.84 && p.y > H * 0.16 && p.y < H * 0.84) {
        p.acting = true;
        p.willAct = false;
        p.actElapsed = 0;
        p.woofDone = false;
      }

      if (p.acting) {
        p.actElapsed += dt;
        const woofAt = 0.35;
        if (!p.woofDone && p.actElapsed >= woofAt) {
          p.woofDone = true;
          spawnWoofBurst(p.x, p.y, p.heading, p.breed.name == 'husky');
        }
        if (p.actElapsed >= p.actDur) {
          p.acting = false;
        }
      } else {
        var ax = Math.cos(t * 0.6 + p.turnPhase) * 12.0 + tiltX * 10.0;
        var ay = Math.sin(t * 0.7 + p.turnPhase) * 12.0;

        for (var j = 0; j < puppyPack.length; j++) {
          if (i == j) continue;
          final o = puppyPack[j];
          final dx = o.x - p.x, dy = o.y - p.y;
          final d2 = dx * dx + dy * dy;
          if (d2 > 1 && d2 < 52 * 52) {
            final d = Math.sqrt(d2);
            ax -= (dx / d) * (52 - d) * 1.4;
            ay -= (dy / d) * (52 - d) * 1.4;
          }
        }

        p.vx += ax * dt;
        p.vy += ay * dt;
        var spd = jsHypot2(p.vx, p.vy);
        if (spd == 0 || spd.isNaN) spd = 1; // `|| 1`
        final clamped = Math.max(36.0, Math.min(66.0, spd));
        p.vx = (p.vx / spd) * clamped;
        p.vy = (p.vy / spd) * clamped;

        p.x += p.vx * dt;
        p.y += p.vy * dt;

        final targetH = Math.atan2(p.vy, p.vx);
        var diff = targetH - p.heading;
        while (diff > Math.pi) {
          diff -= Math.pi * 2;
        }
        while (diff < -Math.pi) {
          diff += Math.pi * 2;
        }
        p.heading += diff * Math.min(1.0, dt * 8);

        p.pawT -= dt;
        if (p.pawT <= 0 && p.x > 12 && p.x < W - 12 && p.y > 12 && p.y < H - 12) {
          p.pawT = 0.26 + rand() * 0.10;
          p.pawStep++;
          final lat = (p.pawStep % 2 == 0 ? 1 : -1) * 5.6 * p.scale;
          final px = p.x - Math.cos(p.heading) * 8 * p.scale - Math.sin(p.heading) * lat;
          final py = p.y - Math.sin(p.heading) * 8 * p.scale + Math.cos(p.heading) * lat;
          pupPaws.add(_Paw(px, py, p.heading, 0, 3.0 + rand() * 1.2));
        }
      }

      if (p.age > 2.5 && (p.x < -82 || p.x > W + 82 || p.y < -82 || p.y > H + 82)) {
        puppyPack.removeAt(i);
        continue;
      }

      drawTopDownPuppy(p, t);
    }

    // 3. Tiny luminous "汪 / 汪~ / woof"
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (var i = pupBubbles.length - 1; i >= 0; i--) {
      final b = pupBubbles[i];
      b.age += dt;
      if (b.age >= b.life) {
        pupBubbles.removeAt(i);
        continue;
      }
      final k = b.age / b.life;
      b.x += (b.vx + Math.sin(t * 2.2 + b.swayPhase) * 7.5) * dt;
      b.y += b.vy * (1 - 0.35 * k) * dt;
      b.rot += b.rotSpd * dt;
      final fadeIn = Math.min(1.0, b.age / 0.22);
      final fadeOut = k > 0.62 ? (1 - (k - 0.62) / 0.38) : 1;
      final a = fadeIn * fadeOut * 0.78;

      ctx.save();
      ctx.translate(b.x, b.y);
      ctx.rotate(b.rot);
      ctx.font = '300 ${b.size.toStringAsFixed(1)}px "PingFang SC", "SF Pro Text", sans-serif';
      ctx.fillStyle = 'rgba(255, 244, 214, ${a.toStringAsFixed(3)})';
      ctx.fillText(b.text, 0, 0);
      ctx.restore();
    }
    ctx.restore();
  }
}
