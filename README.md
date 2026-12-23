# 家里控制台（iOS / iPadOS）

用 SwiftUI 写的家庭机房控制台：NAS、软路由、Mac、显卡电脑、扫地机、DNS、流量、后台任务，一个 App 看完。支持 iPhone、iPad 和折叠屏 iPhone，深色浅色、特大字都能用。

![截图](docs/screenshots.jpg)

*截图里全是 `tools/demo.py` 编的数据。*

## 先说清楚

**这只是客户端。** 数据要由你自己的控制台提供，App 按固定的接口去读。接口没有单独的文档，`tools/demo.py` 就是参考：它把每个接口都用假数据实现了一遍，照着返回就行。字段缺了或类型不对，App 会显示「—」，不会崩。

界面目前只有中文。

## 跑起来看看

要 Xcode 27、[XcodeGen](https://github.com/yonaskolb/XcodeGen) 和 Python 3.8 以上。

```bash
python3 -I tools/demo.py          # 假控制台，开在 127.0.0.1:8095
xcodegen generate
open HomeConsole.xcodeproj        # 选个模拟器，运行
```

## 换成自己家的

```bash
mkdir -p Private
cp Config/Home.example.json Private/Home.json
```

`Private/` 不进仓库，编译时有就带上。没有自带图标的应用可以填 `symbol`（系统图标名），或把图标放到 `Private/icons/app-<id>@3x.png`。`Home.json` 里主要是这几样：

| 字段 | 是什么 |
| --- | --- |
| `routes` | 连回家的三条路：`lan` 家里局域网、`tailscale`、`outside` 公网域名。App 从上往下试，用第一条通的；不用的可以删掉 |
| `gated` | 有登录页挡着的域名，不会拿去填给别的 App |
| `paths` | 你的接口名和 App 里的不一样时，在这里对上，比如 `{"api/x/gpu": "api/x/mypc"}` |
| `apps` | 首页上的应用卡片 |
| `sites` | 侧栏里的页面。`id` 是网页版的 `#id`，`native` 指定用哪种原生页 |
| `second` | 第二个家叫什么；没有就删掉，相关的格子会一起消失 |
| `monitor` | 监控大盘画哪些线 |

真机运行再建一个 `Private/Local.xcconfig`，填自己的 `APP_BUNDLE_ID` 和 `DEVELOPMENT_TEAM`，可填的项见 `Config/App.xcconfig`。上传 TestFlight 用 `tools/testflight.sh`。

## 连接和安全

- 局域网和 Tailscale 地址段允许走 http，公网一律要 https。
- `outside` 按 Cloudflare Access 来做：登录走系统登录窗口，凭据只存在本机。控制台要有一个 `/app-login` 页，登录后跳到 `kchome://login?token=<CF_Authorization>`。
- 会让机器动的操作（扫地机）都先问一遍，而且只发给 `outside` 那个地址。**谁能操作由服务器决定**，App 不做权限判断。
- `kchome://page/<id>` 可以从快捷指令或别的 App 直接打开某一页，只能看，不会触发操作。

## 测试

```bash
python3 -I tools/demo.py &
xcodebuild test -project HomeConsole.xcodeproj -scheme HomeConsole \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:HomeConsoleTests -only-testing:HomeConsoleUITests/NativeTests
```

`StateTests` 测断网、没登录、接口返回乱七八糟的内容，要另开 `tools/mock.py`，用法写在文件开头。

## 许可

代码是 MIT。应用图标来自 [dashboard-icons](https://github.com/homarr-labs/dashboard-icons)（Apache-2.0），各图标的商标属于各自的所有者。本项目和 Jellyfin、Unraid、Tailscale、石头科技等没有关系。
