import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snow_speaks/core/avatar/scene/phonetic_references.dart';
import 'package:snow_speaks/core/avatar/scene/phonetic_pack_revision.dart';
import 'package:snow_speaks/core/avatar/scene/speech_client.dart';
import 'package:snow_speaks/features/lesson/domain/ipa_sounds.dart';

class PackBundle extends CachingAssetBundle {
  bool offline = false;
  int reads = 0;
  String? corrupt;
  @override
  Future<ByteData> load(String key) async {
    reads++;
    if (offline) throw StateError('Network unavailable');
    final bytes = await File(key).readAsBytes();
    if (key.endsWith(corrupt ?? '!')) bytes[bytes.length - 1] ^= 1;
    return ByteData.sublistView(bytes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'all 46 bundled Cambridge sounds survive a new player with no network',
    () async {
      final disk = <String, Uint8List>{};
      final bundle = PackBundle();
      LocalPhoneticReferences player(AssetBundle assets) =>
          LocalPhoneticReferences(
            bundle: assets,
            readCache: (key) async => disk[key],
            writeCache: (key, bytes) async {
              disk[key] = Uint8List.fromList(bytes);
            },
          );
      final online = player(bundle);
      await online.preload();
      expect(disk.length, 47);
      final expected = <String, String>{};
      for (final symbol in ipaSounds.keys) {
        expected[symbol] = (await online.asset(symbol))['sha256'] as String;
      }
      final disconnected = PackBundle()..offline = true;
      final offline = player(disconnected);
      await offline.preload();
      for (final symbol in ipaSounds.keys) {
        final item = await offline.asset(symbol);
        expect(
          sha256
              .convert(base64Decode(item['inlineAudio'] as String))
              .toString(),
          expected[symbol],
        );
        expect(item['referenceRevision'], phoneticPackRevision);
      }
      expect(disconnected.reads, 0);
    },
  );

  test(
    'damaged cache is repaired; damaged packaged audio never plays',
    () async {
      final disk = <String, Uint8List>{};
      LocalPhoneticReferences player(PackBundle bundle) =>
          LocalPhoneticReferences(
            bundle: bundle,
            readCache: (key) async => disk[key],
            writeCache: (key, bytes) async {
              disk[key] = Uint8List.fromList(bytes);
            },
          );
      final expected = await player(PackBundle()).asset('əʊ');
      final key = disk.keys.singleWhere((k) => k.endsWith('/phoneme_ow.wav'));
      disk[key]![100] ^= 1;
      final repaired = await player(PackBundle()).asset('əʊ');
      expect(repaired['sha256'], expected['sha256']);
      disk.remove(key);
      await expectLater(
        player(PackBundle()..corrupt = 'phoneme_ow.wav').asset('əʊ'),
        throwsStateError,
      );
      expect(disk.containsKey(key), false);
    },
  );

  test(
    'legacy phoneme IDs and current local playback use the same packaged bytes',
    () async {
      final speech = SpeechClient();
      for (final entry in ipaSounds.entries) {
        final local = await speech.prepareVerified({
          'kind': 'local-phonetic-reference',
          'symbol': entry.key,
        });
        final legacy = await speech.prepare('phoneme_${entry.value}', {
          'kind': 'phoneme',
          'bundled': true,
          'reference': true,
          'cues': [],
        });
        expect(legacy.bytes, local.bytes, reason: entry.key);
        expect(legacy.path, local.path, reason: entry.key);
      }
      speech.client.close();
    },
  );
}
