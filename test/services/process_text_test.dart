import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/services/process_text.dart';

void main() {
  test('malformed external process bytes do not throw UTF-8 errors', () {
    final decoded = decodeProcessBytes(<int>[
      0x7b,
      0x22,
      0x78,
      0x22,
      0x3a,
      0x80,
      0x7d,
    ]);
    expect(decoded, contains('{"x":'));
  });
}
