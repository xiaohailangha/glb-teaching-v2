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

enum LeoPokeZone {
  head,
  body;

  static LeoPokeZone forCanvasTap(double localY, double height) =>
      localY / height < .56 ? head : body;
}

enum _PokeGesture {
  headGiggle,
  headDodgeLeft,
  headDodgeRight,
  headPout,
  headGuardWave,
  bodyTickle,
  bodyStartleBack,
  bodyShrugDodge,
  bodyPushWave,
  bodyLookDown,
}

enum _AmbientGesture {
  lookUp,
  lookAround,
  tiltBlink,
  exhale,
  glanceSmile,
  curiousTilt,
  shoulderRoll,
  weightShift,
  closeUpShy,
  leanEarListen,
  confidentCheer,
  snowMoment,
  atmosphericSurprise,
  streakFiveCheer,
}

typedef _Variation = (Enum, String, double, double);
typedef ArmPose = ({double upper, double forearm, double wrist});
typedef TrialPose = ({
  double headPitch,
  double headYaw,
  double headRoll,
  double chest,
  double gaze,
  double weightYaw,
  double bodyRoll,
  ArmPose left,
  ArmPose right,
  double expression,
});

class TrialMotion {
  const TrialMotion(this.moment, this.index, this._variation);
  const TrialMotion._poke(this._variation)
    : moment = MotionMoment.refocus,
      index = 0;

  static const headPokeReactions = <TrialMotion>[
    TrialMotion._poke((_PokeGesture.headGiggle, 'happy', 2.1, 1)),
    TrialMotion._poke((_PokeGesture.headDodgeLeft, 'shy', 1.95, 1)),
    TrialMotion._poke((_PokeGesture.headDodgeRight, 'curious', 2.0, 1)),
    TrialMotion._poke((_PokeGesture.headPout, 'surprised', 2.2, 1)),
    TrialMotion._poke((_PokeGesture.headGuardWave, 'happy', 2.25, 1)),
  ];
  static const bodyPokeReactions = <TrialMotion>[
    TrialMotion._poke((_PokeGesture.bodyTickle, 'happy', 2.15, 1)),
    TrialMotion._poke((_PokeGesture.bodyStartleBack, 'surprised', 2.15, 1)),
    TrialMotion._poke((_PokeGesture.bodyShrugDodge, 'shy', 2.0, 1)),
    TrialMotion._poke((_PokeGesture.bodyPushWave, 'proud', 2.3, 1)),
    TrialMotion._poke((_PokeGesture.bodyLookDown, 'curious', 2.25, 1)),
  ];

  static const idleAliveReactions = <TrialMotion>[
    TrialMotion._poke((_AmbientGesture.lookUp, 'curious', 2.45, .45)),
    TrialMotion._poke((_AmbientGesture.lookAround, 'curious', 2.35, .40)),
    TrialMotion._poke((_AmbientGesture.tiltBlink, 'happy', 2.25, .32)),
    TrialMotion._poke((_AmbientGesture.exhale, 'relieved', 2.65, .35)),
    TrialMotion._poke((_AmbientGesture.glanceSmile, 'happy', 2.10, .55)),
    TrialMotion._poke((_AmbientGesture.curiousTilt, 'curious', 2.30, .60)),
    TrialMotion._poke((_AmbientGesture.shoulderRoll, 'relieved', 2.45, .35)),
    TrialMotion._poke((_AmbientGesture.weightShift, 'curious', 2.50, .35)),
  ];
  static const atmosphericSurprise = TrialMotion._poke((
    _AmbientGesture.atmosphericSurprise,
    'surprised',
    2.0,
    1,
  ));
  static const closeUpShy = TrialMotion._poke((
    _AmbientGesture.closeUpShy,
    'shy',
    1.52,
    .60,
  ));

