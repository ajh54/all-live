import 'dart:convert';

/// Read one object from React flight data, ignoring trailing array delimiters.
Map<String, dynamic> readEmbeddedObject(String text) {
  final start = text.indexOf('{');
  if (start < 0) throw const FormatException('未找到直播间数据');
  var depth = 0;
  var quoted = false;
  var escaped = false;
  for (var i = start; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (escaped) { escaped = false; } else if (c == '\\') { escaped = true; } else if (c == '"') { quoted = false; }
    } else if (c == '"') {
      quoted = true;
    } else if (c == '{') {
      depth++;
    } else if (c == '}' && --depth == 0) {
      return jsonDecode(text.substring(start, i + 1)) as Map<String, dynamic>;
    }
  }
  throw const FormatException('直播间数据不完整');
}
