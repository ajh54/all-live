import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/embedded_json.dart';
import 'package:simple_live_core/src/danmaku/twitch_danmaku.dart';
import 'package:simple_live_app/modules/live_room/recovery_guard.dart';

void main() {
  test('Twitch channel input accepts channel links but rejects foreign hosts', () {
    expect(TwitchSite.normalizeChannel(' https://www.twitch.tv/Jerma985?x=1 '), 'jerma985');
    expect(TwitchSite.normalizeChannel('twitch.tv/ohnepixel'), 'ohnepixel');
    for (final value in ['https://twitch.tv.evil.com/a', 'directory', 'foo/bar', '']) {
      expect(() => TwitchSite.normalizeChannel(value), throwsFormatException);
    }
  });
  test('HLS preserves variant URLs, resolution, frame rate and audio-only', () {
    final values = TwitchSite.parsePlaylist('''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080,FRAME-RATE=59.94,VIDEO="chunked"
source/index.m3u8?token=abc
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720,FRAME-RATE=30
https://cdn.example/720.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=128000
audio/index.m3u8
''', Uri.parse('https://cdn.example/master.m3u8'));
    expect(values.map((v) => v.quality), ['1080p60（原画）', '720p', '仅音频']);
    expect(values.first.data, 'https://cdn.example/source/index.m3u8?token=abc');
    expect(() => TwitchSite.parsePlaylist('<html>403</html>', Uri.parse('https://example.com')), throwsFormatException);
    expect(() => TwitchSite.parsePlaylist('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nfile:///secret', Uri.parse('https://example.com')), throwsFormatException);
  });
  test('Anonymous IRC parses display names, escapes, colors and ignores notices', () {
    final msg = TwitchDanmaku.parseMessage(r'@display-name=Test\sUser;color=#0000FF :test!test@test PRIVMSG #channel :hello 世界');
    expect(msg?.userName, 'Test User');
    expect(msg?.message, 'hello 世界');
    expect(msg?.color.b, 255);
    expect(msg?.color.r, 0);
    expect(TwitchDanmaku.parseMessage('PING :tmi.twitch.tv'), isNull);
  });
  test('Douyin embedded JSON tolerates trailing flight delimiters and braces inside strings', () {
    expect(readEmbeddedObject('{"state":{"title":"a}b","nested":{"ok":true}}}]]')['state']['nested']['ok'], true);
    expect(() => readEmbeddedObject('{"state":'), throwsFormatException);
  });
  test('Retry budget coalesces duplicate errors, caps attempts, invalidates stale work', () {
    final guard = RecoveryGuard();
    final first = guard.begin()!;
    expect(guard.begin(), isNull);
    guard.finish(first);
    guard.finish(guard.begin()!);
    guard.finish(guard.begin()!);
    expect(guard.begin(), isNull);
    guard.reset();
    expect(guard.valid(first), false);
    final second = guard.begin()!;
    guard.finish(first);
    expect(guard.busy, true);
    guard.finish(second);
    guard.healthy();
    expect(guard.attempts, 0);
    guard.close();
    expect(guard.begin(), isNull);
  });
  test('Twitch detail, offline state, search, categories and token refresh use public API contract', () async {
    final requests = <RequestOptions>[];
    final dio = Dio();
    var offline = false;
    var tokenCount = 0;
    final stream = {'title':'Live', 'viewersCount':123, 'previewImageURL':'https://example.com/cover.jpg'};
    Map<String,dynamic> user() => {'login':'tester', 'displayName':'Tester', 'profileImageURL':'https://example.com/a.png', 'stream':offline ? null : stream};
    dio.interceptors.add(InterceptorsWrapper(onRequest: (r,h) {
      requests.add(r);
      if (r.method == 'GET') {
        h.resolve(Response(requestOptions:r, statusCode:200, data:'#EXTM3U\n#EXT-X-STREAM-INF:RESOLUTION=1280x720\nhttps://example.com/live.m3u8'));
        return;
      }
      final q = r.data['query'] as String;
      dynamic data;
      if (q.contains('streamPlaybackAccessToken')) {tokenCount++; data={'streamPlaybackAccessToken':{'signature':'sig$tokenCount','value':jsonEncode({'channel':'tester'})}};}
      else if(q.contains('searchFor')) {data={'searchFor':{'channels':{'edges':[{'item':user()}]}}};}
      else if(q.contains('games(first')) {data={'games':{'edges':[{'node':{'id':'1','name':'Game','boxArtURL':'https://example.com/game.png'}}]}};}
      else if(q.contains('streams(first')) {data={'streams':{'edges':[{'node':{...stream,'broadcaster':user()}}]}};}
      else {data={'user':user()};}
      h.resolve(Response(requestOptions:r,statusCode:200,data:{'data':data}));
    }));
    final site = TwitchSite(client:dio);
    final room=await site.getRoomDetail(roomId:'tester');
    expect(room.status,true);
    expect((await site.getRecommendRooms()).items.single.roomId,'tester');
    expect((await site.getRecommendRooms(page:2)).items,isEmpty);
    expect((await site.searchRooms('tester')).items.single.userName,'Tester');
    expect((await site.searchAnchors('tester')).items.single.liveStatus,true);
    expect((await site.getCategores()).single.children.single.id,'1');
    await site.getPlayQualites(detail:room);
    final q=await site.getPlayQualites(detail:room);
    expect(tokenCount,2);
    expect((await site.getPlayUrls(detail:room,quality:q.first)).urls.single,contains('live.m3u8'));
    expect(requests.first.headers['Client-ID'],isNotEmpty);
    offline=true;
    expect(await site.getLiveStatus(roomId:'tester'),false);
    expect((await site.getPlayQualites(detail:await site.getRoomDetail(roomId:'tester'))),isEmpty);
  });
}
