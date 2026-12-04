# 聚合直播安卓定制版 1.12.0

基于 xiaoyaocz/dart_simple_live ba828e6783b176ea5709fcd09f0eb01dfaceeb51，
对照桌面 AllLive 9a7d0f03790b1d1f7256470498af32f52e6f6779 移植。

| 桌面功能 | 安卓实现 |
| --- | --- |
| Twitch 推荐、分类、房间/主播搜索、频道链接 | TwitchSite，公开 GraphQL 接口；匿名目录只展示首屏，与电脑版相同 |
| Twitch 多画质 HLS/音频 | 解析 master playlist，获取新播放凭据；不绕过登录/订阅限制 |
| Twitch 收藏、历史、开播状态、分享 | 接入统一站点表，复用安卓端收藏和历史；升级追加站点 |
| Twitch 只读弹幕 | 匿名 IRC WebSocket，PING/PONG、断线退避重连、离开房间取消旧连接 |
| 抖音本地签名及页面 JSON 修复 | 保留安卓原生 QuickJS 本地签名；搜索也签名；解析单个嵌入 JSON 对象 |
| 虎牙新版 token 和 UID 算法 | 安卓基线已包含 getCdnTokenInfoEx、低 32 位旋转、HYSDK UA |
| 断流/错误恢复 | 重新获取房间、凭据、画质和线路，保留画质偏好，最多三次自动重试；显式平台下播才标记下播 |
| 卡死检测 | 前台播放进度连续 25 秒不动时刷新取流；持续正常播放 60 秒后恢复重试预算 |
| Twitch 缓冲和解码 | 安卓 media_kit/MediaCodec 硬解设置，20 秒读取预缓冲、64MiB 上限；保留用户硬解选择 |

Windows 的 AdaptiveMediaSource 不能在安卓运行，安卓继续使用媒体引擎的硬件解码路径；
不宣称与 Windows 原生管线完全相同，也不宣称未经真机测试的连续播放效果。
其余基础平台、弹幕、收藏、历史、画中画等保留安卓原有实现。
Twitch 需要手机自身能连接 Twitch 的网络；应用不调整系统代理、路由或 TUN。

## 构建与验证

工作流 .github/workflows/build-android-parity.yml 执行接口夹具测试、恢复预算/异步失效测试、
HLS/IRC/嵌入 JSON 测试、静态分析、Release APK 编译、apksigner 验签。
签名沿用用户个人密钥，包名 com.xycz.simple_live，versionCode 11200。
运行 flutter test simple_live_app/test/desktop_parity_test.dart 时应先进入 simple_live_app。

尚需安卓真机验证：各平台实际播放、15 分钟以上持续播放、前后台切换和设备特定硬解行为。
平台 API 可能变动，单元测试不代表所有线上频道可用。

保留上游 GPL-3.0 许可证及 simple_live_core 原有许可证，源代码随构建提供。
