import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'authored_tracks.dart';
import 'teaching_math.dart';
import 'intent_motion.dart';
import 'trial_motion.dart';
import 'trial_micro_motion.dart';

// Mirror the authored Three.js XYZ rotations into Scene's left-handed basis.
vm.Quaternion authoredRotation(double x, double y, double z) {
  final c1 = math.cos(x / 2),
      c2 = math.cos(y / 2),
      c3 = math.cos(z / 2),
      s1 = math.sin(x / 2),
      s2 = math.sin(y / 2),
      s3 = math.sin(z / 2);
  return vm.Quaternion(
    -(s1 * c2 * c3 + c1 * s2 * s3),
    -(c1 * s2 * c3 - s1 * c2 * s3),
    c1 * c2 * s3 + s1 * s2 * c3,
    c1 * c2 * c3 - s1 * s2 * s3,
  );
}

vm.Quaternion lerpRotation(vm.Quaternion a, vm.Quaternion b, double t) {
  final sign = a.dot(b) < 0 ? -1.0 : 1.0;
  return vm.Quaternion(
    a.x + (b.x * sign - a.x) * t,
    a.y + (b.y * sign - a.y) * t,
    a.z + (b.z * sign - a.z) * t,
    a.w + (b.w * sign - a.w) * t,
  )..normalize();
}

List<Node> descendants(Node root) => [
  root,
  for (final child in root.children) ...descendants(child),
];

// Quaternion.rotated in vector_math applies the inverse rotation. Positions
// attached to a joint must use the same active matrix as Node.localTransform.
vm.Vector3 rotateAttachedVector(vm.Quaternion rotation, vm.Vector3 vector) =>
    rotation.asRotationMatrix().transform(vector.clone());

/// Runs on every scene prepass, before the model's animation player. A paint
/// requested by GPU completion can occur without a new SceneView ticker tick.
class RestoreSecondaryMotion extends Component {
  RestoreSecondaryMotion(this.motion);
  final SecondaryMotion motion;
  @override
  void tick(double deltaSeconds) => motion.restore();
}

class BonePose {
  BonePose(this.node) : p = node.position, q = node.rotation, s = node.scale;
  final Node node;
  vm.Vector3 p, s;
  vm.Quaternion q;
  void capture() {
    p = node.position;
    q = node.rotation;
    s = node.scale;
  }

  void restore() {
    node.position = p;
    node.rotation = q;
    node.scale = s;
  }
}

class Spring {
  double value = 0, velocity = 0;
  double step(
    double drive,
    double dt, {
    double frequency = 10,
    double damping = .72,
    double limit = .075,
  }) {
    final steps = math.max(1, (math.min(dt, .1) * 120).ceil()),
        h = math.min(dt, .1) / steps;
    for (var i = 0; i < steps; i++) {
      velocity +=
          (-frequency * frequency * value -
              2 * damping * frequency * velocity +
              drive) *
          h;
      value += velocity * h;
      if (value.abs() > limit) {
        value = value.sign * limit;
        velocity *= .25;
      }
    }
    return value;
  }
}

class HairRecord extends BonePose {
  HairRecord(super.node, this.parentName);
  final String? parentName;
  final x = Spring(), y = Spring(), z = Spring();
  bool done = false;
  vm.Matrix4 base = vm.Matrix4.identity(),
      inverse = vm.Matrix4.identity(),
      delta = vm.Matrix4.identity();
}

({double headYaw, double bodyYaw, double gaze}) trialSpatialMotion(double x) {
  final follow = x.clamp(-1.0, 1.0);
  return (headYaw: -follow * .24, bodyYaw: -follow * .14, gaze: -follow * .38);
}

