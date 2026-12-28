import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';

import 'support/app_font.dart';

/// Whether the font maps [code] to a glyph, read from its Unicode `cmap`
/// table (format 4, which covers the basic plane).
bool _hasGlyph(Uint8List bytes, int code) {
  final d = ByteData.sublistView(bytes);
  var cmap = 0;
  for (var i = 0; i < d.getUint16(4); i++) {
    final record = 12 + i * 16;
    if (String.fromCharCodes(bytes, record, record + 4) == 'cmap') {
      cmap = d.getUint32(record + 8);
    }
  }
  for (var i = 0; i < d.getUint16(cmap + 2); i++) {
    final table = cmap + d.getUint32(cmap + 4 + i * 8 + 4);
    if (d.getUint16(table) != 4) continue;
    final segX2 = d.getUint16(table + 6);
    for (var s = 0; s < segX2; s += 2) {
      final end = d.getUint16(table + 14 + s);
      final start = d.getUint16(table + 16 + segX2 + s);
      if (code < start || code > end) continue;
      final delta = d.getInt16(table + 16 + 2 * segX2 + s);
      final rangeAt = table + 16 + 3 * segX2 + s;
      final range = d.getUint16(rangeAt);
      if (range == 0) return (code + delta) & 0xFFFF != 0;
      return d.getUint16(rangeAt + range + 2 * (code - start)) != 0;
    }
  }
  return false;
}

void main() {
  test('every weight has the signs the app writes', () {
    for (final path in fontFiles) {
      final bytes = File(path).readAsBytesSync();
      for (final sign in ['×', '→', '−', '—', '+', '%']) {
        expect(_hasGlyph(bytes, sign.codeUnitAt(0)), isTrue,
            reason: '$sign in $path');
      }
    }
  });

  test('the theme uses the bundled font', () {
    final theme = buildTheme();
    expect(theme.textTheme.bodyMedium!.fontFamily, Tokens.font);
    expect(theme.textTheme.titleLarge!.fontFamily, Tokens.font);
  });
}
