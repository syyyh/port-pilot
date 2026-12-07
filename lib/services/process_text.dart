import 'dart:convert';

/// Windows child processes may emit the active console code page instead of
/// UTF-8. Keep the UI usable when such output contains malformed bytes.
String decodeProcessBytes(List<int> bytes) =>
    const Utf8Decoder(allowMalformed: true).convert(bytes);

Future<List<int>> collectProcessBytes(Stream<List<int>> stream) async {
  final bytes = <int>[];
  await for (final chunk in stream) {
    bytes.addAll(chunk);
  }
  return bytes;
}
