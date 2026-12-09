// JavaScript number semantics used by the prototype, reproduced exactly.
import 'dart:math' as math;

/// JS `%`: result takes the sign of the dividend (Dart `%` is always >= 0).
double jsMod(num a, num b) => (a.toDouble()).remainder(b.toDouble());

/// JS `Math.round`: rounds .5 toward +Infinity.
double jsRound(num x) => (x + 0.5).floorToDouble();

/// JS `Math.floor` returning a double (JS has no int type).
double jsFloor(num x) => x.floorToDouble();

/// JS `Number.prototype.toFixed` for the small non-negative/negative values the
/// prototype formats (alpha, font sizes). Returns the numeric value it encodes.
double jsFixed(num x, int digits) => double.parse(x.toStringAsFixed(digits));

/// V8 `Math.hypot`: scale by max, Kahan-compensated sum of squares.
double jsHypot(List<double> v) {
  var max = 0.0;
  for (final x in v) {
    final a = x.abs();
    if (a.isNaN) return double.nan;
    if (a > max) max = a;
  }
  if (max == 0) return 0;
  if (max.isInfinite) return double.infinity;
  var sum = 0.0, compensation = 0.0;
  for (final x in v) {
    final n = x.abs() / max;
    final summand = n * n - compensation;
    final preliminary = sum + summand;
    compensation = (preliminary - sum) - summand;
    sum = preliminary;
  }
  return math.sqrt(sum) * max;
}

double jsHypot2(double a, double b) => jsHypot([a, b]);

/// The prototype's seeded LCG: `seed = (seed * 1664525 + 1013904223) >>> 0`.
class JsRand {
  JsRand(this.seed);
  int seed;
  double call() {
    seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF;
    return seed / 4294967296;
  }
}

/// `setTimeout` replacement driven by the frame clock (deterministic; fires in
/// due-time order, then insertion order, before the frame is drawn).
class FrameTimers {
  double _now = 0; // ms
  int _serial = 0;
  final _items = <_Timer>[];

  double get now => _now;

  int after(double ms, void Function() fn) {
    final t = _Timer(_now + ms, _serial++, fn);
    _items.add(t);
    return t.serial;
  }

  void cancel(int id) => _items.removeWhere((t) => t.serial == id);
  void clear() => _items.clear();

  void advanceTo(double nowMs) {
    _now = nowMs;
    while (true) {
      _Timer? next;
      for (final t in _items) {
        if (t.due <= _now && (next == null || t.due < next.due || (t.due == next.due && t.serial < next.serial))) {
          next = t;
        }
      }
      if (next == null) return;
      _items.remove(next);
      next.fn();
    }
  }
}

class _Timer {
  _Timer(this.due, this.serial, this.fn);
  final double due;
  final int serial;
  final void Function() fn;
}
