import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expected = {
    'lib/core/snow_eggs/gallery_page.dart':
        '3b22ba3898bef08d69be4e4009592586cc825e0ec8f3afa9ccce6eaa25e94e24',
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

  const v50 = {
    'lib/core/snow_eggs/snow_eggs.dart':
        '9d8c9bde929567bcb89931d3fa14d017cd9e97405d77b3e6f536d464b2471963',
    'lib/core/snow_eggs/door_stage.dart':
        'f36381f9ec280b9a60b26749a98acfe85635cac2d61c295f84e3976aec815fd7',
    'lib/core/snow_eggs/src/modes/door.dart':
        '21810f410af0b0b99974da8b5dc5f50c0a91babe01c47583b67d9da80aa09189',
    'lib/core/snow_eggs/src/modes/firework.dart':
        '84ea484aabdbe8631a81f2b176307f86cf4ead988d00cfbb6689b832b96c1425',
    'lib/core/avatar/scene/trial_spatial_view.dart':
        'bbdfbdc4653b0b16853cfe9e67dd8f4a81b557cf5f59de2dd60e19388a0840e0',
  };
  for (final entry in v50.entries) {
    test('V50 delivery preserves ${entry.key} byte for byte', () async {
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
        '51b4e7a875cd4f83a75ac11fb880ccb3a11db7ce3b43b2038b84ae420df4bce6',
  };
  for (final entry in studioAndBlink.entries) {
    test('V49 delivery preserves ${entry.key} byte for byte', () async {
      final bytes = await File(entry.key).readAsBytes();
      expect(sha256.convert(bytes).toString(), entry.value);
    });
  }
}
