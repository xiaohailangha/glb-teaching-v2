import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Step state driven by AuthGate (supports New User, Returning User, and Already Logged-In).
enum DoorLoginStep {
  /// Opening sequence: letters physically push the glass doors open.
  opening,

  /// Step 1: Phone input.
  phone,

  /// Step 2: Verification code input (supports `←` back to phone).
  code,

  /// Step 3: Nickname input for new users (supports `←` back to code).
  nickname,

  /// Monument Valley clipped 3D doorway portal glide into midnight classroom.
  entering,
}

/// Snow Speaks V42 Signature Login Stage ("When words open the door").
/// - Exact 3/4 architectural glass doors with 2-beat physical letter pushing ("顶门")
///   and living gust-swaying open glass leaves.
/// - 3D aerodynamic tumbling English letters with 2-bounce ground collision & gentle fade-out.
/// - 100% Canvas-rendered 1px border & `←`/`→` arrows (zero DOM/Canvas jump) that assemble
///   from 40 colorful squiggly curved shards into a straight minimalist frame and shatter back
///   into colorful squiggly curves on submit/back.
/// - Monument Valley clipped 3D doorway portal revealing the starry Snow Speaks classroom
///   as the camera smoothly glides straight through the threshold.
class DoorLoginStage extends StatefulWidget {
  const DoorLoginStage({
    super.key,
    required this.step,
    required this.phoneController,
    required this.codeController,
    required this.nicknameController,
    required this.phoneFocus,
    required this.codeFocus,
    required this.nicknameFocus,
    required this.onSubmitPhone,
    required this.onSubmitCode,
    required this.onSubmitNickname,
    required this.onBackFromCode,
    required this.onBackFromNickname,
    required this.onPortalArrived,
    this.returningNickname,
    this.fastWelcome = false,
    this.errorText = '',
    this.busy = false,
  });

  final DoorLoginStep step;
  final TextEditingController phoneController;
  final TextEditingController codeController;
  final TextEditingController nicknameController;
  final FocusNode phoneFocus;
  final FocusNode codeFocus;
  final FocusNode nicknameFocus;
  final VoidCallback onSubmitPhone;
  final VoidCallback onSubmitCode;
  final VoidCallback onSubmitNickname;
  final VoidCallback onBackFromCode;
  final VoidCallback onBackFromNickname;
  final VoidCallback onPortalArrived;

  /// When a returning user logs in (skipping nickname), pass their saved nickname
  /// so it floats into the Monument Valley doorway ahead of the camera.
  final String? returningNickname;

  /// True for already logged-in users: plays a crisp ~1.5s welcome door open + portal glide
  /// (tapping anywhere skips immediately).
  final bool fastWelcome;
  final String errorText;
  final bool busy;

  @override
  State<DoorLoginStage> createState() => _DoorLoginStageState();
}

