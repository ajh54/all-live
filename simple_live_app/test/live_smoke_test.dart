import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';

// Network-dependent checks are reported separately from deterministic build gates.
void main() {
  test('Twitch live directory -> room -> HLS playlist', () async {
    final site = TwitchSite();
    final rooms = await site.getRecommendRooms();
    expect(rooms.items, isNotEmpty);
    final room = await site.getRoomDetail(roomId: rooms.items.first.roomId);
    expect(room.status, true);
    final qualities = await site.getPlayQualites(detail: room);
    expect(qualities, isNotEmpty);
    final urls = await site.getPlayUrls(detail: room, quality: qualities.first);
    final response = await Dio(BaseOptions(receiveTimeout: const Duration(seconds:20),
      connectTimeout:const Duration(seconds:20))).get<String>(urls.urls.first,
        options:Options(responseType:ResponseType.plain,headers:urls.headers));
    expect(response.data, contains('#EXTM3U'));
  }, timeout: const Timeout(Duration(seconds:100)));
  test('Huya token and selected live stream URL', () async {
    final site = HuyaSite();
    final rooms = await site.getRecommendRooms();
    expect(rooms.items, isNotEmpty);
    final room = await site.getRoomDetail(roomId:rooms.items.first.roomId);
    final qualities = await site.getPlayQualites(detail:room);
    expect(qualities,isNotEmpty);
    final urls = await site.getPlayUrls(detail:room,quality:qualities.first);
    expect(urls.urls,isNotEmpty);
    expect(Uri.parse(urls.urls.first).queryParameters['wsSecret'],isNotEmpty);
  }, timeout: const Timeout(Duration(seconds:100)));
}
