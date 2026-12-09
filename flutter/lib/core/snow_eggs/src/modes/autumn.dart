// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 4: 🍂 落叶 (mode key "blossom") — line-by-line port of prototype script lines 1020-1299.
// Names, constants, statement order and rand() call order are unchanged.
import 'dart:math' as Math;

import '../engine_base.dart';
import '../js_compat.dart';

class LeafTint {
  const LeafTint({required this.lit, required this.shade, required this.rim});
  final String lit, shade, rim;
}

class AutBranchDef {
  const AutBranchDef({
    required this.p0,
    required this.p1,
    required this.p2,
    required this.p3,
    required this.baseW,
    required this.tipW,
    required this.delay,
    required this.dur,
    required this.stiffness,
    required this.damping,
    required this.swayPhase,
  });
  final List<double> p0, p1, p2, p3;
  final double baseW, tipW, delay, dur, stiffness, damping, swayPhase;
}

/// `{ ...d, bend: 0, bendVel: 0 }`
class _AutBranch {
  _AutBranch(AutBranchDef d)
      : p0 = d.p0,
        p1 = d.p1,
        p2 = d.p2,
        p3 = d.p3,
        baseW = d.baseW,
        tipW = d.tipW,
        delay = d.delay,
        dur = d.dur,
        stiffness = d.stiffness,
        damping = d.damping,
        swayPhase = d.swayPhase;
  final List<double> p0, p1, p2, p3;
  final double baseW, tipW, delay, dur, stiffness, damping, swayPhase;
  double bend = 0;
  double bendVel = 0;
}

class _AttachedLeaf {
  _AttachedLeaf(this.bi, this.u, this.side, this.size, this.angleOff, this.tint, this.state, this.regrowTimer,
      this.growK, this.flutterPhase);
  final int bi;
  final double u, side, size, angleOff;
  final LeafTint tint;
  String state;
  double regrowTimer, growK;
  final double flutterPhase;
}

class _TumblingLeaf {
  double x = 0, y = 0, z = 0, size = 0;
  late LeafTint tint;
  double vx = 0, vy = 0, roll = 0, rollSpd = 0, pitch = 0, pitchSpd = 0, yaw = 0, yawSpd = 0;
  double swirlPhase = 0, swirlFreq = 0, swirlAmp = 0, alpha = 0, age = 0;
}

class _AutPt {
  _AutPt(this.x, this.y);
  final double x, y;
}

class _BranchPts {
  _BranchPts(this.p0, this.p1, this.p2, this.p3, this.growK, this.bend);
  final _AutPt p0, p1, p2, p3;
  final double growK, bend;
}

class _Ready {
  _Ready(this.al, this.x, this.y);
  final _AttachedLeaf al;
  final double x, y;
}

// evalCubic / evalCubicTangent (prototype lines 1394-1408, MODE 6 section) are
// used by this section; private copies so the mixins do not collide.
_AutPt _evalCubic(_AutPt p0, _AutPt p1, _AutPt p2, _AutPt p3, double u) {
  final iu = 1 - u;
  final iu2 = iu * iu, u2 = u * u;
  return _AutPt(
    iu2 * iu * p0.x + 3 * iu2 * u * p1.x + 3 * iu * u2 * p2.x + u2 * u * p3.x,
    iu2 * iu * p0.y + 3 * iu2 * u * p1.y + 3 * iu * u2 * p2.y + u2 * u * p3.y,
  );
}

double _evalCubicTangent(_AutPt p0, _AutPt p1, _AutPt p2, _AutPt p3, double u) {
  final iu = 1 - u;
  final dx = 3 * iu * iu * (p1.x - p0.x) + 6 * iu * u * (p2.x - p1.x) + 3 * u * u * (p3.x - p2.x);
  final dy = 3 * iu * iu * (p1.y - p0.y) + 6 * iu * u * (p2.y - p1.y) + 3 * u * u * (p3.y - p2.y);
  return Math.atan2(dy, dx);
}

