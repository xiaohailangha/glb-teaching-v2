// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 7 (NEW): 🐟 看小鱼 — line-by-line port of prototype script lines 1819-2039.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';
import '../js_compat.dart';

class _Fish {
  _Fish(this.x, this.y, this.vx, this.vy, this.dir, this.z, this.size, this.swimPhase, this.swimFreq, this.turnPhase,
      this.isGold, this.alpha, this.age);
  double x, y, vx, vy, dir, z, size, swimPhase, swimFreq, turnPhase;
  bool isGold;
  double alpha, age;
}

class _FishBubble {
  _FishBubble(this.x, this.y, this.vy, this.r, this.phase, this.age, this.life);
  double x, y, vy, r, phase, age, life;
}

mixin FishMode on EggEngineBase {
  // const schoolFish = [];
  final List<_Fish> schoolFish = [];
  // const fishBubbles = [];
  final List<_FishBubble> fishBubbles = [];
  // let nextFishWaveIn = 0.25;
  double nextFishWaveIn = 0.25;

  /// Load-time top-level statements of this section, in source order.
  void initStaticsFish() {
    cp('L1821');
    schoolFish.clear();
    cp('L1822');
    fishBubbles.clear();
    cp('L1823');
    nextFishWaveIn = 0.25;
  }

  /// This section's lines inside resetModeState(), in source order.
  void resetFishForModeState() {
    // fishBubbles.length = 0; schoolFish.length = 0; nextFishWaveIn = 0.25;
    fishBubbles.clear();
    schoolFish.clear();
    nextFishWaveIn = 0.25;
  }

  void spawnFishWave() {
    if (schoolFish.length >= 16) return;
    // Organic variable pod size: sometimes a solitary pair (1-2), sometimes a cozy school (3-6)!
    final roll = rand();
    final podCount = roll < 0.28
        ? (1 + jsFloor(rand() * 2))
        : (roll < 0.78 ? (3 + jsFloor(rand() * 3)) : (5 + jsFloor(rand() * 3)));
    final double dir = rand() < 0.56 ? 1.0 : -1.0;
    final entryY = (0.16 + rand() * 0.68) * H;
    final driftSlope = (rand() - 0.5) * 14; // gentle natural diagonal glide
    final baseZ = 0.34 + rand() * 0.56;
    final hasGold = rand() < 0.42;

    for (var i = 0; i < podCount; i++) {
      if (schoolFish.length >= 18) break;
      final z = Math.max(0.26, Math.min(1.0, baseZ + (rand() - 0.5) * 0.28));
      final spd = 26 + z * 34 + (rand() - 0.5) * 6;
      // Object literal fields evaluate in source order (same rand() order).
      // Staggered organically outside left or right edge so they swim in naturally in loose formation
      final x = dir > 0 ? (-36 - i * (22 + rand() * 28) - rand() * 30) : (W + 36 + i * (22 + rand() * 28) + rand() * 30);
      final y = Math.max(36.0, Math.min(H - 36, entryY + (rand() - 0.5) * 76));
      final vx = dir * spd;
      final vy = driftSlope + (rand() - 0.5) * 8;
      final size = 7.2 + z * 10.5;
      final swimPhase = rand() * Math.pi * 2;
      final swimFreq = 5.0 + rand() * 2.4;
      final turnPhase = rand() * Math.pi * 2;
      final isGold = hasGold && i == 0;
      final alpha = 0.36 + z * 0.56;
      schoolFish.add(_Fish(x, y, vx, vy, dir, z, size, swimPhase, swimFreq, turnPhase, isGold, alpha, 0));
    }
  }

  void drawArticulatedFish(_Fish f, double t) {
    final heading = Math.atan2(f.vy, f.vx);
    final L = f.size;
    const segs = 8;
    final spine = <List<double>>[];
    for (var i = 0; i <= segs; i++) {
      final u = i / segs;
      final sx = -u * L * 1.65;
      final amp = L * 0.24 * Math.pow(u, 1.55);
      final sy = Math.sin(t * f.swimFreq - u * 4.2 + f.swimPhase) * amp;
      spine.add([sx, sy]);
    }

    ctx.save();
    ctx.translate(f.x, f.y);
    ctx.rotate(heading);

    final bodyColor = f.isGold ? [255, 224, 152] : [234, 246, 255];
    final finColor = f.isGold ? [255, 196, 112] : [188, 226, 252];

    // Delicate pectoral fins
    final finBeat = Math.sin(t * f.swimFreq * 0.5 + f.swimPhase) * 0.22;
    ctx.fillStyle = 'rgba(${finColor[0]}, ${finColor[1]}, ${finColor[2]}, ${f.alpha * 0.38})';
    for (final side in const [-1.0, 1.0]) {
      ctx.save();
      ctx.translate(spine[2][0], spine[2][1] + side * L * 0.14);
      ctx.rotate(side * (0.68 + finBeat));
      ctx.beginPath();
      ctx.moveTo(0, 0);
      ctx.quadraticCurveTo(-L * 0.25, side * L * 0.42, -L * 0.58, side * L * 0.26);
      ctx.quadraticCurveTo(-L * 0.32, side * L * 0.05, 0, 0);
      ctx.closePath();
      ctx.fill();
      ctx.restore();
    }

    // Flowing gossamer tail fin
    final tailBase = spine[segs - 1];
    final tailTip = spine[segs];
    final tailAngle = Math.atan2(tailTip[1] - tailBase[1], tailTip[0] - tailBase[0]);
    ctx.save();
    ctx.translate(tailTip[0], tailTip[1]);
    ctx.rotate(tailAngle - Math.pi);
    final tG = ctx.createLinearGradient(0, 0, -L * 0.95, 0);
    tG.addColorStop(0.0, 'rgba(${bodyColor[0]}, ${bodyColor[1]}, ${bodyColor[2]}, ${f.alpha * 0.72})');
    tG.addColorStop(0.6, 'rgba(${finColor[0]}, ${finColor[1]}, ${finColor[2]}, ${f.alpha * 0.34})');
    tG.addColorStop(1.0, 'rgba(${finColor[0]}, ${finColor[1]}, ${finColor[2]}, 0.00)');
    ctx.fillStyle = tG;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.bezierCurveTo(-L * 0.32, -L * 0.34, -L * 0.75, -L * 0.48, -L * 0.95, -L * 0.30);
    ctx.quadraticCurveTo(-L * 0.52, 0, -L * 0.95, L * 0.30);
    ctx.bezierCurveTo(-L * 0.75, L * 0.48, -L * 0.32, L * 0.34, 0, 0);
    ctx.closePath();
    ctx.fill();
    ctx.restore();

    // Sculpted teardrop body wrapped around the 8-segment spine
    final leftPts = <List<double>>[], rightPts = <List<double>>[];
    for (var i = 0; i <= segs; i++) {
      final u = i / segs;
      final halfW = L * 0.25 * Math.sin(Math.pow(u, 0.55) * Math.pi) * (1 - 0.35 * u);
      final prev = spine[Math.max(0, i - 1)];
      final next = spine[Math.min(segs, i + 1)];
      final ang = Math.atan2(next[1] - prev[1], next[0] - prev[0]);
      final nx = -Math.sin(ang), ny = Math.cos(ang);
      leftPts.add([spine[i][0] + nx * halfW, spine[i][1] + ny * halfW]);
      rightPts.add([spine[i][0] - nx * halfW, spine[i][1] - ny * halfW]);
    }

    final bG = ctx.createLinearGradient(0, 0, -L * 1.65, 0);
    bG.addColorStop(0.0, 'rgba(255, 255, 255, ${f.alpha * 0.96})');
    bG.addColorStop(0.45, 'rgba(${bodyColor[0]}, ${bodyColor[1]}, ${bodyColor[2]}, ${f.alpha * 0.86})');
    bG.addColorStop(1.0, 'rgba(${finColor[0]}, ${finColor[1]}, ${finColor[2]}, ${f.alpha * 0.52})');
    ctx.fillStyle = bG;
    ctx.beginPath();
    ctx.moveTo(spine[0][0] + L * 0.10, spine[0][1]);
    for (var i = 0; i <= segs; i++) ctx.lineTo(leftPts[i][0], leftPts[i][1]);
    for (var i = segs; i >= 0; i--) ctx.lineTo(rightPts[i][0], rightPts[i][1]);
    ctx.closePath();
    ctx.fill();

    ctx.strokeStyle = 'rgba(255, 255, 255, ${f.alpha * 0.52})';
    ctx.lineWidth = 0.65;
    ctx.beginPath();
    for (var i = 0; i <= segs - 1; i++) {
      if (i == 0)
        ctx.moveTo(spine[i][0], spine[i][1]);
      else
        ctx.lineTo(spine[i][0], spine[i][1]);
    }
    ctx.stroke();
    ctx.restore();
  }

  void drawFishMode(double t, double dt) {
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';

    // Spontaneously invite small pods of fish from off-screen (natural breathing intervals!)
    nextFishWaveIn -= dt;
    if (nextFishWaveIn <= 0) {
      spawnFishWave();
      // If pond is quiet, invite another small pod sooner; if lively, give it serene breathing room
      nextFishWaveIn = schoolFish.length < 4 ? (1.4 + rand() * 1.6) : (3.2 + rand() * 3.8);
    }

    for (var i = schoolFish.length - 1; i >= 0; i--) {
      final f = schoolFish[i];
      f.age += dt;
      double ax = 0, ay = 0;

      for (var j = 0; j < schoolFish.length; j++) {
        if (i == j) continue;
        final o = schoolFish[j];
        final dx = o.x - f.x, dy = o.y - f.y;
        final d2 = dx * dx + dy * dy;
        if (d2 < 1 || d2 > 95 * 95) continue;
        final d = Math.sqrt(d2);
        if (d < 28) {
          ax -= (dx / d) * (28 - d) * 1.1;
          ay -= (dy / d) * (28 - d) * 1.1;
        } else if (o.dir == f.dir) {
          ax += (o.vx - f.vx) * 0.14 + (dx / d) * 2.0;
          ay += (o.vy - f.vy) * 0.14 + (dy / d) * 2.0;
        }
      }

      // Gentle S-curve meandering + soft top/bottom margin steering
      ay += Math.sin(t * 0.55 + f.turnPhase) * 14.0;
      if (f.y < H * 0.12) ay += 24;
      if (f.y > H * 0.88) ay -= 24;
      // Keep gentle forward cruising bias in their natural swimming direction so they genuinely swim through & exit!
      ax += f.dir * 8.0 + tiltX * 10.0;

      f.vx += ax * dt;
      f.vy += ay * dt;

      final targetSpd = 28 + f.z * 34;
      final h = jsHypot2(f.vx, f.vy);
      final spd = (h == 0 || h.isNaN) ? 1.0 : h; // Math.hypot(...) || 1
      final clamped = Math.max(20.0, Math.min(targetSpd * 1.25, spd));
      f.vx = (f.vx / spd) * clamped;
      f.vy = (f.vy / spd) * clamped;

      f.x += f.vx * dt;
      f.y += f.vy * dt;

      // Once a fish has gracefully swum all the way past the far edge, let it genuinely exit & despawn!
      final exitedRight = f.dir > 0 && f.x > W + 95;
      final exitedLeft = f.dir < 0 && f.x < -95;
      final exitedVert = f.age > 3.0 && (f.y < -65 || f.y > H + 65);
      if (exitedRight || exitedLeft || exitedVert) {
        schoolFish.removeAt(i);
        continue;
      }

      if (f.x > -20 && f.x < W + 20 && fishBubbles.length < 40 && rand() < 0.025) {
        // Object literal fields evaluate in source order (same rand() order).
        final bx = f.x - Math.cos(Math.atan2(f.vy, f.vx)) * f.size * 1.1;
        final by = f.y + (rand() - 0.5) * 4;
        final bvy = -(10 + rand() * 14);
        final br = 0.55 + rand() * 0.95;
        final bphase = rand() * Math.pi * 2;
        final blife = 2.0 + rand() * 1.8;
        fishBubbles.add(_FishBubble(bx, by, bvy, br, bphase, 0, blife));
      }

      drawArticulatedFish(f, t);
    }

    for (var i = fishBubbles.length - 1; i >= 0; i--) {
      final b = fishBubbles[i];
      b.age += dt;
      if (b.age >= b.life) {
        fishBubbles.removeAt(i);
        continue;
      }
      final k = b.age / b.life;
      b.y += b.vy * dt;
      b.x += (-tiltX * 14.0 + Math.sin(t * 2.5 + b.phase) * 5.0) * dt;
      ctx.strokeStyle = 'rgba(232, 248, 255, ${Math.sin(k * Math.pi) * 0.52})';
      ctx.lineWidth = 0.65;
      ctx.beginPath();
      ctx.arc(b.x, b.y, b.r, 0, Math.pi * 2);
      ctx.stroke();
    }
    ctx.restore();
  }
}