class _DoorLoginStageState extends State<DoorLoginStage>
    with SingleTickerProviderStateMixin {
  static const double _doorHw = 1.00;
  static const double _doorHt = 2.38;
  static const String _glyphs =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
  static const List<Color> _palette = [
    Color(0xFFE63956),
    Color(0xFFFF5D6C),
    Color(0xFFF4A210),
    Color(0xFFE5B828),
    Color(0xFFD6337C),
    Color(0xFF8D52DF),
    Color(0xFF3B95D8),
    Color(0xFFEF78A2),
    Color(0xFFEC7418),
  ];

  final _rng = math.Random(20261207);
  late final Ticker _ticker;
  final _repaint = ValueNotifier<int>(0);
  final List<Timer> _timers = [];

  Size _size = const Size(844, 390);
  Duration? _lastTick;
  double _totalT = 0;
  double _phaseT = 0;

  // Camera lookAt basis
  double _ex = 2.52, _ey = 2.72, _ez = 5.20;
  double _tx = -0.34, _ty = 0.98, _tz = 0.42;
  double _fx = 0, _fy = 0, _fz = -1;
  double _rx = 1, _ry = 0, _rz = 0;
  double _ux = 0, _uy = 1, _uz = 0;

  // Door hinge state
  double _angleL = 0, _angleR = 0, _velL = 0, _velR = 0;
  int _latch = 0; // 0=closed, 1=bumped crack, 2=wide ~138deg, 3=living corridor
  double _jet = 0.45, _jetTarget = 0.85, _suction = 0;
  double _streamAcc = 0;

  // Particles
  final List<_AirLetter> _air = [];
  final List<_FloorLetter> _floor = [];
  final List<_ShardIn> _assembleShards = [];
  final List<_CharIn> _assembleChars = [];
  final List<_ShardOut> _shatterPieces = [];
  final List<_PortalStar> _portalStars = [];

  // Active box aerodynamic hover state
  bool _boxReady = false;
  double _hoverAge = 0;
  double _curX = 0, _curY = 0, _rotZ = 0;
  bool _portalNotified = false;
  DoorLoginStep? _assembledStep;
  int _transitionSerial = 0;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < 42; i++) {
      _portalStars.add(
        _PortalStar(
          u: _rng.nextDouble(),
          v: _rng.nextDouble(),
          r: 0.5 + _rng.nextDouble() * 1.15,
          phase: _rng.nextDouble() * math.pi * 2,
          freq: 1.1 + _rng.nextDouble() * 1.8,
          snow: _rng.nextDouble() < 0.35,
        ),
      );
    }
    _updateCamBasis();
    _ticker = createTicker(_onTick)..start();
    _startOpeningSequence();
  }

  @override
  void didUpdateWidget(covariant DoorLoginStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.step != widget.step) {
      _handleStepTransition(oldWidget.step, widget.step);
    }
  }

  void _after(Duration d, VoidCallback fn) {
    _timers.add(Timer(d, () {
      if (mounted) fn();
    }));
  }

  void _clearTimers() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _startOpeningSequence() {
    _clearTimers();
    _latch = 0;
    _angleL = 0;
    _angleR = 0;
    _velL = 0;
    _velR = 0;
    _boxReady = false;
    _portalNotified = false;

    if (widget.fastWelcome) {
      // Crisp 1.5s welcome door open -> Monument Valley glide for already logged-in users!
      _after(const Duration(milliseconds: 120), () {
        _latch = 2;
        _jet = 1.65;
        _velL += 3.8;
        _velR += 4.0;
      });
      _after(const Duration(milliseconds: 520), () {
        _latch = 3;
        _phaseT = 0;
      });
      _after(const Duration(milliseconds: 1550), () {
        if (!_portalNotified) {
          _portalNotified = true;
          widget.onPortalArrived();
        }
      });
      return;
    }

    // Standard 2-beat physical "顶门" sequence
    _after(const Duration(milliseconds: 360), () {
      _latch = 1;
      _jet = 1.30;
      _jetTarget = 1.25;
      _velL += 1.75;
      _velR += 1.90;
    });
    _after(const Duration(milliseconds: 820), () {
      _latch = 2;
      _jet = 1.85;
      _jetTarget = 1.45;
      _velL += 4.2;
      _velR += 4.4;
    });
    _after(const Duration(milliseconds: 1350), () {
      _latch = 3;
      _jet = 1.55;
      _jetTarget = 1.25;
    });
  }

  void _handleStepTransition(DoorLoginStep from, DoorLoginStep to) {
    final serial = ++_transitionSerial;
    _assembledStep = null;
    final prevText = switch (from) {
      DoorLoginStep.phone => widget.phoneController.text.trim(),
      DoorLoginStep.code => widget.codeController.text.trim(),
      DoorLoginStep.nickname => widget.nicknameController.text.trim(),
      _ => '',
    };
    final prevHasBack =
        from == DoorLoginStep.code || from == DoorLoginStep.nickname;

    if (from == DoorLoginStep.phone ||
        from == DoorLoginStep.code ||
        from == DoorLoginStep.nickname) {
      final isPortal = to == DoorLoginStep.entering;
      final portalText = isPortal
          ? (from == DoorLoginStep.nickname
              ? (prevText.isEmpty ? 'Snow' : prevText)
              : (widget.returningNickname ?? prevText))
          : prevText;
      _shatterCurrentBox(
        portalText.isEmpty ? _placeholderFor(from) : portalText,
        portal: isPortal,
        hasBack: prevHasBack,
      );
      _boxReady = false;
      _velL += 1.45;
      _velR += 1.65;
      _jet = 1.45;
    }

    if (to == DoorLoginStep.entering) {
      _phaseT = 0;
      _suction = 0.85;
      _jetTarget = 0.12;
      _after(const Duration(milliseconds: 1950), () {
        if (!_portalNotified) {
          _portalNotified = true;
          widget.onPortalArrived();
        }
      });
    } else if (to == DoorLoginStep.phone ||
        to == DoorLoginStep.code ||
        to == DoorLoginStep.nickname) {
      _after(const Duration(milliseconds: 260), () {
        if (serial == _transitionSerial) _startShardAssembly(to);
      });
    }
  }

  String _placeholderFor(DoorLoginStep s) => switch (s) {
        DoorLoginStep.phone => '手机号',
        DoorLoginStep.code => '验证码',
        DoorLoginStep.nickname => '昵称',
        _ => '',
      };

  void _startShardAssembly(DoorLoginStep step) {
    if (widget.step != step || _assembledStep == step) return;
    _assembledStep = step;
    _assembleShards.clear();
    _assembleChars.clear();
    _boxReady = false;
    final cx = _size.width * 0.5, cy = _size.height * 0.5;
    const hw = 121.5, hh = 21.5;
    final doorScr = _project(0, _doorHt * 0.50, -2.8) ??
        _Proj(_size.width * 0.57, _size.height * 0.40, 100, 5);

    void addEdge(double tx, double ty, double len, bool vert, double delay) {
      final sx = doorScr.x + (_rng.nextDouble() - 0.5) * 44;
      final sy = doorScr.y + (_rng.nextDouble() - 0.5) * 54;
      _assembleShards.add(
        _ShardIn(
          sx: sx,
          sy: sy,
          mx: (sx + tx) * 0.5 + (_rng.nextDouble() - 0.5) * 100,
          my: (sy + ty) * 0.5 - 16 + (_rng.nextDouble() - 0.5) * 70,
          tx: tx,
          ty: ty,
          len: len,
          vert: vert,
          color: _palette[_rng.nextInt(_palette.length)],
          wiggleAmp: 5.0 + _rng.nextDouble() * 5.8,
          wigglePhase: _rng.nextDouble() * math.pi * 2,
          wiggleFreq: 6.5 + _rng.nextDouble() * 5.5,
          startRoll: (_rng.nextDouble() - 0.5) * 5.8,
          delay: delay,
          dur: 0.94 + _rng.nextDouble() * 0.22,
        ),
      );
    }

    const hCount = 16;
    const hStep = (hw * 2) / hCount;
    for (var i = 0; i < hCount; i++) {
      final tx = cx - hw + (i + 0.5) * hStep;
      final u = i / (hCount - 1);
      addEdge(tx, cy - hh, hStep, false, (1 - u) * 0.34 + _rng.nextDouble() * 0.20);
      addEdge(tx, cy + hh, hStep, false, u * 0.34 + _rng.nextDouble() * 0.20);
    }
    const vCount = 4;
    const vStep = (hh * 2) / vCount;
    for (var i = 0; i < vCount; i++) {
      final ty = cy - hh + (i + 0.5) * vStep;
      addEdge(cx - hw, ty, vStep, true, 0.14 + i * 0.08 + _rng.nextDouble() * 0.12);
      addEdge(cx + hw, ty, vStep, true, 0.04 + i * 0.08 + _rng.nextDouble() * 0.12);
    }

    final saved = switch (step) {
      DoorLoginStep.phone => widget.phoneController.text.trim(),
      DoorLoginStep.code => widget.codeController.text.trim(),
      DoorLoginStep.nickname => widget.nicknameController.text.trim(),
      _ => '',
    };
    final hasSaved = saved.isNotEmpty;
    final label = hasSaved ? saved : _placeholderFor(step);
    final hasBack =
        step == DoorLoginStep.code || step == DoorLoginStep.nickname;
    var cursor = cx - 122 + (hasBack ? 37.0 : 17.0);
    for (var i = 0; i < label.length; i++) {
      final ch = label[i];
      _assembleChars.add(
        _CharIn(
          ch: ch,
          placeholder: !hasSaved,
          color: _palette[_rng.nextInt(_palette.length)],
          sx: doorScr.x + (_rng.nextDouble() - 0.5) * 26,
          sy: doorScr.y + (_rng.nextDouble() - 0.5) * 30,
          tx: cursor + 6,
          ty: cy + 1.0,
          delay: 0.24 + i * 0.055,
          dur: 0.96,
        ),
      );
      cursor += (hasSaved ? 10.0 : 17.0);
    }
    if (hasBack) {
      _assembleChars.add(_CharIn(
        ch: '←', placeholder: false, color: _palette[6],
        sx: doorScr.x, sy: doorScr.y, tx: cx - 100, ty: cy, delay: 0.26, dur: 0.96,
      ));
    }
    _assembleChars.add(_CharIn(
      ch: '→', placeholder: false, color: _palette[0],
      sx: doorScr.x, sy: doorScr.y, tx: cx + 100, ty: cy, delay: 0.32, dur: 0.96,
    ));
  }

  void _shatterCurrentBox(String text, {required bool portal, required bool hasBack}) {
    final cx = _size.width * 0.5 + _curX;
    final cy = _size.height * 0.5 + _curY;
    const hw = 121.5, hh = 21.5;
    final rotRad = _rotZ * math.pi / 180;
    final cosR = math.cos(rotRad), sinR = math.sin(rotRad);

    void push(double sx, double sy, {String? ch, double lenPx = 15, bool vert = false, required double delay, required bool toPortal}) {
      final lx = sx - cx, ly = sy - cy;
      final rx = cx + lx * cosR - ly * sinR;
      final ry = cy + lx * sinR + ly * cosR;
      final wp = _unproject(rx, ry, 3.25);
      _shatterPieces.add(
        _ShardOut(
          ch: ch,
          len3D: lenPx / wp.scale,
          vert: vert,
          refScale: wp.scale,
          portal: toPortal,
          color: _palette[_rng.nextInt(_palette.length)],
          x: wp.x, y: wp.y, z: wp.z,
          vx: toPortal ? (_rng.nextDouble() - 0.5) * 0.18 : (lx / hw * 0.18 + (_rng.nextDouble() - 0.5) * 0.22),
          vy: toPortal ? (0.20 + _rng.nextDouble() * 0.18) : (-ly / hh * 0.15 + 0.08 + _rng.nextDouble() * 0.20),
          vz: toPortal ? (-0.95 - _rng.nextDouble() * 0.30) : (0.68 + _rng.nextDouble() * 0.68),
          roll: rotRad,
          vRoll: (_rng.nextDouble() - 0.5) * (toPortal ? 1.0 : 5.4),
          vPitch: (_rng.nextDouble() - 0.5) * (toPortal ? 1.1 : 5.8),
          wiggleAmp: 5.0 + _rng.nextDouble() * 5.8,
          wigglePhase: _rng.nextDouble() * math.pi * 2,
          delay: delay,
          life: toPortal ? 1.45 : (2.10 + _rng.nextDouble() * 0.50),
        ),
      );
    }

    const hCount = 16;
    const hStep = (hw * 2) / hCount;
    for (var i = 0; i < hCount; i++) {
      final sx = cx - hw + (i + 0.5) * hStep;
      final wave = ((hCount - 1 - i) / (hCount - 1)) * 0.42;
      push(sx, cy - hh, lenPx: hStep, delay: wave + _rng.nextDouble() * 0.07, toPortal: false);
      push(sx, cy + hh, lenPx: hStep, delay: wave + 0.04 + _rng.nextDouble() * 0.07, toPortal: false);
    }
    const vCount = 4;
    const vStep = (hh * 2) / vCount;
    for (var i = 0; i < vCount; i++) {
      final sy = cy - hh + (i + 0.5) * vStep;
      push(cx + hw, sy, lenPx: vStep, vert: true, delay: i * 0.028, toPortal: false);
      push(cx - hw, sy, lenPx: vStep, vert: true, delay: 0.40 + i * 0.030, toPortal: false);
    }

    var cursor = cx - 122 + (hasBack ? 37.0 : 17.0);
    for (var i = 0; i < text.length; i++) {
      push(
        cursor + 6,
        cy + 1.0,
        ch: text[i],
        delay: portal ? (0.06 + i * 0.05) : (0.10 + (text.length - 1 - i) * 0.035),
        toPortal: portal,
      );
      cursor += 11.0;
    }
    if (hasBack) push(cx - 100, cy, ch: '←', delay: 0.42, toPortal: false);
    push(cx + 100, cy, ch: '→', delay: 0.02, toPortal: false);
  }

  void _updateCamBasis() {
    var fx = _tx - _ex, fy = _ty - _ey, fz = _tz - _ez;
    final fl = math.sqrt(fx * fx + fy * fy + fz * fz);
    fx /= fl; fy /= fl; fz /= fl;
    var rx = -fz, rz = fx;
    final rl = math.sqrt(rx * rx + rz * rz);
    rx /= rl; rz /= rl;
    _fx = fx; _fy = fy; _fz = fz;
    _rx = rx; _ry = 0; _rz = rz;
    _ux = -rz * fy;
    _uy = rz * fx - rx * fz;
    _uz = rx * fy;
  }

  _Proj? _project(double wx, double wy, double wz) {
    final dx = wx - _ex, dy = wy - _ey, dz = wz - _ez;
    final depth = dx * _fx + dy * _fy + dz * _fz;
    if (depth < 0.12) return null;
    final cx = dx * _rx + dy * _ry + dz * _rz;
    final cy = dx * _ux + dy * _uy + dz * _uz;
    final focal = math.min(_size.width, _size.height) * 1.06;
    final scale = focal / depth;
    return _Proj(_size.width * 0.52 + cx * scale, _size.height * 0.49 - cy * scale, scale, depth);
  }

  ({double x, double y, double z, double scale}) _unproject(double sx, double sy, double depth) {
    final focal = math.min(_size.width, _size.height) * 1.06;
    final cx = (sx - _size.width * 0.52) * depth / focal;
    final cy = (_size.height * 0.49 - sy) * depth / focal;
    return (
      x: _ex + _fx * depth + _rx * cx + _ux * cy,
      y: _ey + _fy * depth + _ry * cx + _uy * cy,
      z: _ez + _fz * depth + _rz * cx + _uz * cy,
      scale: focal / depth,
    );
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == null
        ? 0.016
        : ((elapsed - _lastTick!).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    _totalT += dt;
    _phaseT += dt;

    _jet += (_jetTarget - _jet) * math.min(1.0, dt * 2.2);

    // Living door hinge physics
    if (_latch == 0) {
      _velL += (-_angleL * 80 - _velL * 9) * dt;
      _velR += (-_angleR * 80 - _velR * 9) * dt;
      _angleL = (_angleL + _velL * dt).clamp(0.0, 0.14);
      _angleR = (_angleR + _velR * dt).clamp(0.0, 0.14);
    } else if (_latch == 1) {
      _velL += ((0.16 - _angleL) * 28 - _velL * 5.0) * dt;
      _velR += ((0.18 - _angleR) * 28 - _velR * 5.0) * dt;
      _angleL = (_angleL + _velL * dt).clamp(0.02, 0.44);
      _angleR = (_angleR + _velR * dt).clamp(0.02, 0.46);
    } else if (_latch == 2) {
      _velL += ((2.38 - _angleL) * 7.2 - _velL * 3.1) * dt;
      _velR += ((2.42 - _angleR) * 7.2 - _velR * 3.1) * dt;
      _angleL = (_angleL + _velL * dt).clamp(0.1, 2.58);
      _angleR = (_angleR + _velR * dt).clamp(0.1, 2.62);
    } else {
      final gL = math.sin(_totalT * 1.15) * 0.22 + math.sin(_totalT * 2.55 + 0.8) * 0.11;
      final gR = math.sin(_totalT * 1.05 + 0.9) * 0.24 + math.cos(_totalT * 2.35 + 1.7) * 0.12;
      _velL += ((1.62 + gL - _angleL) * 4.4 - _velL * 2.2) * dt;
      _velR += ((1.66 + gR - _angleR) * 4.4 - _velR * 2.2) * dt;
      _angleL = (_angleL + _velL * dt).clamp(0.85, 2.48);
      _angleR = (_angleR + _velR * dt).clamp(0.85, 2.52);
    }

    // Monument Valley camera glide during `entering` (or `fastWelcome` after 0.52s)
    final isEntering = widget.step == DoorLoginStep.entering ||
        (widget.fastWelcome && _latch == 3);
    if (isEntering) {
      final rawP = ((_phaseT - (widget.fastWelcome ? 0.0 : 0.18)) /
              (widget.fastWelcome ? 1.05 : 1.82))
          .clamp(0.0, 1.0);
      final p = rawP < 0.5
          ? 8 * rawP * rawP * rawP * rawP
          : 1 - math.pow(-2 * rawP + 2, 4).toDouble() / 2;
      final alignP = (rawP * 1.45).clamp(0.0, 1.0);
      _ex = ui.lerpDouble(2.52, 0.0, alignP)!;
      _ey = ui.lerpDouble(2.72, _doorHt * 0.50, p)!;
      _ez = ui.lerpDouble(5.20, 0.16, p)!;
      _tx = ui.lerpDouble(-0.34, 0.0, alignP)!;
      _ty = ui.lerpDouble(0.98, _doorHt * 0.50, p)!;
      _tz = ui.lerpDouble(0.42, -3.5, p)!;
      _updateCamBasis();
    }

    // Continuous gap-free letter emission
    final rate = isEntering
        ? 28.0
        : _totalT < 0.36
            ? 36.0
            : _totalT < 0.82
                ? 145.0
                : _totalT < 3.40
                    ? 240.0
                    : 52.0;
    _streamAcc += dt * rate;
    while (_streamAcc >= 1 && _air.length < 480) {
      _streamAcc -= 1;
      _air.add(
        _AirLetter(
          ch: _glyphs[_rng.nextInt(_glyphs.length)],
          color: _palette[_rng.nextInt(_palette.length)],
          x: (_rng.nextDouble() * 2 - 1) * _doorHw * 0.90,
          y: 0.12 + _rng.nextDouble() * (_doorHt * 0.78),
          z: -1.8 + _rng.nextDouble() * 1.65,
          vx: (_rng.nextDouble() - 0.5) * 0.75,
          vy: -0.1 + _rng.nextDouble() * 0.75,
          vz: 3.4 + _rng.nextDouble() * 3.6,
          size: 0.105 + _rng.nextDouble() * 0.06,
          roll: _rng.nextDouble() * math.pi * 2,
          pitch: _rng.nextDouble() * math.pi * 2,
          vRoll: (_rng.nextDouble() - 0.5) * 5.0,
          vPitch: (_rng.nextDouble() - 0.5) * 5.0,
          life: 9.0,
        ),
      );
    }

    // Step airborne letters with 2-bounce ground collision
    for (var i = _air.length - 1; i >= 0; i--) {
      final p = _air[i];
      p.age += dt;
      if (p.age > p.life || p.z > 5.8 || p.y < -0.4) {
        _air.removeAt(i);
        continue;
      }
      final zSpan = p.z < 0 ? math.exp(p.z * 0.35) : 1 / (1 + p.z * 0.11);
      final targetVz = (_jet * 5.6 + (_latch >= 2 ? 1.8 : 0.0)) * zSpan - _suction * 3.6;
      p.vz += (targetVz - p.vz) * 1.2 * dt;
      p.vy -= 2.35 * dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.z += p.vz * dt;
      p.roll += p.vRoll * dt;
      p.pitch += p.vPitch * dt;

      if (p.y <= 0.015) {
        if (p.bounces == 0 && p.vy < -0.45) {
          p.y = 0.018;
          p.vy = -p.vy * (0.30 + _rng.nextDouble() * 0.15);
          p.vx *= 0.72;
          p.vz *= 0.80;
          p.bounces = 1;
        } else if (p.bounces == 1 && p.vy < -0.26) {
          p.y = 0.016;
          p.vy = -p.vy * 0.24;
          p.bounces = 2;
        } else {
          _floor.add(
            _FloorLetter(
              ch: p.ch,
              color: p.color,
              x: p.x,
              z: p.z,
              vx: p.vx * 0.55,
              vz: p.vz * 0.58,
              size: p.size,
              yaw: p.roll,
              life: 11.0 + _rng.nextDouble() * 4.5,
            ),
          );
          _air.removeAt(i);
        }
      }
    }

    final fric = math.exp(-4.6 * dt);
    final excess = math.max(0, _floor.length - 480);
    for (var i = _floor.length - 1; i >= 0; i--) {
      final fl = _floor[i];
      final rateMul = (excess > 0 && i < excess + 20) ? (1.0 + excess * 0.08) : 1.0;
      fl.age += dt * rateMul;
      if (fl.age >= fl.life) {
        _floor.removeAt(i);
        continue;
      }
      fl.x += fl.vx * dt;
      fl.z += fl.vz * dt;
      fl.vx *= fric;
      fl.vz *= fric;
    }

    // Step shard assembly
    if (_assembleShards.isNotEmpty || _assembleChars.isNotEmpty) {
      var allDone = true;
      for (final s in _assembleShards) {
        if (s.delay > 0) { s.delay -= dt; allDone = false; continue; }
        s.age += dt;
        if (s.age < s.dur) allDone = false;
      }
      for (final c in _assembleChars) {
        if (c.delay > 0) { c.delay -= dt; allDone = false; continue; }
        c.age += dt;
        if (c.age < c.dur) allDone = false;
      }
      if (allDone) {
        _assembleShards.clear();
        _assembleChars.clear();
        _boxReady = true;
        _hoverAge = 0;
        _curX = 0;
        _curY = 0;
        _rotZ = 0;
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (widget.step == DoorLoginStep.phone) widget.phoneFocus.requestFocus();
          if (widget.step == DoorLoginStep.code) widget.codeFocus.requestFocus();
          if (widget.step == DoorLoginStep.nickname) widget.nicknameFocus.requestFocus();
        });
      }
    }

    // Step resting aerodynamic sway
    if (_boxReady) {
      _hoverAge += dt;
      final env = (_hoverAge / 0.85).clamp(0.0, 1.0);
      final smoothEnv = env * env * (3 - 2 * env);
      final gust = math.sin(_totalT * 1.15) * 0.65 + math.sin(_totalT * 2.3 + 0.7) * 0.35;
      _curX += (gust * 4.2 * smoothEnv - _curX) * math.min(1.0, dt * 5.2);
      _curY += (math.cos(_totalT * 1.55) * 3.6 * smoothEnv - _curY) * math.min(1.0, dt * 5.2);
      _rotZ += (math.sin(_totalT * 1.1) * 1.45 * smoothEnv - _rotZ) * math.min(1.0, dt * 5.2);
    }

    // Step outgoing shattered fragments
    for (var i = _shatterPieces.length - 1; i >= 0; i--) {
      final c = _shatterPieces[i];
      if (c.delay > 0) {
        c.delay -= dt;
        continue;
      }
      c.age += dt;
      if (c.age >= c.life) {
        _shatterPieces.removeAt(i);
        continue;
      }
      if (c.portal) {
        c.vx += ((0 - c.x) * 3.4 - c.vx * 2.2) * dt;
        c.vy += ((1.22 - c.y) * 3.2 - c.vy * 2.2) * dt;
        c.vz += ((-2.4 - c.z) * 2.2 - c.vz * 1.1) * dt;
      } else {
        c.vz += (3.0 - c.vz) * 1.05 * dt;
        c.vy -= 0.85 * dt;
      }
      c.x += c.vx * dt;
      c.y += c.vy * dt;
      c.z += c.vz * dt;
      c.roll += c.vRoll * dt;
      c.pitch += c.vPitch * dt;
    }

    _repaint.value++;
  }

  @override
  void dispose() {
    _clearTimers();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeController = switch (widget.step) {
      DoorLoginStep.phone => widget.phoneController,
      DoorLoginStep.code => widget.codeController,
      DoorLoginStep.nickname => widget.nicknameController,
      _ => widget.phoneController,
    };
    final activeFocus = switch (widget.step) {
      DoorLoginStep.phone => widget.phoneFocus,
      DoorLoginStep.code => widget.codeFocus,
      DoorLoginStep.nickname => widget.nicknameFocus,
      _ => widget.phoneFocus,
    };
    final hasBack = widget.step == DoorLoginStep.code ||
        widget.step == DoorLoginStep.nickname;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.fastWelcome
          ? () {
              if (!_portalNotified) {
                _portalNotified = true;
                widget.onPortalArrived();
              }
            }
          : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = Size(constraints.maxWidth, constraints.maxHeight);
          return Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFF3F5F9), Color(0xFFFFFFFF), Color(0xFFEDF1F7)],
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _DoorStagePainter(
                        repaint: _repaint,
                        totalT: _totalT,
                        phaseT: _phaseT,
                        entering: widget.step == DoorLoginStep.entering ||
                            (widget.fastWelcome && _latch == 3),
                        angleL: _angleL,
                        angleR: _angleR,
                        boxReady: _boxReady,
                        hasBack: hasBack,
                        curX: _curX,
                        curY: _curY,
                        rotZ: _rotZ,
                        air: _air,
                        floor: _floor,
                        assembleShards: _assembleShards,
                        assembleChars: _assembleChars,
                        shatterPieces: _shatterPieces,
                        portalStars: _portalStars,
                        project: _project,
                      ),
                    ),
                  ),
                ),
                if (_boxReady &&
                    (widget.step == DoorLoginStep.phone ||
                        widget.step == DoorLoginStep.code ||
                        widget.step == DoorLoginStep.nickname))
                  AnimatedBuilder(
                    animation: _repaint,
                    builder: (context, child) {
                      return Positioned.fill(
                        child: Center(
                          child: Transform.translate(
                            offset: Offset(_curX, _curY),
                            child: Transform.rotate(
                              angle: _rotZ * math.pi / 180,
                              child: child,
                            ),
                          ),
                        ),
                      );
                    },
                    child: SizedBox(
                      width: 244,
                      height: 44,
                      child: Row(
                        children: [
                          if (hasBack)
                            SizedBox(
                              width: 36,
                              height: 44,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.busy
                                    ? null
                                    : (widget.step == DoorLoginStep.code
                                        ? widget.onBackFromCode
                                        : widget.onBackFromNickname),
                              ),
                            )
                          else
                            const SizedBox(width: 17),
                          Expanded(
                            child: TextField(
                              controller: activeController,
                              focusNode: activeFocus,
                              enabled: !widget.busy,
                              keyboardType: widget.step == DoorLoginStep.phone ||
                                      widget.step == DoorLoginStep.code
                                  ? TextInputType.number
                                  : TextInputType.text,
                              style: TextStyle(
                                color: const Color(0xFF111827),
                                fontSize: 15,
                                fontWeight: FontWeight.w400,
                                letterSpacing:
                                    widget.step == DoorLoginStep.code ? 4 : 0,
                              ),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                isCollapsed: true,
                                hintText: _placeholderFor(widget.step),
                                hintStyle: const TextStyle(
                                  color: Color.fromRGBO(28, 40, 56, 0.54),
                                  fontSize: 15,
                                  letterSpacing: 2,
                                ),
                              ),
                              onSubmitted: (_) => _submitCurrent(),
                            ),
                          ),
                          SizedBox(
                            width: 36,
                            height: 44,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.busy ? null : _submitCurrent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (widget.errorText.isNotEmpty)
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: 24,
                    child: Text(
                      widget.errorText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFD63356),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _submitCurrent() {
    switch (widget.step) {
      case DoorLoginStep.phone:
        widget.onSubmitPhone();
      case DoorLoginStep.code:
        widget.onSubmitCode();
      case DoorLoginStep.nickname:
        widget.onSubmitNickname();
      default:
        break;
    }
  }
}

class _Proj {
  _Proj(this.x, this.y, this.scale, this.depth);
  final double x, y, scale, depth;
}

class _AirLetter {
  _AirLetter({
    required this.ch, required this.color, required this.x, required this.y, required this.z,
    required this.vx, required this.vy, required this.vz, required this.size,
    required this.roll, required this.pitch, required this.vRoll, required this.vPitch, required this.life,
  });
  final String ch;
  final Color color;
  double x, y, z, vx, vy, vz, roll, pitch, age = 0;
  final double size, vRoll, vPitch, life;
  int bounces = 0;
}

class _FloorLetter {
  _FloorLetter({
    required this.ch, required this.color, required this.x, required this.z,
    required this.vx, required this.vz, required this.size, required this.yaw, required this.life,
  });
  final String ch;
  final Color color;
  double x, z, vx, vz, age = 0;
  final double size, yaw, life;
}

class _ShardIn {
  _ShardIn({
    required this.sx, required this.sy, required this.mx, required this.my,
    required this.tx, required this.ty, required this.len, required this.vert,
    required this.color, required this.wiggleAmp, required this.wigglePhase,
    required this.wiggleFreq, required this.startRoll, required this.delay, required this.dur,
  });
  final double sx, sy, mx, my, tx, ty, len, wiggleAmp, wigglePhase, wiggleFreq, startRoll, dur;
  final bool vert;
  final Color color;
  double delay, age = 0;
}

class _CharIn {
  _CharIn({
    required this.ch, required this.placeholder, required this.color,
    required this.sx, required this.sy, required this.tx, required this.ty,
    required this.delay, required this.dur,
  });
  final String ch;
  final bool placeholder;
  final Color color;
  final double sx, sy, tx, ty, dur;
  double delay, age = 0;
}

class _ShardOut {
  _ShardOut({
    this.ch, required this.len3D, required this.vert, required this.refScale,
    required this.portal, required this.color, required this.x, required this.y, required this.z,
    required this.vx, required this.vy, required this.vz, required this.roll,
    required this.vRoll, required this.vPitch, required this.wiggleAmp, required this.wigglePhase,
    required this.delay, required this.life,
  });
  final String? ch;
  final double len3D, refScale, vRoll, vPitch, wiggleAmp, wigglePhase, life;
  final bool vert, portal;
  final Color color;
  double x, y, z, vx, vy, vz, roll, pitch = 0, delay, age = 0;
}

class _PortalStar {
  _PortalStar({required this.u, required this.v, required this.r, required this.phase, required this.freq, required this.snow});
  final double u, v, r, phase, freq;
  final bool snow;
}

class _DoorStagePainter extends CustomPainter {
  _DoorStagePainter({
    required super.repaint,
    required this.totalT,
    required this.phaseT,
    required this.entering,
    required this.angleL,
    required this.angleR,
    required this.boxReady,
    required this.hasBack,
    required this.curX,
    required this.curY,
    required this.rotZ,
    required this.air,
    required this.floor,
    required this.assembleShards,
    required this.assembleChars,
    required this.shatterPieces,
    required this.portalStars,
    required this.project,
  });

  final double totalT, phaseT, angleL, angleR, curX, curY, rotZ;
  final bool entering, boxReady, hasBack;
  final List<_AirLetter> air;
  final List<_FloorLetter> floor;
  final List<_ShardIn> assembleShards;
  final List<_CharIn> assembleChars;
  final List<_ShardOut> shatterPieces;
  final List<_PortalStar> portalStars;
  final _Proj? Function(double, double, double) project;

  void _drawGlyph(Canvas canvas, String ch, double x, double y, double px, Color col, double rot, double scaleY) {
    if (px < 2.2) return;
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(rot);
    canvas.scale(1.0, scaleY);
    final tp = TextPainter(
      text: TextSpan(
        text: ch,
        style: TextStyle(fontSize: px, fontWeight: FontWeight.w600, color: col),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width * 0.5, -tp.height * 0.5));
    canvas.restore();
  }

  void _drawSquiggle(Canvas canvas, double half, bool vert, double wig, double phase, Paint p) {
    final path = Path();
    if (wig < 0.15) {
      if (vert) {
        path..moveTo(0, -half)..lineTo(0, half);
      } else {
        path..moveTo(-half, 0)..lineTo(half, 0);
      }
    } else {
      final s1 = math.sin(phase) * wig;
      final s2 = -math.sin(phase + 1.35) * wig;
      if (vert) {
        path
          ..moveTo(0, -half)
          ..cubicTo(s1, -half * 0.35, s2, half * 0.35, 0, half);
      } else {
        path
          ..moveTo(-half, 0)
          ..cubicTo(-half * 0.35, s1, half * 0.35, s2, half, 0);
      }
    }
    canvas.drawPath(path, p);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Floor letter carpet
    for (final fl in floor) {
      final pr = project(fl.x, 0.004, fl.z);
      if (pr == null) continue;
      final rem = fl.life - fl.age;
      final fade = rem < 2.2 ? (rem / 2.2).clamp(0.0, 1.0) : 1.0;
      _drawGlyph(canvas, fl.ch, pr.x, pr.y, fl.size * pr.scale * 1.15, fl.color.withValues(alpha: fade * 0.92), fl.yaw, 0.44);
    }

    // 2. Monument Valley clipped 3D doorway portal interior
    final bl = project(-1.0, 0, 0), br = project(1.0, 0, 0);
    final tr = project(1.0, 2.38, 0), tl = project(-1.0, 2.38, 0);
    if (entering && bl != null && br != null && tr != null && tl != null) {
      final reveal = (phaseT / 0.55).clamp(0.0, 1.0);
      canvas.save();
      final clipPath = Path()
        ..moveTo(bl.x, bl.y)
        ..lineTo(br.x, br.y)
        ..lineTo(tr.x, tr.y)
        ..lineTo(tl.x, tl.y)
        ..close();
      canvas.clipPath(clipPath);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, size.height),
            [
              Color.fromRGBO(22, 25, 38, reveal),
              Color.fromRGBO(36, 38, 54, reveal),
              Color.fromRGBO(46, 44, 56, reveal),
            ],
            const [0.0, 0.68, 1.0],
          ),
      );
      final stPaint = Paint();
      for (final st in portalStars) {
        final sx = st.snow ? (st.u * size.width + math.sin(totalT * 0.7 + st.phase) * 18) % size.width : st.u * size.width;
        final sy = st.snow ? (st.v * size.height + totalT * 14) % size.height : st.v * size.height * 0.78;
        final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(totalT * st.freq + st.phase));
        stPaint.color = Color.fromRGBO(255, 248, 226, tw * 0.72 * reveal);
        canvas.drawCircle(Offset(sx, sy), st.r, stPaint);
      }
      canvas.restore();
    }

    // 3. Glass door frame + swinging leaves
    final frameAlpha = entering ? (1.0 - ((phaseT - 1.55) / 0.45).clamp(0.0, 1.0)) : 1.0;
    if (frameAlpha > 0.01 && bl != null && br != null && tr != null && tl != null) {
      final fp = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..color = Color.fromRGBO(104, 174, 232, 0.62 * frameAlpha);
      canvas.drawLine(Offset(bl.x, bl.y), Offset(tl.x, tl.y), fp);
      canvas.drawLine(Offset(tl.x, tl.y), Offset(tr.x, tr.y), fp);
      canvas.drawLine(Offset(tr.x, tr.y), Offset(br.x, br.y), fp);
      _paintLeaf(canvas, -1, angleL, frameAlpha);
      _paintLeaf(canvas, 1, angleR, frameAlpha);
    }

    // 4. Airborne letters
    for (final p in air) {
      final pr = project(p.x, p.y, p.z);
      if (pr == null) continue;
      final cosP = math.cos(p.pitch);
      _drawGlyph(canvas, p.ch, pr.x, pr.y, p.size * pr.scale * 1.18, p.color.withValues(alpha: 0.94), p.roll, math.max(0.28, cosP.abs()));
    }

    // 5. 100% Canvas-rendered resting 1px border & arrows (ZERO jump!)
    if (boxReady) {
      canvas.save();
      canvas.translate(size.width * 0.5 + curX, size.height * 0.5 + curY);
      canvas.rotate(rotZ * math.pi / 180);
      canvas.drawRect(
        const Rect.fromLTRB(-121.5, -21.5, 121.5, 21.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = const Color.fromRGBO(20, 30, 44, 0.62),
      );
      if (hasBack) _drawGlyph(canvas, '←', -100, 0, 16, const Color.fromRGBO(17, 24, 39, 0.78), 0, 1);
      _drawGlyph(canvas, '→', 100, 0, 16, const Color.fromRGBO(17, 24, 39, 0.78), 0, 1);
      canvas.restore();
    }

    // 6. Incoming 40 colorful squiggly shards -> straightening into 1px border
    for (final s in assembleShards) {
      if (s.delay > 0) continue;
      final tNorm = (s.age / s.dur).clamp(0.0, 1.0);
      final e = tNorm < 0.5 ? 4 * tNorm * tNorm * tNorm : 1 - math.pow(-2 * tNorm + 2, 3).toDouble() / 2;
      final inv = 1 - e;
      final x = inv * inv * s.sx + 2 * inv * e * s.mx + e * e * s.tx;
      final y = inv * inv * s.sy + 2 * inv * e * s.my + e * e * s.ty;
      final colorMix = (1 - ((tNorm - 0.52) / 0.44).clamp(0.0, 1.0));
      final wig = s.wiggleAmp * colorMix;
      final col = Color.lerp(const Color.fromRGBO(20, 30, 44, 0.62), s.color, colorMix)!;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(s.startRoll * inv);
      _drawSquiggle(
        canvas,
        s.len * 0.5,
        s.vert,
        wig,
        s.wigglePhase + totalT * s.wiggleFreq,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0 + colorMix * 0.65
          ..strokeCap = wig < 0.2 ? StrokeCap.butt : StrokeCap.round
          ..color = col,
      );
      canvas.restore();
    }
    for (final c in assembleChars) {
      if (c.delay > 0) continue;
      final tNorm = (c.age / c.dur).clamp(0.0, 1.0);
      final e = tNorm < 0.5 ? 4 * tNorm * tNorm * tNorm : 1 - math.pow(-2 * tNorm + 2, 3).toDouble() / 2;
      final x = ui.lerpDouble(c.sx, c.tx, e)!;
      final y = ui.lerpDouble(c.sy, c.ty, e)!;
      final colorMix = (1 - ((tNorm - 0.55) / 0.42).clamp(0.0, 1.0));
      final base = c.placeholder ? const Color.fromRGBO(28, 40, 56, 0.54) : const Color(0xFF111827);
      _drawGlyph(canvas, c.ch, x, y, 15, Color.lerp(base, c.color, colorMix)!, 0, 1);
    }

    // 7. Outgoing shattered colorful squiggly shards + trailed chars
    for (final c in shatterPieces) {
      final pr = project(c.x, c.y, c.z);
      if (pr == null) continue;
      final rem = c.life - c.age;
      final alpha = (rem < 0.45 ? (rem / 0.45).clamp(0.0, 1.0) : 1.0);
      if (c.ch == null) {
        final bloom = (c.age / 0.34).clamp(0.0, 1.0);
        final wig = c.wiggleAmp * bloom;
        final col = Color.lerp(const Color.fromRGBO(20, 30, 44, 0.62), c.color, bloom)!.withValues(alpha: alpha);
        canvas.save();
        canvas.translate(pr.x, pr.y);
        canvas.rotate(c.roll);
        _drawSquiggle(
          canvas,
          c.len3D * pr.scale * 0.5,
          c.vert,
          wig,
          c.wigglePhase + totalT * 8,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0 + bloom * 0.65
            ..strokeCap = wig < 0.2 ? StrokeCap.butt : StrokeCap.round
            ..color = col,
        );
        canvas.restore();
      } else {
        final px = (15 * (pr.scale / c.refScale)).clamp(6.0, 38.0);
        _drawGlyph(canvas, c.ch!, pr.x, pr.y, px, const Color(0xFF111827).withValues(alpha: alpha), c.roll, math.max(0.28, math.cos(c.pitch).abs()));
      }
    }
  }

  void _paintLeaf(Canvas canvas, int side, double ang, double alpha) {
    final hx = side * 1.0;
    const leafW = 0.984;
    final dx = -side * math.cos(ang), dz = math.sin(ang);
    _Proj? pt(double u, double v) => project(hx + dx * u, v, dz * u);
    final p0 = pt(0, 0), p1 = pt(leafW, 0), p2 = pt(leafW, 2.38), p3 = pt(0, 2.38);
    if (p0 == null || p1 == null || p2 == null || p3 == null) return;
    final quad = Path()
      ..moveTo(p0.x, p0.y)
      ..lineTo(p1.x, p1.y)
      ..lineTo(p2.x, p2.y)
      ..lineTo(p3.x, p3.y)
      ..close();
    canvas.drawPath(quad, Paint()..color = Color.fromRGBO(212, 235, 255, 0.095 * alpha));
    canvas.drawPath(
      quad,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..color = Color.fromRGBO(98, 170, 232, 0.82 * alpha),
    );
  }

  @override
  bool shouldRepaint(covariant _DoorStagePainter oldDelegate) => true;
}