  static const leanEarListen = TrialMotion(MotionMoment.listen, 0, (
    _AmbientGesture.leanEarListen,
    'curious',
    2.3,
    .72,
  ));
  static const confidentCheer = TrialMotion(MotionMoment.celebrate, 0, (
    _AmbientGesture.confidentCheer,
    'happy',
    2.25,
    .82,
  ));
  static const snowMoment = TrialMotion(MotionMoment.refocus, 0, (
    _AmbientGesture.snowMoment,
    'relieved',
    2.3,
    .68,
  ));

  static const streakFiveCheer = TrialMotion(MotionMoment.celebrate, 0, (
    _AmbientGesture.streakFiveCheer,
    'happy',
    2.65,
    .82,
  ));

  final MotionMoment moment;
  final int index;
  final _Variation _variation;
  _PokeGesture? get _poke => switch (_variation.$1) {
    final _PokeGesture gesture => gesture,
    _ => null,
  };
  bool get isPoke => _poke != null;
  _AmbientGesture? get _ambient => switch (_variation.$1) {
    final _AmbientGesture gesture => gesture,
    _ => null,
  };
  String get id =>
      _poke?.name ?? _ambient?.name ?? '${moment.name}-${index + 1}';
  String get emotion => _variation.$2;
  double get duration => _variation.$3;

  bool get isClassroomEmotion =>
      _ambient == _AmbientGesture.atmosphericSurprise ||
      (_ambient == null &&
          _poke == null &&
          switch (moment) {
            MotionMoment.pass ||
            MotionMoment.celebrate ||
            MotionMoment.support ||
            MotionMoment.listen => true,
            _ => false,
          });

  String emotionAt(double age, {bool centeredTrial = false}) {
    if (_ambient == _AmbientGesture.atmosphericSurprise) {
      return age < .60 ? 'surprised' : 'happy';
    }
    if (centeredTrial && isClassroomEmotion) {
      return switch (moment) {
        MotionMoment.pass || MotionMoment.celebrate => 'happy',
        MotionMoment.support => age < .50 ? 'sad' : 'proud',
        MotionMoment.listen => 'curious',
        _ => emotion,
      };
    }
    return switch (_poke) {
      _PokeGesture.headPout when age >= .26 => 'angry',
      _PokeGesture.bodyStartleBack when age >= .36 => 'proud',
      _PokeGesture.bodyLookDown when age >= .7 => 'confused',
      null when emotion == 'surprised' && age > duration * .42 => 'happy',
      _ => emotion,
    };
  }

  double blinkAt(double age, {bool centeredTrial = false}) {
    final center = switch (_variation.$1) {
      _PokeGesture.headGiggle => .16,
      _AmbientGesture.tiltBlink => .62,
      _AmbientGesture.glanceSmile => duration - .28,
      _AmbientGesture.closeUpShy => .30,
      _PokeGesture() when centeredTrial => .095,
      _ => null,
    };
    return center == null
        ? 0
        : 1 - ((age - center).abs() / .10).clamp(0.0, 1.0);
  }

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