class SecondaryMotion {
  SecondaryMotion(
    this.model,
    Map<String, dynamic> rig, {
    this.centeredTrial = false,
    this.trialRestPose = true,
  }) : yaw = centeredTrial ? 0 : .30 {
    final nodes = descendants(model),
        byName = {for (final n in nodes) n.name: n};
    head = byName[rig['head']];
    chest = byName['DEF-Spine4'];
    eyes = [
      for (final name in rig['eyes'] as List)
        if (byName[name] != null) byName[name]!,
    ];
    final parts = {
      rig['head'],
      ...(rig['eyes'] as List),
      for (final h in rig['hair'] as List) h['name'],
    };
    headParts = [
      for (final node in nodes)
        if (parts.contains(node.name)) BonePose(node),
    ];
    chestJoints = [
      for (final n in nodes)
        if (parts.contains(n.name) ||
            RegExp(
              r'^DEF-(Spine4$|Neck|Shoulder\.|UpperArm_|Forearm_|Wrist\.|Finger)',
            ).hasMatch(n.name))
          n,
    ];
    for (final item in rig['hair'] as List) {
      final node = byName[item['name']];
      if (node != null) {
        hair[node.name] = HairRecord(node, item['parent'] as String?);
      }
    }
    if (head != null) {
      final inverse = vm.Matrix4.inverted(head!.localTransform);
      for (final node in [
        ...eyes,
        if (hair['MSTR-Hair'] != null) hair['MSTR-Hair']!.node,
      ]) {
        headAnchors[node] = inverse.transform3(node.position.clone());
      }
      for (final eye in eyes) {
        eyeBindRotations[eye] = head!.rotation.conjugated() * eye.rotation;
      }
    }
    for (final side in ['L', 'R']) {
      final elbow = byName['DEF-Forearm_1.$side'];
      if (elbow != null) {
        arms.add((
          side: side,
          elbow: elbow,
          upper: byName['DEF-UpperArm_1.$side'],
          wrist: byName['DEF-Wrist.$side'],
          upperJoints: [
            for (final n in nodes)
              if (n.name.endsWith('.$side') &&
                  RegExp(r'^DEF-(UpperArm_|Forearm_|Wrist\.|Finger)')
                      .hasMatch(n.name))
                n,
          ],
          handJoints: [
            for (final n in nodes)
              if (n.name.endsWith('.$side') &&
                  RegExp(r'^DEF-(Wrist\.|Finger)').hasMatch(n.name))
                n,
          ],
          records: [
            for (final n in nodes)
              if (n.name.endsWith(side) &&
                  RegExp(r'^DEF-(Forearm_|Wrist|Finger)').hasMatch(n.name))
                BonePose(n),
          ],
        ));
      }
    }
    smoothed = [
      for (final n in nodes)
        if (n.mesh == null &&
            n != model &&
            (n == head || !parts.contains(n.name)))
          BonePose(n),
    ];
  }
  final Node model;
  final bool centeredTrial;
  final bool trialRestPose;
  late final _micro = TrialMicroMotion();
  final _poseRandom = math.Random();
  late double _nextRestTurn = 25 + 15 * _poseRandom.nextDouble();
  double _restSide = 1, _restTurnStarted = -2;
  Node? head, chest;
  late final List<Node> chestJoints;
  late List<Node> eyes;
  late List<BonePose> headParts, smoothed;
  final hair = <String, HairRecord>{};
  final headAnchors = <Node, vm.Vector3>{};
  final eyeBindRotations = <Node, vm.Quaternion>{};
  final arms =
      <
        ({
          String side,
          Node elbow,
          Node? upper,
          Node? wrist,
          List<Node> upperJoints,
          List<Node> handJoints,
          List<BonePose> records,
        })
      >[];
  final saved = <Node, BonePose>{};
  vm.Quaternion? lastHeadWorld;
  double time = 0,
      yaw,
      headYaw = 0,
      roll = 0,
      pitch = 0,
      gaze = 0,
      hairPeak = 0;
  final face = <String, double>{},
      affect = <String, double>{},
      armAmount = <String, double>{};
  bool smoothingStarted = false;
  void restore() {
    for (final p in saved.values) {
      p.restore();
    }
    saved.clear();
  }

  void remember(Node n) {
    saved.putIfAbsent(n, () => BonePose(n));
  }

  void _turnJoint(Node node, vm.Vector3 pivot, vm.Quaternion rotation) {
    remember(node);
    node.position =
        rotateAttachedVector(rotation, node.position - pivot) + pivot;
    node.rotation = rotation * node.rotation;
  }

