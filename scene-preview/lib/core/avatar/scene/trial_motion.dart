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
  final MotionMoment moment;
  final int index;
  final _Variation _variation;
  String get id => '${moment.name}-${index + 1}';
  String get emotion => _variation.$2;
  double get duration => _variation.$3;

  double get intensity => switch (moment) {
    MotionMoment.support || MotionMoment.refocus => .42 + .08 * _variation.$4,
    MotionMoment.invite || MotionMoment.listen => .45 + .10 * _variation.$4,
    MotionMoment.pass => .62 + .08 * _variation.$4,
    MotionMoment.celebrate => .68 + .08 * _variation.$4,
    _ => .44 + .16 * _variation.$4,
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
    final emphatic =
        gesture == _Gesture.doubleNod || gesture == _Gesture.surprise;
    final nod = switch (gesture) {
      _Gesture.nod ||
      _Gesture.doubleNod ||
      _Gesture.proud ||
      _Gesture.surprise =>
        (.08 + .03 * vigor) *
            math.pow(math.sin(math.pi * (emphatic ? 2 : 1) * t), 2),
      _ => .016 * math.sin(math.pi * t),
    };
    final look = pointing || gesture == _Gesture.glance;
    final tilt = switch (gesture) {
      _Gesture.tiltL || _Gesture.offerL => -.06 - .05 * vigor,
      _Gesture.tiltR || _Gesture.offerR => .06 + .05 * vigor,
      _ => .022 * (left ? -1 : 1),
    };
    final chest = switch (gesture) {
      _Gesture.lean || _Gesture.offerL || _Gesture.offerR => -.058,
      _Gesture.proud || _Gesture.surprise || _Gesture.openHands => .055,
      _Gesture.settle => .035,
      _ => -.020,
    };
    final sweep = waving ? math.sin(5.0 * math.pi * t) : .3;
    final reach = envelope * (.64 + .36 * vigor);
    final shoulder =
        reach *
        (waving
            ? .31
            : pointing
            ? .27
            : .21);
    final bend =
        reach *
        (waving
            ? 1.16
            : pointing
            ? .74
            : .81);
    return (
      headPitch: nod * envelope,
      headYaw:
          (look ? .17 + .09 * vigor : .03 * tilt.sign) *
          (look ? lead : envelope),
      headRoll: tilt * envelope,
      chest: chest * envelope,
      gaze: look ? (.23 + .13 * vigor) * lead : .04 * tilt.sign * envelope,
      left: (
        upper: _clamp(-1.32 + (left ? shoulder : 0), leftUpper),
        forearm: _clamp(-.08 + (left ? bend : 0), leftForearm),
        wrist: _clamp(left ? (-.22 + .18 * sweep) * reach : 0, leftWrist),
      ),
      right: (
        upper: _clamp(1.32 - (right ? shoulder : 0), rightUpper),
        forearm: _clamp(-.08 + (right ? bend : 0), rightForearm),
        wrist: _clamp(right ? .14 * sweep * reach : 0, rightWrist),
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
    (_Gesture.waveR, 'happy', 1.6, .8),
    (_Gesture.waveL, 'happy', 1.8, .9),
    (_Gesture.offerR, 'relieved', 1.4, .55),
    (_Gesture.offerL, 'happy', 1.7, .7),
    (_Gesture.glance, 'curious', 1.9, .55),
    (_Gesture.openHands, 'happy', 1.8, .85),
    (_Gesture.nod, 'happy', 1.25, .6),
    (_Gesture.lean, 'shy', 1.6, .6),
    (_Gesture.waveBoth, 'happy', 2.1, .63),
    (_Gesture.boardL, 'curious', 2.15, .7),
  ],
  MotionMoment.explain: [
    (_Gesture.boardL, 'curious', 1.9, .8),
    (_Gesture.boardR, 'happy', 1.65, .58),
    (_Gesture.glance, 'curious', 1.2, .72),
    (_Gesture.glance, 'proud', 2.15, .9),
    (_Gesture.openHands, 'happy', 2.15, .77),
    (_Gesture.nod, 'proud', 1.3, .8),
    (_Gesture.doubleNod, 'happy', 1.85, .83),
    (_Gesture.offerR, 'relieved', 1.52, .67),
    (_Gesture.offerL, 'curious', 1.9, .9),
    (_Gesture.lean, 'curious', 1.6, .65),
    (_Gesture.boardL, 'happy', 2.3, .58),
    (_Gesture.boardR, 'proud', 2.05, .86),
    (_Gesture.tiltL, 'confused', 1.4, .64),
    (_Gesture.tiltR, 'shy', 1.55, .7),
    (_Gesture.surprise, 'surprised', 1.5, .8),
    (_Gesture.settle, 'relieved', 1.45, .52),
    (_Gesture.nod, 'sad', 1.65, .55),
    (_Gesture.lean, 'afraid', 1.3, .58),
    (_Gesture.tiltL, 'frustrated', 1.7, .53),
    (_Gesture.tiltR, 'disgusted', 1.62, .57),
    (_Gesture.offerR, 'angry', 1.35, .53),
    (_Gesture.openHands, 'proud', 2.38, .95),
  ],
  MotionMoment.invite: [
    (_Gesture.offerL, 'curious', 1.45, .8),
    (_Gesture.offerR, 'happy', 1.62, .8),
    (_Gesture.lean, 'curious', 1.4, .7),
    (_Gesture.openHands, 'happy', 1.75, .66),
    (_Gesture.tiltL, 'curious', 1.54, .69),
    (_Gesture.tiltR, 'relieved', 1.7, .52),
    (_Gesture.nod, 'happy', 1.13, .7),
    (_Gesture.boardL, 'curious', 1.9, .67),
    (_Gesture.offerR, 'curious', 2.1, .94),
    (_Gesture.doubleNod, 'happy', 1.6, .55),
  ],
  MotionMoment.listen: [
    (_Gesture.lean, 'curious', 1.85, .84),
    (_Gesture.tiltL, 'curious', 1.8, .76),
    (_Gesture.tiltR, 'curious', 1.77, .81),
    (_Gesture.nod, 'happy', 1.4, .67),
    (_Gesture.doubleNod, 'curious', 2.25, .73),
    (_Gesture.settle, 'relieved', 1.9, .58),
    (_Gesture.lean, 'happy', 2.15, .68),
    (_Gesture.tiltR, 'confused', 1.42, .63),
    (_Gesture.tiltL, 'happy', 1.65, .81),
    (_Gesture.nod, 'proud', 1.6, .88),
  ],
  MotionMoment.pass: [
    (_Gesture.nod, 'happy', 1.17, .78),
    (_Gesture.nod, 'proud', 1.4, .86),
    (_Gesture.doubleNod, 'happy', 1.6, .8),
    (_Gesture.proud, 'proud', 1.45, .68),
    (_Gesture.offerL, 'happy', 1.55, .71),
    (_Gesture.offerR, 'happy', 1.48, .75),
    (_Gesture.openHands, 'happy', 1.8, .74),
    (_Gesture.lean, 'happy', 1.35, .62),
    (_Gesture.waveL, 'happy', 1.68, .69),
    (_Gesture.waveR, 'happy', 1.58, .8),
    (_Gesture.settle, 'relieved', 1.5, .66),
    (_Gesture.tiltR, 'proud', 1.3, .72),
  ],
  MotionMoment.celebrate: [
    (_Gesture.openHands, 'happy', 2.1, .92),
    (_Gesture.surprise, 'surprised', 1.85, .95),
    (_Gesture.proud, 'proud', 1.8, .88),
    (_Gesture.doubleNod, 'happy', 1.73, 1.0),
    (_Gesture.waveBoth, 'happy', 2.35, .91),
    (_Gesture.waveL, 'happy', 2.0, .93),
    (_Gesture.waveR, 'happy', 1.9, .91),
    (_Gesture.offerR, 'proud', 1.77, .93),
    (_Gesture.offerL, 'relieved', 1.84, .87),
    (_Gesture.nod, 'proud', 1.67, .98),
  ],
  MotionMoment.support: [
    (_Gesture.boardL, 'curious', 1.85, .8),
    (_Gesture.boardL, 'relieved', 2.25, .7),
    (_Gesture.glance, 'curious', 1.8, .84),
    (_Gesture.tiltL, 'confused', 1.5, .67),
    (_Gesture.offerL, 'happy', 1.68, .62),
    (_Gesture.nod, 'relieved', 1.35, .69),
    (_Gesture.lean, 'curious', 1.66, .76),
    (_Gesture.openHands, 'relieved', 2.15, .52),
    (_Gesture.boardR, 'happy', 1.9, .66),
    (_Gesture.settle, 'relieved', 1.7, .65),
  ],
  MotionMoment.refocus: [
    (_Gesture.tiltL, 'curious', 1.46, .65),
    (_Gesture.tiltR, 'curious', 1.52, .84),
    (_Gesture.lean, 'curious', 1.75, .76),
    (_Gesture.nod, 'happy', 1.25, .54),
    (_Gesture.offerL, 'relieved', 1.88, .58),
    (_Gesture.offerR, 'curious', 1.8, .71),
  ],
  MotionMoment.closing: [
    (_Gesture.waveL, 'happy', 1.9, .65),
    (_Gesture.waveR, 'happy', 1.85, .78),
    (_Gesture.waveBoth, 'happy', 2.31, .62),
    (_Gesture.settle, 'relieved', 1.92, .77),
    (_Gesture.proud, 'proud', 1.7, .74),
    (_Gesture.nod, 'proud', 1.42, .66),
    (_Gesture.offerL, 'relieved', 1.75, .67),
    (_Gesture.offerR, 'happy', 1.8, .75),
    (_Gesture.openHands, 'relieved', 2.28, .7),
    (_Gesture.lean, 'happy', 1.6, .55),
  ],
};