mixin AutumnMode on EggEngineBase {
  static const LEAF_TINTS = [
    // Lit face, shaded back face, subtle rim highlight (gives genuine 3D tumbling depth!)
    LeafTint(lit: '#FFE28A', shade: '#C98A32', rim: 'rgba(255, 246, 210, 0.72)'), // sunlit ginkgo gold
    LeafTint(lit: '#F6B25E', shade: '#B8622A', rim: 'rgba(255, 228, 184, 0.70)'), // warm honey amber
    LeafTint(lit: '#EE7D62', shade: '#9E382C', rim: 'rgba(255, 208, 194, 0.70)'), // Kyoto maple crimson
    LeafTint(lit: '#F79A5B', shade: '#B24B2C', rim: 'rgba(255, 218, 186, 0.68)'), // autumn persimmon
  ];

  static const AUT_BRANCH_DEFS = [
    AutBranchDef(
      p0: [-0.01, 0.04], p1: [0.06, 0.02], p2: [0.14, 0.16], p3: [0.26, 0.20],
      baseW: 1.85, tipW: 0.38, delay: 0.00, dur: 1.15,
      stiffness: 11.5, damping: 3.5, swayPhase: 0.0,
    ),
    AutBranchDef(
      p0: [0.03, 0.05], p1: [0.10, 0.00], p2: [0.18, 0.08], p3: [0.29, 0.04],
      baseW: 1.30, tipW: 0.34, delay: 0.18, dur: 1.05,
      stiffness: 14.5, damping: 3.9, swayPhase: 1.7,
    ),
    AutBranchDef(
      p0: [0.01, 0.06], p1: [0.03, 0.16], p2: [0.10, 0.22], p3: [0.16, 0.34],
      baseW: 1.25, tipW: 0.32, delay: 0.28, dur: 1.05,
      stiffness: 13.0, damping: 3.7, swayPhase: 3.1,
    ),
  ];

  List<_AutBranch> autBranches = [];
  List<_AttachedLeaf> attachedLeaves = [];
  final List<_TumblingLeaf> tumblingLeaves = [];
  double nextDetachT = 0.55;
  double nextMicroT = 0.18;

  void initAutumnTree() {
    autBranches = AUT_BRANCH_DEFS.map((d) => _AutBranch(d)).toList();
    attachedLeaves = [];
    for (var bi = 0; bi < autBranches.length; bi++) {
      final count = bi == 0 ? 11 : 8;
      for (var li = 0; li < count; li++) {
        final u = 0.18 + (li / Math.max(1, count - 1)) * 0.80;
        final side = li % 2 == 0 ? 1.0 : -1.0;
        // Object literal fields evaluate in source order (same rand() order).
        final size = 4.2 + rand() * 2.6;
        final angleOff = side * (0.48 + rand() * 0.42);
        final tint = LEAF_TINTS[jsFloor(rand() * LEAF_TINTS.length).toInt()];
        const state = 'on';
        const regrowTimer = 0.0;
        const growK = 0.0;
        final flutterPhase = rand() * Math.pi * 2;
        attachedLeaves.add(_AttachedLeaf(bi, u, side, size, angleOff, tint, state, regrowTimer, growK, flutterPhase));
      }
    }
    tumblingLeaves.clear();
    nextDetachT = 0.55;
    nextMicroT = 0.18;
  }

  /// Load-time top-level statements of this section, in source order.
  void initStaticsAutumn() {
    cp('L1078');
    initAutumnTree();
  }

  /// This section's lines inside resetModeState(), in source order.
  void resetAutumnForModeState() {
    initAutumnTree();
  }

  void drawWarmTaperedBranch(_AutPt p0, _AutPt p1, _AutPt p2, _AutPt p3, double frac, double baseW, double tipW) {
    if (frac <= 0.01) return;
    const segs = 26;
    final n = Math.max(2.0, (segs * frac).ceilToDouble());
    ctx.lineCap = 'round';
    for (var i = 0; i < n; i++) {
      final u0 = i / segs;
      final u1 = Math.min(frac, (i + 1) / segs);
      if (u1 <= u0) break;
      final a = _evalCubic(p0, p1, p2, p3, u0);
      final b = _evalCubic(p0, p1, p2, p3, u1);
      final w = baseW * (1 - u0) + tipW * u0;
      final segA = 0.34 + 0.48 * Math.sin(Math.min(1.0, u0 * 1.15) * Math.pi * 0.5);
      ctx.strokeStyle = 'rgba(244, 210, 170, $segA)';
      ctx.lineWidth = w;
      ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y); ctx.stroke();
    }
  }

  // TRUE 3D-CURVED TUMBLING LEAF
  void drawCurved3DLeaf(double x, double y, double s, double roll, double pitch, double yaw, LeafTint tint, double alpha) {
    if (alpha <= 0.01 || s <= 0.5) return;
    final cosP = Math.cos(pitch);
    final sinP = Math.sin(pitch);
    final cosY = Math.cos(yaw);
    // ignore: unused_local_variable
    final sinY = Math.sin(yaw);

    final widthScale = Math.max(0.18, cosP.abs());
    final lenScale = 0.65 + 0.35 * cosY.abs();
    final curveBend = sinP * s * 0.72;
    final L = s * lenScale;
    final Wd = s * 0.58 * widthScale;

    final facing = cosP * cosY;
    final isFront = facing >= 0;

    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(roll);
    ctx.globalAlpha = alpha;

    final grad = ctx.createLinearGradient(-Wd, -L, Wd + curveBend, L);
    if (isFront) {
      grad.addColorStop(0.0, tint.lit);
      grad.addColorStop(1.0, tint.shade);
    } else {
      grad.addColorStop(0.0, tint.shade);
      grad.addColorStop(1.0, tint.lit);
    }
    ctx.fillStyle = grad;

    ctx.beginPath();
    ctx.moveTo(0, L * 0.78);
    ctx.bezierCurveTo(
      -Wd * 1.15 + curveBend * 0.35, L * 0.25,
      -Wd * 0.95 + curveBend * 0.85, -L * 0.42,
      curveBend, -L * 0.96,
    );
    ctx.bezierCurveTo(
      Wd * 0.88 + curveBend * 0.65, -L * 0.38,
      Wd * 1.05 + curveBend * 0.20, L * 0.28,
      0, L * 0.78,
    );
    ctx.closePath();
    ctx.fill();

    if (s > 5.5) {
      ctx.strokeStyle = tint.rim;
      ctx.globalAlpha = alpha * (isFront ? 0.55 : 0.28);
      ctx.lineWidth = 0.45;
      ctx.stroke();

      ctx.beginPath();
      ctx.moveTo(0, L * 0.74);
      ctx.quadraticCurveTo(curveBend * 0.55, 0, curveBend * 0.88, -L * 0.78);
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
    ctx.restore();
  }

  void spawnTumblingLeaf(double x, double y, String tier, [LeafTint? tintOverride]) {
    if (tumblingLeaves.length >= 185) return;
    final isNear = tier == 'near';
    final isMid = tier == 'mid';
    final z = isNear ? (0.85 + rand() * 0.15) : (isMid ? (0.45 + rand() * 0.38) : (0.15 + rand() * 0.28));
    final size = isNear ? (8.2 + rand() * 3.0) : (isMid ? (4.8 + rand() * 3.2) : (2.2 + rand() * 2.0));
    final tint = tintOverride ?? LEAF_TINTS[jsFloor(rand() * LEAF_TINTS.length).toInt()];

    // Object literal fields evaluate in source order (same rand() order).
    final l = _TumblingLeaf()
      ..x = x
      ..y = y
      ..z = z
      ..size = size
      ..tint = tint;
    l.vx = (isNear ? 38 : isMid ? 24 : 18) + rand() * 22;
    l.vy = (isNear ? 14 : isMid ? 13 : 10) + rand() * 14;
    l.roll = rand() * Math.pi * 2;
    l.rollSpd = (rand() - 0.5) * (isNear ? 1.8 : 2.8);
    l.pitch = rand() * Math.pi * 2;
    l.pitchSpd = (1.4 + rand() * 2.4) * (rand() < 0.5 ? 1 : -1);
    l.yaw = rand() * Math.pi * 2;
    l.yawSpd = (1.0 + rand() * 1.9) * (rand() < 0.5 ? 1 : -1);
    l.swirlPhase = rand() * Math.pi * 2;
    l.swirlFreq = 1.1 + rand() * 1.5;
    l.swirlAmp = (isNear ? 16 : isMid ? 12 : 8) + rand() * 8;
    l.alpha = isNear ? 0.88 : (isMid ? (0.68 + rand() * 0.26) : (0.38 + rand() * 0.42));
    l.age = 0;
    tumblingLeaves.add(l);
  }

  void drawBlossomMode(double t, double dt) {
    final gustWave = 0.48 + 0.52 * (0.5 + 0.5 * Math.sin(t * 0.52));
    final wind = 26.0 + tiltX * 16.0 + Math.sin(t * 0.58) * 7.0;

    // 1. Update & draw the 3 elastic warm-amber S-branches
    final branchPts = <_BranchPts>[];
    ctx.save(); ctx.globalCompositeOperation = 'lighter';
    for (var bi = 0; bi < autBranches.length; bi++) {
      final br = autBranches[bi];
      final lt = Math.max(0.0, modeTime - br.delay);
      final growK = 1 - Math.pow(1 - Math.min(1.0, lt / br.dur), 2.5);

      final targetBend = Math.sin(t * 0.78 + br.swayPhase) * 6.0 + (tiltX * 10.0 + 4.0);
      final acc = (targetBend - br.bend) * br.stiffness - br.bendVel * br.damping;
      br.bendVel += acc * dt;
      br.bend += br.bendVel * dt;
      final b = br.bend;
      final droop = Math.min(14.0, b * b * 0.014);

      final p0 = _AutPt(br.p0[0] * W, br.p0[1] * H);
      final p1 = _AutPt(br.p1[0] * W + b * 0.08, br.p1[1] * H + droop * 0.12);
      final p2 = _AutPt(br.p2[0] * W + b * 0.48, br.p2[1] * H + droop * 0.52);
      final p3 = _AutPt(br.p3[0] * W + b, br.p3[1] * H + droop);
      branchPts.add(_BranchPts(p0, p1, p2, p3, growK.toDouble(), b));

      drawWarmTaperedBranch(p0, p1, p2, p3, growK.toDouble(), br.baseW, br.tipW);
    }
    ctx.restore();

    // 2. Draw 3D-curved leaves perched on the branches
    final readyToDetach = <_Ready>[];
    for (var i = 0; i < attachedLeaves.length; i++) {
      final al = attachedLeaves[i];
      final bp = branchPts[al.bi];
      if (bp.growK < al.u) continue;

      if (al.state == 'regrow') {
        al.regrowTimer -= dt;
        if (al.regrowTimer <= 0) { al.state = 'on'; al.growK = 0; }
        continue;
      }

      al.growK = Math.min(1.0, al.growK + dt * 1.45);
      final pt = _evalCubic(bp.p0, bp.p1, bp.p2, bp.p3, al.u);
      final tang = _evalCubicTangent(bp.p0, bp.p1, bp.p2, bp.p3, al.u);
      final flutter = Math.sin(t * 3.4 + al.flutterPhase) * (0.14 + tiltX.abs() * 0.16);
      final rot = tang + al.angleOff + Math.pi * 0.5 + flutter;
      final ox = pt.x + Math.cos(tang + al.angleOff) * (al.size * 0.72 * al.growK);
      final oy = pt.y + Math.sin(tang + al.angleOff) * (al.size * 0.72 * al.growK);

      drawCurved3DLeaf(ox, oy, al.size * al.growK, rot, 0.35 + flutter * 1.2, 0.25, al.tint, 0.86 * al.growK);
      if (al.growK > 0.85) readyToDetach.add(_Ready(al, ox, oy));
    }

    // 3. Genuinely detach perched leaves
    nextDetachT -= dt;
    if (nextDetachT <= 0 && readyToDetach.length > 3) {
      final pick = readyToDetach[jsFloor(rand() * readyToDetach.length).toInt()];
      pick.al.state = 'regrow';
      pick.al.regrowTimer = 1.6 + rand() * 1.8;

      final tier = rand() < 0.14 ? 'near' : 'mid';
      spawnTumblingLeaf(pick.x, pick.y, tier, pick.al.tint);
      spawnTumblingLeaf(pick.x + (rand() - 0.5) * 18, pick.y + (rand() - 0.5) * 14, 'far');
      nextDetachT = 0.22 + (1 - gustWave) * 0.24;
    }

    // Ongoing continuous stream of tiny distant tumbling leaves
    nextMicroT -= dt;
    if (nextMicroT <= 0 && readyToDetach.isNotEmpty) {
      final pick = readyToDetach[jsFloor(rand() * readyToDetach.length).toInt()];
      spawnTumblingLeaf(pick.x + (rand() - 0.5) * 26, pick.y + (rand() - 0.5) * 20, rand() < 0.22 ? 'mid' : 'far');
      nextMicroT = 0.075 + (1 - gustWave) * 0.065;
    }

    // 4. Render all 3D-curved tumbling leaves
    for (var i = tumblingLeaves.length - 1; i >= 0; i--) {
      final l = tumblingLeaves[i];
      l.age += dt;
      final swirlX = Math.cos(t * l.swirlFreq + l.swirlPhase) * l.swirlAmp;
      final swirlY = Math.sin(t * l.swirlFreq * 1.15 + l.swirlPhase) * (l.swirlAmp * 0.72);
      final vx = Math.max(10.0, (l.vx * 0.55 + wind * (0.65 + 0.55 * l.z)) * (0.76 + 0.38 * gustWave) + swirlX);
      final vy = l.vy * (0.75 + 0.35 * l.z) + swirlY;

      l.x += vx * dt;
      l.y += vy * dt;
      l.roll += (l.rollSpd + tiltX * 0.45) * dt;
      l.pitch += l.pitchSpd * dt;
      l.yaw += l.yawSpd * dt;

      if (l.x > W + 36 || l.y > H + 32 || l.y < -42) {
        tumblingLeaves.removeAt(i);
        continue;
      }

      final fadeIn = Math.min(1.0, l.age / 0.22);
      final edgeFade = Math.min(1.0, (H + 24 - l.y) / 44) * Math.min(1.0, (W + 28 - l.x) / 48);
      drawCurved3DLeaf(l.x, l.y, l.size, l.roll, l.pitch, l.yaw, l.tint, l.alpha * fadeIn * Math.max(0.0, edgeFade));
    }
  }
}
