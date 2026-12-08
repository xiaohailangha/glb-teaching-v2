// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// MODE 10: 🚪 推门登录 — line-by-line port of prototype script lines 2490-3995.
// Names, constants, statement order and rand() call order are unchanged.
// The few DOM elements the section touches are modelled by [DomEl] (same
// member names as the DOM API) so the code stays line-for-line; a Flutter
// overlay reads them to place the real text fields.
import 'dart:math' as Math;

import '../canvas2d.dart';
import '../engine_base.dart';
import '../js_compat.dart';

// ---------------------------------------------------------------------------
// Tiny DOM model (only what the visual code touches).
// ---------------------------------------------------------------------------
class DomClassList {
  DomClassList(this._set);
  final Set<String> _set;
  void add(String c) => _set.add(c);
  void remove(String c) => _set.remove(c);
  bool contains(String c) => _set.contains(c);
  bool toggle(String c, [bool? force]) {
    final on = force ?? !_set.contains(c);
    if (on) {
      _set.add(c);
    } else {
      _set.remove(c);
    }
    return on;
  }

  @override
  String toString() => _set.join(' ');
}

class DomStyle {
  String opacity = '';
  String transform = '';
}

class DomEl {
  DomEl(this.id, String className) {
    this.className = className;
  }

  /// data-se-id of the element in the prototype markup.
  final String id;
  final Set<String> _classes = <String>{};
  late final DomClassList classList = DomClassList(_classes);
  final DomStyle style = DomStyle();

  /// `<input>.value`.
  String value = '';

  /// Number of `focus()` calls (the overlay focuses the real field on change).
  int focusCount = 0;
  void Function(DomEl el)? onFocus;
  void focus() {
    focusCount++;
    onFocus?.call(this);
  }

  String get className => _classes.join(' ');
  set className(String v) {
    _classes
      ..clear()
      ..addAll(v.split(RegExp(r'\s+')).where((s) => s.isNotEmpty));
  }
}

// ---------------------------------------------------------------------------
// Plain data objects (same field names as the JS object literals).
// ---------------------------------------------------------------------------
class _DPt {
  _DPt(this.x, this.y, this.scale, this.depth);
  final double x, y, scale, depth;
}

class _DUnproj {
  _DUnproj(this.x, this.y, this.z, this.scale);
  final double x, y, z, scale;
}

class _DoorCam {
  double ex = 0, ey = 0, ez = 0;
  double tx = 0, ty = 0, tz = 0;
  double fov = 0;
  double rx = 1, ry = 0, rz = 0;
  double ux = 0, uy = 1, uz = 0;
  double fx = 0, fy = 0, fz = -1;
}

class _DWind {
  _DWind(this.vx, this.vy, this.vz);
  final double vx, vy, vz;
}

class _DAirLetter {
  int gi = 0, ci = 0;
  double x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0;
  double size = 0, mass = 0, roll = 0, pitch = 0, yaw = 0, vRoll = 0, vPitch = 0, vYaw = 0;
  int bounces = 0;
  double age = 0, life = 0;
}

class _DFloorLetter {
  int gi = 0, ci = 0;
  double x = 0, z = 0, vx = 0, vz = 0, size = 0, yaw = 0, vyaw = 0, flatT = 0, age = 0, life = 0;
}

class _DXY {
  _DXY(this.x, this.y);
  final double x, y;
}

class _DTyped {
  String pieceType = '';
  String ch = '';
  bool isPlaceholder = false;
  double baseFontPx = 16;
  double segLen3D = 0;
  bool segVert = false;
  double fleckR = 2.0;
  List<int> rgb = const [0, 0, 0];
  double wiggleAmp = 0, wigglePhase = 0, wiggleFreq = 0;
  double refScale = 1;
  String kind = 'blow';
  double x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0;
  double mass = 0, roll = 0, pitch = 0, yaw = 0, vRoll = 0, vPitch = 0, vYaw = 0;
  final List<_DXY> trail = [];
  double delay = 0, age = 0, life = 0;
}

class _DRibbon {
  double sx = 0, sy = 0, mx = 0, my = 0, tx = 0, ty = 0;
  double segLen = 0;
  bool segVert = false;
  List<int> rgb = const [0, 0, 0];
  double wiggleAmp = 0, wigglePhase = 0, wiggleFreq = 0;
  double startRoll = 0, startPitch = 0, startScale = 0;
  double delay = 0, dur = 0, age = 0;
}

class _DAssemble {
  String ch = '';
  bool isPlaceholder = false;
  List<int> rgb = const [0, 0, 0];
  double sx = 0, sy = 0, mx = 0, my = 0, tx = 0, ty = 0;
  double startRoll = 0, startPitch = 0, startScale = 0;
  double delay = 0, dur = 0, age = 0;
}

class _DGlint {
  _DGlint(this.x, this.y, this.age, this.dur, this.maxR);
  double x, y, age, dur, maxR;
}

class _DBarBody {
  String mode = 'hidden';
  double curX = 0, curY = 0, rotX = 0, rotY = 0, rotZ = 0, alpha = 0, age = 0;
}

class _DPortalStar {
  _DPortalStar(this.u, this.v, this.r, this.phase, this.freq, this.snow);
  final double u, v, r, phase, freq;
  final bool snow;
}

/// Options object of pushScreenPiece (undefined fields == null).
class _DPieceOpts {
  _DPieceOpts({
    required this.pieceType,
    this.ch,
    this.isPlaceholder,
    this.baseFontPx,
    required this.sx,
    required this.sy,
    this.segLenPx,
    this.segVert,
    this.fleckR,
    this.delay,
    this.forceKind,
  });
  final String pieceType;
  final String? ch;
  final bool? isPlaceholder;
  final double? baseFontPx;
  final double sx, sy;
  final double? segLenPx;
  final bool? segVert;
  final double? fleckR;
  final double? delay;
  final String? forceKind;
}

class _DAirItem {
  _DAirItem(this.p, this.pr, this.idx);
  final _DAirLetter p;
  final _DPt pr;
  final int idx;
}

