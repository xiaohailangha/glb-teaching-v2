// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// A CanvasRenderingContext2D-compatible facade over dart:ui Canvas.
//
// Only the API surface used by snow-speaks-easter-eggs-v42.html is provided,
// with the HTML Canvas semantics that matter for pixel fidelity:
//  * path points are captured in device space at construction time (so later
//    transform changes do not move an already-built path),
//  * strokes and gradients are evaluated in the transform current at
//    fill()/stroke() time (non-uniform scale squashes line width like Canvas),
//  * arc()/ellipse() connect to the current point with a straight line,
//  * 'lighter' == additive (BlendMode.plus), miterLimit 10, nonzero fill.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Canvas2D 2x3 affine matrix [a c e; b d f].
class Affine {
  const Affine(this.a, this.b, this.c, this.d, this.e, this.f);
  static const identity = Affine(1, 0, 0, 1, 0, 0);
  final double a, b, c, d, e, f;

  Affine multiply(double a2, double b2, double c2, double d2, double e2, double f2) => Affine(
        a * a2 + c * b2,
        b * a2 + d * b2,
        a * c2 + c * d2,
        b * c2 + d * d2,
        a * e2 + c * f2 + e,
        b * e2 + d * f2 + f,
      );

  double get det => a * d - b * c;

  Affine? inverse() {
    final dt = det;
    if (dt == 0 || dt.isNaN) return null;
    return Affine(d / dt, -b / dt, -c / dt, a / dt, (c * f - d * e) / dt, (b * e - a * f) / dt);
  }

  double tx(double x, double y) => a * x + c * y + e;
  double ty(double x, double y) => b * x + d * y + f;

  Float64List get matrix4 => Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, e, f, 0, 1]);
  bool get isIdentity => a == 1 && b == 0 && c == 0 && d == 1 && e == 0 && f == 0;
}

/// Result of createLinearGradient / createRadialGradient.
class CanvasGradient {
  CanvasGradient._linear(this._x0, this._y0, this._x1, this._y1)
      : _radial = false,
        _r0 = 0,
        _r1 = 0;
  CanvasGradient._radial(this._x0, this._y0, this._r0, this._x1, this._y1, this._r1) : _radial = true;

  final bool _radial;
  final double _x0, _y0, _r0, _x1, _y1, _r1;
  final _stops = <(double, ui.Color)>[];

  void addColorStop(num offset, Object color) {
    final o = offset.toDouble();
    if (o < 0 || o > 1 || o.isNaN) throw ArgumentError('IndexSizeError: $o');
    // Canvas keeps insertion order for equal offsets; stable sort below.
    _stops.add((o, parseCssColor(color)));
  }

  ui.Shader? _shader(Affine m, double globalAlpha) {
    if (_stops.isEmpty) return null;
    final sorted = [..._stops];
    // Stable insertion sort (keeps order of equal offsets like Canvas).
    for (var i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      var j = i - 1;
      while (j >= 0 && sorted[j].$1 > cur.$1) {
        sorted[j + 1] = sorted[j];
        j--;
      }
      sorted[j + 1] = cur;
    }
    final colors = [for (final s in sorted) _withAlpha(s.$2, globalAlpha)];
    final stops = [for (final s in sorted) s.$1];
    if (colors.length == 1) {
      colors.add(colors.first);
      stops.add(1);
    }
    if (!_radial) {
      if (_x0 == _x1 && _y0 == _y1) return null; // Canvas paints nothing
      return ui.Gradient.linear(ui.Offset(_x0, _y0), ui.Offset(_x1, _y1), colors, stops, ui.TileMode.clamp, m.matrix4);
    }
    if (_x0 == _x1 && _y0 == _y1 && _r0 == _r1) return null;
    if (_x0 == _x1 && _y0 == _y1 && _r0 == 0) {
      return ui.Gradient.radial(ui.Offset(_x1, _y1), _r1, colors, stops, ui.TileMode.clamp, m.matrix4);
    }
    // dart:ui asserts when center and focal are both at the origin, so build the
    // two-point conical gradient shifted by +1px and undo the shift in the matrix.
    final shifted = m.multiply(1, 0, 0, 1, -1, -1);
    return ui.Gradient.radial(ui.Offset(_x1 + 1, _y1 + 1), _r1, colors, stops, ui.TileMode.clamp, shifted.matrix4,
        ui.Offset(_x0 + 1, _y0 + 1), _r0);
  }
}

