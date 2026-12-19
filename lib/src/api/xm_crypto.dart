import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart cryptographic helpers for Ximalaya Web endpoints:
/// - `xm-sign` header generation (AES-128-CBC + IEEE CRC32 + Base62 timestamp)
/// - `www2` `playUrlList` URL decryption (S-box substitution + tail IV XOR +
///   32-byte key XOR)
///
/// Protocol parameters follow open-source community documentation
/// (`DIYgod/RSSHub`, `jerryqx/dsh-ximalaya`).

const String _base62Chars =
    '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

final Uint8List _xmSignKey = Uint8List.fromList(
  utf8.encode('y3hbnr8d4s2ztjbc'), // 16-byte AES-128 key & IV
);

const List<int> _sboxO = <int>[
  183, 174, 108, 16, 131, 159, 250, 5, 239, 110, 193, 202, 153, 137, 251, 176,
  119, 150, 47, 204, 97, 237, 1, 71, 177, 42, 88, 218, 166, 82, 87, 94,
  14, 195, 69, 127, 215, 240, 225, 197, 238, 142, 123, 44, 219, 50, 190, 29,
  181, 186, 169, 98, 139, 185, 152, 13, 141, 76, 6, 157, 200, 132, 182, 49,
  20, 116, 136, 43, 155, 194, 101, 231, 162, 242, 151, 213, 53, 60, 26, 134,
  211, 56, 28, 223, 107, 161, 199, 15, 229, 61, 96, 41, 66, 158, 254, 21,
  165, 253, 103, 89, 3, 168, 40, 246, 81, 95, 58, 31, 172, 78, 99, 45,
  148, 187, 222, 124, 55, 203, 235, 64, 68, 149, 180, 35, 113, 207, 118, 111,
  91, 38, 247, 214, 7, 212, 209, 189, 241, 18, 115, 173, 25, 236, 121, 249,
  75, 57, 216, 10, 175, 112, 234, 164, 70, 206, 198, 255, 140, 230, 12, 32,
  83, 46, 245, 0, 62, 227, 72, 191, 156, 138, 248, 114, 220, 90, 84, 170,
  128, 19, 24, 122, 146, 80, 39, 37, 8, 34, 22, 11, 93, 130, 63, 154,
  244, 160, 144, 79, 23, 133, 92, 54, 102, 210, 65, 67, 27, 196, 201, 106,
  143, 52, 74, 100, 217, 179, 48, 233, 126, 117, 184, 226, 85, 171, 167, 86,
  2, 147, 17, 135, 228, 252, 105, 30, 192, 129, 178, 120, 36, 145, 51, 163,
  77, 205, 73, 4, 188, 125, 232, 33, 243, 109, 224, 104, 208, 221, 59, 9,
];

const List<int> _keyA = <int>[
  204, 53, 135, 197, 39, 73, 58, 160, 79, 24, 12, 83, 180, 250, 101, 60,
  206, 30, 10, 227, 36, 95, 161, 16, 135, 150, 235, 116, 242, 116, 165, 171,
];

/// Encodes a non-negative integer in Base62 padded to 8 characters.
String encodeBase62(int value) {
  var n = value < 0 ? 0 : value;
  final buf = StringBuffer();
  final chars = <String>[];
  do {
    chars.add(_base62Chars[n % 62]);
    n ~/= 62;
  } while (n > 0);
  for (var i = chars.length - 1; i >= 0; i--) {
    buf.write(chars[i]);
  }
  return buf.toString().padLeft(8, '0');
}

/// Computes unsigned IEEE 802.3 CRC32.
int crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= (byte & 0xFF);
    for (var bit = 0; bit < 8; bit++) {
      if ((crc & 1) != 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc = crc >>> 1;
      }
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Generates a fresh `xm-sign` header value.
String generateXmSign({int? nowMs, Random? random}) {
  final rng = random ?? Random.secure();
  final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  String randHex(int length) {
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      buf.write(rng.nextInt(16).toRadixString(16));
    }
    return buf.toString();
  }

  final head = '${randHex(8)}${randHex(4)}${encodeBase62(ts)}0202';
  final checksum = crc32(utf8.encode(head)).toRadixString(16).padLeft(8, '0');
  final payload = Uint8List.fromList(utf8.encode('$head$checksum'));
  final encrypted = aes128CbcEncryptPkcs7(payload, _xmSignKey, _xmSignKey);
  final b64 = base64Url.encode(encrypted).replaceAll('=', '');
  return '&&${b64}_2';
}

