import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xmly_gizlet/src/api/xm_client.dart';
import 'package:xmly_gizlet/src/api/xm_crypto.dart';
import 'package:xmly_gizlet/src/models/models.dart';

void main() {
  group('xm_crypto', () {
    test('crc32 matches IEEE 802.3 standard test vector', () {
      expect(crc32(utf8.encode('123456789')), equals(0xCBF43926));
      expect(crc32(const []), equals(0x00000000));
    });

    test('encodeBase62 pads to 8 characters', () {
      expect(encodeBase62(0), equals('00000000'));
      expect(encodeBase62(61), equals('0000000Z'));
      expect(encodeBase62(62), equals('00000010'));
      expect(encodeBase62(1797707066880).length, equals(8));
    });

    test('aes128CbcEncryptPkcs7 matches FIPS-197 block vector', () {
      // FIPS 197 Appendix B:
      // Key: 2b7e151628aed2a6abf7158809cf4f3c
      // Plaintext (16 bytes): 3243f6a8885a308d313198a2e0370734
      // With zero IV, first 16 bytes of CBC ciphertext == ECB block:
      // 3925841d02dc09fbdc118597196a0b32
      Uint8List hex(String s) => Uint8List.fromList([
        for (var i = 0; i < s.length; i += 2)
          int.parse(s.substring(i, i + 2), radix: 16),
      ]);
      final key = hex('2b7e151628aed2a6abf7158809cf4f3c');
      final iv = Uint8List(16);
      final pt = hex('3243f6a8885a308d313198a2e0370734');
      final ct = aes128CbcEncryptPkcs7(pt, key, iv);
      expect(ct.length, equals(32)); // 16-byte block + 16-byte PKCS#7 pad
      final firstBlock = ct
          .sublist(0, 16)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      expect(firstBlock, equals('3925841d02dc09fbdc118597196a0b32'));
    });

    test('generateXmSign produces expected &&..._2 format', () {
      final sign = generateXmSign(nowMs: 1797707066880, random: Random(42));
      expect(sign.startsWith('&&'), isTrue);
      expect(sign.endsWith('_2'), isTrue);
      expect(sign.length, greaterThan(40));
    });

    test('decryptPlayUrl handles empty and malformed input safely', () {
      expect(decryptPlayUrl(''), equals(''));
      expect(decryptPlayUrl('!!!not-base64!!!'), equals(''));
    });
  });

  group('XmClient helpers & formatters', () {
    test('normalizeCoverUrl handles all Ximalaya CDN path variants', () {
      expect(XmClient.normalizeCoverUrl(''), equals(''));
      expect(
        XmClient.normalizeCoverUrl('storages/abc/def.jpeg'),
        equals('https://imagev2.xmcdn.com/storages/abc/def.jpeg'),
      );
      expect(
        XmClient.normalizeCoverUrl('group67/M06/foo.jpg'),
        equals('https://imagev2.xmcdn.com/group67/M06/foo.jpg'),
      );
      expect(
        XmClient.normalizeCoverUrl('//imagev2.xmcdn.com/group84/pic.jpg'),
        equals('https://imagev2.xmcdn.com/group84/pic.jpg'),
      );
      expect(
        XmClient.normalizeCoverUrl(
          'http://imagev2.xmcdn.com/group85/pic.jpg!op_type=3&columns=290',
        ),
        equals('https://imagev2.xmcdn.com/group85/pic.jpg'),
      );
    });

    test('formatPlayCount and formatDuration format cleanly', () {
      expect(formatPlayCount(4773025008, zh: true), equals('47.7亿'));
      expect(formatPlayCount(25052362, zh: true), equals('2505万'));
      expect(formatPlayCount(15200, zh: true), equals('1.5万'));
      expect(formatPlayCount(1500000, zh: false), equals('1.5M'));
      expect(formatDuration(const Duration(minutes: 8, seconds: 5)), equals('08:05'));
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        equals('1:02:03'),
      );
    });
  });
}
