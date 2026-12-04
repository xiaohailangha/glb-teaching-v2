import 'dart:typed_data';

Future<Uint8List> cachedStepAudio(
  Uri url,
  bool Function(Uint8List) verified,
  Future<Uint8List> Function() download,
) => download();
