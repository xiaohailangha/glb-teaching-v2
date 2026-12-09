// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 2: ✨ 细雨 — line-by-line port of prototype script lines 253-425.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';
import '../js_compat.dart';

class _RainStreak {
  _RainStreak(this.x, this.y, this.z, this.vy, this.len, this.alpha, this.phase);
  double x, y, z, vy, len, alpha, phase;
}

class _GoldenItem {
  _GoldenItem(this.x, this.y, this.size, this.kind, this.rot, this.age, this.life, this.phase);
  double x, y, size;
  String kind;
  double rot, age, life, phase;
}

class _RainSpark {
  _RainSpark(this.x, this.y, this.vx, this.vy, this.age, this.life, this.r);
  double x, y, vx, vy, age, life, r;
}

mixin RainMode on EggEngineBase {
  final List<_RainStreak> rainStreaks = [];
  final List<_GoldenItem> goldenSea = [];
  final List<_RainSpark> rainSplashSparks = [];

  _RainStreak makeRainStreak([bool staggerTop = true]) {
    final z = 0.25 + rand() * 0.75;
    // Object literal fields evaluate in source order (same rand() order).
    final x = (0.00 + rand() * 1.00) * 844;
    final y = staggerTop ? (-20 - rand() * 360) : (-20 - rand() * 90);
    // Unhurried, soothing slow-motion drizzle speed (95..170 px/s)
    final vy = 95 + z * 75;
    final len = 24 + z * 38;
    final alpha = 0.22 + z * 0.48;
    final phase = rand() * Math.pi * 2;
    return _RainStreak(x, y, z, vy, len, alpha, phase);
  }

  /// Load-time top-level statements of this section, in source order.
  void initStaticsRain() {
    // L268: const rainStreaks = Array.from({length: 56}, () => makeRainStreak(true));
    cp('L268');
    for (var i = 0; i < 56; i++) {
      rainStreaks.add(makeRainStreak(true));
    }
  }

  /// This section's lines inside resetModeState(), in source order.
  void resetRainForModeState() {
    rainSplashSparks.clear();
    goldenSea.clear();
    for (var i = 0; i < rainStreaks.length; i++) {
      rainStreaks[i] = makeRainStreak(true);
    }
  }

  void drawWarmStar(double x, double y, double r, double rot, double alpha) {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(rot);
    final g = ctx.createRadialGradient(0, 0, 0, 0, 0, r * 2.4);
    g.addColorStop(0.0, 'rgba(255, 226, 128, ${alpha * 0.52})');
    g.addColorStop(0.5, 'rgba(255, 194, 80, ${alpha * 0.16})');
    g.addColorStop(1.0, 'rgba(255, 168, 40, 0)');
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(0, 0, r * 2.4, 0, Math.pi * 2);
    ctx.fill();

    ctx.fillStyle = 'rgba(255, 249, 220, $alpha)';
    ctx.beginPath();
    for (var i = 0; i < 10; i++) {
      final rad = i % 2 == 0 ? r : r * 0.42;
      final ang = (i * Math.pi) / 5 - Math.pi / 2;
      final px = Math.cos(ang) * rad, py = Math.sin(ang) * rad;
      if (i == 0) {
        ctx.moveTo(px, py);
      } else {
        ctx.lineTo(px, py);
      }
    }
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  }

  void drawWarmMoon(double x, double y, double r, double rot, double alpha) {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(rot);
    final g = ctx.createRadialGradient(0, 0, 0, 0, 0, r * 2.4);
    g.addColorStop(0.0, 'rgba(255, 226, 128, ${alpha * 0.48})');
    g.addColorStop(0.5, 'rgba(255, 194, 80, ${alpha * 0.14})');
    g.addColorStop(1.0, 'rgba(255, 168, 40, 0)');
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(0, 0, r * 2.4, 0, Math.pi * 2);
    ctx.fill();

    ctx.fillStyle = 'rgba(255, 248, 214, $alpha)';
    ctx.beginPath();
    ctx.arc(0, 0, r, 0.35, Math.pi * 2 - 0.35, false);
    ctx.arc(r * 0.48, -r * 0.08, r * 0.80, Math.pi * 2 - 0.65, 0.65, true);
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  }

  void drawRainUmbrellaMode(double t, double dt) {
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    ctx.lineCap = 'round';

    // 1. Floor golden glow builds up organically as stars accumulate
    final accumRatio = Math.min(1.0, goldenSea.length / 26);
    if (accumRatio > 0.01) {
      final floorG = ctx.createLinearGradient(0, H - 56, 0, H);
      floorG.addColorStop(0.0, 'rgba(255, 198, 84, 0.00)');
      floorG.addColorStop(0.55, 'rgba(255, 204, 96, ${0.09 * accumRatio})');
      floorG.addColorStop(1.0, 'rgba(255, 212, 108, ${0.20 * accumRatio})');
      ctx.fillStyle = floorG;
      ctx.fillRect(0, H - 56, W, 56);
    }

    // Gentle natural breeze + phone tilt gravity direction
    final breeze = Math.sin(t * 0.45) * 10.0;
    final windVx = tiltX * 72.0 + breeze;

    // 2. Slow, gentle diagonal rain streaks aligned to exact velocity vector (vx, vy)
    for (var i = 0; i < rainStreaks.length; i++) {
      final d = rainStreaks[i];
      final vx = windVx * (0.55 + 0.45 * d.z);
      final vy = d.vy;
      d.x += vx * dt;
      d.y += vy * dt;

      // Wrap horizontally so tilted rain never leaves a bald corner
      if (d.x > W + 40) d.x -= (W + 80);
      if (d.x < -40) d.x += (W + 80);

      // Natural landing plane hugging the lower edge (5..32px from bottom)
      final landY = H - 5 - ((i * 19) % 27);
      if (d.y >= landY) {
        // Crisp 3-spark collision burst right at exact impact point (d.x, landY)
        for (var k = 0; k < 3; k++) {
          if (rainSplashSparks.length < 64) {
            final sx = d.x, sy = landY;
            final svx = vx * 0.16 + (rand() - 0.5) * 40;
            final svy = -(18 + rand() * 32);
            final slife = 0.40 + rand() * 0.28;
            final sr = 0.62 + rand() * 0.68;
            rainSplashSparks.add(_RainSpark(sx, sy, svx, svy, 0, slife, sr));
          }
        }
        // ~42% of drops visibly blossom right at impact into a warm star or crescent moon
        if (rand() < 0.42) {
          if (goldenSea.length >= 36) goldenSea.removeAt(0);
          final gx = d.x;
          final gy = landY;
          final size = 2.1 + rand() * 3.1;
          final kind = rand() < 0.26 ? 'moon' : (rand() < 0.72 ? 'star' : 'orb');
          final rot = (rand() - 0.5) * 1.1;
          final life = 2.8 + rand() * 2.2; // serene 2.8-5s glow then gently fades away!
          final phase = rand() * Math.pi * 2;
          goldenSea.add(_GoldenItem(gx, gy, size, kind, rot, 0, life, phase));
        }
        rainStreaks[i] = makeRainStreak(false);
        rainStreaks[i].x = rand() * W;
        continue;
      }

      if (d.y < -60) continue;
      final mag = jsHypot2(vx, vy);
      final tx = d.x - (vx / mag) * d.len;
      final ty = d.y - (vy / mag) * d.len;

      final g = ctx.createLinearGradient(tx, ty, d.x, d.y);
      g.addColorStop(0.0, 'rgba(255, 255, 255, 0)');
      g.addColorStop(0.82, 'rgba(225, 242, 255, ${d.alpha * 0.70})');
      g.addColorStop(1.0, 'rgba(255, 252, 224, ${d.alpha})');
      ctx.strokeStyle = g;
      ctx.lineWidth = 0.85;
      ctx.beginPath();
      ctx.moveTo(tx, ty);
      ctx.lineTo(d.x, d.y);
      ctx.stroke();

      ctx.fillStyle = 'rgba(255, 253, 234, ${Math.min(1.0, d.alpha * 1.35)})';
      ctx.beginPath();
      ctx.arc(d.x, d.y, 0.95, 0, Math.pi * 2);
      ctx.fill();
    }

    // 3. Collision burst sparks arcing upward & fading cleanly
    for (var i = rainSplashSparks.length - 1; i >= 0; i--) {
      final sp = rainSplashSparks[i];
      sp.age += dt;
      if (sp.age >= sp.life) {
        rainSplashSparks.removeAt(i);
        continue;
      }
      sp.vy += 110 * dt;
      sp.x += sp.vx * dt;
      sp.y += sp.vy * dt;
      final a = (1 - sp.age / sp.life) * 0.90;
      ctx.fillStyle = 'rgba(255, 242, 184, $a)';
      ctx.beginPath();
      ctx.arc(sp.x, sp.y, sp.r, 0, Math.pi * 2);
      ctx.fill();
    }

    // 4. Organically accumulated warm golden stars, moons & tiny light pearls
    for (var i = goldenSea.length - 1; i >= 0; i--) {
      final s = goldenSea[i];
      s.age += dt;
      if (s.age >= s.life) {
        goldenSea.removeAt(i);
        continue;
      }
      final k = s.age / s.life;
      final fadeIn = Math.min(1.0, s.age / 0.35);
      final fadeOut = k > 0.78 ? (1 - (k - 0.78) / 0.22) : 1.0;
      final bounce = s.age < 0.44 ? -Math.sin((s.age / 0.44) * Math.pi) * 6.0 : 0.0;
      final tw = 0.74 + 0.26 * Math.sin(t * 2.4 + s.phase);
      final a = fadeIn * fadeOut * tw * 0.92;
      final py = Math.min(H - 6, s.y);

      if (s.kind == 'moon') {
        drawWarmMoon(s.x, py + bounce, s.size, s.rot, a);
      } else if (s.kind == 'star') {
        drawWarmStar(s.x, py + bounce, s.size, s.rot, a);
      } else {
        final og = ctx.createRadialGradient(s.x, py + bounce, 0, s.x, py + bounce, s.size * 1.9);
        og.addColorStop(0.0, 'rgba(255, 244, 190, ${a * 0.85})');
        og.addColorStop(0.5, 'rgba(255, 206, 98, ${a * 0.30})');
        og.addColorStop(1.0, 'rgba(255, 180, 60, 0)');
        ctx.fillStyle = og;
        ctx.beginPath();
        ctx.arc(s.x, py + bounce, s.size * 1.9, 0, Math.pi * 2);
        ctx.fill();
      }
    }
    ctx.restore();
  }
}
