import 'dart:math' as math;

enum MotionMoment {
  opening,
  explain,
  invite,
  listen,
  pass,
  celebrate,
  support,
  refocus,
  closing,
}

enum _Gesture {
  waveL,
  waveR,
  waveBoth,
  boardL,
  boardR,
  glance,
  offerL,
  offerR,
  openHands,
  nod,
  doubleNod,
  tiltL,
  tiltR,
  lean,
  proud,
  surprise,
  settle,
  duck,
}

typedef _Variation = (_Gesture, String, double, double);
typedef ArmPose = ({double upper, double forearm, double wrist});
typedef TrialPose = ({
  double headPitch,
  double headYaw,
  double headRoll,
  double chest,
  double gaze,
  ArmPose left,
  ArmPose right,
  double expression,
});

class TrialMotion {
  const TrialMotion(this.moment, this.index, this._variation);
  static const pokeReactions = <TrialMotion>[
    TrialMotion(MotionMoment.refocus, 100, (
      _Gesture.tiltL,
      'curious',
      1.65,
      .8,
    )),
    TrialMotion(MotionMoment.refocus, 101, (_Gesture.duck, 'shy', 1.75, .8)),
    TrialMotion(MotionMoment.refocus, 102, (
      _Gesture.openHands,
      'proud',
      2.05,
      .9,
    )),
  ];

  final MotionMoment moment;
  final int index;
  final _Variation _variation;
  String get id => '${moment.name}-${index + 1}';
  String get emotion => _variation.$2;
  double get duration => _variation.$3;

  double get intensity => switch (moment) {
    MotionMoment.support || MotionMoment.refocus => .55 + .10 * _variation.$4,
    MotionMoment.invite || MotionMoment.listen => .58 + .12 * _variation.$4,
    MotionMoment.pass => .65 + .13 * _variation.$4,
    MotionMoment.celebrate => .72 + .10 * _variation.$4,
    _ => .55 + .20 * _variation.$4,
  };

  // FK controls are baked into model-space DEF joints in the shipping GLB.
  // Absolute FK limits below use the teaching tracks in storm_motion.py.
  static const leftUpper = (-1.32, -.97), rightUpper = (.93, 1.32);
  static const leftForearm = (-.08, 1.95), rightForearm = (-.08, 2.20);
  static const leftWrist = (-.72, 0.0), rightWrist = (-.18, .16);
  static double _clamp(double value, (double, double) limits) =>
      value.clamp(limits.$1, limits.$2);
  static double _smooth(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  TrialPose at(double age) {
    final gesture = _variation.$1, vigor = _variation.$4;
    final t = (age / duration).clamp(0.0, 1.0);
    final envelope = _smooth(t / .22) * _smooth((1 - t) / .36);
    final lead = _smooth(t / .16) * _smooth((.72 - t) / .32);
    final left = switch (gesture) {
      _Gesture.waveL ||
      _Gesture.waveBoth ||
      _Gesture.boardL ||
      _Gesture.offerL ||
      _Gesture.duck ||
      _Gesture.openHands => true,
      _ => false,
    };
    final right = switch (gesture) {
      _Gesture.waveR ||
      _Gesture.waveBoth ||
      _Gesture.boardR ||
      _Gesture.offerR ||
      _Gesture.openHands => true,
      _ => false,
    };
    final pointing = gesture == _Gesture.boardL || gesture == _Gesture.boardR;
    final waving =
        gesture == _Gesture.waveL ||
        gesture == _Gesture.waveR ||
        gesture == _Gesture.waveBoth;
    final nod = switch (gesture) {
      _Gesture.nod || _Gesture.doubleNod || _Gesture.proud =>
        (.13 + .05 * vigor) *
            math.pow(
              math.sin(math.pi * (gesture == _Gesture.doubleNod ? 2 : 1) * t),
              2,
            ),
      _Gesture.surprise => -.10 * _smooth(t / .27) * _smooth((.82 - t) / .34),
      _ => .024 * math.sin(math.pi * t),
    };
    final look = pointing || gesture == _Gesture.glance;
    final tilt = switch (gesture) {
      _Gesture.tiltL || _Gesture.offerL => -.16 - .08 * vigor,
      _Gesture.tiltR || _Gesture.offerR => .16 + .08 * vigor,
      _ => .035 * (left ? -1 : 1),
    };
    final chest = switch (gesture) {
      _Gesture.lean || _Gesture.offerL || _Gesture.offerR => -.08 - .03 * vigor,
      _Gesture.proud ||
      _Gesture.duck ||
      _Gesture.surprise ||
      _Gesture.openHands => .08 + .03 * vigor,
      _Gesture.settle => .05,
      _ => -.025,
    };
    final duck = gesture == _Gesture.duck;
    final sweep = waving ? math.sin(5.0 * math.pi * t) : .3;
    final reach = envelope * (.64 + .36 * vigor);
    final shoulder =
        reach *
        (waving
            ? .37
            : pointing
            ? .33
            : gesture == _Gesture.duck
            ? .13
            : .28);
    final bend =
        reach *
        (waving
            ? 1.62
            : pointing
            ? 1.04
            : gesture == _Gesture.duck
            ? .40
            : 1.14);
    return (
      headPitch: nod * envelope,
      headYaw:
          (look
              ? .24 + .12 * vigor
              : duck
              ? -.16
              : .045 * tilt.sign) *
          (look ? lead : envelope),
      headRoll: (duck ? .15 : tilt) * envelope,
      chest: chest * envelope,
      gaze: look
          ? (.28 + .10 * vigor) * lead
          : (duck ? -.32 : .07 * tilt.sign) * envelope,
      left: (
        upper: _clamp(-1.32 + (left ? shoulder : 0), leftUpper),
        forearm: _clamp(-.08 + (left ? bend : 0), leftForearm),
        wrist: _clamp(left ? (-.27 + .23 * sweep) * reach : 0, leftWrist),
      ),
      right: (
        upper: _clamp(1.32 - (right ? shoulder : 0), rightUpper),
        forearm: _clamp(-.08 + (right ? bend : 0), rightForearm),
        wrist: _clamp(right ? .16 * sweep * reach : 0, rightWrist),
      ),
      expression: envelope * intensity,
    );
  }
}

/// One instance belongs to the trial page and survives course changes.
class MotionDeck {
  MotionDeck({math.Random? random}) : _random = random ?? math.Random();
  final math.Random _random;
  final _bags = <MotionMoment, List<TrialMotion>>{};
  final _previous = <MotionMoment, TrialMotion>{};

