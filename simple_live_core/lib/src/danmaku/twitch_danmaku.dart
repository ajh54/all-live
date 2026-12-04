import 'dart:async';
import 'dart:io';
import 'dart:math';
import '../interface/live_danmaku.dart';
import '../model/live_message.dart';
import '../twitch_site.dart';

class TwitchDanmaku extends LiveDanmaku {
  WebSocket? _socket;
  Timer? _retry;
  int _generation = 0;
  int _attempt = 0;
  @override
  Future start(dynamic args) async {
    await stop();
    final channel = TwitchSite.normalizeChannel(args.toString());
    _attempt = 0;
    await _connect(channel, _generation);
  }
  Future<void> _connect(String channel, int generation) async {
    if (generation != _generation) return;
    try {
      var abandoned = false;
      final socket = await WebSocket.connect('wss://irc-ws.chat.twitch.tv:443')
          .then((value) {
            if (abandoned || generation != _generation) value.close();
            return value;
          }).timeout(const Duration(seconds: 20), onTimeout: () {
            abandoned = true;
            throw TimeoutException('Twitch IRC connection timed out');
          });
      if (generation != _generation) { await socket.close(); return; }
      _socket = socket;
      socket.pingInterval = const Duration(seconds: 30);
      socket.add('CAP REQ :twitch.tv/tags twitch.tv/commands\r\nNICK justinfan${10000 + Random().nextInt(89999)}\r\nJOIN #$channel\r\n');
      String pending = '';
      socket.listen((data) {
        if (generation != _generation || data is! String) return;
        pending += data;
        if (pending.length > 65536) { socket.close(); return; }
        final lines = pending.split('\r\n');
        pending = lines.removeLast();
        for (final line in lines) {
          if (line.startsWith('PING ')) socket.add('PONG ${line.substring(5)}\r\n');
          if (line.contains(' 001 ')) { _attempt = 0; onReady?.call(); }
          if (line.contains(' RECONNECT')) socket.close();
          final msg = parseMessage(line);
          if (msg != null) onMessage?.call(msg);
        }
      }, onError: (_) { socket.close(); }, onDone: () {
        if (generation != _generation) return;
        onClose?.call('Twitch 弹幕断开，正在重连');
        _schedule(channel, generation);
      });
    } catch (_) {
      if (generation != _generation) return;
      onClose?.call('Twitch 弹幕连接失败，正在重连');
      _schedule(channel, generation);
    }
  }
  void _schedule(String channel, int generation) {
    _retry?.cancel();
    _retry = Timer(Duration(seconds: min(30, 2 << min(_attempt++, 4))), () => _connect(channel, generation));
  }
  static String _unescape(String s) => s.replaceAllMapped(RegExp(r'\\(.)'), (m) =>
    {'s': ' ', ':': ';', 'r': '\r', 'n': '\n', '\\': '\\'}[m[1]] ?? m[1]!);
  static LiveMessage? parseMessage(String line) {
    final match = RegExp(r'(?:^| ):(\w+)![^ ]+ PRIVMSG #[^ ]+ :(.+)$').firstMatch(line);
    if (match == null) return null;
    final tags = <String, String>{};
    if (line.startsWith('@')) {
      for (final tag in line.substring(1, line.indexOf(' ')).split(';')) {
        final eq = tag.indexOf('=');
        if (eq >= 0) tags[tag.substring(0, eq)] = _unescape(tag.substring(eq + 1));
      }
    }
    final color = int.tryParse((tags['color'] ?? '').replaceFirst('#', ''), radix: 16);
    return LiveMessage(type: LiveMessageType.chat, userName: tags['display-name']?.isNotEmpty == true ? tags['display-name']! : match[1]!,
      message: match[2]!.replaceAll('\u0001', '').replaceFirst(RegExp(r'^ACTION '), ''),
      color: color == null ? LiveMessageColor.white : LiveMessageColor((color >> 16) & 255, (color >> 8) & 255, color & 255));
  }
  @override
  Future stop() async {
    _generation++;
    _retry?.cancel();
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }
}
