import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expected = {
    'lib/core/snow_eggs/snow_eggs.dart':
        'd1491c2234ab8e620b00d8b55649999424651ea34b72c82261517ca44a607312',
    'lib/core/snow_eggs/door_stage.dart':
        '4fb0b539bc0f1b35f3ad4849dd7f359f12616149b8ead88faf4a30044dd30845',
    'lib/core/snow_eggs/fireworks_stage.dart':
        'd4b882d3febd9ead599e619dc522dd7f19ec53b824dd249092728b96df47b39a',
    'lib/core/snow_eggs/weather_atmosphere_stage.dart':
        'f4921b8a5deafe044d71a43af5c38c79c70d8ebbf30ce366642750ccbec9b61c',
    'lib/core/snow_eggs/src/canvas2d.dart':
        '9786b49e9e2d8cd2516a60e314bf1c827f5ef2e51ba1aea792e48dfdc57d141f',
    'lib/core/snow_eggs/src/engine_base.dart':
        'dbf782aa7afc90299baea4d54af9263f257041800bf2a1e58744999358d958fe',
    'lib/core/snow_eggs/src/js_compat.dart':
        'ce228fe30253849acb07eb40ae2ccfb3fe9f7f8c53370070a7e7f71c6d03b1cf',
    'lib/core/snow_eggs/src/modes/ocean.dart':
        'adc627008b99aa075fd8f25952e9397007db71c7cedebc484112e2fc0db73556',
    'lib/core/snow_eggs/src/modes/rain.dart':
        'f91c96e42d080d1c064b9380d1d4552e2e48a5b4a80edeb81ba9b2ea3c0fd0dd',
    'lib/core/snow_eggs/src/modes/meteor.dart':
        'b29b102dc6b026d69c4a65b28b41d478d82264c73aae3292aa7291d75c67d00d',
    'lib/core/snow_eggs/src/modes/firework.dart':
        'd6ec78cfa4ce7d49f7c8f4347a48d17ad742ea41d2695914b3c86ea037828a16',
    'lib/core/snow_eggs/src/modes/autumn.dart':
        '2319dbcfce28b9048b3b17f578b73ea2f66db3c9b4a9abead8f905b2481dd0c2',
    'lib/core/snow_eggs/src/modes/lantern.dart':
        '2e70f413f8f73fcac3a47ded8ade8854bce199f914c03f85ab8d771ddbfc0ee0',
    'lib/core/snow_eggs/src/modes/bloom.dart':
        '98f998b2cd7c04cc25ea8d0bce682f99251a8c5bd8b45b0dd67118743f77cd9e',
    'lib/core/snow_eggs/src/modes/fish.dart':
        'de7ed759bba8536bcc3759236b5f50fa90303e7b8f931b3dd42390fc34963e75',
    'lib/core/snow_eggs/src/modes/puppy.dart':
        '740df7a170cf6496dd12daad079142c8e0fd2a53e8fa3a824c1c3ab8f4fe0d0b',
    'lib/core/snow_eggs/src/modes/door.dart':
        '89f4bd4d3239caaf596e70ec716d51b32aebc11f74e0a0baa3018772c76fabcc',
    'lib/features/auth/door_login_stage.dart':
        'cad4e8262212d9f71af418afc293dafec0796959753e9b5284f21934abc8bf4f',
    'lib/features/lesson/presentation/weather_atmosphere.dart':
        '685447bcea72e357d1eac572ab95a57f1c868b15e831786756e6d8f660e4ef98',
    'lib/features/lesson/presentation/lesson_fireworks.dart':
        'c4c8765571dcfde37616eccc73ac5a37e5ca1635657b01e91c22fc54b1a03b56',
  };

  for (final entry in expected.entries) {
    test('V44 delivery preserves ${entry.key} byte for byte', () async {
      final bytes = await File(entry.key).readAsBytes();
      expect(sha256.convert(bytes).toString(), entry.value);
    });
  }
}