ui.Color _withAlpha(ui.Color c, double globalAlpha) =>
    globalAlpha >= 1 ? c : c.withValues(alpha: c.a * globalAlpha.clamp(0.0, 1.0));

final _colorCache = <String, ui.Color>{};

/// Parses the CSS colors used by the prototype (#rgb, #rrggbb, rgb(), rgba(),
/// hsl(), hsla(), a few keywords). Also accepts a ui.Color directly.
ui.Color parseCssColor(Object value) {
  if (value is ui.Color) return value;
  final s = value as String;
  final hit = _colorCache[s];
  if (hit != null) return hit;
  final c = _parse(s.trim().toLowerCase());
  if (_colorCache.length > 4096) _colorCache.clear();
  _colorCache[s] = c;
  return c;
}

ui.Color _rgba(double r, double g, double b, double a) {
  int ch(double v) => v.isNaN ? 0 : v.round().clamp(0, 255);
  final alpha = a.isNaN ? 0.0 : a.clamp(0.0, 1.0);
  // Canvas stores 8-bit alpha.
  return ui.Color.fromARGB((alpha * 255).round(), ch(r), ch(g), ch(b));
}

ui.Color _parse(String s) {
  if (s.startsWith('#')) {
    var h = s.substring(1);
    if (h.length == 3 || h.length == 4) h = h.split('').map((x) => '$x$x').join();
    final v = int.parse(h, radix: 16);
    if (h.length == 8) return ui.Color.fromARGB(v & 0xFF, (v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF);
    return ui.Color(0xFF000000 | v);
  }
  final open = s.indexOf('(');
  if (open > 0 && s.endsWith(')')) {
    final fn = s.substring(0, open).trim();
    final parts = s.substring(open + 1, s.length - 1).split(RegExp(r'[\s,/]+')).where((x) => x.isNotEmpty).toList();
    double num(String x, double scale) =>
        x.endsWith('%') ? double.parse(x.substring(0, x.length - 1)) / 100 * scale : double.parse(x);
    final a = parts.length > 3 ? num(parts[3], 1) : 1.0;
    if (fn == 'rgb' || fn == 'rgba') return _rgba(num(parts[0], 255), num(parts[1], 255), num(parts[2], 255), a);
    if (fn == 'hsl' || fn == 'hsla') {
      final h = (double.parse(parts[0].replaceAll('deg', '')) % 360) / 360;
      final sat = num(parts[1], 1), l = num(parts[2], 1);
      double hue(double p, double q, double t) {
        if (t < 0) t += 1;
        if (t > 1) t -= 1;
        if (t < 1 / 6) return p + (q - p) * 6 * t;
        if (t < 1 / 2) return q;
        if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
        return p;
      }

      final q = l < 0.5 ? l * (1 + sat) : l + sat - l * sat;
      final p = 2 * l - q;
      return _rgba(hue(p, q, h + 1 / 3) * 255, hue(p, q, h) * 255, hue(p, q, h - 1 / 3) * 255, a);
    }
  }
  return switch (s) {
    'white' => const ui.Color(0xFFFFFFFF),
    'black' => const ui.Color(0xFF000000),
    'transparent' => const ui.Color(0x00000000),
    _ => throw ArgumentError('unsupported css color: $s'),
  };
}

class _State {
  _State();
  Affine m = Affine.identity;
  Object fill = const ui.Color(0xFF000000);
  Object stroke = const ui.Color(0xFF000000);
  double lineWidth = 1;
  String lineCap = 'butt';
  String lineJoin = 'miter';
  double globalAlpha = 1;
  String composite = 'source-over';
  String font = '10px sans-serif';
  String textAlign = 'start';
  String textBaseline = 'alphabetic';

  _State copy() => _State()
    ..m = m
    ..fill = fill
    ..stroke = stroke
    ..lineWidth = lineWidth
    ..lineCap = lineCap
    ..lineJoin = lineJoin
    ..globalAlpha = globalAlpha
    ..composite = composite
    ..font = font
    ..textAlign = textAlign
    ..textBaseline = textBaseline;
}

class TextMetrics {
  const TextMetrics(this.width);
  final double width;
}

/// Font configuration for fillText. On device the CSS font list resolves to the
/// platform UI font (SF Pro on iOS, Roboto on Android), exactly what Safari /
/// Chrome pick for "-apple-system / sans-serif". Tests can force one family.
class Canvas2DFonts {
  static String? familyOverride;
  static String? monoFamily;
}

/// Image source for drawImage(): either an [OffscreenCanvas] or a ui.Image.
abstract class CanvasImageSource {
  ui.Image? get image;
  double get width;
  double get height;
}

/// `document.createElement('canvas')` replacement: records drawing, then
/// materialises a ui.Image the first time it is used as an image source.
class OffscreenCanvas implements CanvasImageSource {
  OffscreenCanvas([this._w = 300, this._h = 150]);
  double _w, _h;
  ui.PictureRecorder? _recorder;
  Ctx2D? _ctx;
  ui.Image? _image;

  @override
  double get width => _w;
  set width(num v) {
    _w = v.toDouble();
    _reset();
  }

  @override
  double get height => _h;
  set height(num v) {
    _h = v.toDouble();
    _reset();
  }

  void _reset() {
    _image?.dispose();
    _image = null;
    _recorder = null;
    _ctx = null;
  }

  Ctx2D getContext(String type) {
    if (_ctx != null) return _ctx!;
    _recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(_recorder!, ui.Rect.fromLTWH(0, 0, _w, _h));
    return _ctx = Ctx2D(canvas, _w, _h);
  }

  @override
  ui.Image? get image {
    if (_image != null) return _image;
    final rec = _recorder;
    if (rec == null) return null;
    final picture = rec.endRecording();
    _image = picture.toImageSync(math.max(1, _w.ceil()), math.max(1, _h.ceil()));
    picture.dispose();
    _recorder = null;
    _ctx = null;
    return _image;
  }
}

class Ctx2D {
  Ctx2D(this.canvas, this.width, this.height, {bool bound = true}) : _bound = bound;

  /// Rebinds to a new frame's canvas. Like a real <canvas>, drawing state
  /// (styles, transform, current path) persists across frames.
  void bind(ui.Canvas c, double w, double h) {
    canvas = c;
    width = w;
    height = h;
    _bound = true;
    _stack.clear();
  }

  /// Detaches after a frame so off-frame save/measureText/restore never touch a
  /// finalized PictureRecorder's native Canvas.
  void unbind() {
    _bound = false;
    _stack.clear();
  }

  ui.Canvas canvas;
  double width, height;
  bool _bound;
  var _s = _State();
  final _stack = <(_State, bool)>[];
  var _path = ui.Path();
  bool _hasPoint = false;
  double _startX = 0, _startY = 0; // device-space subpath start (for closePath)

  // ---- state ----
  void save() {
    _stack.add((_s.copy(), _bound));
    if (_bound) canvas.save();
  }

  void restore() {
    if (_stack.isEmpty) return;
    final (prev, savedOnCanvas) = _stack.removeLast();
    _s = prev;
    if (_bound && savedOnCanvas) canvas.restore();
  }

  set fillStyle(Object v) => _s.fill = v is CanvasGradient ? v : parseCssColor(v);
  Object get fillStyle => _s.fill;
  set strokeStyle(Object v) => _s.stroke = v is CanvasGradient ? v : parseCssColor(v);
  Object get strokeStyle => _s.stroke;
  set lineWidth(num v) {
    final d = v.toDouble();
    if (d > 0 && d.isFinite) _s.lineWidth = d;
  }

  double get lineWidth => _s.lineWidth;
  set lineCap(String v) => _s.lineCap = v;
  String get lineCap => _s.lineCap;
  set lineJoin(String v) => _s.lineJoin = v;
  set globalAlpha(num v) {
    final d = v.toDouble();
    if (d >= 0 && d <= 1) _s.globalAlpha = d;
  }

  double get globalAlpha => _s.globalAlpha;
  set globalCompositeOperation(String v) {
    if (v == 'lighter' || v == 'source-over') _s.composite = v;
  }

  String get globalCompositeOperation => _s.composite;
  set font(String v) => _s.font = v;
  String get font => _s.font;
  set textAlign(String v) => _s.textAlign = v;
  set textBaseline(String v) => _s.textBaseline = v;

  // ---- transforms ----
  void translate(num x, num y) => _s.m = _s.m.multiply(1, 0, 0, 1, x.toDouble(), y.toDouble());
  void scale(num x, num y) => _s.m = _s.m.multiply(x.toDouble(), 0, 0, y.toDouble(), 0, 0);
  void rotate(num angle) {
    final c = math.cos(angle), s = math.sin(angle);
    _s.m = _s.m.multiply(c, s, -s, c, 0, 0);
  }

  void transform(num a, num b, num c, num d, num e, num f) =>
      _s.m = _s.m.multiply(a.toDouble(), b.toDouble(), c.toDouble(), d.toDouble(), e.toDouble(), f.toDouble());
  void setTransform(num a, num b, num c, num d, num e, num f) =>
      _s.m = Affine(a.toDouble(), b.toDouble(), c.toDouble(), d.toDouble(), e.toDouble(), f.toDouble());

  // ---- paths (device space) ----
  void beginPath() {
    _path = ui.Path();
    _hasPoint = false;
  }

  void moveTo(num x, num y) {
    final m = _s.m, dx = m.tx(x.toDouble(), y.toDouble()), dy = m.ty(x.toDouble(), y.toDouble());
    _path.moveTo(dx, dy);
    _startX = dx;
    _startY = dy;
    _hasPoint = true;
  }

  void _ensure(double x, double y) {
    if (!_hasPoint) moveTo(x, y);
  }

  void lineTo(num x, num y) {
    if (!_hasPoint) {
      moveTo(x, y);
      return;
    }
    final m = _s.m;
    _path.lineTo(m.tx(x.toDouble(), y.toDouble()), m.ty(x.toDouble(), y.toDouble()));
  }

  void quadraticCurveTo(num cx, num cy, num x, num y) {
    _ensure(cx.toDouble(), cy.toDouble());
    final m = _s.m;
    _path.quadraticBezierTo(m.tx(cx.toDouble(), cy.toDouble()), m.ty(cx.toDouble(), cy.toDouble()),
        m.tx(x.toDouble(), y.toDouble()), m.ty(x.toDouble(), y.toDouble()));
  }

  void bezierCurveTo(num c1x, num c1y, num c2x, num c2y, num x, num y) {
    _ensure(c1x.toDouble(), c1y.toDouble());
    final m = _s.m;
    _path.cubicTo(
      m.tx(c1x.toDouble(), c1y.toDouble()),
      m.ty(c1x.toDouble(), c1y.toDouble()),
      m.tx(c2x.toDouble(), c2y.toDouble()),
      m.ty(c2x.toDouble(), c2y.toDouble()),
      m.tx(x.toDouble(), y.toDouble()),
      m.ty(x.toDouble(), y.toDouble()),
    );
  }

  void closePath() {
    if (!_hasPoint) return;
    _path.close();
    // After close the current point is the subpath start.
    _path.moveTo(_startX, _startY);
  }

  void rect(num x, num y, num w, num h) {
    moveTo(x, y);
    lineTo(x + w, y);
    lineTo(x + w, y + h);
    lineTo(x, y + h);
    closePath();
  }

  /// Canvas arc sweep rules (HTML spec "ellipse method steps").
  static double _sweep(double start, double end, bool ccw) {
    const tau = math.pi * 2;
    if (!ccw) {
      if (end - start >= tau) return tau;
      var s = (end - start) % tau;
      if (s < 0) s += tau;
      return s;
    } else {
      if (start - end >= tau) return -tau;
      var s = (start - end) % tau;
      if (s < 0) s += tau;
      return -s;
    }
  }

  void arc(num x, num y, num r, num start, num end, [bool ccw = false]) =>
      ellipse(x, y, r, r, 0, start, end, ccw);

  void ellipse(num x, num y, num rx, num ry, num rotation, num start, num end, [bool ccw = false]) {
    final cx = x.toDouble(), cy = y.toDouble(), a = rx.toDouble(), b = ry.toDouble();
    if (a < 0 || b < 0) throw ArgumentError('IndexSizeError');
    final st = start.toDouble(), sweep = _sweep(st, end.toDouble(), ccw);
    final local = Affine.identity
        .multiply(1, 0, 0, 1, cx, cy)
        .multiply(math.cos(rotation), math.sin(rotation), -math.sin(rotation), math.cos(rotation), 0, 0);
    final m = _s.m.multiply(local.a, local.b, local.c, local.d, local.e, local.f);
    // Start point of the arc in device space.
    final sx = a * math.cos(st), sy = b * math.sin(st);
    final devX = m.tx(sx, sy), devY = m.ty(sx, sy);
    if (_hasPoint) {
      _path.lineTo(devX, devY);
    } else {
      _path.moveTo(devX, devY);
      _startX = devX;
      _startY = devY;
      _hasPoint = true;
    }
    if (sweep == 0 || a == 0 || b == 0) return;
    final seg = ui.Path()..moveTo(sx, sy);
    final oval = ui.Rect.fromLTRB(-a, -b, a, b);
    // Split into <= 180deg pieces so full circles never degenerate.
    var remaining = sweep, angle = st;
    while (remaining.abs() > 1e-12) {
      final step = remaining.abs() > math.pi ? math.pi * remaining.sign : remaining;
      seg.arcTo(oval, angle, step, false);
      angle += step;
      remaining -= step;
    }
    _path.extendWithPath(seg, ui.Offset.zero, matrix4: m.matrix4);
  }

  // ---- gradients ----
  CanvasGradient createLinearGradient(num x0, num y0, num x1, num y1) =>
      CanvasGradient._linear(x0.toDouble(), y0.toDouble(), x1.toDouble(), y1.toDouble());
  CanvasGradient createRadialGradient(num x0, num y0, num r0, num x1, num y1, num r1) => CanvasGradient._radial(
      x0.toDouble(), y0.toDouble(), r0.toDouble(), x1.toDouble(), y1.toDouble(), r1.toDouble());

  // ---- painting ----
  ui.BlendMode get _blend => _s.composite == 'lighter' ? ui.BlendMode.plus : ui.BlendMode.srcOver;

  ui.Paint? _paint(Object style, ui.PaintingStyle mode, Affine m) {
    final p = ui.Paint()
      ..isAntiAlias = true
      ..style = mode
      ..blendMode = _blend;
    if (style is CanvasGradient) {
      final shader = style._shader(m, _s.globalAlpha);
      if (shader == null) return null;
      p.shader = shader;
    } else {
      final c = _withAlpha(style as ui.Color, _s.globalAlpha);
      if (c.a == 0) return null;
      p.color = c;
    }
    return p;
  }

  void fill() {
    final p = _paint(_s.fill, ui.PaintingStyle.fill, _s.m);
    if (p == null) return;
    canvas.drawPath(_path, p);
  }

  void stroke() => _strokePath(_path);

  void _strokePath(ui.Path devicePath) {
    final m = _s.m, inv = m.inverse();
    if (inv == null) return;
    final p = _paint(_s.stroke, ui.PaintingStyle.stroke, Affine.identity);
    if (p == null) return;
    p
      ..strokeWidth = _s.lineWidth
      ..strokeMiterLimit = 10
      ..strokeCap = switch (_s.lineCap) {
        'round' => ui.StrokeCap.round,
        'square' => ui.StrokeCap.square,
        _ => ui.StrokeCap.butt,
      }
      ..strokeJoin = switch (_s.lineJoin) {
        'round' => ui.StrokeJoin.round,
        'bevel' => ui.StrokeJoin.bevel,
        _ => ui.StrokeJoin.miter,
      };
    canvas.save();
    canvas.transform(m.matrix4);
    canvas.drawPath(devicePath.transform(inv.matrix4), p);
    canvas.restore();
  }

  void clip() => canvas.clipPath(_path);

  ui.Path _rectPath(num x, num y, num w, num h) {
    final m = _s.m;
    final xs = [x.toDouble(), (x + w).toDouble()], ys = [y.toDouble(), (y + h).toDouble()];
    return ui.Path()
      ..moveTo(m.tx(xs[0], ys[0]), m.ty(xs[0], ys[0]))
      ..lineTo(m.tx(xs[1], ys[0]), m.ty(xs[1], ys[0]))
      ..lineTo(m.tx(xs[1], ys[1]), m.ty(xs[1], ys[1]))
      ..lineTo(m.tx(xs[0], ys[1]), m.ty(xs[0], ys[1]))
      ..close();
  }

  void fillRect(num x, num y, num w, num h) {
    final p = _paint(_s.fill, ui.PaintingStyle.fill, _s.m);
    if (p == null) return;
    canvas.drawPath(_rectPath(x, y, w, h), p);
  }

  void strokeRect(num x, num y, num w, num h) => _strokePath(_rectPath(x, y, w, h));

  void clearRect(num x, num y, num w, num h) {
    canvas.drawPath(_rectPath(x, y, w, h), ui.Paint()..blendMode = ui.BlendMode.clear);
  }

  // ---- text ----
  static final _fontRe = RegExp(r'^\s*(?:(italic|normal)\s+)?(?:(\d{3}|bold|normal)\s+)?([\d.]+)px\s+(.+)$');
  final _paraCache = <String, ui.Paragraph>{};

  ui.Paragraph _paragraph(String text, ui.Color color) {
    final key = '${_s.font}|${color.toARGB32()}|$text';
    final hit = _paraCache[key];
    if (hit != null) return hit;
    final m = _fontRe.firstMatch(_s.font);
    final size = m == null ? 10.0 : double.parse(m.group(3)!);
    final w = m?.group(2);
    final weight = switch (w) {
      'bold' => ui.FontWeight.w700,
      null || 'normal' => ui.FontWeight.w400,
      _ => ui.FontWeight.values[(int.parse(w) ~/ 100 - 1).clamp(0, 8)],
    };
    final families = m?.group(4) ?? 'sans-serif';
    final mono = families.contains('monospace');
    final family = mono ? (Canvas2DFonts.monoFamily ?? Canvas2DFonts.familyOverride) : Canvas2DFonts.familyOverride;
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: size, fontWeight: weight, fontFamily: family))
      ..pushStyle(ui.TextStyle(color: color, fontSize: size, fontWeight: weight, fontFamily: family))
      ..addText(text);
    final p = b.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
    if (_paraCache.length > 512) _paraCache.clear();
    _paraCache[key] = p;
    return p;
  }

  TextMetrics measureText(String text) => TextMetrics(_paragraph(text, const ui.Color(0xFF000000)).maxIntrinsicWidth);

  void fillText(String text, num x, num y) {
    final style = _s.fill;
    if (style is! ui.Color) return; // prototype only fills text with solid colors
    final c = _withAlpha(style, _s.globalAlpha);
    if (c.a == 0) return;
    final p = _paragraph(text, c);
    final w = p.maxIntrinsicWidth;
    final lines = p.computeLineMetrics();
    final ascent = lines.isEmpty ? p.alphabeticBaseline : lines.first.ascent;
    final descent = lines.isEmpty ? p.height - p.alphabeticBaseline : lines.first.descent;
    final baseline = p.alphabeticBaseline;
    var left = x.toDouble();
    switch (_s.textAlign) {
      case 'center':
        left -= w / 2;
      case 'right' || 'end':
        left -= w;
    }
    // Position of the alphabetic baseline relative to y, per textBaseline.
    final baselineY = switch (_s.textBaseline) {
      'top' || 'hanging' => y + ascent,
      'middle' => y + (ascent - descent) / 2,
      'bottom' || 'ideographic' => y - descent,
      _ => y.toDouble(),
    };
    canvas.save();
    canvas.transform(_s.m.matrix4);
    if (_s.composite == 'lighter') {
      canvas.saveLayer(null, ui.Paint()..blendMode = ui.BlendMode.plus);
      canvas.drawParagraph(p, ui.Offset(left, baselineY - baseline));
      canvas.restore();
    } else {
      canvas.drawParagraph(p, ui.Offset(left, baselineY - baseline));
    }
    canvas.restore();
  }

  // ---- images ----
  void drawImage(CanvasImageSource src, num a1, num a2, [num? a3, num? a4, num? a5, num? a6, num? a7, num? a8]) {
    final img = src.image;
    if (img == null) return;
    final sw = src.width, sh = src.height;
    final scaleX = img.width / sw, scaleY = img.height / sh;
    ui.Rect s, d;
    if (a5 != null) {
      s = ui.Rect.fromLTWH(a1 * scaleX, a2 * scaleY, a3! * scaleX, a4! * scaleY);
      d = ui.Rect.fromLTWH(a5.toDouble(), a6!.toDouble(), a7!.toDouble(), a8!.toDouble());
    } else if (a3 != null) {
      s = ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
      d = ui.Rect.fromLTWH(a1.toDouble(), a2.toDouble(), a3.toDouble(), a4!.toDouble());
    } else {
      s = ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
      d = ui.Rect.fromLTWH(a1.toDouble(), a2.toDouble(), sw, sh);
    }
    final p = ui.Paint()
      ..isAntiAlias = true
      ..filterQuality = ui.FilterQuality.low
      ..blendMode = _blend
      ..color = ui.Color.fromARGB((_s.globalAlpha * 255).round(), 0, 0, 0);
    canvas.save();
    canvas.transform(_s.m.matrix4);
    canvas.drawImageRect(img, s, d, p);
    canvas.restore();
  }
}
