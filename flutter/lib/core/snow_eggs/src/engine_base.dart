// ignore_for_file: prefer_initializing_formals, non_constant_identifier_names, constant_identifier_names, library_prefixes, library_private_types_in_public_api, prefer_if_null_operators, prefer_interpolation_to_compose_strings, curly_braces_in_flow_control_structures
// Shared prototype globals (script lines 1-41) and the frame loop.
// Each effect is a mixin ported line-by-line from its MODE section.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'canvas2d.dart';
import 'js_compat.dart';

abstract class EggEngineBase {
  // let W = 844, H = 390, DPR = Math.min(window.devicePixelRatio || 1, 2);
  double W = 844, H = 390;
  // Flutter renders at device resolution itself; logical coordinates == CSS px.
  final double DPR = 1;
  // let mode = 'door';
  String mode = 'door';
  // let tiltX = 0.28;
  double tiltX = 0.28;
  // let modeTime = 0;
  double modeTime = 0;

  // let seed = 20261207; function rand() {...}
  final JsRand _rand = JsRand(20261207);
  double rand() => _rand();
  set debugSeed(int s) => _rand.seed = s;
  int get debugSeed => _rand.seed;

  /// Seed checkpoints recorded from the instrumented prototype (label -> seed
  /// *before* that statement). `cp(label)` is called at the same statements in
  /// Dart. inject=true forces the seed (isolates one mode during porting);
  /// inject=false verifies the whole rand() call order matches the prototype.
  Map<String, int>? seedPlan;
  bool seedInject = false;
  final List<String> seedMismatches = [];
  void cp(String label) {
    final want = seedPlan?[label];
    if (want == null) return;
    if (seedInject) {
      _rand.seed = want;
    } else if (_rand.seed != want) {
      seedMismatches.add('$label dart=${_rand.seed} js=$want');
    }
  }

  /// setTimeout replacement (ms, driven by the frame clock).
  final FrameTimers timers = FrameTimers();
  int setTimeout(void Function() fn, num ms) => timers.after(ms.toDouble(), fn);
  void clearTimeout(int id) => timers.cancel(id);

  // const ctx = cv.getContext('2d');
  Ctx2D ctx = Ctx2D(ui.Canvas(ui.PictureRecorder()), 844, 390, bound: false);

  static const LETTER_POOL = 'Sorry?aeiouwvnmlrsth';

  /// Per-mode draw dispatch, filled in by the concrete engine.
  void dispatch(double elapsed, double dt);
}

/// Shared math helpers used verbatim by the prototype.
const double PI = math.pi;
