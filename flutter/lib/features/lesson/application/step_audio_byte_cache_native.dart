import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Future<bool> stepAudioHashMatches(Uint8List bytes, String expected) async =>
    sha256.convert(bytes).toString() == expected;

Future<Uint8List> cachedStepAudio(
  Uri url,
  Future<bool> Function(Uint8List) verified,
  Future<Uint8List> Function() download,
) async {
  final bytes = await download();
  if (!await verified(bytes)) {
    throw const FormatException('Asset integrity check failed');
  }
  return bytes;
}
