// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 3: 🌠 流星雨 — line-by-line port of prototype script lines 426-715.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';
import '../js_compat.dart';

class _SkyStar {
  _SkyStar(this.x, this.y, this.z, this.r, this.a, this.f, this.p, this.warm);
  final double x, y, z, r, a, f, p;
  final bool warm;
}

class _Dust {
  _Dust(this.x, this.y, this.r, this.a, this.f, this.p, this.tint);
  final double x, y, r, a, f, p;
  final String tint;
}

class _Constellation {
  const _Constellation(this.name, this.phase, this.pts, this.edges);
  final String name;
  final double phase;
  // [x, y, size, tint]; tint is false | true | 'gold' exactly like the JS arrays.
  final List<(double, double, double, Object)> pts;
  final List<(int, int)> edges;
}

class _Meteor {
  double x = 0, y = 0, vx = 0, vy = 0, len = 0, width = 0, alpha = 0, age = 0, life = 0;
  bool isDistant = false, isBolide = false, burstDone = false;
}

class _MeteorEmber {
  _MeteorEmber(this.x, this.y, this.vx, this.vy, this.r, this.warm, this.age, this.life);
  double x, y, vx, vy, r;
  bool warm;
  double age, life;
}

mixin MeteorMode on EggEngineBase {
  // 1. Deep pinpoint background starfield (with depth z for subtle sky-dome tilt parallax!)
  final List<_SkyStar> nightSkyStars = [];
  // 2. Ultra-fine diagonal Milky Way pinpoint stardust band
  final List<_Dust> milkyWayDust = [];

  // 3. Authentic IAU astronomical star-chart constellations: Scorpius (天蝎座) & Pisces (双鱼座)!
  static const CONSTELLATIONS = [
    _Constellation(
      'Scorpius',
      0.0,
      [
        (0.345, 0.120, 1.15, false), // 0: β Sco (Graffias, upper claw)
        (0.358, 0.172, 1.20, false), // 1: δ Sco (Dschubba, forehead)
        (0.366, 0.228, 1.00, false), // 2: π Sco (lower claw)
        (0.408, 0.208, 1.55, true), // 3: α Sco (Antares 心宿二)
        (0.428, 0.242, 0.95, false), // 4: τ Sco
        (0.454, 0.300, 1.15, false), // 5: ε Sco
        (0.470, 0.368, 1.00, false), // 6: μ/ζ Sco
        (0.488, 0.430, 1.05, false), // 7: ζ Sco (bottom curve)
        (0.524, 0.446, 1.10, false), // 8: η Sco
        (0.558, 0.426, 1.15, false), // 9: θ Sco (Sargas)
        (0.574, 0.378, 1.00, false), // 10: ι Sco
        (0.565, 0.330, 1.05, false), // 11: κ Sco
        (0.545, 0.304, 1.35, false), // 12: λ Sco (Shaula 尾宿八)
        (0.534, 0.314, 0.95, false), // 13: υ Sco (Lesath)
      ],
      [(0, 1), (1, 2), (1, 3), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 13)],
    ),
    _Constellation(
      'Pisces',
      2.5,
      [
        (0.865, 0.845, 1.20, false), // 0: α Psc (Alrescha 外屏七 — V-knot)
        (0.878, 0.788, 0.95, false), // 1: ο Psc
        (0.892, 0.712, 1.50, 'gold'), // 2: η Psc (Alpherg)
        (0.904, 0.638, 0.95, false), // 3: φ Psc
        (0.922, 0.578, 1.00, false), // 4: τ Psc (Northern fish tip)
        (0.892, 0.568, 0.95, false), // 5: υ Psc
        (0.818, 0.822, 0.95, false), // 6: ν Psc (Western ribbon)
        (0.778, 0.798, 0.95, false), // 7: μ Psc
        (0.742, 0.772, 1.00, false), // 8: ζ Psc
        (0.712, 0.748, 1.05, false), // 9: ε Psc
        (0.684, 0.716, 1.05, false), // 10: ω Psc (Circlet entry)
        (0.660, 0.678, 1.10, false), // 11: ι Psc (Circlet top-right)
        (0.630, 0.674, 1.05, false), // 12: θ Psc (Circlet top-left)
        (0.614, 0.712, 1.15, false), // 13: γ Psc (Circlet far-left)
        (0.634, 0.748, 1.00, false), // 14: κ Psc (Circlet bottom-left)
        (0.666, 0.746, 1.00, false), // 15: λ Psc (Circlet bottom-right)
      ],
      [
        (0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 3), // Northern fish ribbon + small fish head
        (0, 6), (6, 7), (7, 8), (8, 9), (9, 10), // Western fish ribbon
        (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (15, 10), // Iconic Circlet of Pisces!
      ],
    ),
  ];

  final List<_Meteor> activeMeteors = [];
  final List<_MeteorEmber> meteorEmbers = [];
  double nextMeteorIn = 0.25;
  int meteorCount = 0;

  /// Load-time top-level statements of this section, in source order.
  void initStaticsMeteor() {
    cp('L429');
    nightSkyStars.clear();
    for (var i = 0; i < 64; i++) {
      // Object literal fields evaluate in source order.
      final x = 0.02 + rand() * 0.96;
      final y = 0.04 + Math.pow(rand(), 1.35).toDouble() * 0.78;
      final z = 0.15 + rand() * 0.85;
      final r = 0.35 + Math.pow(rand(), 1.6).toDouble() * 0.78;
      final a = 0.14 + rand() * 0.44;
      final f = 0.5 + rand() * 1.4;
      final p = rand() * Math.pi * 2;
      final warm = rand() < 0.25;
      nightSkyStars.add(_SkyStar(x, y, z, r, a, f, p, warm));
    }

    cp('L441');
    milkyWayDust.clear();
    for (var i = 0; i < 145; i++) {
      final along = rand(); // 0..1 across diagonal band
      final spread = (rand() + rand() - 1.0) * 0.14; // Gaussian-like cluster around diagonal axis
      final x = 0.04 + along * 0.92 + spread * 0.55;
      final y = 0.72 - along * 0.62 + spread;
      final r = 0.26 + rand() * 0.34;
      final a = 0.08 + rand() * 0.26;
      final f = 0.7 + rand() * 1.8;
      final p = rand() * Math.pi * 2;
      final tint = rand() < 0.35 ? 'rgba(204, 226, 255, ' : (rand() < 0.7 ? 'rgba(232, 240, 255, ' : 'rgba(255, 240, 214, ');
      milkyWayDust.add(_Dust(x, y, r, a, f, p, tint));
    }

    cp('L509');
    activeMeteors.clear();
    meteorEmbers.clear();
    nextMeteorIn = 0.25;
    meteorCount = 0;
  }

  /// This section's lines inside resetModeState() (prototype line 4003).
  void resetMeteorForModeState() {
    activeMeteors.clear();
    meteorEmbers.clear();
    nextMeteorIn = 0.15;
    meteorCount = 0;
  }

  void spawnCinematicMeteor([String kind = 'normal']) {
    final isDistant = kind == 'distant';
    final isBolide = kind == 'bolide'; // rare wishing-star hero meteor with gentle ember fragmentation!
    final angle = 0.56 + (rand() - 0.5) * 0.07 + tiltX * 0.08;
    final speed = isDistant ? (230 + rand() * 110) : (isBolide ? (370 + rand() * 110) : (420 + rand() * 190));
    final startX = (isBolide ? (0.14 + rand() * 0.45) : (0.04 + rand() * 0.78)) * W;
    final startY = -10 + rand() * (H * (isBolide ? 0.22 : 0.36));
    final m = _Meteor()
      ..x = startX
      ..y = startY
      ..vx = Math.cos(angle) * speed
      ..vy = Math.sin(angle) * speed;
    m.len = isDistant ? (36 + rand() * 34) : (isBolide ? (135 + rand() * 55) : (85 + rand() * 78));
    m.width = isDistant ? 0.65 : (isBolide ? 1.55 : (1.05 + rand() * 0.45));
    m.alpha = isDistant ? (0.35 + rand() * 0.24) : (isBolide ? 1.0 : (0.76 + rand() * 0.22));
    m.age = 0;
    m.life = isDistant ? (0.55 + rand() * 0.35) : (isBolide ? (0.95 + rand() * 0.30) : (0.68 + rand() * 0.42));
    m.isDistant = isDistant;
    m.isBolide = isBolide;
    m.burstDone = false;
    activeMeteors.add(m);
  }

  void drawMeteorSeaMode(double t, double dt) {
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    ctx.lineCap = 'round';
    final parallax = tiltX * 10.0;

    // 1. Ultra-fine Milky Way diagonal pinpoint stardust band
    for (final d in milkyWayDust) {
      final tw = 0.55 + 0.45 * Math.sin(t * d.f + d.p);
      ctx.fillStyle = d.tint + (d.a * tw).toStringAsFixed(3) + ')';
      ctx.beginPath();
      ctx.arc(d.x * W - parallax * 0.25, d.y * H, d.r, 0, Math.pi * 2);
      ctx.fill();
    }

    // 2. Quiet pinpoint starfield with subtle dome parallax
    for (final s in nightSkyStars) {
      final tw = 0.52 + 0.48 * Math.sin(t * s.f + s.p);
      ctx.fillStyle = s.warm ? 'rgba(255, 240, 212, ${s.a * tw})' : 'rgba(232, 244, 255, ${s.a * tw})';
      ctx.beginPath();
      ctx.arc(s.x * W - parallax * s.z, s.y * H, s.r, 0, Math.pi * 2);
      ctx.fill();
    }

    // 3. Serene astronomical constellations (Scorpius & Pisces)
    for (final c in CONSTELLATIONS) {
      final breath = 0.55 + 0.45 * Math.sin(t * 0.35 + c.phase);

      // Steady, whisper-fine constellation lines
      ctx.strokeStyle = 'rgba(210, 236, 255, ${0.16 * breath})';
      ctx.lineWidth = 0.48;
      ctx.beginPath();
      for (final (a, b) in c.edges) {
        final pa = c.pts[a], pb = c.pts[b];
        ctx.moveTo(pa.$1 * W - parallax * 0.65, pa.$2 * H);
        ctx.lineTo(pb.$1 * W - parallax * 0.65, pb.$2 * H);
      }
      ctx.stroke();

      // Pure, unhurried twinkling identical to the background stars
      for (var si = 0; si < c.pts.length; si++) {
        final pt = c.pts[si];
        final sx = pt.$1 * W - parallax * 0.65, sy = pt.$2 * H;
        final sr = (pt.$3 == 0 || pt.$3.isNaN) ? 1.05 : pt.$3; // `pt[2] || 1.05`
        final starTint = pt.$4;
        final twFreq = 1.05 + jsMod(si * 0.37 + c.phase, 0.85); // exact same 3.5-6s calm cadence
        final twPhase = si * 2.41 + c.phase * 1.7;
        final starTw = 0.5 + 0.5 * Math.sin(t * twFreq + twPhase); // full clean 0..1 wave

        if (starTint == true) {
          // Antares (α Sco) — warm amber-crimson supergiant halo breathing gently
          final ag = ctx.createRadialGradient(sx, sy, 0, sx, sy, 4.2);
          ag.addColorStop(0, 'rgba(255, 212, 168, ${0.18 + 0.56 * starTw})');
          ag.addColorStop(1, 'rgba(255, 168, 110, 0)');
          ctx.fillStyle = ag;
          ctx.beginPath();
          ctx.arc(sx, sy, 4.2, 0, Math.pi * 2);
          ctx.fill();
        } else if (starTint == 'gold') {
          // Alpherg (η Psc) — pale champagne-gold halo breathing gently
          final ag = ctx.createRadialGradient(sx, sy, 0, sx, sy, 4.2);
          ag.addColorStop(0, 'rgba(255, 244, 198, ${0.18 + 0.56 * starTw})');
          ag.addColorStop(1, 'rgba(255, 224, 138, 0)');
          ctx.fillStyle = ag;
          ctx.beginPath();
          ctx.arc(sx, sy, 4.2, 0, Math.pi * 2);
          ctx.fill();
        }

        ctx.fillStyle = starTint == true
            ? 'rgba(255, 234, 206, ${0.22 + 0.76 * starTw})'
            : starTint == 'gold'
                ? 'rgba(255, 250, 224, ${0.22 + 0.76 * starTw})'
                : 'rgba(244, 251, 255, ${0.14 + 0.84 * starTw})';
        ctx.beginPath();
        ctx.arc(sx, sy, sr, 0, Math.pi * 2);
        ctx.fill();
      }
    }

    // 4. Rhythmic meteor choreography (solos, occasional 3-meteor flurry, and rare wishing-star bolide!)
    nextMeteorIn -= dt;
    if (nextMeteorIn <= 0) {
      meteorCount++;
      if (meteorCount % 6 == 0) {
        spawnCinematicMeteor('bolide');
        nextMeteorIn = 1.65 + rand() * 1.1;
      } else if (rand() < 0.34) {
        spawnCinematicMeteor('normal');
        setTimeout(() {
          if (mode == 'meteor') spawnCinematicMeteor('normal');
        }, 220);
        setTimeout(() {
          if (mode == 'meteor') spawnCinematicMeteor('distant');
        }, 420);
        nextMeteorIn = 1.65 + rand() * 1.3;
      } else {
        spawnCinematicMeteor(rand() < 0.36 ? 'distant' : 'normal');
        nextMeteorIn = 0.65 + rand() * 0.90;
      }
    }

    // 5. Render meteors + bolide fragmentation stardust + faint bottom reflection
    for (var i = activeMeteors.length - 1; i >= 0; i--) {
      final m = activeMeteors[i];
      m.age += dt;
      if (m.age >= m.life || m.x > W + 180 || m.y > H + 110) {
        activeMeteors.removeAt(i);
        continue;
      }
      m.x += m.vx * dt;
      m.y += m.vy * dt;

      final k = m.age / m.life;
      final env = k < 0.16 ? (k / 0.16) : Math.pow(1 - (k - 0.16) / 0.84, 1.35).toDouble();
      final a = m.alpha * env;
      final mag = jsHypot2(m.vx, m.vy);
      final tx = m.x - (m.vx / mag) * m.len * (0.45 + 0.55 * env);
      final ty = m.y - (m.vy / mag) * m.len * (0.45 + 0.55 * env);

      final mg = ctx.createLinearGradient(tx, ty, m.x, m.y);
      mg.addColorStop(0.00, 'rgba(170, 218, 255, 0)');
      if (m.isBolide) {
        // Ice-cyan -> silver -> warm champagne-gold wishing star tail!
        mg.addColorStop(0.45, 'rgba(196, 232, 255, ${a * 0.45})');
        mg.addColorStop(0.84, 'rgba(255, 244, 212, ${a * 0.88})');
        mg.addColorStop(1.00, 'rgba(255, 253, 240, $a)');
      } else {
        mg.addColorStop(0.60, 'rgba(214, 238, 255, ${a * 0.42})');
        mg.addColorStop(0.92, 'rgba(248, 252, 255, ${a * 0.88})');
        mg.addColorStop(1.00, 'rgba(255, 255, 255, $a)');
      }
      ctx.strokeStyle = mg;
      ctx.lineWidth = m.width;
      ctx.beginPath();
      ctx.moveTo(tx, ty);
      ctx.lineTo(m.x, m.y);
      ctx.stroke();

      if (!m.isDistant) {
        final headR = m.isBolide ? 5.2 : 3.6;
        final hg = ctx.createRadialGradient(m.x, m.y, 0, m.x, m.y, headR);
        hg.addColorStop(0, 'rgba(255, 255, 255, $a)');
        hg.addColorStop(0.45, m.isBolide ? 'rgba(255, 236, 184, ${a * 0.55})' : 'rgba(215, 238, 255, ${a * 0.45})');
        hg.addColorStop(1, 'rgba(180, 220, 255, 0)');
        ctx.fillStyle = hg;
        ctx.beginPath();
        ctx.arc(m.x, m.y, headR, 0, Math.pi * 2);
        ctx.fill();

        // Bolide gentle micro-fragmentation burst near the end of its streak!
        if (m.isBolide && k > 0.68 && !m.burstDone) {
          m.burstDone = true;
          for (var b = 0; b < 8; b++) {
            if (meteorEmbers.length < 72) {
              // Arguments evaluate left-to-right (same rand() order as the literal).
              meteorEmbers.add(_MeteorEmber(
                m.x, m.y,
                m.vx * (0.08 + rand() * 0.10) + (rand() - 0.5) * 28,
                m.vy * (0.08 + rand() * 0.10) + (rand() - 0.5) * 22,
                0.45 + rand() * 0.60,
                true,
                0, 0.75 + rand() * 0.55,
              ));
            }
          }
        }

        if (meteorEmbers.length < 72 && rand() < (m.isBolide ? 0.78 : 0.48)) {
          meteorEmbers.add(_MeteorEmber(
            m.x - (m.vx / mag) * (4 + rand() * 18) + (rand() - 0.5) * 2.5,
            m.y - (m.vy / mag) * (4 + rand() * 18) + (rand() - 0.5) * 2.5,
            m.vx * 0.04 + (rand() - 0.5) * 6,
            m.vy * 0.04 + 4 + rand() * 6,
            0.38 + rand() * 0.48,
            m.isBolide,
            0, 0.45 + rand() * 0.45,
          ));
        }

        final refY = H - 8 - (H - m.y) * 0.05;
        final refG = ctx.createLinearGradient(m.x - 24, refY, m.x + 24, refY);
        refG.addColorStop(0, 'rgba(220,242,255,0)');
        refG.addColorStop(0.5, 'rgba(230,246,255,${a * 0.22})');
        refG.addColorStop(1, 'rgba(220,242,255,0)');
        ctx.strokeStyle = refG;
        ctx.lineWidth = 1.0;
        ctx.beginPath();
        ctx.moveTo(m.x - 24, refY);
        ctx.lineTo(m.x + 24, refY);
        ctx.stroke();
      }
    }

    for (var i = meteorEmbers.length - 1; i >= 0; i--) {
      final e = meteorEmbers[i];
      e.age += dt;
      if (e.age >= e.life) {
        meteorEmbers.removeAt(i);
        continue;
      }
      e.x += e.vx * dt;
      e.y += e.vy * dt;
      final a = (1 - e.age / e.life) * 0.72;
      ctx.fillStyle = e.warm ? 'rgba(255, 240, 198, $a)' : 'rgba(244, 251, 255, $a)';
      ctx.beginPath();
      ctx.arc(e.x, e.y, e.r, 0, Math.pi * 2);
      ctx.fill();
    }
    ctx.restore();
  }
}
