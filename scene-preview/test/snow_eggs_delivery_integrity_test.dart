import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expected = {
    'lib/core/snow_eggs/snow_eggs.dart':
        '58b942ac194a4d118e3dbea718a172d9942bad0e3270bd925bd784ad10c4c06d',
    'lib/core/snow_eggs/door_stage.dart':
        'fd8b61c942b275ac66ad3de7f3fb3e4bd44412ed0dc78d29a225d90dd910e218',
    'lib/core/snow_eggs/gallery_page.dart':
        '3b22ba3898bef08d69be4e4009592586cc825e0ec8f3afa9ccce6eaa25e94e24',
    'lib/core/snow_eggs/src/modes/door.dart':
        'd18fc9ba6acae8c5724c6ee04cd46ec64545c84d802d7abb0783f81ebeea29a5',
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
    'lib/features/auth/door_login_stage.dart':
        'cad4e8262212d9f71af418afc293dafec0796959753e9b5284f21934abc8bf4f',
    'lib/features/lesson/presentation/weather_atmosphere.dart':
        '685447bcea72e357d1eac572ab95a57f1c868b15e831786756e6d8f660e4ef98',
    'lib/features/lesson/presentation/lesson_fireworks.dart':
        'c4c8765571dcfde37616eccc73ac5a37e5ca1635657b01e91c22fc54b1a03b56',
  };

  for (final entry in expected.entries) {
    test('V46 delivery preserves ${entry.key} byte for byte', () async {
      final bytes = await File(entry.key).readAsBytes();
      expect(sha256.convert(bytes).toString(), entry.value);
    });
  }

  const studioAndBlink = {
    'lib/core/avatar/trial_studio_light.dart':
        'fac4b5e3126807e1d58c941d1df54fa3dd4cb5635543987eed472987bfe55b8c',
    'lib/core/avatar/scene/trial_reaction.dart':
        'a4651f04316849cd4e1ee99694200f54de684443409ba08567205e2ad6fc760e',
    'test/trial_studio_time_and_blink_test.dart':
        'a7fdfc5c968fe33e224ca02747d6a63869ae2fb76da03228fa6d95be41236fda',
  };
  for (final entry in studioAndBlink.entries) {
    test('V49 delivery preserves ${entry.key} byte for byte', () async {
      final bytes = await File(entry.key).readAsBytes();
      expect(sha256.convert(bytes).toString(), entry.value);
    });
  }
}
