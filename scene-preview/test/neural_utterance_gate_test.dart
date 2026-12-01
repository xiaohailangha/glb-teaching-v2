import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/neural_utterance_gate.dart';

Uint8List frame(int marker) => Uint8List(1024)..fillRange(0, 1024, marker);

void main() {
  test('neural voice preserves 500ms lead including low-energy first consonants', () {
    final gate = NeuralUtteranceGate();
    for (var i = 0; i < 20; i++) gate.add(frame(i), .01);
    expect(gate.add(frame(100), .8), isFalse);
    expect(gate.candidate, isTrue);
    expect(gate.add(frame(101), .8), isTrue);
    // The retained lead is exactly 16000 bytes, not an amplitude-trimmed clip.
    expect(gate.buffered.length, 17024 + 2048);
    expect(gate.buffered[0], 3); // 500ms required history plus one model frame.
    expect(gate.buffered[17023], 19);
    expect(gate.buffered[17024], 100);
  });
  test('one 32ms neural spike is withdrawn and the next word can start', () {
    final gate = NeuralUtteranceGate();
    expect(gate.add(frame(33), .95), isFalse);
    expect(gate.speaking, isFalse);
    gate.add(frame(0), .01);
    gate.add(frame(0), .01);
    expect(gate.candidate, isFalse);
    expect(gate.buffered, isEmpty);
    expect(gate.add(frame(44), .8), isFalse);
    expect(gate.add(frame(45), .8), isTrue);
    expect(gate.buffered, contains(44));
    expect(gate.buffered, contains(45));
    expect(gate.voicedMilliseconds, 64);
  });
  test('a half-second mid-sentence pause and cloud slice2 cannot cut incomplete repeat', () {
    final gate = NeuralUtteranceGate();
    for (var i = 0; i < 7; i++) gate.add(frame(1), .9);
    gate.cloudEnded = true;
    for (var i = 0; i < 16; i++) gate.add(frame(0), .01);
    expect(gate.quietMilliseconds, 512);
    expect(
      gate.ready(fixed: true, target: 'A pen, please.', transcript: 'A pen'),
      isFalse,
    );
    gate.add(frame(2), .8);
    expect(gate.cloudEnded, isFalse);
    for (var i = 0; i < 5; i++) gate.add(frame(0), .01);
    expect(
      gate.ready(
        fixed: true,
        target: 'A pen, please.',
        transcript: 'A pen, please.',
      ),
      isTrue,
    );
  });
  test(
    'open cloud boundaries require real neural quiet beyond a natural 0.5s gap',
    () {
      final gate = NeuralUtteranceGate();
      for (var i = 0; i < 4; i++) gate.add(frame(1), .9);
      gate.cloudEnded = true;
      for (var i = 0; i < 16; i++) gate.add(frame(0), .01);
      expect(
        gate.ready(fixed: false, target: '', transcript: 'Some water'),
        isFalse,
      );
      for (var i = 0; i < 4; i++) gate.add(frame(0), .01);
      expect(
        gate.ready(fixed: false, target: '', transcript: 'Some water'),
        isTrue,
      );
    },
  );
  test(
    'loud background with a low neural probability never starts an utterance',
    () {
      final gate = NeuralUtteranceGate();
      final noise = Uint8List(1024)..fillRange(0, 1024, 127);
      for (var i = 0; i < 150; i++) expect(gate.add(noise, .03), isFalse);
      expect(gate.speaking, isFalse);
      expect(gate.buffered, isEmpty);
    },
  );
  test('complete target matching preserves word order and full coverage', () {
    expect(
      NeuralUtteranceGate.completeTarget('Thank you.', 'THANK YOU!'),
      isTrue,
    );
    expect(
      NeuralUtteranceGate.completeTarget('A pen, please.', 'a pen'),
      isFalse,
    );
    expect(NeuralUtteranceGate.completeTarget('Say say.', 'say'), isFalse);
    expect(
      NeuralUtteranceGate.completeTarget('Thank you.', 'you thank'),
      isFalse,
    );
  });
}