  void update(
    double dt,
    Map<String, double> w, {
    bool speaking = false,
    bool engaged = false,
    bool emoting = false,
    String phase = 'idle',
    double? storyTime,
    double stageElapsed = 0,
    double reactionNod = 0,
    TrialPose? trialPose,
    bool pokeMotion = false,
    double boardAttention = 0,
    double spatialFollow = 0,
  }) {
    final follow = trialSpatialMotion(spatialFollow);
    final authoredHeadInverse = head == null
        ? null
        : vm.Matrix4.inverted(head!.localTransform);
    for (final p in smoothed) {
      if (smoothingStarted) {
        final blend = 1 - math.exp(-dt * 18);
        p.p = p.p + (p.node.position - p.p) * blend;
        p.q = lerpRotation(p.q, p.node.rotation, blend);
        p.s = p.s + (p.node.scale - p.s) * blend;
        p.restore();
      } else {
        p.capture();
      }
    }
    // These imported joints are siblings with model-space transforms. Smooth
    // the head once and carry its attached joints by that same rigid delta;
    // independent position lerps cut different chords through a head turn.
    if (smoothingStarted && authoredHeadInverse != null) {
      final delta = head!.localTransform * authoredHeadInverse;
      for (final part in headParts) {
        if (part.node == head) continue;
        final matrix = delta * part.node.localTransform;
        final position = vm.Vector3.zero(), scale = vm.Vector3.zero();
        final rotation = vm.Quaternion.identity();
        matrix.decompose(position, rotation, scale);
        part.node.position = position;
        part.node.rotation = rotation;
        part.node.scale = scale;
      }
    }
    smoothingStarted = true;
    // Baked sibling translations are interpolated linearly while the head
    // rotates on a quaternion arc. Keep rigid eye centers and the scalp root
    // on their bind anchors even between authored keys. Hair tips still bend.
    if (head != null) {
      final transform = head!.localTransform;
      for (final eye in eyes) {
        eye.position = transform.transform3(headAnchors[eye]!.clone());
      }
      final root = hair['MSTR-Hair']?.node;
      if (root != null) {
        final shift =
            transform.transform3(headAnchors[root]!.clone()) - root.position;
        for (final record in hair.values) {
          record.node.position = record.node.position + shift;
        }
      }
    }
    time += dt;
    final t = ((storyTime ?? time) % 18 + 18) % 18,
        gain = engaged || storyTime != null ? 1.0 : .60;
    double track(String name, double at) => curve(actingTracks[name], at);
    final listening = ['listen', 'choice', 'recall'].contains(phase);
    final intent = teachingIntent(
      phase,
      stageElapsed,
      engaged: engaged,
      speaking: speaking,
      centeredTrial: centeredTrial,
    );
    final spin = storyTime == null
        ? 0.0
        : curve([
            [0, 0],
            [14, 0],
            [14.6, -.18],
            [15.2, 0],
            [18.8, math.pi * 2],
            [24, math.pi * 2],
          ], storyTime);
    var trialRestYaw = 0.0;
    if (centeredTrial && trialRestPose && storyTime == null) {
      if (time >= _nextRestTurn) {
        _restSide = -_restSide;
        _restTurnStarted = time;
        _nextRestTurn = time + 25 + 15 * _poseRandom.nextDouble();
      }
      final p = ((time - _restTurnStarted) / 1.6).clamp(0.0, 1.0);
      final side = _restSide * (2 * p * p * (3 - 2 * p) - 1);
      trialRestYaw = side * (listening ? .19 : .23);
    }
    final liveTrial = centeredTrial && storyTime == null;
    final mutePose = emoting && !liveTrial;
    final muteIntent = emoting && liveTrial;
    final breath = liveTrial ? math.sin(time * 1.35) : 0.0;
    double drift(double offset) =>
        .68 * math.sin(time * .19 * 2 * math.pi + offset) +
        .32 * math.sin(time * .37 * 2 * math.pi + offset * 2);
    final weightShift = (trialPose?.weightYaw ?? 0) * _restSide;
    final bodyIntent = muteIntent ? 0 : intent.body + follow.bodyYaw;
    final headIntent = muteIntent
        ? 0
        : intent.head +
              follow.headYaw * (1 - boardAttention * .80) +
              boardAttention * .16;
    var bodyTarget = storyTime != null
        ? track('turn', math.max(0, t - .10)) * .35
        : (bodyIntent + trialRestYaw + weightShift).clamp(-.38, .38);
    if (mutePose) bodyTarget = centeredTrial ? 0 : .04;
    bodyTarget += spin;
    yaw +=
        math.atan2(math.sin(bodyTarget - yaw), math.cos(bodyTarget - yaw)) *
        (1 - math.exp(-dt * 11));
    final desiredHeadYaw = mutePose
        ? 0
        : storyTime != null
        ? (track('turn', t) - .30) * .20
        : (headIntent +
                  (trialPose?.headYaw ?? 0) -
                  trialRestYaw * .18 +
                  (liveTrial ? drift(.50) * .048 : 0))
              .clamp(-.55, .55);
    if (liveTrial) {
      _micro.update(
        dt,
        speaking: speaking,
        listening: listening,
        yawDelta: desiredHeadYaw - headYaw,
      );
    }
    headYaw = damp(headYaw, desiredHeadYaw.toDouble(), 20, dt);
    roll = damp(
      roll,
      mutePose
          ? 0
          : storyTime != null
          ? track('lean', t) * .5
          : (muteIntent ? 0 : intent.roll) +
                (trialPose?.headRoll ?? 0) +
                (liveTrial ? drift(1.75) * .030 : 0),
      18,
      dt,
    );
    pitch = damp(
      pitch,
      mutePose
          ? 0
          : storyTime != null
          ? track('nod', t)
          : (muteIntent ? 0 : intent.pitch) +
                reactionNod +
                (trialPose?.headPitch ?? 0) +
                (liveTrial ? drift(3.40) * .025 : 0),
      24,
      dt,
    );
    // Keep the widened head gesture distinct from the shoulder silhouette.
    final bodyRoll = trialPose == null
        ? roll * .32
        : (roll * .22).clamp(-.04, .04);
    model.rotation = authoredRotation(
      0,
      yaw,
      bodyRoll + (trialPose?.bodyRoll ?? 0),
    );
    model.position = vm.Vector3(
      .006 * math.sin(spin),
      (liveTrial ? .0026 * breath : breathingOffset(time)) -
          .004 * math.pow(math.sin(spin * .5), 2),
      0,
    );
    final chestPitch = (trialPose?.chest ?? 0) + .010 * breath;
    if (chest case final center? when chestPitch.abs() > .0001) {
      final pivot = center.position.clone();
      final q = authoredRotation(chestPitch, 0, 0);
      for (final joint in chestJoints) {
        _turnJoint(joint, pivot, q);
      }
    }
    if (head != null) {
      final pivot = head!.position - vm.Vector3(0, .035, 0),
          q = authoredRotation(pitch, headYaw, roll);
      for (final p in headParts) {
        remember(p.node);
        p.node.position =
            rotateAttachedVector(q, p.node.position - pivot) + pivot;
        p.node.rotation = q * p.node.rotation;
      }
    }
    for (final arm in arms) {
      if (liveTrial && breath > 0) {
        for (final joint in arm.upperJoints) {
          remember(joint);
          joint.position = joint.position + vm.Vector3(0, .002 * breath, 0);
        }
      }
      if (trialPose != null) {
        final left = arm.side == 'L';
        final angles = left ? trialPose.left : trialPose.right;
        final spread = left ? angles.upper + 1.32 : 1.32 - angles.upper;
        if (arm.upper case final shoulder? when spread > .0001) {
          final pivot = shoulder.position.clone();
          final outside = (pivot.x - (chest?.position.x ?? 0)).sign;
          final q = authoredRotation(-spread * .6, 0, spread * outside);
          for (final joint in arm.upperJoints) {
            _turnJoint(joint, pivot, q);
          }
        }
        final flex = angles.forearm + .08;
        if (flex > .0001) {
          final pivot = arm.elbow.position.clone();
          final q = authoredRotation(-flex, 0, flex * (left ? -.09 : .09));
          for (final record in arm.records) {
            _turnJoint(record.node, pivot, q);
          }
        }
        if (arm.wrist case final wrist? when angles.wrist.abs() > .0001) {
          final pivot = wrist.position.clone();
          final q = left
              ? authoredRotation(0, angles.wrist, 0)
              : authoredRotation(0, 0, angles.wrist);
          for (final joint in arm.handJoints) {
            _turnJoint(joint, pivot, q);
          }
        }
        continue;
      }
      final shift = arm.side == 'L' ? 0.30 : 0.0;
      final target = storyTime == null
          ? (emoting
                ? 0.0
                : arm.side == 'L'
                ? intent.left
                : intent.right)
          : curve([
                  [0, 0],
                  [2 + shift, 0],
                  [3.7 + shift, .52],
                  [5.1 + shift, .70],
                  [6.7 + shift, 0],
                  [12, 0],
                  [14, .46],
                  [16, .64],
                  [19, .15],
                  [21, 0],
                  [24, 0],
                ], storyTime) *
                (engaged && !listening && !emoting ? 1 : 0);
      final gesture = armAmount[arm.side] = damp(
        armAmount[arm.side] ?? 0,
        target,
        24,
        dt,
      );
      final pivot = arm.elbow.position,
          q = authoredRotation(
            -gesture,
            0,
            gesture * (arm.side == 'L' ? -.12 : .12),
          );
      for (final p in arm.records) {
        remember(p.node);
        p.node.position =
            rotateAttachedVector(q, p.node.position - pivot) + pivot;
        p.node.rotation = q * p.node.rotation;
      }
    }
    if (!emoting) {
      final a = articulation(w),
          s = storyTime != null ? track('smile', t) * .7 : intent.smile,
          interest = storyTime != null
              ? track('interest', t) * .7
              : intent.interest;
      final desired = {
        'SmileLeft': s * (1 - .78 * a),
        'SmileRight': (s * .82 + .025) * (1 - .78 * a),
        'SmileEyes': .22 + s * .78,
        'BrowLeft': .08 + interest * .47,
        'BrowRight': .04 + interest * .28,
        'Curious': .05 + interest * .25,
        'Attentive': listening ? 0.36 : .10 + interest * .18,
      };
      for (final entry in desired.entries) {
        final target = engaged
            ? (w[entry.key] ?? 0) * .38 + entry.value * .62
            : entry.value;
        face[entry.key] = damp(
          face[entry.key] ?? target,
          target,
          entry.key.startsWith('Brow') ? 24 : 16,
          dt,
        );
        w[entry.key] = face[entry.key]!;
      }
      w['SmileLeft'] = math.min(w['SmileLeft']!, 1 - .78 * a);
      w['SmileRight'] = math.min(w['SmileRight']!, 1 - .78 * a);
      final gazeTarget =
          intent.gaze +
          (trialPose?.gaze ?? 0) -
          (liveTrial ? trialRestYaw * .48 : 0) +
          follow.gaze * (1 - boardAttention * .80) +
          boardAttention * .30;
      gaze = damp(
        gaze,
        storyTime != null
            ? boundedGaze((track('turn', t + .1) - .30) * .4)
            : pokeMotion
            ? gazeTarget.clamp(-.42, .42)
            : boundedGaze(gazeTarget),
        45,
        dt,
      );
      final eyeGaze = gaze + (liveTrial ? _micro.gaze : 0);
      w['GazeRight'] = math.max(0, eyeGaze);
      w['GazeLeft'] = math.max(0, -eyeGaze);
      w['GazeDown'] = liveTrial
          ? .012 + .012 * interest
          : centeredTrial
          ? 0
          : .025 + .025 * interest;
      w['GazeUp'] = 0;
      double pulse(double a, double b, double c, double d) => curve([
        [0, 0],
        [a, 0],
        [b, 1],
        [c, .72],
        [d, 0],
        [18, 0],
      ], t);
      final accents = {
        'curious': storyTime != null ? pulse(2.1, 3.5, 4.5, 6) * .18 : 0.0,
        'confused': storyTime != null ? pulse(5.7, 7, 8, 9.5) * .16 : 0.0,
        'relieved': storyTime != null ? pulse(11, 12.7, 13.4, 15) * .14 : 0.0,
        'happy': storyTime != null ? pulse(13.5, 14.7, 15.3, 17.4) * .14 : 0.0,
      };
      for (final e in accents.entries) {
        affect[e.key] = damp(
          affect[e.key] ?? 0,
          speaking ? 0 : e.value * gain,
          speaking ? 30 : 6,
          dt,
        );
        w['Emotion_${e.key}'] = affect[e.key]! * (1 - a);
        w['EmotionBlink_${e.key}'] = (w['Blink'] ?? 0) * w['Emotion_${e.key}']!;
      }
      for (final start
          in liveTrial ? const <double>[] : const [2.0, 5.6, 9.0, 12.5, 16.6]) {
        final d = t - start;
        if (d >= 0 && d < .23) {
          w['Blink'] = math.max(
            w['Blink'] ?? 0,
            curve([
              [0, 0],
              [.065, 1],
              [.095, 1],
              [.23, 0],
            ], d),
          );
        }
      }
    }
    if (liveTrial) w['Blink'] = math.max(w['Blink'] ?? 0, _micro.blink);
    // Use the same baked gaze corrections on eyes, corners and lids. Rotating
    // the globe separately while moving the lid morphs exposes the inner shell.
    if (head != null) {
      for (final eye in eyes) {
        remember(eye);
        eye.rotation = head!.rotation * eyeBindRotations[eye]!;
      }
    }
    for (final key in ['HeadNod', 'LookLeft', 'LookRight', 'Gesture']) {
      w[key] = 0;
    }
    w['Breathe'] = liveTrial ? .35 * (breath + 1) / 2 : 0;
    _hair(dt);
  }