mixin DoorMode on EggEngineBase {
  // ---- DOM (prototype markup, 'effects' variant initial classes) ----
  final DomEl stage = DomEl('stage', 'stage gallery');
  final DomEl mockUI = DomEl('mockUI', 'mock-ui hidden');
  final DomEl doorArena = DomEl('doorArena', 'door-arena');
  final DomEl doorVeil = DomEl('doorVeil', 'door-veil');
  final Map<int, DomEl> doorBars = {
    1: DomEl('doorBar1', 'door-bar'),
    2: DomEl('doorBar2', 'door-bar'),
    3: DomEl('doorBar3', 'door-bar'),
  };
  final DomEl doorPhoneEl = DomEl('doorPhone', 'door-input');
  final DomEl doorCodeEl = DomEl('doorCode', 'door-input code-mode');
  final DomEl doorNickEl = DomEl('doorNick', 'door-input');

  /// Host play(): door -> 'stage gallery', others -> 'stage night'.
  void prepareStageFor(String mode) {
    stage.className = mode == 'door' ? 'stage gallery' : 'stage night';
  }

  /// When true, step transitions are driven by Flutter's AuthGate instead of the
  /// standalone 2200ms demo timer / empty-input fallbacks.
  bool hostControlsSteps = false;
  int _hostDesiredBar = 0; // 0 = opening, 1 = phone, 2 = code, 3 = nick, 4 = entering
  String _hostPortalName = '';
  bool _hostWaitingForInit = false;

  /// Dynamic portal sky gradient synced to the live classic studio time-of-day
  /// backdrop. Defaults to the original midnight stops so pixel-gate tests stay
  /// bit-for-bit identical when unset.
  List<String> doorPortalColors = const ['#161926', '#242636', '#2e2c38'];
  List<double> doorPortalStops = const [0.0, 0.68, 1.0];

  /// Mobile performance mode: keeps the same 3D letter physics & visual feel
  /// while lowering waiting-for-init emission rate and floor carpet cap so
  /// initialization stays smooth alongside 3D model loading on phones.
  bool doorMobileLite = false;

  /// True while the open door is continuously blowing letters outward as an
  /// initialization progress visual before diving through the portal.
  bool get isWaitingForInit => _hostWaitingForInit;

  /// Returns the live aerodynamic hover offset (px, px, deg) of bar [id] (1..3),
  /// or null while hidden / still assembling on Canvas.
  ({double curX, double curY, double rotZ})? activeBarHover(int id) {
    final b = dBarBody[id];
    if (b == null || b.mode != 'hover') return null;
    return (curX: b.curX, curY: b.curY, rotZ: b.rotZ);
  }

  bool get isDoorDark => !stage.classList.contains('gallery');
  bool get isPortalCovered => stage.classList.contains('night') || dPhase == 'done';
  bool get isPortalDone => dPhase == 'done';

  static const DOOR_GLYPHS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
  static const DOOR_PALETTE = [
    '#e63956', '#ff5d6c', '#f4a210', '#e5b828', '#d6337c',
    '#8d52df', '#3b95d8', '#ef78a2', '#ec7418',
  ];
  static const DOOR_PALETTE_BACK = [
    '#b0203a', '#c93444', '#bd7604', '#b08814', '#9a1d54',
    '#6131a8', '#22699e', '#be5076', '#b35006',
  ];

  // Pre-rendered offscreen glyph sprite atlas
  static const double ATLAS_CELL = 36;
  static final int ATLAS_COLS = DOOR_GLYPHS.length;
  static final int ATLAS_ROWS = DOOR_PALETTE.length * 2; // top half = front colors, bottom half = back colors
  OffscreenCanvas? doorAtlas;
  void ensureDoorAtlas() {
    if (doorAtlas != null) return;
    doorAtlas = OffscreenCanvas();
    doorAtlas!.width = ATLAS_COLS * ATLAS_CELL;
    doorAtlas!.height = ATLAS_ROWS * ATLAS_CELL;
    final actx = doorAtlas!.getContext('2d');
    actx.font = '700 26px "SF Pro Display", "Helvetica Neue", -apple-system, sans-serif';
    actx.textAlign = 'center';
    actx.textBaseline = 'middle';
    for (var ci = 0; ci < DOOR_PALETTE.length; ci++) {
      for (var gi = 0; gi < ATLAS_COLS; gi++) {
        final cx = gi * ATLAS_CELL + ATLAS_CELL * 0.5;
        actx.fillStyle = DOOR_PALETTE[ci];
        actx.fillText(DOOR_GLYPHS[gi], cx, ci * ATLAS_CELL + ATLAS_CELL * 0.52);
        actx.fillStyle = DOOR_PALETTE_BACK[ci];
        actx.fillText(DOOR_GLYPHS[gi], cx, (ci + DOOR_PALETTE.length) * ATLAS_CELL + ATLAS_CELL * 0.52);
      }
    }
  }

  static const double DOOR_HW = 1.00; // half width
  static const double DOOR_HT = 2.38; // height
  static const double DOOR_REST_CAM_ex = 2.52, DOOR_REST_CAM_ey = 2.72, DOOR_REST_CAM_ez = 5.20;
  static const double DOOR_REST_CAM_tx = -0.34, DOOR_REST_CAM_ty = 0.98, DOOR_REST_CAM_tz = 0.42;
  static const double DOOR_REST_CAM_fov = 1.06;
  final _DoorCam doorCam = _DoorCam()
    ..ex = DOOR_REST_CAM_ex
    ..ey = DOOR_REST_CAM_ey
    ..ez = DOOR_REST_CAM_ez
    ..tx = DOOR_REST_CAM_tx
    ..ty = DOOR_REST_CAM_ty
    ..tz = DOOR_REST_CAM_tz
    ..fov = DOOR_REST_CAM_fov;

  void updateDoorCamBasis() {
    var fx = doorCam.tx - doorCam.ex;
    var fy = doorCam.ty - doorCam.ey;
    var fz = doorCam.tz - doorCam.ez;
    var fl = jsHypot([fx, fy, fz]);
    if (fl == 0 || fl.isNaN) fl = 1;
    fx /= fl;
    fy /= fl;
    fz /= fl;
    var rx = -fz, ry = 0.0, rz = fx;
    var rl = jsHypot2(rx, rz);
    if (rl == 0 || rl.isNaN) rl = 1;
    rx /= rl;
    rz /= rl;
    final ux = ry * fz - rz * fy;
    final uy = rz * fx - rx * fz;
    final uz = rx * fy - ry * fx;
    doorCam.fx = fx;
    doorCam.fy = fy;
    doorCam.fz = fz;
    doorCam.rx = rx;
    doorCam.ry = ry;
    doorCam.rz = rz;
    doorCam.ux = ux;
    doorCam.uy = uy;
    doorCam.uz = uz;
  }

  _DPt? projDoor(double wx, double wy, double wz) {
    final dx = wx - doorCam.ex;
    final dy = wy - doorCam.ey;
    final dz = wz - doorCam.ez;
    final depth = dx * doorCam.fx + dy * doorCam.fy + dz * doorCam.fz;
    if (depth < 0.12) return null;
    final cx = dx * doorCam.rx + dy * doorCam.ry + dz * doorCam.rz;
    final cy = dx * doorCam.ux + dy * doorCam.uy + dz * doorCam.uz;
    final focal = Math.min(W, H) * doorCam.fov;
    final scale = focal / depth;
    return _DPt(
      W * 0.52 + cx * scale,
      H * 0.49 - cy * scale,
      scale,
      depth,
    );
  }

  _DUnproj unprojDoor(double sx, double sy, double depth) {
    final focal = Math.min(W, H) * doorCam.fov;
    final cx = (sx - W * 0.52) * depth / focal;
    final cy = (H * 0.49 - sy) * depth / focal;
    return _DUnproj(
      doorCam.ex + doorCam.fx * depth + doorCam.rx * cx + doorCam.ux * cy,
      doorCam.ey + doorCam.fy * depth + doorCam.ry * cx + doorCam.uy * cy,
      doorCam.ez + doorCam.fz * depth + doorCam.rz * cx + doorCam.uz * cy,
      focal / depth,
    );
  }

  // Door state & aerodynamics
  String dPhase = 'push1';
  double dPhaseT = 0;
  double dTotalT = 0;
  double dAngleL = 0, dAngleR = 0;
  double dVelL = 0, dVelR = 0;
  int dLatch = 0; // 0 = closed, 1 = bumped crack, 2 = wide burst (~138°), 3 = corridor settle (~90°)
  double dJet = 0.5, dJetTarget = 0.95;
  double dCross = 0;
  double dSuction = 0;
  final List<int> dTimers = [];
  double dStreamAcc = 0;
  double dMainRiverLeft = 0;

  final List<_DAirLetter> dAir = [];
  final List<_DFloorLetter> dFloor = [];
  final List<_DTyped> dTypedAir = [];
  final List<_DRibbon> dRibbons = [];
  final List<_DAssemble> dAssemble = [];
  final List<_DGlint> dCornerGlints = [];
  int dAssembleStep = 0;
  bool dAssembleDone = false;
  double dAssembleHold = 0;
  double dSheenT = -1;
  final Map<int, String> dSavedVals = {1: '', 2: '', 3: ''};
  static const D_MAX_AIR = 650;
  static const D_SOFT_FLOOR = 640;

  static const DOOR_PALETTE_RGB = [
    [230, 57, 86], [255, 93, 108], [244, 162, 16], [229, 184, 40], [214, 51, 124],
    [141, 82, 223], [59, 149, 216], [239, 120, 162], [236, 116, 24],
  ];

  String blendShardColor(List<int> rgbColor, bool isDark, double colorMix, double alpha) {
    final double baseR = isDark ? 255 : 20, baseG = isDark ? 255 : 30, baseB = isDark ? 255 : 44;
    final r = jsRound(baseR + (rgbColor[0] - baseR) * colorMix);
    final g = jsRound(baseG + (rgbColor[1] - baseG) * colorMix);
    final b = jsRound(baseB + (rgbColor[2] - baseB) * colorMix);
    final a = (isDark ? 0.68 : 0.62) + (0.94 - (isDark ? 0.68 : 0.62)) * colorMix;
    return 'rgba(${_jsNum(r)},${_jsNum(g)},${_jsNum(b)},${(a * alpha).toStringAsFixed(3)})';
  }

  void drawSquigglyShard(double halfLen, bool isVert, double wiggleAmp, double phase) {
    ctx.beginPath();
    if (wiggleAmp < 0.15) {
      if (isVert) {
        ctx.moveTo(0, -halfLen);
        ctx.lineTo(0, halfLen);
      } else {
        ctx.moveTo(-halfLen, 0);
        ctx.lineTo(halfLen, 0);
      }
    } else {
      final s1 = Math.sin(phase) * wiggleAmp;
      final s2 = -Math.sin(phase + 1.35) * wiggleAmp;
      if (isVert) {
        ctx.moveTo(0, -halfLen);
        ctx.bezierCurveTo(s1, -halfLen * 0.35, s2, halfLen * 0.35, 0, halfLen);
      } else {
        ctx.moveTo(-halfLen, 0);
        ctx.bezierCurveTo(-halfLen * 0.35, s1, halfLen * 0.35, s2, halfLen, 0);
      }
    }
    ctx.stroke();
  }

  static const DOOR_UI_FONT = '-apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif';

  List<double> computeInputCharXs(List<String> chars, double cx, double hw, bool hasBack, bool isPlaceholder, bool isCode) {
    const fontSize = 15;
    final double tracking = isPlaceholder ? 2 : (isCode ? 4 : 0);
    ctx.save();
    ctx.font = '400 ${fontSize}px $DOOR_UI_FONT';
    final leftStart = cx - hw + (hasBack ? 37 : 17);
    var cursor = leftStart;
    final xs = <double>[];
    for (var i = 0; i < chars.length; i++) {
      final w = ctx.measureText(chars[i]).width;
      xs.add(cursor + w * 0.5);
      cursor += w + tracking;
    }
    ctx.restore();
    return xs;
  }

  void spawnCornerGlints(double cx, double cy, double hw, double hh) {
    final corners = [
      _DXY(cx - hw, cy - hh),
      _DXY(cx + hw, cy - hh),
      _DXY(cx + hw, cy + hh),
      _DXY(cx - hw, cy + hh),
    ];
    for (var i = 0; i < corners.length; i++) {
      dCornerGlints.add(_DGlint(
        corners[i].x,
        corners[i].y,
        -i * 0.025,
        0.34,
        6.5 + (i % 2) * 2.0,
      ));
    }
    dSheenT = 0;
  }

  void startShardAssembly(int stepId) {
    dRibbons.clear();
    dAssemble.clear();
    dCornerGlints.clear();
    dAssembleStep = stepId;
    dAssembleDone = false;
    dAssembleHold = 0;
    dSheenT = -1;

    final cx = W * 0.5, cy = H * 0.5;
    const double bw = 244, bh = 44;
    const hw = bw * 0.5 - 0.5, hh = bh * 0.5 - 0.5;
    final doorScr = projDoor(0, DOOR_HT * 0.50, -2.8) ?? _DPt(W * 0.57, H * 0.40, 0, 0);

    void addBorderShard(double tx, double ty, double segLen, bool segVert, double waveDelay, double durBase) {
      final sx = doorScr.x + (rand() - 0.5) * 44;
      final sy = doorScr.y + (rand() - 0.5) * 54;
      final mx = (sx + tx) * 0.5 + (rand() - 0.5) * 105;
      final my = (sy + ty) * 0.5 - 16 + (rand() - 0.5) * 74;
      final r = _DRibbon()
        ..sx = sx
        ..sy = sy
        ..mx = mx
        ..my = my
        ..tx = tx
        ..ty = ty
        ..segLen = segLen
        ..segVert = segVert;
      r.rgb = DOOR_PALETTE_RGB[jsFloor(rand() * DOOR_PALETTE_RGB.length).toInt()];
      r.wiggleAmp = 5.0 + rand() * 5.8;
      r.wigglePhase = rand() * Math.pi * 2;
      r.wiggleFreq = 6.5 + rand() * 5.5;
      r.startRoll = (rand() - 0.5) * 5.8;
      r.startPitch = (rand() - 0.5) * 4.2;
      r.startScale = 0.11 + rand() * 0.11;
      r.delay = waveDelay;
      r.dur = durBase + rand() * 0.22;
      r.age = 0;
      dRibbons.add(r);
    }

    const hCount = 16, hStep = (hw * 2) / hCount;
    for (var i = 0; i < hCount; i++) {
      final tx = cx - hw + (i + 0.5) * hStep;
      final u = i / (hCount - 1); // 0..1 left to right
      final delayTop = (1 - u) * 0.34 + rand() * 0.20;
      final delayBot = u * 0.34 + rand() * 0.20;
      addBorderShard(tx, cy - hh, hStep, false, delayTop, 0.94);
      addBorderShard(tx, cy + hh, hStep, false, delayBot, 0.94);
    }
    const vCount = 4, vStep = (hh * 2) / vCount;
    for (var i = 0; i < vCount; i++) {
      final ty = cy - hh + (i + 0.5) * vStep;
      addBorderShard(cx - hw, ty, vStep, true, 0.14 + i * 0.08 + rand() * 0.12, 0.94);
      addBorderShard(cx + hw, ty, vStep, true, 0.04 + i * 0.08 + rand() * 0.12, 0.94);
    }

    const prompts = {1: '手机号', 2: '验证码', 3: '昵称'};
    final saved = dSavedVals[stepId] ?? '';
    final hasSaved = saved.isNotEmpty;
    final label = hasSaved ? saved : prompts[stepId]!;
    final chars = _arrayFrom(label);
    final hasBack = stepId > 1;
    final xs = computeInputCharXs(chars, cx, bw * 0.5, hasBack, !hasSaved, stepId == 2 && hasSaved);

    void addChar(String ch, double tx, double ty, bool isPlaceholder, double delay) {
      final sx = doorScr.x + (rand() - 0.5) * 26;
      final sy = doorScr.y + (rand() - 0.5) * 30;
      final mx = (sx + tx) * 0.5 + (rand() - 0.5) * 56;
      final my = (sy + ty) * 0.5 - 24 - rand() * 26;
      final s = _DAssemble()
        ..ch = ch
        ..isPlaceholder = isPlaceholder;
      s.rgb = DOOR_PALETTE_RGB[jsFloor(rand() * DOOR_PALETTE_RGB.length).toInt()];
      s
        ..sx = sx
        ..sy = sy
        ..mx = mx
        ..my = my
        ..tx = tx
        ..ty = ty;
      s.startRoll = (rand() - 0.5) * 3.6;
      s.startPitch = (rand() - 0.5) * 3.8;
      s.startScale = 0.11 + rand() * 0.07;
      s.delay = delay;
      s.dur = 0.96 + rand() * 0.12;
      s.age = 0;
      dAssemble.add(s);
    }

    for (var i = 0; i < chars.length; i++) {
      addChar(chars[i], xs[i], cy + 1.0, !hasSaved, 0.24 + i * Math.min(0.055, 0.36 / Math.max(1, chars.length)));
    }
    if (hasBack) addChar('←', cx - bw * 0.5 + 22, cy, false, 0.26);
    addChar('→', cx + bw * 0.5 - 22, cy, false, 0.32);
  }

  void releaseBoxAndTextToWind(String text, String modeKind, [bool hasBack = false, int stepId = 1, bool isPlaceholderText = false]) {
    final chars = _arrayFrom(text);
    final isPortal = modeKind == 'portal';
    const refDepth = 3.25;
    final bState = dBarBody[stepId];
    final bobX = (bState != null && _truthy(bState.curX)) ? bState.curX : 0.0;
    final bobY = (bState != null && _truthy(bState.curY)) ? bState.curY : 0.0;
    final rotRad = ((bState != null && _truthy(bState.rotZ)) ? bState.rotZ : 0.0) * Math.pi / 180;
    final cosR = Math.cos(rotRad), sinR = Math.sin(rotRad);

    final cx = W * 0.5 + bobX;
    final cy = H * 0.5 + bobY;
    const double bw = 244, bh = 44;
    const hw = bw * 0.5 - 0.5, hh = bh * 0.5 - 0.5;

    void pushScreenPiece(_DPieceOpts opts) {
      final piecePortal = opts.forceKind != null ? (opts.forceKind == 'portal') : isPortal;
      final lx = opts.sx - cx;
      final ly = opts.sy - cy;
      final rx = cx + lx * cosR - ly * sinR;
      final ry = cy + lx * sinR + ly * cosR;
      final wp = unprojDoor(rx, ry, refDepth);
      final radX = lx / hw;
      final radY = ly / hh;
      final c = _DTyped()
        ..pieceType = opts.pieceType
        ..ch = (opts.ch == null || opts.ch!.isEmpty) ? '' : opts.ch!
        ..isPlaceholder = opts.isPlaceholder == true
        ..baseFontPx = _orNum(opts.baseFontPx, 16)
        ..segLen3D = _orNum(opts.segLenPx, 14) / wp.scale
        ..segVert = opts.segVert == true
        ..fleckR = _orNum(opts.fleckR, 2.0);
      c.rgb = DOOR_PALETTE_RGB[jsFloor(rand() * DOOR_PALETTE_RGB.length).toInt()];
      c.wiggleAmp = 5.0 + rand() * 5.8;
      c.wigglePhase = rand() * Math.pi * 2;
      c.wiggleFreq = 6.5 + rand() * 5.5;
      c.refScale = wp.scale;
      c.kind = piecePortal ? 'portal' : 'blow';
      c
        ..x = wp.x
        ..y = wp.y
        ..z = wp.z;
      c.vx = piecePortal ? (rand() - 0.5) * 0.18 : (radX * 0.18 + (rand() - 0.5) * 0.22);
      c.vy = piecePortal ? (0.20 + rand() * 0.18) : (-radY * 0.15 + 0.08 + rand() * 0.20);
      c.vz = piecePortal ? (-0.95 - rand() * 0.30) : (0.68 + rand() * 0.68);
      c.mass = 0.62 + rand() * 0.52;
      c.roll = rotRad;
      c.pitch = 0;
      c.yaw = rand() * Math.pi * 2;
      c.vRoll = (rand() - 0.5) * (piecePortal ? 1.0 : 5.4);
      c.vPitch = (rand() - 0.5) * (piecePortal ? 1.1 : 5.8);
      c.vYaw = (rand() - 0.5) * 3.4;
      c.delay = _orNum(opts.delay, 0);
      c.age = 0;
      c.life = piecePortal ? 1.45 : (2.15 + rand() * 0.55);
      dTypedAir.add(c);
    }

    const hCount = 16, hStep = (hw * 2) / hCount;
    for (var i = 0; i < hCount; i++) {
      final sx = cx - hw + (i + 0.5) * hStep;
      final progressR2L = (hCount - 1 - i) / (hCount - 1);
      final wave = progressR2L * 0.44;
      pushScreenPiece(_DPieceOpts(
        pieceType: 'seg', sx: sx, sy: cy - hh,
        segLenPx: hStep,
        delay: wave + rand() * 0.07, forceKind: 'blow',
      ));
      pushScreenPiece(_DPieceOpts(
        pieceType: 'seg', sx: sx, sy: cy + hh,
        segLenPx: hStep,
        delay: wave + 0.04 + rand() * 0.07, forceKind: 'blow',
      ));
    }
    const vCount = 4, vStep = (hh * 2) / vCount;
    for (var i = 0; i < vCount; i++) {
      final sy = cy - hh + (i + 0.5) * vStep;
      pushScreenPiece(_DPieceOpts(pieceType: 'seg', sx: cx + hw, sy: sy, segLenPx: vStep, segVert: true, delay: 0.00 + i * 0.028, forceKind: 'blow'));
      pushScreenPiece(_DPieceOpts(pieceType: 'seg', sx: cx - hw, sy: sy, segLenPx: vStep, segVert: true, delay: 0.42 + i * 0.032, forceKind: 'blow'));
    }

    final xs = computeInputCharXs(chars, cx, bw * 0.5, hasBack, isPlaceholderText, modeKind == 'code' && !isPlaceholderText);
    for (var i = 0; i < chars.length; i++) {
      if (chars[i] == ' ') continue;
      pushScreenPiece(_DPieceOpts(
        pieceType: 'char',
        ch: chars[i],
        isPlaceholder: isPlaceholderText,
        baseFontPx: 15,
        sx: xs[i],
        sy: cy + 1.0,
        delay: isPortal ? (0.06 + i * 0.055) : (0.10 + (chars.length - 1 - i) * 0.038),
        forceKind: isPortal ? 'portal' : 'blow',
      ));
      if (isPortal) {
        for (var m = 0; m < 4; m++) {
          final msx = xs[i] + (rand() - 0.5) * 10;
          final msy = cy + (rand() - 0.5) * 10;
          final mfleckR = 1.2 + rand() * 1.4;
          pushScreenPiece(_DPieceOpts(
            pieceType: 'mote',
            sx: msx,
            sy: msy,
            fleckR: mfleckR,
            delay: 0.08 + i * 0.05 + m * 0.03,
            forceKind: 'portal',
          ));
        }
      }
    }

    if (hasBack) {
      pushScreenPiece(_DPieceOpts(pieceType: 'char', ch: '←', baseFontPx: 16, sx: cx - bw * 0.5 + 22, sy: cy, delay: 0.44, forceKind: 'blow'));
    }
    pushScreenPiece(_DPieceOpts(pieceType: 'char', ch: '→', baseFontPx: 16, sx: cx + bw * 0.5 - 22, sy: cy, delay: 0.02, forceKind: 'blow'));
  }

  final Map<int, _DBarBody?> dBarBody = {1: null, 2: null, 3: null};

  void dClearTimers() {
    for (var i = 0; i < dTimers.length; i++) {
      clearTimeout(dTimers[i]);
    }
    dTimers.clear();
  }

  void dAfter(void Function() fn, num ms) {
    dTimers.add(setTimeout(fn, ms));
  }

  double dClamp(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);
  double dLerp(double a, double b, double t) => a + (b - a) * t;
  double dSmooth(double t) {
    t = dClamp(t, 0, 1);
    return t * t * (3 - 2 * t);
  }

  double dEaseInOut(double t) {
    t = dClamp(t, 0, 1);
    return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3).toDouble() / 2;
  }

  _DWind sampleDoorWind(double x, double y, double z, double t) {
    final zSpan = z < 0 ? Math.exp(z * 0.35) : 1 / (1 + z * 0.11);
    final corridorTight = (z >= -0.1 && z <= 1.2) ? 1.04 : (1.04 + Math.max(0.0, z - 1.2) * 0.20);
    final xEnv = Math.exp(-(x * x) / (DOOR_HW * DOOR_HW * corridorTight * corridorTight * 1.45));
    final yEnv = Math.exp(-Math.pow((y - DOOR_HT * 0.48) / (DOOR_HT * 0.82), 2).toDouble());
    final openFrac = dLatch >= 2 ? dClamp((dAngleL + dAngleR) / 2.6, 0.25, 1.0) : (dLatch == 1 ? 0.26 : 0.06);
    final pass = z >= -0.02 ? openFrac : 1.0;

    var vz = dJet * 6.8 * zSpan * xEnv * yEnv * pass;
    if (dLatch >= 2) vz += 1.85 * zSpan * xEnv;
    vz -= dSuction * 4.0 * xEnv;

    final turbX = Math.sin(z * 1.35 - t * 2.5 + y * 1.1) * 0.44;
    final turbY = Math.cos(x * 1.5 + z * 1.15 - t * 2.2) * 0.48;
    final lintelLift =
        Math.exp(-Math.pow(z - 0.6, 2).toDouble() * 0.9) * Math.exp(-Math.pow(y - DOOR_HT * 0.78, 2).toDouble() * 1.35);
    final fgMask = dSmooth((z - 0.5) / 1.6);

    final channelX = (z > 0 && z < 1.8 && x.abs() > DOOR_HW * 0.84) ? -x.sign * 1.05 : 0.0;
    final vx = channelX + turbX * (0.28 + dJet * 0.48) + dCross * 6.5 * fgMask;
    final vy = turbY * (0.25 + dJet * 0.48) + lintelLift * dJet * 1.55 + dCross.abs() * 1.1 * fgMask;

    final bl = dClamp(y / 0.14, 0.24, 1.0);
    return _DWind(vx * bl, vy * dClamp(y / 0.12, 0, 1), vz * bl);
  }

  void spawnDoorLetter(double x, double y, double z, double vx, double vy, double vz, [int? colorBias]) {
    if (dAir.length >= D_MAX_AIR) return;
    final ci = colorBias != null ? colorBias : jsFloor(rand() * DOOR_PALETTE.length).toInt();
    final p = _DAirLetter();
    p.gi = jsFloor(rand() * ATLAS_COLS).toInt();
    p.ci = ci;
    p
      ..x = x
      ..y = y
      ..z = z
      ..vx = vx
      ..vy = vy
      ..vz = vz;
    p.size = 0.105 + rand() * 0.062;
    p.mass = 0.72 + rand() * 0.62;
    p.roll = rand() * Math.pi * 2;
    p.pitch = rand() * Math.pi * 2;
    p.yaw = rand() * Math.pi * 2;
    p.vRoll = (rand() - 0.5) * 5.2;
    p.vPitch = (rand() - 0.5) * 5.2;
    p.vYaw = (rand() - 0.5) * 4.2;
    p.bounces = 0;
    p.age = 0;
    p.life = 9.0 + rand() * 5.0;
    dAir.add(p);
  }

  void emitDoorWave(int count, double vzBase, double zMin, double zMax, [bool warmOnly = false]) {
    const warmCols = [0, 1, 2, 3, 7, 8];
    for (var i = 0; i < count; i++) {
      final isHigh = rand() < 0.22;
      final y = isHigh ? (DOOR_HT * 0.58 + rand() * DOOR_HT * 0.40) : (0.08 + rand() * DOOR_HT * 0.72);
      final ci = warmOnly
          ? warmCols[jsFloor(rand() * warmCols.length).toInt()]
          : jsFloor(rand() * DOOR_PALETTE.length).toInt();
      spawnDoorLetter(
        (rand() * 2 - 1) * DOOR_HW * 0.90,
        y,
        zMin + rand() * (zMax - zMin),
        (rand() - 0.5) * (isHigh ? 1.35 : 0.68),
        isHigh ? (0.85 + rand() * 1.4) : (-0.15 + rand() * 0.7),
        vzBase * (0.72 + rand() * 0.75),
        ci,
      );
    }
  }

  void resolveDoorLeafHit(_DAirLetter p) {
    if (p.y < 0 || p.y > DOOR_HT || p.x.abs() > DOOR_HW * 1.05) return;
    final side = p.x < 0 ? -1 : 1;
    final ang = side < 0 ? dAngleL : dAngleR;
    final dirX = -side * Math.cos(ang);
    if (dirX.abs() < 0.08) {
      if (p.z > 0 && p.z < DOOR_HW * 1.05) {
        if (p.x < -DOOR_HW * 0.94 && p.vx < 0) {
          p.x = -DOOR_HW * 0.94;
          p.vx = -p.vx * 0.35;
        } else if (p.x > DOOR_HW * 0.94 && p.vx > 0) {
          p.x = DOOR_HW * 0.94;
          p.vx = -p.vx * 0.35;
        }
      }
      return;
    }
    final u = (p.x - side * DOOR_HW) / dirX;
    if (u < 0 || u > DOOR_HW) return;
    final zPlane = Math.sin(ang) * u;
    final dist = p.z - zPlane;
    if (dist > -0.15 && dist < 0.14 && p.vz > 0.15) {
      final lever = dClamp(u / DOOR_HW, 0.2, 1.0);
      final imp = p.vz * p.mass * lever;
      if (dLatch < 2) {
        if (side < 0) {
          dVelL += imp * 0.052;
        } else {
          dVelR += imp * 0.056;
        }
        p.z = zPlane - 0.06;
        p.vz = -p.vz * 0.25;
        p.vx += (rand() - 0.5) * 1.6;
        p.vy += (rand() - 0.2) * 1.0;
      } else {
        final nx = side * Math.sin(ang);
        final nz = -Math.cos(ang);
        final vn = p.vx * nx + p.vz * nz;
        if (vn < 0) {
          p.vx -= 1.15 * vn * nx - side * 0.3;
          p.vz -= 1.15 * vn * nz;
        }
      }
    }
  }

  void launchDoorBar(int id) {
    for (var k = 1; k <= 3; k++) {
      dBarBody[k] = _DBarBody()
        ..mode = 'hidden'
        ..curX = 0
        ..curY = 0
        ..rotX = 0
        ..rotY = 0
        ..rotZ = 0
        ..alpha = 0
        ..age = 0;
      doorBars[k]!.classList.remove('interactive');
      doorBars[k]!.style.opacity = '0';
    }
    if (id == 1) doorPhoneEl.value = dSavedVals[1] ?? '';
    if (id == 2) doorCodeEl.value = dSavedVals[2] ?? '';
    if (id == 3) doorNickEl.value = dSavedVals[3] ?? '';
    startShardAssembly(id);
  }

  void activateAssembledBar(int id) {
    dBarBody[id] = _DBarBody()
      ..mode = 'hover'
      ..curX = 0
      ..curY = 0
      ..rotZ = 0
      ..alpha = 1
      ..age = 0;
    doorBars[id]!.classList.add('interactive');
    doorBars[id]!.style.opacity = '1';
    doorBars[id]!.style.transform = 'translate(-50%,-50%) translate3d(0px,0px,0px) rotateZ(0deg)';
    if (id == 1) doorPhoneEl.focus();
    if (id == 2) doorCodeEl.focus();
    if (id == 3) doorNickEl.focus();
  }

  void updateDoorBars(double dt) {
    for (var id = 1; id <= 3; id++) {
      final b = dBarBody[id];
      final el = doorBars[id]!;
      if (b == null || b.mode != 'hover') {
        el.style.opacity = '0';
        continue;
      }
      b.age += dt;
      final swayEnv = dSmooth(b.age / 0.85);
      final wind = sampleDoorWind(0, 1.15, 2.1, dTotalT);
      final gust = Math.sin(dTotalT * 1.15 + id) * 0.65 + Math.sin(dTotalT * 2.3 + 0.7) * 0.35;

      final targetX = (gust * 4.2 + wind.vx * 1.6) * swayEnv;
      final targetY = (Math.cos(dTotalT * 1.55 + id) * 3.6 + wind.vy * 1.5) * swayEnv;
      final targetRotZ = (Math.sin(dTotalT * 1.1 + id * 1.7) * 1.45 + wind.vx * 0.45) * swayEnv;

      final k = Math.min(1.0, dt * 5.2);
      b.curX = dLerp(b.curX, targetX, k);
      b.curY = dLerp(b.curY, targetY, k);
      b.rotZ = dLerp(b.rotZ, targetRotZ, k);

      el.style.opacity = '1';
      el.style.transform = 'translate(-50%,-50%) translate3d(${b.curX.toStringAsFixed(2)}px,${b.curY.toStringAsFixed(2)}px,0px) '
          'rotateZ(${b.rotZ.toStringAsFixed(2)}deg)';
    }
  }

  void resetDoorMode() {
    ensureDoorAtlas();
    dClearTimers();
    dAir.clear();
    dFloor.clear();
    dTypedAir.clear();
    dRibbons.clear();
    dAssemble.clear();
    dCornerGlints.clear();
    dAssembleStep = 0;
    dAssembleDone = false;
    dSheenT = -1;
    dSavedVals[1] = '';
    dSavedVals[2] = '';
    dSavedVals[3] = '';
    doorPhoneEl.value = '';
    doorCodeEl.value = '';
    doorNickEl.value = '';

    dPhase = 'push1';
    dPhaseT = 0;
    dTotalT = 0;
    dAngleL = 0;
    dAngleR = 0;
    dVelL = 0;
    dVelR = 0;
    dLatch = 0;
    dJet = 0.45;
    dJetTarget = 0.85;
    dCross = 0;
    dSuction = 0;
    dStreamAcc = 0;
    dMainRiverLeft = 0;

    doorCam.ex = DOOR_REST_CAM_ex;
    doorCam.ey = DOOR_REST_CAM_ey;
    doorCam.ez = DOOR_REST_CAM_ez;
    doorCam.tx = DOOR_REST_CAM_tx;
    doorCam.ty = DOOR_REST_CAM_ty;
    doorCam.tz = DOOR_REST_CAM_tz;
    doorCam.fov = DOOR_REST_CAM_fov;
    updateDoorCamBasis();

    for (var id = 1; id <= 3; id++) {
      dBarBody[id] = null;
      doorBars[id]!.classList.remove('interactive');
      doorBars[id]!.style.opacity = '0';
    }
    doorVeil.style.opacity = '0';
    if (mode == 'door') {
      doorArena.classList.add('active');
      mockUI.classList.add('hidden');
    } else {
      doorArena.classList.remove('active');
    }

    // 0.00s: Quiet early letters flutter behind closed glass (video 00:00)
    emitDoorWave(14, 1.5, -0.75, -0.18, true);

    // 0.36s: FIRST PHYSICAL "顶门" BUMP
    dAfter(() {
      if (mode != 'door') return;
      dLatch = 1;
      dJet = 1.30;
      dJetTarget = 1.25;
      dVelL += 1.75;
      dVelR += 1.90;
    }, 360);

    // 0.82s: MASSIVE BURST
    dAfter(() {
      if (mode != 'door') return;
      dPhase = 'burst';
      dLatch = 2;
      dJet = 1.85;
      dJetTarget = 1.45;
      dVelL += 4.2;
      dVelR += 4.4;
    }, 820);

    // 1.35s: corridor
    dAfter(() {
      if (mode != 'door') return;
      dLatch = 3;
      dJet = 1.55;
      dJetTarget = 1.25;
      if (hostControlsSteps && _hostDesiredBar > 0) {
        _hostFlushPendingAfterBurst();
      }
    }, 1350);

    // 2.20s: Step 1 Phone pill
    dAfter(() {
      if (mode != 'door' || dPhase != 'burst') return;
      if (hostControlsSteps) {
        _hostFlushPendingAfterBurst();
        return;
      }
      dPhase = 'step1';
      dPhaseT = 0;
      launchDoorBar(1);
    }, 2200);
  }

  void _hostHideAllBars() {
    dRibbons.clear();
    dAssemble.clear();
    dAssembleDone = true;
    for (var id = 1; id <= 3; id++) {
      if (dBarBody[id] != null) dBarBody[id]!.mode = 'hidden';
      doorBars[id]!.classList.remove('interactive');
      doorBars[id]!.style.opacity = '0';
    }
  }

  void hostSyncInputs({required String phone, required String code, required String nick}) {
    doorPhoneEl.value = phone;
    doorCodeEl.value = code;
    doorNickEl.value = nick;
    dSavedVals[1] = phone;
    dSavedVals[2] = code;
    dSavedVals[3] = nick;
  }

  void _hostFlushPendingAfterBurst() {
    if (mode != 'door' || dPhase != 'burst') return;
    if (_hostDesiredBar >= 1 && _hostDesiredBar <= 3) {
      final id = _hostDesiredBar;
      dPhase = 'step$id';
      dPhaseT = 0;
      launchDoorBar(id);
    } else if (_hostDesiredBar == 4 && !_hostWaitingForInit) {
      _hostBeginEntering(_hostPortalName, fromStep: 0);
    }
  }

  void _hostBeginEntering(String portalText, {required int fromStep}) {
    final clean = portalText.trim();
    dPhase = 'entering';
    dPhaseT = 0;
    dMainRiverLeft = 0;
    dJetTarget = 0.12;
    dSuction = 0.85;
    dVelL += 1.35;
    dVelR += 1.45;
    if (fromStep >= 1 && fromStep <= 3) {
      if (clean.isNotEmpty) {
        releaseBoxAndTextToWind(clean, 'portal', fromStep > 1, fromStep, false);
      } else {
        final fallback = fromStep == 1 ? '手机号' : (fromStep == 2 ? '验证码' : '昵称');
        releaseBoxAndTextToWind(fallback, 'blow', fromStep > 1, fromStep, true);
      }
    } else if (clean.isNotEmpty) {
      // Returning session fast-welcome: float their nickname gently into the open doorway!
      releaseBoxAndTextToWind(clean, 'portal', false, 3, false);
    }
    _hostHideAllBars();
    emitDoorWave(45, 2.8, -1.8, -0.2, false);

    dAfter(() {
      if (mode != 'door' || dPhase != 'entering') return;
      final compact = stage.classList.contains('compact') ? ' compact' : '';
      stage.className = 'stage night' + compact;
      mockUI.classList.remove('hidden');
    }, 1920);

    dAfter(() {
      if (mode != 'door' || dPhase != 'entering') return;
      dPhase = 'done';
    }, 2250);
  }

  /// Drives the exact prototype transition when AuthGate's step changes.
  /// [target]: 0=opening, 1=phone, 2=code, 3=nickname, 4=entering.
  /// When [waitingForInit] is true on target 4, the glass doors stay wide open
  /// continuously blowing colorful 3D letters outward until initialization
  /// finishes, then immediately glide through the portal once [waitingForInit]
  /// becomes false.
  void hostSetStep(
    int target, {
    String portalName = '',
    bool fastWelcome = false,
    bool waitingForInit = false,
  }) {
    hostControlsSteps = true;
    final prev = _hostDesiredBar;
    final wasWaiting = _hostWaitingForInit;
    _hostDesiredBar = target;
    _hostPortalName = portalName;
    _hostWaitingForInit = target == 4 && waitingForInit;
    if (mode != 'door') return;

    if (target == 0) return;

    // Hold open-door letter streaming while initialization is still loading.
    if (target == 4 && _hostWaitingForInit) {
      if (prev >= 1 && prev <= 3 && dPhase == 'step$prev') {
        final raw = switch (prev) {
          1 => doorPhoneEl.value.trim(),
          2 => doorCodeEl.value.trim(),
          _ => doorNickEl.value.trim(),
        };
        final placeholder = switch (prev) {
          1 => '手机号',
          2 => '验证码',
          _ => '昵称',
        };
        final kind = prev == 2 ? 'code' : 'blow';
        releaseBoxAndTextToWind(
          raw.isNotEmpty ? raw : placeholder,
          kind,
          prev > 1,
          prev,
          raw.isEmpty,
        );
        _hostHideAllBars();
        dPhase = 'burst';
        dPhaseT = 0;
        dLatch = 3;
        dCross = -1.1;
        dJet = 1.48;
        dJetTarget = 1.18;
        dVelL += 1.45;
        dVelR += 1.65;
        emitDoorWave(68, 4.6, -1.8, -0.15, false);
      }
      return;
    }

    // Initialization just completed while holding target == 4: dive in now
    // (unless still in the first 1.35s opening burst, which flushes at 1350ms).
    if (target == 4 && wasWaiting && !_hostWaitingForInit) {
      if (dPhase == 'push1' || (dPhase == 'burst' && dLatch < 3)) {
        return;
      }
      if (dPhase != 'entering' && dPhase != 'done') {
        _hostBeginEntering(portalName, fromStep: 0);
      }
      return;
    }

    // Fast-welcome returning user: as soon as doors have burst open (1.35s corridor), glide in!
    if (target == 4 && (dPhase == 'push1' || (dPhase == 'burst' && dLatch < 3))) {
      return;
    }

    // Still in opening push/burst before 1.35s corridor: the 1350ms/2200ms callback flushes once!
    if (dPhase == 'push1' || (dPhase == 'burst' && dLatch < 3)) {
      return;
    }

    // Doors are already in the 90° corridor ('burst', dLatch >= 3): launch now!
    if (dPhase == 'burst') {
      _hostFlushPendingAfterBurst();
      return;
    }

    if (target == prev) return;

    // Entering portal from an active input step (phone / code / nickname):
    if (target == 4) {
      if (dPhase == 'entering' || dPhase == 'done') return;
      final from = (prev >= 1 && prev <= 3) ? prev : 0;
      if (from == 3 && portalName.trim().isNotEmpty) {
        doorNickEl.value = portalName.trim();
        dPhase = 'step3';
        doorSubmitNick();
      } else {
        _hostBeginEntering(portalName, fromStep: from);
      }
      return;
    }

    // Standard step-to-step transitions (1<->2, 2<->3, 1<->3):
    if (prev == 1 && target == 2 && dPhase == 'step1') {
      doorSubmitPhone();
      return;
    }
    if (prev == 2 && target == 1 && dPhase == 'step2') {
      doorBackToPhone();
      return;
    }
    if (prev == 2 && target == 3 && dPhase == 'step2') {
      doorSubmitCode();
      return;
    }
    if (prev == 3 && target == 2 && dPhase == 'step3') {
      doorBackToCode();
      return;
    }

    // Direct jump (e.g. 1->3 skip-code, 3->1 back-without-code, or mid-transition override):
    final forward = target > prev;
    final fromStep = (prev >= 1 && prev <= 3) ? prev : 1;
    final raw = switch (fromStep) {
      1 => doorPhoneEl.value.trim(),
      2 => doorCodeEl.value.trim(),
      _ => doorNickEl.value.trim(),
    };
    final placeholder = switch (fromStep) { 1 => '手机号', 2 => '验证码', _ => '昵称' };
    final kind = fromStep == 2 ? 'code' : 'blow';
    dPhase = 'step$target';
    dPhaseT = 0;
    if (forward) {
      dCross = -1.2;
      dJet = 1.45;
      dJetTarget = 0.72;
      dVelL += 1.45;
      dVelR += 1.65;
    } else {
      dJet = 1.15;
      dJetTarget = 0.72;
      dVelL += 0.9;
      dVelR += 1.0;
    }
    releaseBoxAndTextToWind(raw.isNotEmpty ? raw : placeholder, kind, fromStep > 1, fromStep, raw.isEmpty);
    _hostHideAllBars();
    if (forward) emitDoorWave(75, 4.9, -1.8, -0.15, false);
    dAfter(() {
      if (mode != 'door' || dPhase != 'step$target') return;
      dCross = 0;
      launchDoorBar(target);
    }, forward ? 300 : 260);
  }

  void doorSubmitPhone() {
    if (mode != 'door' || dPhase != 'step1') return;
    final raw = doorPhoneEl.value.trim();
    final val = raw.isNotEmpty ? raw : '13800138000';
    dSavedVals[1] = val;
    dPhase = 'step2';
    dPhaseT = 0;
    dCross = -1.2;
    dJet = 1.45;
    dJetTarget = 0.72;
    dVelL += 1.45;
    dVelR += 1.65;
    releaseBoxAndTextToWind(raw.isNotEmpty ? raw : '手机号', 'blow', false, 1, raw.isEmpty);
    if (dBarBody[1] != null) dBarBody[1]!.mode = 'hidden';
    doorBars[1]!.classList.remove('interactive');
    doorBars[1]!.style.opacity = '0';
    emitDoorWave(75, 4.9, -1.8, -0.15, false);
    dAfter(() {
      if (mode != 'door' || dPhase != 'step2') return;
      dCross = 0;
      launchDoorBar(2);
    }, 300);
  }

  void doorBackToPhone() {
    if (mode != 'door' || dPhase != 'step2') return;
    final raw = doorCodeEl.value.trim();
    dSavedVals[2] = raw;
    dPhase = 'step1';
    dPhaseT = 0;
    dJet = 1.15;
    dJetTarget = 0.72;
    dVelL += 0.9;
    dVelR += 1.0;
    releaseBoxAndTextToWind(raw.isNotEmpty ? raw : '验证码', 'code', true, 2, raw.isEmpty);
    if (dBarBody[2] != null) dBarBody[2]!.mode = 'hidden';
    doorBars[2]!.classList.remove('interactive');
    doorBars[2]!.style.opacity = '0';
    dAfter(() {
      if (mode != 'door' || dPhase != 'step1') return;
      launchDoorBar(1);
    }, 260);
  }

  void doorSubmitCode() {
    if (mode != 'door' || dPhase != 'step2') return;
    final raw = doorCodeEl.value.trim();
    final val = raw.isNotEmpty ? raw : '629408';
    dSavedVals[2] = val;
    dPhase = 'step3';
    dPhaseT = 0;
    dCross = -1.2;
    dJet = 1.45;
    dJetTarget = 0.72;
    dVelL += 1.50;
    dVelR += 1.70;
    releaseBoxAndTextToWind(raw.isNotEmpty ? raw : '验证码', 'code', true, 2, raw.isEmpty);
    if (dBarBody[2] != null) dBarBody[2]!.mode = 'hidden';
    doorBars[2]!.classList.remove('interactive');
    doorBars[2]!.style.opacity = '0';
    emitDoorWave(80, 5.0, -1.8, -0.15, false);
    dAfter(() {
      if (mode != 'door' || dPhase != 'step3') return;
      dCross = 0;
      launchDoorBar(3);
    }, 300);
  }

  void doorBackToCode() {
    if (mode != 'door' || dPhase != 'step3') return;
    final raw = doorNickEl.value.trim();
    dSavedVals[3] = raw;
    dPhase = 'step2';
    dPhaseT = 0;
    dJet = 1.15;
    dJetTarget = 0.72;
    dVelL += 0.9;
    dVelR += 1.0;
    releaseBoxAndTextToWind(raw.isNotEmpty ? raw : '昵称', 'blow', true, 3, raw.isEmpty);
    if (dBarBody[3] != null) dBarBody[3]!.mode = 'hidden';
    doorBars[3]!.classList.remove('interactive');
    doorBars[3]!.style.opacity = '0';
    dAfter(() {
      if (mode != 'door' || dPhase != 'step2') return;
      launchDoorBar(2);
    }, 260);
  }

  void doorSubmitNick() {
    if (mode != 'door' || dPhase != 'step3') return;
    final raw = doorNickEl.value.trim();
    final val = raw.isNotEmpty ? raw : '小雪';
    dSavedVals[3] = val;
    dPhase = 'entering';
    dPhaseT = 0;
    dMainRiverLeft = 0;
    dJetTarget = 0.12;
    dSuction = 0.85;
    dVelL += 1.35;
    dVelR += 1.45;
    releaseBoxAndTextToWind(val, 'portal', true, 3, false);
    if (dBarBody[3] != null) dBarBody[3]!.mode = 'hidden';
    doorBars[3]!.classList.remove('interactive');
    doorBars[3]!.style.opacity = '0';
    emitDoorWave(45, 2.8, -1.8, -0.2, false);

    dAfter(() {
      if (mode != 'door' || dPhase != 'entering') return;
      final compact = stage.classList.contains('compact') ? ' compact' : '';
      stage.className = 'stage night' + compact;
      mockUI.classList.remove('hidden');
    }, 1920);

    dAfter(() {
      if (mode != 'door' || dPhase != 'entering') return;
      dPhase = 'done';
    }, 2250);
  }

  // Lines 3276-3289 (onclick / keydown wiring) are not ported as DOM: the host
  // calls doorSubmitPhone / doorSubmitCode / doorSubmitNick / doorBackToPhone /
  // doorBackToCode directly.

  void drawDoorLine(_DPt? p1, _DPt? p2, String col, double lw) {
    if (p1 == null || p2 == null) return;
    ctx.beginPath();
    ctx.moveTo(p1.x, p1.y);
    ctx.lineTo(p2.x, p2.y);
    ctx.strokeStyle = col;
    ctx.lineWidth = lw;
    ctx.stroke();
  }

  void drawDoorQuad(List<_DPt?> pts, String? fill, String? stroke, double lw) {
    if (pts[0] == null || pts[1] == null || pts[2] == null || pts[3] == null) return;
    ctx.beginPath();
    ctx.moveTo(pts[0]!.x, pts[0]!.y);
    ctx.lineTo(pts[1]!.x, pts[1]!.y);
    ctx.lineTo(pts[2]!.x, pts[2]!.y);
    ctx.lineTo(pts[3]!.x, pts[3]!.y);
    ctx.closePath();
    if (fill != null) {
      ctx.fillStyle = fill;
      ctx.fill();
    }
    if (stroke != null) {
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lw;
      ctx.stroke();
    }
  }

  void drawGlassDoorLeaf(double side, double ang, bool isDark) {
    final hx = side * DOOR_HW;
    const leafW = DOOR_HW - 0.016;
    final dx = -side * Math.cos(ang);
    final dz = Math.sin(ang);
    _DPt? pt(double u, double v) => projDoor(hx + dx * u, v, dz * u);

    final frameCol = isDark ? 'rgba(138,202,255,0.78)' : 'rgba(98,170,232,0.82)';
    final innerCol = isDark ? 'rgba(138,202,255,0.34)' : 'rgba(128,190,240,0.46)';
    final glassCol = isDark ? 'rgba(110,178,255,0.065)' : 'rgba(212,235,255,0.095)';

    drawDoorQuad([pt(0, 0), pt(leafW, 0), pt(leafW, DOOR_HT), pt(0, DOOR_HT)], glassCol, frameCol, 1.35);
    const m = 0.082;
    drawDoorQuad([pt(m, m), pt(leafW - m, m), pt(leafW - m, DOOR_HT - m), pt(m, DOOR_HT - m)], null, innerCol, 0.85);

    const hu = leafW - 0.14;
    final nx = -side * Math.sin(ang) * 0.032, nz = Math.cos(ang) * 0.032;
    final hb = projDoor(hx + dx * hu + nx, DOOR_HT * 0.36, dz * hu + nz);
    final ht = projDoor(hx + dx * hu + nx, DOOR_HT * 0.54, dz * hu + nz);
    if (hb != null && ht != null) {
      final hCol = isDark ? 'rgba(155,215,255,0.88)' : 'rgba(78,158,226,0.88)';
      drawDoorLine(pt(hu, DOOR_HT * 0.39), hb, hCol, 1.2);
      drawDoorLine(pt(hu, DOOR_HT * 0.51), ht, hCol, 1.2);
      ctx.save();
      ctx.lineCap = 'round';
      drawDoorLine(hb, ht, hCol, Math.max(2.2, hb.scale * 0.015));
      ctx.restore();
    }
  }

  // Subtle twinkling stars & snow motes living inside the Monument Valley doorway portal!
  final List<_DPortalStar> dPortalStars = [];

  /// Load-time top-level statements of this section, in source order.
  void initStaticsDoor() {
    cp('L3339');
    dPortalStars.clear();
    for (var i = 0; i < 42; i++) {
      final u = rand(), v = rand();
      final r = 0.5 + rand() * 1.15;
      final phase = rand() * Math.pi * 2;
      final freq = 1.1 + rand() * 1.8;
      final snow = rand() < 0.35;
      dPortalStars.add(_DPortalStar(u, v, r, phase, freq, snow));
    }
  }

  /// This section's lines inside resetModeState() (prototype lines 4009-4015).
  void resetDoorForModeState() {
    if (mode == 'door') {
      resetDoorMode();
    } else {
      dClearTimers();
      doorArena.classList.remove('active');
      doorVeil.style.opacity = '0';
    }
  }

  void drawMonumentPortalInterior(_DPt? bl, _DPt? br, _DPt? tr, _DPt? tl, double portalReveal) {
    if (bl == null || br == null || tr == null || tl == null || portalReveal <= 0.005) return;
    final minX = Math.min(Math.min(bl.x, br.x), Math.min(tr.x, tl.x));
    final maxX = Math.max(Math.max(bl.x, br.x), Math.max(tr.x, tl.x));
    final minY = Math.min(Math.min(bl.y, br.y), Math.min(tr.y, tl.y));
    final maxY = Math.max(Math.max(bl.y, br.y), Math.max(tr.y, tl.y));
    final pw = Math.max(1.0, maxX - minX);
    final ph = Math.max(1.0, maxY - minY);

    ctx.save();
    ctx.beginPath();
    ctx.moveTo(bl.x, bl.y);
    ctx.lineTo(br.x, br.y);
    ctx.lineTo(tr.x, tr.y);
    ctx.lineTo(tl.x, tl.y);
    ctx.closePath();
    ctx.clip();

    ctx.globalAlpha = portalReveal;
    final sky = ctx.createLinearGradient(0, Math.max(0.0, minY), 0, Math.min(H, maxY));
    final colors = doorPortalColors.length >= 3
        ? doorPortalColors
        : const ['#161926', '#242636', '#2e2c38'];
    final stops = doorPortalStops.length >= 3
        ? doorPortalStops
        : const [0.0, 0.68, 1.0];
    sky.addColorStop(stops[0], colors[0]);
    sky.addColorStop(stops[1], colors[1]);
    sky.addColorStop(stops[2], colors[2]);
    ctx.fillStyle = sky;
    ctx.fillRect(Math.max(-20.0, minX - 2), Math.max(-20.0, minY - 2), Math.min(W + 40, pw + 4), Math.min(H + 40, ph + 4));

    final cx = (minX + maxX) * 0.5;
    final cy = (minY + maxY) * 0.44;
    final glowR = Math.max(pw, ph) * 0.68;
    final innerGlow = ctx.createRadialGradient(cx, cy, glowR * 0.04, cx, cy, glowR);
    innerGlow.addColorStop(0, 'rgba(189, 229, 221, 0.16)');
    innerGlow.addColorStop(0.55, 'rgba(116, 176, 232, 0.06)');
    innerGlow.addColorStop(1, 'rgba(22, 25, 38, 0)');
    ctx.fillStyle = innerGlow;
    ctx.fillRect(0, 0, W, H);

    for (var i = 0; i < dPortalStars.length; i++) {
      final st = dPortalStars[i];
      final sx = st.snow ? jsMod(jsMod(st.u * W + Math.sin(dTotalT * 0.7 + st.phase) * 18, W) + W, W) : st.u * W;
      final sy = st.snow ? jsMod(st.v * H + dTotalT * 14, H) : st.v * H * 0.78;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * Math.sin(dTotalT * st.freq + st.phase));
      ctx.fillStyle = st.snow
          ? 'rgba(225, 242, 255, ${(tw * 0.55 * portalReveal).toStringAsFixed(3)})'
          : 'rgba(255, 248, 226, ${(tw * 0.72 * portalReveal).toStringAsFixed(3)})';
      ctx.beginPath();
      ctx.arc(sx, sy, st.r, 0, Math.pi * 2);
      ctx.fill();
    }

    final fMid = projDoor(0, 0, -2.5);
    if (fMid != null) {
      final pathGrad = ctx.createLinearGradient(0, bl.y, 0, fMid.y);
      pathGrad.addColorStop(0, 'rgba(189, 229, 221, 0.14)');
      pathGrad.addColorStop(1, 'rgba(189, 229, 221, 0)');
      ctx.fillStyle = pathGrad;
      ctx.beginPath();
      ctx.moveTo(bl.x, bl.y);
      ctx.lineTo(br.x, br.y);
      ctx.lineTo(fMid.x + pw * 0.18, fMid.y);
      ctx.lineTo(fMid.x - pw * 0.18, fMid.y);
      ctx.closePath();
      ctx.fill();
    }

    ctx.restore();
  }

  void drawDoorMode(double t, double dt) {
    ensureDoorAtlas();
    dTotalT += dt;
    dPhaseT += dt;

    if (dPhase == 'done') return;

    final isDark = !stage.classList.contains('gallery');
    dJet = dLerp(dJet, dJetTarget, Math.min(1.0, dt * 2.2));
    dCross *= Math.exp(-dt * 2.6);

    // 1. Video-faithful 4-stage door hinge kinematics
    if (dLatch == 0) {
      dVelL += (-dAngleL * 80 - dVelL * 9) * dt;
      dVelR += (-dAngleR * 80 - dVelR * 9) * dt;
      dAngleL = dClamp(dAngleL + dVelL * dt, 0, 0.14);
      dAngleR = dClamp(dAngleR + dVelR * dt, 0, 0.14);
    } else if (dLatch == 1) {
      dVelL += ((0.16 - dAngleL) * 28 - dVelL * 5.0) * dt;
      dVelR += ((0.18 - dAngleR) * 28 - dVelR * 5.0) * dt;
      dAngleL = dClamp(dAngleL + dVelL * dt, 0.02, 0.44);
      dAngleR = dClamp(dAngleR + dVelR * dt, 0.02, 0.46);
    } else if (dLatch == 2) {
      dVelL += ((2.38 - dAngleL) * 7.2 - dVelL * 3.1) * dt;
      dVelR += ((2.42 - dAngleR) * 7.2 - dVelR * 3.1) * dt;
      dAngleL = dClamp(dAngleL + dVelL * dt, 0.1, 2.58);
      dAngleR = dClamp(dAngleR + dVelR * dt, 0.1, 2.62);
    } else {
      final gustWaveL = Math.sin(dTotalT * 1.15) * 0.22 + Math.sin(dTotalT * 2.55 + 0.8) * 0.11 + Math.cos(dTotalT * 0.62) * 0.10;
      final gustWaveR =
          Math.sin(dTotalT * 1.05 + 0.9) * 0.24 + Math.cos(dTotalT * 2.35 + 1.7) * 0.12 + Math.sin(dTotalT * 0.58 + 0.4) * 0.10;
      final jetPush = dClamp((dJet - 0.6) * 0.36, -0.12, 0.45);
      final targetL = 1.62 + gustWaveL + jetPush;
      final targetR = 1.66 + gustWaveR + jetPush * 1.06;
      dVelL += ((targetL - dAngleL) * 4.4 - dVelL * 2.2) * dt;
      dVelR += ((targetR - dAngleR) * 4.4 - dVelR * 2.2) * dt;
      dAngleL = dClamp(dAngleL + dVelL * dt, 0.85, 2.48);
      dAngleR = dClamp(dAngleR + dVelR * dt, 0.85, 2.52);
    }

    // 2. Monument Valley Camera Choreography
    if (dPhase == 'entering') {
      final rawP = dClamp((dPhaseT - 0.18) / 1.82, 0, 1);
      final p = rawP < 0.5 ? 8 * rawP * rawP * rawP * rawP : 1 - Math.pow(-2 * rawP + 2, 4).toDouble() / 2;
      final alignP = dSmooth(rawP * 1.45);
      doorCam.ex = dLerp(DOOR_REST_CAM_ex, 0.0, alignP);
      doorCam.ey = dLerp(DOOR_REST_CAM_ey, DOOR_HT * 0.50, p);
      doorCam.ez = dLerp(DOOR_REST_CAM_ez, 0.16, p);
      doorCam.tx = dLerp(DOOR_REST_CAM_tx, 0.0, alignP);
      doorCam.ty = dLerp(DOOR_REST_CAM_ty, DOOR_HT * 0.50, p);
      doorCam.tz = dLerp(DOOR_REST_CAM_tz, -3.5, p);
      dAngleL = dLerp(dAngleL, 2.25, Math.min(1.0, dt * 2.2));
      dAngleR = dLerp(dAngleR, 2.28, Math.min(1.0, dt * 2.2));
      updateDoorCamBasis();
    }

    // 3. Seamless continuous emission envelope
    double rate = 42;
    if (dPhase == 'entering') {
      rate = 30;
    } else if (dTotalT < 0.36) {
      rate = 36;
    } else if (dTotalT < 0.82) {
      rate = dLerp(95, 165, (dTotalT - 0.36) / 0.46);
    } else if (dTotalT < 3.40) {
      rate = dLerp(290, 235, (dTotalT - 0.82) / 2.58);
    } else if (hostControlsSteps && _hostWaitingForInit) {
      rate = doorMobileLite ? 76 : 148;
      dJetTarget = 1.18;
    } else if (dTotalT < 5.20) {
      final k = dSmooth((dTotalT - 3.40) / 1.80);
      rate = dLerp(235, 52, k);
      dJetTarget = dLerp(1.25, 0.78, k);
    } else {
      rate = 52;
    }
    if (doorMobileLite && !(hostControlsSteps && _hostWaitingForInit)) {
      rate *= 0.58;
    }
    final warmProb = dClamp(1 - (dTotalT - 1.2) / 1.1, 0, 1);
    const warmCols = [0, 1, 2, 3, 7, 8];

    dStreamAcc += dt * rate;
    while (dStreamAcc >= 1) {
      dStreamAcc -= 1;
      final high = rand() < 0.21;
      final ci = rand() < warmProb
          ? warmCols[jsFloor(rand() * warmCols.length).toInt()]
          : jsFloor(rand() * DOOR_PALETTE.length).toInt();
      final zStart = dLatch < 2 ? (-1.15 + rand() * 1.02) : (-1.85 + rand() * 1.70);
      spawnDoorLetter(
        (rand() * 2 - 1) * DOOR_HW * 0.90,
        high ? (DOOR_HT * 0.56 + rand() * DOOR_HT * 0.42) : (0.12 + rand() * DOOR_HT * 0.72),
        zStart,
        (rand() - 0.5) * (high ? 1.25 : 0.60),
        high ? (0.75 + rand() * 1.3) : (-0.1 + rand() * 0.65),
        3.6 + rand() * 3.8,
        ci,
      );
    }

    // 4. Aerodynamic thin-plate update + REAL 2-bounce ground collision physics!
    const gravity = 2.35;
    for (var i = dAir.length - 1; i >= 0; i--) {
      final p = dAir[i];
      p.age += dt;
      if (p.age > p.life || p.z > 5.8 || p.y < -0.5) {
        dAir.removeAt(i);
        continue;
      }

      final w = sampleDoorWind(p.x, p.y, p.z, dTotalT);
      final rvx = w.vx - p.vx, rvy = w.vy - p.vy, rvz = w.vz - p.vz;
      final relSpd = jsHypot([rvx, rvy, rvz]) + 0.001;
      final sp = Math.sin(p.pitch), cp = Math.cos(p.pitch);
      final nx = sp * Math.cos(p.yaw), ny = cp, nz = sp * Math.sin(p.yaw);
      final vDotN = rvx * nx + rvy * ny + rvz * nz;
      final sinA = dClamp(vDotN.abs() / relSpd, 0, 1);

      final drag = (0.46 + 2.35 * sinA * sinA) / p.mass;
      final lift = (vDotN * (1 - sinA * sinA)) * 1.38 / p.mass;
      final cushion = p.y < 0.18 ? (0.18 - p.y) * 1.15 * Math.max(0.0, -p.vy) : 0.0;

      p.vx += (rvx * drag + nx * lift) * dt;
      p.vy += (rvy * drag + ny * lift - gravity + cushion) * dt;
      p.vz += (rvz * drag + nz * lift) * dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.z += p.vz * dt;

      p.vPitch += ((vDotN / p.mass) * 1.55 - p.vPitch * 1.8) * dt;
      p.vRoll += ((rvx * ny - rvy * nx) * 1.1 - p.vRoll * 1.6) * dt;
      p.vYaw += ((rvz * nx - rvx * nz) * 0.9 - p.vYaw * 1.7) * dt;
      p.pitch += p.vPitch * dt;
      p.roll += p.vRoll * dt;
      p.yaw += p.vYaw * dt;

      resolveDoorLeafHit(p);

      if (p.y <= 0.015) {
        if (p.bounces == 0 && p.vy < -0.45) {
          p.y = 0.018;
          p.vy = -p.vy * (0.30 + rand() * 0.16);
          p.vx = p.vx * 0.72 + (rand() - 0.5) * 0.45;
          p.vz = p.vz * 0.80 + 0.18;
          p.vPitch = (rand() - 0.5) * 9.0;
          p.vRoll = (rand() - 0.5) * 8.0;
          p.bounces = 1;
        } else if (p.bounces == 1 && p.vy < -0.26) {
          p.y = 0.016;
          p.vy = -p.vy * 0.24;
          p.vx *= 0.76;
          p.vz *= 0.82;
          p.vPitch *= 0.55;
          p.bounces = 2;
        } else {
          final fl = _DFloorLetter()
            ..gi = p.gi
            ..ci = p.ci
            ..x = p.x
            ..z = p.z
            ..vx = dClamp(p.vx * 0.58, -1.6, 1.6)
            ..vz = dClamp(p.vz * 0.62, -0.8, 2.4)
            ..size = p.size
            ..yaw = p.yaw;
          fl.vyaw = (rand() - 0.5) * 4.0;
          fl.flatT = 0;
          fl.age = 0;
          fl.life = 10.5 + rand() * 5.0;
          dFloor.add(fl);
          dAir.removeAt(i);
        }
      }
    }

    // Update floor letters
    final fFric = Math.exp(-4.6 * dt);
    final softFloorCap = doorMobileLite ? 96 : D_SOFT_FLOOR;
    final excess = Math.max(0, dFloor.length - softFloorCap);
    for (var i = dFloor.length - 1; i >= 0; i--) {
      final fl = dFloor[i];
      final ageRate = (excess > 0 && i < excess + 24) ? (1.0 + excess * 0.08) : 1.0;
      fl.age += dt * ageRate;
      if (fl.age >= fl.life) {
        dFloor.removeAt(i);
        continue;
      }
      if (fl.flatT < 1) fl.flatT = Math.min(1.0, fl.flatT + dt * 5.5);
      if (fl.vx.abs() > 0.005 || fl.vz.abs() > 0.005) {
        fl.x += fl.vx * dt;
        fl.z += fl.vz * dt;
        fl.yaw += fl.vyaw * dt;
        fl.vx *= fFric;
        fl.vz *= fFric;
        fl.vyaw *= fFric;
      }
    }

    updateDoorBars(dt);

    // 5. Render Floor Letter Carpet
    for (var i = 0; i < dFloor.length; i++) {
      final fl = dFloor[i];
      final pr = projDoor(fl.x, 0.004, fl.z);
      if (pr == null || pr.x < -30 || pr.x > W + 30 || pr.y < -30 || pr.y > H + 30) continue;
      final sz = fl.size * pr.scale * 1.42;
      if (sz < 2.0) continue;
      final rem = fl.life - fl.age;
      final fadeOut = rem < 2.2 ? dSmooth(rem / 2.2) : 1.0;
      final alpha = dClamp(1.28 - pr.depth / 13, 0.28, 0.96) * fadeOut;
      if (alpha <= 0.01) continue;
      final half = sz * 0.5;
      final flatScaleY = dLerp(0.72, 0.44, fl.flatT);
      ctx.save();
      ctx.translate(pr.x, pr.y);
      ctx.scale(1, flatScaleY);
      ctx.rotate(fl.yaw);
      ctx.globalAlpha = alpha;
      ctx.drawImage(doorAtlas!, fl.gi * ATLAS_CELL, fl.ci * ATLAS_CELL, ATLAS_CELL, ATLAS_CELL, -half, -half, sz, sz);
      ctx.restore();
    }

    // 6. Partition airborne letters behind vs in front of z = 0
    final bAir = <_DAirItem>[], fAir = <_DAirItem>[];
    for (var i = 0; i < dAir.length; i++) {
      final p = dAir[i];
      final pr = projDoor(p.x, p.y, p.z);
      if (pr == null || pr.x < -40 || pr.x > W + 40 || pr.y < -40 || pr.y > H + 40) continue;
      if (p.z <= 0.02) {
        bAir.add(_DAirItem(p, pr, bAir.length));
      } else {
        fAir.add(_DAirItem(p, pr, fAir.length));
      }
    }
    // JS Array.prototype.sort is stable: tie-break on insertion index.
    int byDepthDesc(_DAirItem a, _DAirItem b) {
      final d = b.pr.depth - a.pr.depth;
      if (d < 0) return -1;
      if (d > 0) return 1;
      return a.idx.compareTo(b.idx);
    }

    bAir.sort(byDepthDesc);
    fAir.sort(byDepthDesc);

    void blitAir(List<_DAirItem> list) {
      for (var i = 0; i < list.length; i++) {
        final p = list[i].p, pr = list[i].pr;
        final sz = p.size * pr.scale * 1.48;
        if (sz < 2.2) continue;
        final half = sz * 0.5;
        final cosP = Math.cos(p.pitch);
        final row = cosP >= 0 ? p.ci : p.ci + DOOR_PALETTE.length;
        final rem = p.life - p.age;
        final fade = (rem < 1.5 ? dSmooth(rem / 1.5) : 1.0) * dClamp(pr.depth / 0.8, 0.16, 1);
        ctx.save();
        ctx.translate(pr.x, pr.y);
        ctx.rotate(p.roll);
        ctx.scale(1, Math.max(0.28, cosP.abs()));
        ctx.globalAlpha = fade * 0.95;
        ctx.drawImage(doorAtlas!, p.gi * ATLAS_CELL, row * ATLAS_CELL, ATLAS_CELL, ATLAS_CELL, -half, -half, sz, sz);
        ctx.restore();
      }
    }

    blitAir(bAir);

    // 7. Monument Valley Living Portal Window + Architectural Door Frame + Floor Text + Swinging Glass Leaves
    final bl = projDoor(-DOOR_HW, 0, 0), br = projDoor(DOOR_HW, 0, 0);
    final tr = projDoor(DOOR_HW, DOOR_HT, 0), tl = projDoor(-DOOR_HW, DOOR_HT, 0);

    if (dPhase == 'entering') {
      final portalReveal = dSmooth(dPhaseT / 0.55);
      drawMonumentPortalInterior(bl, br, tr, tl, portalReveal);
    }

    final frameAlpha = dPhase == 'entering' ? dClamp(1 - (dPhaseT - 1.55) / 0.45, 0, 1) : 1.0;
    if (frameAlpha > 0.01) {
      ctx.save();
      ctx.globalAlpha = frameAlpha;
      final fCol = isDark ? 'rgba(130,194,255,0.56)' : 'rgba(104,174,232,0.62)';
      drawDoorLine(bl, tl, fCol, 1.35);
      drawDoorLine(tl, tr, fCol, 1.35);
      drawDoorLine(tr, br, fCol, 1.35);
      drawDoorLine(bl, br, isDark ? 'rgba(130,194,255,0.16)' : 'rgba(104,174,232,0.22)', 1.0);

      final pO = projDoor(-DOOR_HW * 1.05, 0.002, 0.36);
      final pR = projDoor(DOOR_HW * 1.05, 0.002, 0.36);
      final pF = projDoor(-DOOR_HW * 1.05, 0.002, 0.84);
      if (pO != null && pR != null && pF != null) {
        final ux = (pR.x - pO.x) / (DOOR_HW * 2.1), uy = (pR.y - pO.y) / (DOOR_HW * 2.1);
        final vx = (pF.x - pO.x) / 0.48, vy = (pF.y - pO.y) / 0.48;
        ctx.save();
        ctx.transform(ux / 108, uy / 108, vx / 108, vy / 108, pO.x, pO.y);
        ctx.font = '500 14px "SF Mono", Menlo, Consolas, monospace';
        ctx.fillStyle = isDark ? 'rgba(138,198,255,0.42)' : 'rgba(98,164,224,0.58)';
        ctx.fillText('When words open the door,', 0, 15);
        ctx.fillText('Snow Speaks.', 0, 35);
        ctx.restore();
      }

      drawGlassDoorLeaf(-1, dAngleL, isDark);
      drawGlassDoorLeaf(1, dAngleR, isDark);
      ctx.restore();
    }

    blitAir(fAir);

    // 8a-0. Draw the active resting box's 1px border + ← / → arrows 100% ON CANVAS!
    for (var id = 1; id <= 3; id++) {
      final b = dBarBody[id];
      if (b == null || b.mode != 'hover') continue;
      final cx = W * 0.5 + b.curX;
      final cy = H * 0.5 + b.curY;
      const hw = 121.5, hh = 21.5;
      final rotRad = b.rotZ * Math.pi / 180;
      final borderCol = isDark ? 'rgba(255,255,255,0.68)' : 'rgba(20,30,44,0.62)';
      final arrowCol = isDark ? 'rgba(255,255,255,0.84)' : 'rgba(17,24,39,0.78)';
      ctx.save();
      ctx.translate(cx, cy);
      ctx.rotate(rotRad);
      ctx.strokeStyle = borderCol;
      ctx.lineWidth = 1.0;
      ctx.strokeRect(-hw, -hh, hw * 2, hh * 2);
      ctx.font = '400 16px $DOOR_UI_FONT';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillStyle = arrowCol;
      if (id > 1) ctx.fillText('←', -100, 0);
      ctx.fillText('→', 100, 0);
      ctx.restore();
    }

    // 8a. Render 40 colorful squiggly shards flying in continuous layered waves
    if (dRibbons.isNotEmpty || dAssemble.isNotEmpty) {
      var allDone = true;
      for (var i = 0; i < dRibbons.length; i++) {
        final r = dRibbons[i];
        if (r.delay > 0) {
          r.delay -= dt;
          allDone = false;
          continue;
        }
        r.age += dt;
        if (r.age < r.dur) allDone = false;
      }
      for (var i = 0; i < dAssemble.length; i++) {
        final s = dAssemble[i];
        if (s.delay > 0) {
          s.delay -= dt;
          allDone = false;
          continue;
        }
        s.age += dt;
        if (s.age < s.dur) allDone = false;
      }

      if (allDone && !dAssembleDone) {
        dAssembleDone = true;
        dRibbons.clear();
        dAssemble.clear();
        spawnCornerGlints(W * 0.5, H * 0.5, 121.5, 21.5);
        activateAssembledBar(dAssembleStep);
      } else {
        ctx.save();
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        for (var i = 0; i < dRibbons.length; i++) {
          final r = dRibbons[i];
          if (r.delay > 0) continue;
          final tNorm = dClamp(r.age / r.dur, 0, 1);
          final e = dEaseInOut(tNorm);
          final inv = 1 - e;
          final x = inv * inv * r.sx + 2 * inv * e * r.mx + e * e * r.tx;
          final y = inv * inv * r.sy + 2 * inv * e * r.my + e * e * r.ty;
          final roll = r.startRoll * inv;
          final pitch = r.startPitch * inv;
          final sc = dLerp(r.startScale, 1.0, e);
          final colorMix = dClamp(1 - dSmooth((tNorm - 0.52) / 0.44), 0, 1);
          final wig = r.wiggleAmp * colorMix;
          final alpha = dSmooth(tNorm * 2.4);

          ctx.save();
          ctx.translate(x, y);
          ctx.rotate(roll);
          ctx.scale(sc, sc * Math.max(0.28, Math.cos(pitch).abs()));
          ctx.strokeStyle = blendShardColor(r.rgb, isDark, colorMix, alpha);
          ctx.lineWidth = 1.0 + colorMix * 0.65;
          ctx.lineCap = wig < 0.2 ? 'butt' : 'round';
          drawSquigglyShard(r.segLen * 0.5, r.segVert, wig, r.wigglePhase + dTotalT * r.wiggleFreq);
          ctx.restore();
        }
        for (var i = 0; i < dAssemble.length; i++) {
          final s = dAssemble[i];
          if (s.delay > 0) continue;
          final tNorm = dClamp(s.age / s.dur, 0, 1);
          final e = dEaseInOut(tNorm);
          final inv = 1 - e;
          final x = inv * inv * s.sx + 2 * inv * e * s.mx + e * e * s.tx;
          final y = inv * inv * s.sy + 2 * inv * e * s.my + e * e * s.ty;
          final roll = s.startRoll * inv;
          final pitch = s.startPitch * inv;
          final sc = dLerp(s.startScale, 1.0, e);
          final colorMix = dClamp(1 - dSmooth((tNorm - 0.55) / 0.42), 0, 1);
          final baseAlpha = s.isPlaceholder ? (isDark ? 0.62 : 0.52) : 1.0;
          final alpha = dSmooth(tNorm * 2.2) * baseAlpha;

          ctx.save();
          ctx.translate(x, y);
          ctx.rotate(roll);
          ctx.scale(sc, sc * Math.max(0.28, Math.cos(pitch).abs()));
          ctx.font = (s.ch == '←' || s.ch == '→') ? '400 16px $DOOR_UI_FONT' : '400 15px $DOOR_UI_FONT';
          final double baseR = isDark ? 255 : 17, baseG = isDark ? 255 : 24, baseB = isDark ? 255 : 39;
          final cr = jsRound(baseR + (s.rgb[0] - baseR) * colorMix);
          final cg = jsRound(baseG + (s.rgb[1] - baseG) * colorMix);
          final cb = jsRound(baseB + (s.rgb[2] - baseB) * colorMix);
          ctx.fillStyle = 'rgba(${_jsNum(cr)},${_jsNum(cg)},${_jsNum(cb)},${alpha.toStringAsFixed(3)})';
          ctx.fillText(s.ch, 0, 0);
          ctx.restore();
        }
        ctx.restore();
      }
    }

    // 8a-ii. Render crystalline 4-point corner-lock glints & whisper-thin border sheen sweep!
    if (dCornerGlints.isNotEmpty) {
      ctx.save();
      for (var i = dCornerGlints.length - 1; i >= 0; i--) {
        final g = dCornerGlints[i];
        g.age += dt;
        if (g.age < 0) continue;
        if (g.age >= g.dur) {
          dCornerGlints.removeAt(i);
          continue;
        }
        final k = g.age / g.dur;
        final r = g.maxR * Math.sin(k * Math.pi);
        final a = (1 - k) * 0.88;
        ctx.strokeStyle = isDark ? 'rgba(215,238,255,${a.toStringAsFixed(3)})' : 'rgba(76,155,224,${a.toStringAsFixed(3)})';
        ctx.lineWidth = 1.0;
        ctx.beginPath();
        ctx.moveTo(g.x - r, g.y);
        ctx.lineTo(g.x + r, g.y);
        ctx.moveTo(g.x, g.y - r);
        ctx.lineTo(g.x, g.y + r);
        ctx.stroke();
      }
      ctx.restore();
    }
    if (dSheenT >= 0) {
      dSheenT += dt * 2.2;
      if (dSheenT >= 1) {
        dSheenT = -1;
      } else {
        final sx = (W * 0.5 - 122) + dSheenT * 244;
        final syTop = H * 0.5 - 21.5, syBot = H * 0.5 + 21.5;
        final a = Math.sin(dSheenT * Math.pi) * 0.72;
        final grad = ctx.createLinearGradient(sx - 28, 0, sx + 28, 0);
        final c = isDark ? '255,255,255' : '98,170,232';
        grad.addColorStop(0, 'rgba($c,0)');
        grad.addColorStop(0.5, 'rgba($c,${a.toStringAsFixed(3)})');
        grad.addColorStop(1, 'rgba($c,0)');
        ctx.save();
        ctx.strokeStyle = grad;
        ctx.lineWidth = 1.6;
        ctx.beginPath();
        ctx.moveTo(sx - 28, syTop);
        ctx.lineTo(sx + 28, syTop);
        ctx.moveTo(sx - 28, syBot);
        ctx.lineTo(sx + 28, syBot);
        ctx.stroke();
        ctx.restore();
      }
    }

    // 8b. Render shattered outgoing 3D crystalline splinters + diamond flecks + trailed typed characters!
    if (dTypedAir.isNotEmpty) {
      ctx.save();
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      // ignore: unused_local_variable
      final inkCol = isDark ? '#ffffff' : '#111827';
      for (var i = dTypedAir.length - 1; i >= 0; i--) {
        final c = dTypedAir[i];
        if (c.delay > 0) {
          c.delay -= dt;
        } else {
          c.age += dt;
          if (c.age >= c.life) {
            dTypedAir.removeAt(i);
            continue;
          }
          if (c.kind == 'blow') {
            final w = sampleDoorWind(c.x, c.y, c.z, dTotalT);
            final rvx = w.vx - c.vx, rvy = w.vy - c.vy, rvz = (w.vz + 1.15) - c.vz;
            final drag = 1.05 / c.mass;
            c.vx += rvx * drag * dt;
            c.vy += (rvy * drag - 0.85) * dt;
            c.vz += rvz * drag * dt;
            c.x += c.vx * dt;
            c.y += c.vy * dt;
            c.z += c.vz * dt;
            c.roll += c.vRoll * dt;
            c.pitch += c.vPitch * dt;
            c.yaw += c.vYaw * dt;
          } else {
            c.vx += ((0 - c.x) * 3.4 - c.vx * 2.2) * dt;
            c.vy += ((1.22 - c.y) * 3.2 - c.vy * 2.2) * dt;
            c.vz += ((-2.4 - c.z) * 2.2 - c.vz * 1.1) * dt;
            c.x += c.vx * dt;
            c.y += c.vy * dt;
            c.z += c.vz * dt;
            c.roll += c.vRoll * dt * 0.35;
            c.pitch += c.vPitch * dt * 0.35;
          }
        }
        final pr = projDoor(c.x, c.y, c.z);
        if (pr == null) {
          dTypedAir.removeAt(i);
          continue;
        }

        if (c.pieceType == 'char' && c.delay <= 0) {
          c.trail.add(_DXY(pr.x, pr.y));
          if (c.trail.length > 4) c.trail.removeAt(0);
        }

        final rem = c.life - c.age;
        final alpha = (rem < 0.45 ? dSmooth(rem / 0.45) : 1.0) * dClamp(pr.depth / 0.65, 0.1, 1);
        final cosP = Math.cos(c.pitch);
        final glintBoost = cosP.abs() < 0.28;

        if (c.pieceType == 'seg') {
          final halfLen = c.segLen3D * pr.scale * 0.5;
          final bloom = dSmooth(c.age / 0.34);
          final wig = _orNum(c.wiggleAmp, 5.0) * bloom * dClamp(pr.scale / _orNum(c.refScale, 1), 0.5, 1.5);
          ctx.save();
          ctx.translate(pr.x, pr.y);
          ctx.rotate(c.roll);
          ctx.scale(1, Math.max(0.24, cosP.abs()));
          ctx.strokeStyle = blendShardColor(c.rgb, isDark, bloom, alpha);
          ctx.lineWidth = 1.0 + bloom * 0.65;
          ctx.lineCap = wig < 0.2 ? 'butt' : 'round';
          drawSquigglyShard(halfLen, c.segVert, wig, _orNum(c.wigglePhase, 0) + dTotalT * _orNum(c.wiggleFreq, 8));
          ctx.restore();
        } else if (c.pieceType == 'fleck' || c.pieceType == 'mote') {
          final r = c.fleckR * (_truthy(c.refScale) ? dClamp(pr.scale / c.refScale, 0.35, 1.8) : 1);
          final rgb = c.rgb;
          ctx.save();
          ctx.translate(pr.x, pr.y);
          ctx.rotate(c.roll);
          ctx.globalAlpha = alpha * 0.86;
          ctx.fillStyle = glintBoost ? '#ffffff' : 'rgb(${rgb[0]},${rgb[1]},${rgb[2]})';
          ctx.beginPath();
          ctx.moveTo(0, -r);
          ctx.lineTo(r * 0.65, 0);
          ctx.lineTo(0, r);
          ctx.lineTo(-r * 0.65, 0);
          ctx.closePath();
          ctx.fill();
          ctx.restore();
        } else {
          final ratio = _truthy(c.refScale) ? (pr.scale / c.refScale) : 1.0;
          final fontPx = dClamp(_orNum(c.baseFontPx, 16) * ratio, 6, 42);
          final bloom = c.kind == 'blow' ? dSmooth(c.age / 0.40) * 0.65 : 0.0;
          final rgb = c.rgb;
          final double baseR = isDark ? 255 : 17, baseG = isDark ? 255 : 24, baseB = isDark ? 255 : 39;
          final cr = jsRound(baseR + (rgb[0] - baseR) * bloom);
          final cg = jsRound(baseG + (rgb[1] - baseG) * bloom);
          final cb = jsRound(baseB + (rgb[2] - baseB) * bloom);
          ctx.font = '400 ${fontPx.toStringAsFixed(1)}px $DOOR_UI_FONT';
          for (var ti = 0; ti < c.trail.length - 1; ti++) {
            final tp = c.trail[ti];
            ctx.globalAlpha = alpha * ((ti + 1) / c.trail.length) * 0.16;
            ctx.fillStyle = c.kind == 'portal'
                ? (isDark ? '#9ad0ff' : '#4c9be0')
                : 'rgb(${_jsNum(cr)},${_jsNum(cg)},${_jsNum(cb)})';
            ctx.fillText(c.ch, tp.x, tp.y);
          }
          ctx.save();
          ctx.translate(pr.x, pr.y);
          ctx.rotate(c.roll);
          ctx.scale(1, Math.max(0.28, cosP.abs()));
          final baseAlpha = c.isPlaceholder ? (isDark ? 0.62 : 0.52) : 1.0;
          ctx.globalAlpha = alpha * baseAlpha;
          ctx.fillStyle = 'rgb(${_jsNum(cr)},${_jsNum(cg)},${_jsNum(cb)})';
          ctx.fillText(c.ch, 0, 0);
          ctx.restore();
        }
      }
      ctx.restore();
    }
  }
}

// ---- JS helpers local to this section ----

/// `Array.from(str)`: split by code points.
List<String> _arrayFrom(String s) => s.runes.map(String.fromCharCode).toList();

/// JS truthiness of a number.
bool _truthy(double v) => !(v == 0 || v.isNaN);

/// `x || d` for an optional number.
double _orNum(double? x, double d) => (x == null || x == 0 || x.isNaN) ? d : x;

/// Number -> string the way a JS template literal prints an integer-valued double.
String _jsNum(double v) => v == v.truncateToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();