  TrialPose at(double age, {double release = 1, bool centeredTrial = false}) {
    if (centeredTrial && isClassroomEmotion) return _emotionPose(age, release);
    if (_ambient case final gesture?)
      return _ambientPose(gesture, age, release);
    if (_poke case final poke?) return _pokePose(poke, age, centeredTrial);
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
      _Gesture.surprise ||
      _Gesture.openHands => .08 + .03 * vigor,
      _Gesture.settle => .05,
      _ => -.025,
    };
    final sweep = waving ? math.sin(5.0 * math.pi * t) : .3;
    final reach = envelope * (.64 + .36 * vigor);
    final shoulder =
        reach *
        (waving
            ? .37
            : pointing
            ? .33
            : .28);
    final bend =
        reach *
        (waving
            ? 1.62
            : pointing
            ? 1.04
            : 1.14);
    return (
      headPitch: nod * envelope,
      headYaw:
          (look ? .24 + .12 * vigor : .045 * tilt.sign) *
          (look ? lead : envelope),
      headRoll: tilt * envelope,
      chest: chest * envelope,
      gaze: look ? (.28 + .10 * vigor) * lead : .07 * tilt.sign * envelope,
      weightYaw: 0,
      bodyRoll: 0,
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

  TrialPose _emotionPose(double age, double release) {
    final tail = _smooth((duration - age) / .55) * release;
    final lift = _smooth(age / .16) * tail;
    final rising = _smooth((age - .50) / .26) * tail;
    final decaying = lift * (1 - _smooth((age - .50) / .26));
    final side = index.isEven ? 1.0 : -1.0;
    final (
      pitch,
      roll,
      chest,
      left,
      right,
      expression,
    ) = _ambient == _AmbientGesture.atmosphericSurprise
        ? (
            -.14 * lift * (1 - _smooth((age - .48) / .32)),
            -.045 * lift,
            .045 * lift,
            1.15 * lift,
            0.0,
            .88 * lift,
          )
        : switch (moment) {
            MotionMoment.pass || MotionMoment.celebrate => (
              .14 * math.sin(math.pi * _smooth(age / 1.05)) * tail,
              .30 * side * lift,
              .045 * lift,
              1.4 * lift,
              1.4 * lift,
              lift,
            ),
            MotionMoment.support => (
              .08 * decaying - .07 * rising,
              .10 * side * rising,
              -.045 * decaying + .045 * rising,
              side < 0 ? 1.5 * rising : 0.0,
              side > 0 ? 1.5 * rising : 0.0,
              .40 * decaying + .75 * rising,
            ),
            _ => (
              .035 * lift,
              .14 * side * lift,
              -.06 * lift,
              0.0,
              0.0,
              .55 * lift,
            ),
          };
    return (
      headPitch: pitch,
      headYaw: .05 * side * lift,
      headRoll: roll,
      chest: chest,
      gaze: -.08 * side * lift,
      weightYaw: 0,
      bodyRoll: 0,
      left: (
        upper: -1.32 + .18 * left,
        forearm: -.08 + left,
        wrist: -.23 * left,
      ),
      right: (
        upper: 1.32 - .18 * right,
        forearm: -.08 + right,
        wrist: .08 * right,
      ),
      expression: intensity * expression,
    );
  }

  TrialPose _ambientPose(_AmbientGesture gesture, double age, double release) {
    final t = (age / duration).clamp(0.0, 1.0);
    final blend = _smooth(t / .22) * _smooth((1 - t) / .31) * release;
    final (pitch, yaw, roll, chest, gaze) = switch (gesture) {
      _AmbientGesture.lookUp => (-.12, .09, -.05, .012, .11),
      _AmbientGesture.lookAround => (
        -.02,
        .22 * math.sin(2 * math.pi * t),
        -.035,
        .01,
        .30 * math.sin(2 * math.pi * t),
      ),
      _AmbientGesture.tiltBlink => (.018, -.06, -.16, -.01, -.09),
      _AmbientGesture.exhale => (
        .035,
        .01,
        .023 * math.sin(2 * math.pi * t),
        .08,
        .035,
      ),
      _AmbientGesture.glanceSmile => (-.035, .20, -.035, .015, .26),
      _AmbientGesture.curiousTilt => (.015, .07, .18, -.05, .13),
      _AmbientGesture.shoulderRoll => (-.02, -.045, -.09, .022, -.08),
      _AmbientGesture.weightShift => (.012, -.075, .045, .014, -.12),
      _AmbientGesture.closeUpShy => (-.025, -.045, .068, .012, -.075),
      _AmbientGesture.leanEarListen => (.02, .045, .20, -.10, -.10),
      _AmbientGesture.confidentCheer => (
        -.10 * (1 - _smooth(t / .24)) +
            .15 * math.sin(math.pi * _smooth(t / .70)),
        .035,
        -.065,
        .065,
        .08,
      ),
      _AmbientGesture.streakFiveCheer => (
        -.14 * (1 - _smooth(t / .26)) +
            .16 * math.pow(math.sin(math.pi * 2 * _smooth(t / .85)), 2),
        .038,
        .06 * math.sin(2 * math.pi * t),
        .105,
        .10,
      ),
      _AmbientGesture.snowMoment => (-.13, -.036, -.095, .025, .11),
      _AmbientGesture.atmosphericSurprise => (0.0, 0.0, 0.0, 0.0, 0.0),
    };
    final cheer = gesture == _AmbientGesture.confidentCheer ? blend : 0.0;
    final streak = gesture == _AmbientGesture.streakFiveCheer ? blend : 0.0;
    final wave = .21 * math.sin(6 * math.pi * t) * streak;
    final expressive =
        gesture == _AmbientGesture.streakFiveCheer ||
        gesture == _AmbientGesture.closeUpShy ||
        gesture == _AmbientGesture.snowMoment ||
        gesture == _AmbientGesture.leanEarListen ||
        gesture == _AmbientGesture.confidentCheer ||
        gesture == _AmbientGesture.glanceSmile ||
        gesture == _AmbientGesture.curiousTilt;
    final idle = gesture.index <= _AmbientGesture.weightShift.index;
    final remaining = duration - age;
    final decay = (remaining / .48).clamp(0.0, 1.0);
    final tail = decay * decay * (3 - 2 * decay) * release;
    double cue(double delay) => _smooth((age - delay) / .25) * tail;
    final eyes = idle ? cue(0) : blend;
    final head = idle ? cue(.12) : blend;
    final body = idle ? cue(.22) : blend;
    final shoulder = gesture == _AmbientGesture.shoulderRoll ? .12 * body : 0.0;
    return (
      headPitch: pitch * head,
      headYaw: yaw * head,
      headRoll: roll * head,
      chest: chest * body,
      gaze: gaze * eyes,
      weightYaw: gesture == _AmbientGesture.weightShift ? -.22 * body : 0,
      bodyRoll: gesture == _AmbientGesture.weightShift ? .03 * body : 0,
      left: (
        upper: -1.32 + .36 * streak + shoulder,
        forearm: -.08 + 1.68 * streak,
        wrist: wave,
      ),
      right: (
        upper: 1.32 - .31 * cheer - .36 * streak,
        forearm: -.08 + 1.27 * cheer + 1.64 * streak,
        wrist: .20 * cheer - wave,
      ),
      expression: intensity * head * (expressive ? 1 : .56),
    );
  }

  TrialPose _pokePose(_PokeGesture gesture, double age, bool centeredTrial) {
    final t = age.clamp(0.0, duration);
    final release = _smooth((duration - t) / .54);
    final hold = _smooth(t / .14) * release;
    final fast = _smooth(t / .10) * release;
    final flinch = _smooth(t / .085) * _smooth((.32 - t) / .13);
    final shake = math.sin((t - .18) * 12) * _smooth((t - .18) / .15) * release;
    final wave = math.sin(t * 13);
    var pitch = 0.0, yaw = 0.0, roll = 0.0, chest = 0.0, gaze = 0.0;
    var leftLift = 0.0, rightLift = 0.0, leftBend = 0.0, rightBend = 0.0;
    var leftWristMotion = 0.0, rightWristMotion = 0.0;
    switch (gesture) {
      case _PokeGesture.headGiggle:
        pitch = -.15 * flinch;
        roll = (centeredTrial ? .30 : .24) * shake;
      case _PokeGesture.headDodgeLeft:
        yaw = (centeredTrial ? -.36 : -.28) * fast;
        roll = .22 * fast;
        chest = .10 * hold;
        gaze = -.42 * fast;
      case _PokeGesture.headDodgeRight:
        yaw = (centeredTrial ? .36 : .28) * fast;
        roll = -.22 * fast;
        chest = .09 * hold;
        gaze = .42 * fast;
      case _PokeGesture.headPout:
        pitch = -.12 * flinch;
        yaw = .25 * shake;
        roll = -.10 * shake;
      case _PokeGesture.headGuardWave:
        roll = -.22 * hold;
        leftLift = rightLift = .37 * hold;
        leftBend = rightBend = 1.72 * hold;
        leftWristMotion = (-.24 + .22 * wave) * hold;
        rightWristMotion = -.15 * wave * hold;
      case _PokeGesture.bodyTickle:
        chest = -.11 * hold;
        pitch = .16 * math.pow(math.sin((t - .10) * 4.5), 2) * hold;
        roll = .15 * shake;
        leftLift = rightLift = .30 * hold;
        leftBend = rightBend = 1.38 * hold;
      case _PokeGesture.bodyStartleBack:
        pitch = -.12 * hold;
        chest = (centeredTrial ? .16 : .12) * hold;
        leftLift = rightLift = .35 * hold;
        leftBend = rightBend = 1.55 * hold;
      case _PokeGesture.bodyShrugDodge:
        yaw = -.22 * fast;
        roll = -.20 * hold;
        chest = -.08 * hold;
        gaze = -.28 * hold;
        leftLift = .32 * hold;
        leftBend = 1.48 * hold;
      case _PokeGesture.bodyPushWave:
        final leftPush = .80 + .20 * wave, rightPush = .80 - .20 * wave;
        leftLift = .37 * leftPush * hold;
        rightLift = .37 * rightPush * hold;
        leftBend = 1.75 * leftPush * hold;
        rightBend = 1.75 * rightPush * hold;
        leftWristMotion = (-.26 + .24 * wave) * hold;
        rightWristMotion = -.16 * wave * hold;
      case _PokeGesture.bodyLookDown:
        final lookUp = _smooth((t - .58) / .12);
        pitch = (.20 - .26 * lookUp) * hold;
        chest = -.08 * hold * (1 - lookUp);
    }
    return (
      headPitch: pitch,
      headYaw: yaw,
      headRoll: roll,
      chest: chest,
      gaze: gaze,
      weightYaw: 0,
      bodyRoll: 0,
      left: (
        upper: _clamp(-1.32 + leftLift, leftUpper),
        forearm: _clamp(-.08 + leftBend, leftForearm),
        wrist: _clamp(leftWristMotion, leftWrist),
      ),
      right: (
        upper: _clamp(1.32 - rightLift, rightUpper),
        forearm: _clamp(-.08 + rightBend, rightForearm),
        wrist: _clamp(rightWristMotion, rightWrist),
      ),
      expression: intensity * fast,
    );
  }
}

/// One instance belongs to the trial page and survives course changes.
class MotionDeck {
  MotionDeck({math.Random? random}) : _random = random ?? math.Random();
  final math.Random _random;
  final _bags = <Object, List<TrialMotion>>{};
  final _previous = <Object, TrialMotion>{};

  static final variants = Map<MotionMoment, List<TrialMotion>>.unmodifiable({
    for (final entry in _choreography.entries)
      entry.key: List<TrialMotion>.unmodifiable([
        for (final (index, variation) in entry.value.indexed)
          TrialMotion(entry.key, index, variation),
      ]),
  });

  TrialMotion next(MotionMoment moment) => _draw(moment, variants[moment]!);

  TrialMotion nextPoke(LeoPokeZone zone) => _draw(zone, switch (zone) {
    LeoPokeZone.head => TrialMotion.headPokeReactions,
    LeoPokeZone.body => TrialMotion.bodyPokeReactions,
  });

  TrialMotion nextIdleAlive() =>
      _draw('idle-alive', TrialMotion.idleAliveReactions);

  TrialMotion _draw(Object key, List<TrialMotion> moves) {
    final bag = _bags.putIfAbsent(key, () => []);
    if (bag.isEmpty) {
      bag.addAll(moves);
      bag.shuffle(_random);
      if (identical(bag.last, _previous[key])) {
        bag.insert(0, bag.removeLast());
      }
    }
    return _previous[key] = bag.removeLast();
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