  void _hair(double dt) {
    if (head == null || dt <= 0) return;
    final world = vm.Quaternion.identity();
    head!.globalTransform.decompose(
      vm.Vector3.zero(),
      world,
      vm.Vector3.zero(),
    );
    final change = lastHeadWorld == null
        ? vm.Quaternion.identity()
        : lastHeadWorld!.conjugated() * world;
    if (change.w < 0) change.scale(-1);
    final angle = 2 * math.acos(math.min(1, change.w)),
        s = math.sqrt(math.max(0, 1 - change.w * change.w));
    final speed = lastHeadWorld != null && s > 1e-6
        ? math.min(6, angle / dt) / s
        : 0.0;
    lastHeadWorld = world;
    for (final r in hair.values) {
      remember(r.node);
      r.capture();
      r.base = vm.Matrix4.compose(r.p, r.q, r.s);
      r.inverse = vm.Matrix4.inverted(r.base);
      r.done = false;
    }
    void solve(HairRecord r) {
      if (r.done) return;
      r.done = true;
      final parent = hair[r.parentName];
      if (parent != null) solve(parent);
      final working = parent == null ? r.base.clone() : parent.delta * r.base;
      final p = vm.Vector3.zero(),
          q = vm.Quaternion.identity(),
          scale = vm.Vector3.all(1);
      working.decompose(p, q, scale);
      final anchored = r.node.name == 'MSTR-Hair',
          tip = RegExp(r'_\d$|2\.').hasMatch(r.node.name),
          frequency = tip ? 8.0 : 11.0,
          gain = tip ? 10.0 : 6.0;
      // Angular velocity is already in Scene coordinates; no second basis flip.
      final ax = r.x.step(
        anchored ? 0 : -change.x * speed * gain,
        dt,
        frequency: frequency,
        limit: tip ? 0.15 : .075,
      );
      final ay = r.y.step(
        anchored ? 0 : -change.y * speed * gain,
        dt,
        frequency: frequency,
        limit: tip ? 0.13 : .065,
      );
      final az = r.z.step(
        anchored ? 0 : -change.z * speed * gain,
        dt,
        frequency: frequency,
        limit: tip ? 0.15 : .075,
      );
      final bend =
          vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), ax) *
          vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), ay) *
          vm.Quaternion.axisAngle(vm.Vector3(0, 0, 1), az);
      r.node.position = p;
      r.node.rotation = bend * q;
      r.node.scale = scale;
      r.delta = r.node.localTransform * r.inverse;
      hairPeak = math.max(
        hairPeak,
        math.max(ax.abs(), math.max(ay.abs(), az.abs())),
      );
    }

    for (final r in hair.values) {
      solve(r);
    }
  }
}
