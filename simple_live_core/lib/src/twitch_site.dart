import 'package:dio/dio.dart';
import '../simple_live_core.dart';
import 'danmaku/twitch_danmaku.dart';

/// Public Twitch directory and live HLS; no account credentials or chat sending.
class TwitchSite extends LiveSite {
  @override
  String id = 'twitch';
  @override
  String name = 'Twitch';
  static const userAgent = 'Mozilla/5.0 Chrome/131.0.0.0 Safari/537.36';
  final Dio http;
  TwitchSite({Dio? client}) : http = client ?? Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 25),
    sendTimeout: const Duration(seconds: 20),
    headers: {'User-Agent': userAgent},
  ));
  static const _stream = 'title viewersCount previewImageURL(width:640,height:360)';
  static const _user = 'login displayName profileImageURL(width:150) stream { $_stream }';

  Future<dynamic> _query(String query, [Map<String, dynamic>? variables]) async {
    final response = await http.post('https://gql.twitch.tv/gql',
      data: {'query': query, 'variables': variables},
      options: Options(headers: {'Client-ID': 'kimne78kx3ncx6brgo4mv6wki5h1ko'}));
    final data = response.data;
    if (data is! Map || data['data'] == null || (data['errors'] as List? ?? []).isNotEmpty) {
      throw StateError('Twitch 接口不可用，请检查网络或稍后重试');
    }
    return data['data'];
  }

  static String normalizeChannel(String input) {
    var channel = input.trim();
    if (channel.startsWith('twitch.tv/') || channel.startsWith('www.twitch.tv/')) channel = 'https://$channel';
    final uri = Uri.tryParse(channel);
    if (uri != null && uri.hasScheme) {
      if (!['http', 'https'].contains(uri.scheme) ||
          !(uri.host == 'twitch.tv' || uri.host.endsWith('.twitch.tv'))) {
        throw const FormatException('请输入 Twitch 频道链接');
      }
      channel = uri.path.replaceAll(RegExp(r'^/|/$'), '');
    }
    channel = channel.toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{1,25}$').hasMatch(channel) ||
        ['directory', 'videos', 'settings', 'downloads', 'search'].contains(channel)) {
      throw const FormatException('请输入 Twitch 频道名或频道链接');
    }
    return channel;
  }

  @override
  LiveDanmaku getDanmaku() => TwitchDanmaku();
  @override
  Future<List<LiveCategory>> getCategores() async {
    final data = await _query('{ games(first:100) { edges { node { id name boxArtURL(width:285,height:380) } } } }');
    return [LiveCategory(id: id, name: '热门分类', children: [
      for (final edge in data['games']['edges']) LiveSubCategory(
        id: edge['node']['id'], name: edge['node']['name'],
        pic: edge['node']['boxArtURL'], parentId: id)
    ])];
  }

  LiveRoomItem _room(dynamic user, dynamic stream) => LiveRoomItem(
    roomId: user['login'], userName: user['displayName'] ?? user['login'],
    title: stream?['title'] ?? '未开播', online: stream?['viewersCount'] ?? 0,
    cover: stream?['previewImageURL'] ?? user['profileImageURL'] ?? '');

  Future<List<dynamic>> _search(String term) async {
    if (term.contains('twitch.tv/')) term = normalizeChannel(term);
    final data = await _query('query(\$term:String!) { searchFor(userQuery:\$term,platform:"web") { channels { edges { item { ... on User { $_user } } } } } }', {'term': term});
    return [for (final e in data['searchFor']['channels']['edges']) if(e['item']?['login'] != null) e['item']];
  }
  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async =>
    LiveSearchRoomResult(hasMore: false, items: page > 1 ? [] : [
      for (final u in await _search(keyword)) _room(u, u['stream'])]);
  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async =>
    LiveSearchAnchorResult(hasMore: false, items: page > 1 ? [] : [
      for (final u in await _search(keyword)) LiveAnchorItem(roomId: u['login'],
        avatar: u['profileImageURL'] ?? '', userName: u['displayName'] ?? u['login'], liveStatus: u['stream'] != null)]);
  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) => _streams(null, page);
  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) => _streams(category.id, page);
  Future<LiveCategoryResult> _streams(String? game, int page) async {
    if (page > 1) return LiveCategoryResult(hasMore: false, items: []);
    const selection = 'streams(first:30) { edges { node { $_stream broadcaster { login displayName profileImageURL(width:150) } } } }';
    final data = await _query(game == null ? '{ $selection }' :
      'query(\$game:ID!) { game(id:\$game) { $selection } }', game == null ? null : {'game': game});
    final edges = (game == null ? data['streams'] : data['game']?['streams'])?['edges'] ?? [];
    return LiveCategoryResult(hasMore: false, items: [for(final e in edges) _room(e['node']['broadcaster'], e['node'])]);
  }
  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    final channel = normalizeChannel(roomId);
    final data = await _query('query(\$login:String!) { user(login:\$login) { $_user description broadcastSettings { title } } }', {'login': channel});
    final u = data['user'];
    if (u == null) throw StateError('Twitch 频道不存在');
    final item = _room(u, u['stream']);
    return LiveRoomDetail(roomId: channel, title: u['stream']?['title'] ?? u['broadcastSettings']?['title'] ?? '未开播',
      cover: item.cover, userName: item.userName, userAvatar: u['profileImageURL'] ?? '', online: item.online,
      status: u['stream'] != null, introduction: u['description'], data: channel,
      danmakuData: channel, url: 'https://www.twitch.tv/$channel');
  }
  @override
  Future<bool> getLiveStatus({required String roomId}) async => (await getRoomDetail(roomId: roomId)).status;
  @override
  Future<List<LivePlayQuality>> getPlayQualites({required LiveRoomDetail detail}) async {
    if (!detail.status) return [];
    final channel = normalizeChannel(detail.roomId);
    final data = await _query('query(\$login:String!) { streamPlaybackAccessToken(channelName:\$login,params:{platform:"web",playerBackend:"mediaplayer",playerType:"site"}) { value signature } }', {'login': channel});
    final token = data['streamPlaybackAccessToken'];
    if (token?['signature'] == null) throw StateError('频道未提供播放凭据，可能需要登录或订阅');
    final uri = Uri.https('usher.ttvnw.net', '/api/v2/channel/hls/$channel.m3u8', {
      'allow_source': 'true', 'allow_audio_only': 'true', 'playlist_include_framerate': 'true',
      'player': 'twitchweb', 'sig': token['signature'], 'token': token['value']});
    final response = await http.get<String>(uri.toString(), options: Options(responseType: ResponseType.plain));
    return parsePlaylist(response.data ?? '', uri);
  }
  static List<LivePlayQuality> parsePlaylist(String text, Uri base) {
    if (!text.trimLeft().startsWith('#EXTM3U')) throw const FormatException('Twitch 播放列表格式无效');
    final result = <LivePlayQuality>[];
    String? pending;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-STREAM-INF:')) {pending = line; continue;}
      if (pending == null || line.isEmpty || line.startsWith('#')) continue;
      final height = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(pending)?.group(1);
      final fps = double.tryParse(RegExp(r'FRAME-RATE=([\d.]+)').firstMatch(pending)?.group(1) ?? '') ?? 0;
      var label = height == null ? '仅音频' : '${height}p${fps > 30 ? "60" : ""}';
      if (pending.contains('VIDEO="chunked"')) label += '（原画）';
      final url = base.resolve(line);
      if (!['https', 'http'].contains(url.scheme)) throw const FormatException('不支持的播放地址');
      result.add(LivePlayQuality(quality: label, data: url.toString(), sort: result.length));
      pending = null;
    }
    if (result.isEmpty) throw StateError('Twitch 暂未提供可播放画质');
    return result;
  }
  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async =>
    LivePlayUrl(urls: [quality.data as String], headers: {'User-Agent': userAgent});
}