  static final variants = Map<MotionMoment, List<TrialMotion>>.unmodifiable({
    for (final entry in _choreography.entries)
      entry.key: List<TrialMotion>.unmodifiable([
        for (final (index, variation) in entry.value.indexed)
          TrialMotion(entry.key, index, variation),
      ]),
  });

  TrialMotion next(MotionMoment moment) {
    final bag = _bags.putIfAbsent(moment, () => []);
    if (bag.isEmpty) {
      bag.addAll(variants[moment]!);
      bag.shuffle(_random);
      if (identical(bag.last, _previous[moment])) {
        final repeated = bag.removeLast();
        bag.insert(0, repeated);
      }
    }
    return _previous[moment] = bag.removeLast();
  }
}

const _choreography = <MotionMoment, List<_Variation>>{
  MotionMoment.opening: [
    (_Gesture.waveR, 'happy', 2.08, .8),
    (_Gesture.waveL, 'happy', 2.36, .9),
    (_Gesture.offerR, 'relieved', 1.79, .55),
    (_Gesture.offerL, 'happy', 2.22, .7),
    (_Gesture.glance, 'curious', 2.51, .55),
    (_Gesture.openHands, 'happy', 2.36, .85),
    (_Gesture.nod, 'happy', 1.57, .6),
    (_Gesture.lean, 'shy', 2.08, .6),
    (_Gesture.waveBoth, 'happy', 2.80, .63),
    (_Gesture.boardL, 'curious', 2.87, .7),
  ],
  MotionMoment.explain: [
    (_Gesture.boardL, 'curious', 2.51, .8),
    (_Gesture.boardR, 'happy', 2.15, .58),
    (_Gesture.glance, 'curious', 1.50, .72),
    (_Gesture.glance, 'proud', 2.87, .9),
    (_Gesture.openHands, 'happy', 2.87, .77),
    (_Gesture.nod, 'proud', 1.64, .8),
    (_Gesture.doubleNod, 'happy', 2.44, .83),
    (_Gesture.offerR, 'relieved', 1.96, .67),
    (_Gesture.offerL, 'curious', 2.51, .9),
    (_Gesture.lean, 'curious', 2.08, .65),
    (_Gesture.boardL, 'happy', 3.08, .58),
    (_Gesture.boardR, 'proud', 2.72, .86),
    (_Gesture.tiltL, 'confused', 1.79, .64),
    (_Gesture.tiltR, 'shy', 2.00, .7),
    (_Gesture.surprise, 'surprised', 1.93, .8),
    (_Gesture.settle, 'relieved', 1.86, .52),
    (_Gesture.nod, 'sad', 2.15, .55),
    (_Gesture.lean, 'afraid', 1.64, .58),
    (_Gesture.tiltL, 'frustrated', 2.22, .53),
    (_Gesture.tiltR, 'disgusted', 2.11, .57),
    (_Gesture.offerR, 'angry', 1.72, .53),
    (_Gesture.openHands, 'proud', 3.20, .95),
  ],
  MotionMoment.invite: [
    (_Gesture.offerL, 'curious', 1.86, .8),
    (_Gesture.offerR, 'happy', 2.11, .8),
    (_Gesture.lean, 'curious', 1.79, .7),
    (_Gesture.openHands, 'happy', 2.29, .66),
    (_Gesture.tiltL, 'curious', 1.99, .69),
    (_Gesture.tiltR, 'relieved', 2.22, .52),
    (_Gesture.nod, 'happy', 1.40, .7),
    (_Gesture.boardL, 'curious', 2.51, .67),
    (_Gesture.offerR, 'curious', 2.80, .94),
    (_Gesture.doubleNod, 'happy', 2.08, .55),
  ],
  MotionMoment.listen: [
    (_Gesture.lean, 'curious', 2.44, .84),
    (_Gesture.tiltL, 'curious', 2.36, .76),
    (_Gesture.tiltR, 'curious', 2.32, .81),
    (_Gesture.nod, 'happy', 1.79, .67),
    (_Gesture.doubleNod, 'curious', 3.01, .73),
    (_Gesture.settle, 'relieved', 2.51, .58),
    (_Gesture.lean, 'happy', 2.87, .68),
    (_Gesture.tiltR, 'confused', 1.82, .63),
    (_Gesture.tiltL, 'happy', 2.15, .81),
    (_Gesture.nod, 'proud', 2.08, .88),
  ],
  MotionMoment.pass: [
    (_Gesture.nod, 'happy', 1.46, .78),
    (_Gesture.nod, 'proud', 1.79, .86),
    (_Gesture.doubleNod, 'happy', 2.08, .8),
    (_Gesture.proud, 'proud', 1.86, .68),
    (_Gesture.offerL, 'happy', 2.00, .71),
    (_Gesture.offerR, 'happy', 1.90, .75),
    (_Gesture.openHands, 'happy', 2.36, .74),
    (_Gesture.lean, 'happy', 1.72, .62),
    (_Gesture.waveL, 'happy', 2.19, .69),
    (_Gesture.waveR, 'happy', 2.05, .8),
    (_Gesture.settle, 'relieved', 1.93, .66),
    (_Gesture.tiltR, 'proud', 1.64, .72),
  ],
  MotionMoment.celebrate: [
    (_Gesture.openHands, 'happy', 2.80, .92),
    (_Gesture.surprise, 'surprised', 2.44, .95),
    (_Gesture.proud, 'proud', 2.36, .88),
    (_Gesture.doubleNod, 'happy', 2.26, 1.0),
    (_Gesture.waveBoth, 'happy', 3.16, .91),
    (_Gesture.waveL, 'happy', 2.65, .93),
    (_Gesture.waveR, 'happy', 2.51, .91),
    (_Gesture.offerR, 'proud', 2.32, .93),
    (_Gesture.offerL, 'relieved', 2.42, .87),
    (_Gesture.nod, 'proud', 2.18, .98),
  ],
  MotionMoment.support: [
    (_Gesture.boardL, 'curious', 2.44, .8),
    (_Gesture.boardL, 'relieved', 3.01, .7),
    (_Gesture.glance, 'curious', 2.36, .84),
    (_Gesture.tiltL, 'confused', 1.93, .67),
    (_Gesture.offerL, 'happy', 2.19, .62),
    (_Gesture.nod, 'relieved', 1.72, .69),
    (_Gesture.lean, 'curious', 2.16, .76),
    (_Gesture.openHands, 'relieved', 2.87, .52),
    (_Gesture.boardR, 'happy', 2.51, .66),
    (_Gesture.settle, 'relieved', 2.22, .65),
  ],
  MotionMoment.refocus: [
    (_Gesture.tiltL, 'curious', 1.88, .65),
    (_Gesture.tiltR, 'curious', 1.96, .84),
    (_Gesture.lean, 'curious', 2.29, .76),
    (_Gesture.nod, 'happy', 1.57, .54),
    (_Gesture.offerL, 'relieved', 2.48, .58),
    (_Gesture.offerR, 'curious', 2.36, .71),
  ],
  MotionMoment.closing: [
    (_Gesture.waveL, 'happy', 2.51, .65),
    (_Gesture.waveR, 'happy', 2.44, .78),
    (_Gesture.waveBoth, 'happy', 3.10, .62),
    (_Gesture.settle, 'relieved', 2.54, .77),
    (_Gesture.proud, 'proud', 2.22, .74),
    (_Gesture.nod, 'proud', 1.82, .66),
    (_Gesture.offerL, 'relieved', 2.29, .67),
    (_Gesture.offerR, 'happy', 2.36, .75),
    (_Gesture.openHands, 'relieved', 3.06, .7),
    (_Gesture.lean, 'happy', 2.08, .55),
  ],
};
