import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/automatic_reader.dart';
import 'package:snow_speaks/core/avatar/scene/neural_utterance_gate.dart';

void main() {
  test('actual old RMS class vs actual Silero Worker probabilities on identical controlled audio', () {
    const directory = 'test/fixtures/content/trial-capture';
    final fixtures = jsonDecode(
      File('$directory/neural-probabilities.json').readAsStringSync(),
    ) as Map;
    final results = <Map<String, dynamic>>[];
    for (final row in (fixtures['cases'] as List).cast<Map>()) {
      final wav = File('$directory/${row['file']}').readAsBytesSync();
      expect(sha256.convert(wav).toString(), row['fixtureSha256']);
      final pcm = Uint8List.sublistView(wav, 44),
          probabilities = (row['probabilities'] as List).cast<num>();
      final processedWav = File('$directory/${row['processedFile']}')
          .readAsBytesSync();
      final processedPcm = Uint8List.sublistView(processedWav, 44);
      expect(
        sha256.convert(processedPcm).toString(),
        row['processedPcmSha256'],
      );
      final target = row['target'] as String;
      final old = UtteranceGate(threshold: .010, preRollBytes: 12800)
        ..pauseBytes = (target.trim().contains(' ') ? 650 : 350) * 32;
      final neural = NeuralUtteranceGate();
      int? oldOnset, newOnset, oldStart, newStart, oldEnd, newEnd;
      bool atPauseCut = false, boundarySent = false;
      for (var i = 0; i < probabilities.length; i++) {
        final frame = Uint8List(1024),
            start = i * 1024,
            end = (start + 1024).clamp(0, pcm.length);
        if (start < pcm.length) frame.setRange(0, end - start, pcm, start);
        final oldVoice = old.voiced;
        final oldClip = old.add(frame);
        if (oldOnset == null && old.voiced > oldVoice) oldOnset = i * 32;
        if (oldClip != null && oldStart == null) {
          oldStart = (i + 1) * 32 - oldClip.length ~/ 32;
          oldEnd = (i + 1) * 32;
        }
        final processedFrame = Uint8List.sublistView(
          processedPcm,
          i * 1024,
          (i + 1) * 1024,
        );
        final onset = neural.add(processedFrame, probabilities[i].toDouble());
        if (onset && newOnset == null) newOnset = i * 32;
        final elapsed = (i + 1) * 32;
        if (row['pauseStartMs'] is num) {
          final pause = (row['pauseStartMs'] as num).toDouble();
          if (!boundarySent && elapsed >= pause + 256) {
            neural.cloudEnded = true;
            boundarySent = true;
          }
        }
        final completed =
            row['targetEndMs'] is num && elapsed >= (row['targetEndMs'] as num);
        final transcript = completed ? target : 'A pen';
        if (newStart == null &&
            neural.ready(fixed: true, target: target, transcript: transcript)) {
          newStart = elapsed - neural.buffered.length ~/ 32;
          newEnd = elapsed;
          if (row['pauseStartMs'] is num &&
              elapsed < (row['targetEndMs'] as num))
            atPauseCut = true;
        }
      }
      final noise = (row['id'] as String).contains('noise');
      final reference = row['firstReferenceSoundMs'] as num?;
      if (noise) {
        expect(newOnset, isNull, reason: row['id'] as String);
      } else {
        expect(newStart, isNotNull, reason: row['id'] as String);
        expect(
          newStart! <= reference!,
          isTrue,
          reason: 'The full initial sound must remain: ${row['id']}',
        );
        expect(atPauseCut, isFalse);
      }
      results.add({
        'id': row['id'],
        'provenance': row['provenance'],
        'humanRecording': false,
        'firstReferenceSoundMs': reference,
        'old': {
          'algorithm': 'actual UtteranceGate RMS .010 / 400ms history / 350-or-650ms endpoint',
          'firstDetectedMs': oldOnset,
          'capturedStartMs': oldStart,
          'capturedEndMs': oldEnd,
          'firstSoundCovered': reference == null
              ? null
              : oldStart != null && oldStart <= reference,
          'noiseOnset': noise && oldOnset != null,
        },
        'new': {
          'algorithm': 'same original input, bounded 8x smooth AGC, actual Silero Worker probabilities .4/.35 / 500ms history plus32ms frame margin / cloud-or-complete-target endpoint',
          'firstDetectedMs': newOnset,
          'capturedStartMs': newStart,
          'capturedEndMs': newEnd,
          'firstSoundCovered': reference == null
              ? null
              : newStart != null && newStart <= reference,
          'noiseOnset': noise && newOnset != null,
          'halfSecondPauseCut': atPauseCut,
        },
      });
    }
    final output = File('../work/trial-capture-before-after.json');
    output.parent.createSync(recursive: true);
    output.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({'passed': true, 'scope': 'Actual old Dart RMS detector, actual browser Silero probabilities; controlled cached TTS/noise only', 'cloudTiming': 'Controlled ASR timing from accepted SOE word alignment; actual WS cloud protocol is tested separately', 'humanRecordingCount': 0, 'realPhoneAcceptance': false, 'results': results})}\n',
    );
  });
}