/// Decrypts an encrypted `www2` `playUrlList` URL back into a plain CDN URL.
String decryptPlayUrl(String encryptedUrl) {
  if (encryptedUrl.isEmpty) return '';
  final normalized = encryptedUrl.replaceAll('_', '/').replaceAll('-', '+');
  final padLen = (4 - (normalized.length % 4)) % 4;
  final padded = normalized + ('=' * padLen);
  Uint8List raw;
  try {
    raw = base64.decode(padded);
  } on FormatException {
    return '';
  }
  if (raw.length < 16) return encryptedUrl;

  final dataLen = raw.length - 16;
  final out = Uint8List(dataLen);
  final iv = raw.sublist(dataLen);

  for (var i = 0; i < dataLen; i++) {
    out[i] = _sboxO[raw[i]];
  }
  for (var i = 0; i < dataLen; i += 16) {
    final end = min(16, dataLen - i);
    for (var j = 0; j < end; j++) {
      out[i + j] ^= iv[j];
    }
  }
  for (var i = 0; i < dataLen; i += 32) {
    final end = min(32, dataLen - i);
    for (var j = 0; j < end; j++) {
      out[i + j] ^= _keyA[j];
    }
  }
  try {
    return utf8.decode(out);
  } on FormatException {
    return '';
  }
}

// ============================================================================
// Pure-Dart AES-128-CBC (FIPS 197) with PKCS#7 padding.
// ============================================================================

const List<int> _aesSbox = <int>[
  0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
  0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
  0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
  0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
  0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
  0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
  0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
  0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
  0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
  0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
  0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
  0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
  0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
  0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
  0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
  0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
];

const List<int> _rcon = <int>[
  0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
];

int _xtime(int a) => ((a << 1) ^ ((a & 0x80) != 0 ? 0x1b : 0)) & 0xFF;

Uint8List _expandAes128Key(Uint8List key) {
  final w = Uint8List(176);
  w.setRange(0, 16, key);
  for (var i = 4; i < 44; i++) {
    var t0 = w[(i - 1) * 4];
    var t1 = w[(i - 1) * 4 + 1];
    var t2 = w[(i - 1) * 4 + 2];
    var t3 = w[(i - 1) * 4 + 3];
    if (i % 4 == 0) {
      final tmp = t0;
      t0 = _aesSbox[t1] ^ _rcon[i ~/ 4];
      t1 = _aesSbox[t2];
      t2 = _aesSbox[t3];
      t3 = _aesSbox[tmp];
    }
    w[i * 4] = w[(i - 4) * 4] ^ t0;
    w[i * 4 + 1] = w[(i - 4) * 4 + 1] ^ t1;
    w[i * 4 + 2] = w[(i - 4) * 4 + 2] ^ t2;
    w[i * 4 + 3] = w[(i - 4) * 4 + 3] ^ t3;
  }
  return w;
}

void _aes128EncryptBlock(Uint8List state, Uint8List roundKeys) {
  void addRoundKey(int round) {
    final offset = round * 16;
    for (var i = 0; i < 16; i++) {
      state[i] ^= roundKeys[offset + i];
    }
  }

  addRoundKey(0);
  for (var round = 1; round <= 10; round++) {
    // SubBytes
    for (var i = 0; i < 16; i++) {
      state[i] = _aesSbox[state[i]];
    }
    // ShiftRows (column-major state)
    var tmp = state[1];
    state[1] = state[5];
    state[5] = state[9];
    state[9] = state[13];
    state[13] = tmp;

    tmp = state[2];
    state[2] = state[10];
    state[10] = tmp;
    tmp = state[6];
    state[6] = state[14];
    state[14] = tmp;

    tmp = state[15];
    state[15] = state[11];
    state[11] = state[7];
    state[7] = state[3];
    state[3] = tmp;

    // MixColumns (skip on final round)
    if (round < 10) {
      for (var c = 0; c < 4; c++) {
        final i = c * 4;
        final a0 = state[i];
        final a1 = state[i + 1];
        final a2 = state[i + 2];
        final a3 = state[i + 3];
        final t = a0 ^ a1 ^ a2 ^ a3;
        state[i] ^= t ^ _xtime(a0 ^ a1);
        state[i + 1] ^= t ^ _xtime(a1 ^ a2);
        state[i + 2] ^= t ^ _xtime(a2 ^ a3);
        state[i + 3] ^= t ^ _xtime(a3 ^ a0);
      }
    }

    addRoundKey(round);
  }
}

/// Encrypts [plaintext] using AES-128-CBC with PKCS#7 padding.
Uint8List aes128CbcEncryptPkcs7(
  Uint8List plaintext,
  Uint8List key,
  Uint8List iv,
) {
  assert(key.length == 16 && iv.length == 16);
  final pad = 16 - (plaintext.length % 16);
  final total = plaintext.length + pad;
  final out = Uint8List(total);
  final roundKeys = _expandAes128Key(key);
  final prev = Uint8List.fromList(iv);
  final block = Uint8List(16);

  for (var offset = 0; offset < total; offset += 16) {
    for (var j = 0; j < 16; j++) {
      final idx = offset + j;
      final byte = idx < plaintext.length ? plaintext[idx] : pad;
      block[j] = byte ^ prev[j];
    }
    _aes128EncryptBlock(block, roundKeys);
    out.setRange(offset, offset + 16, block);
    prev.setRange(0, 16, block);
  }
  return out;
}
