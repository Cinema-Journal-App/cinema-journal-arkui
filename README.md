<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/AppIcon-Dark.png">
    <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/AppIcon.png" width="76" alt="影见">
  </picture>
</p>
<h1 align="center">影见 · Cinema Journal for HarmonyOS NEXT</h1>
<p align="center"><em>A personal cinema journal built with ArkTS and ArkUI.</em></p>
<p align="center">
  <a href="https://beetya.ng/cinemajournal">官网</a> ·
  <a href="https://github.com/Cinema-Journal-App">全平台</a> ·
  <a href="https://github.com/Cinema-Journal-App/cinema-journal-core">共享核心</a> ·
  <a href="docs/development.md">开发与测试</a> ·
  <a href="https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.7/harmony-device.md">真机复测</a>
</p>

打开观影地图，选一座城市，找回在那里看过的电影。影见使用 ArkUI 原生界面，适配手机、折叠屏和平板。片库从空白开始，第一场只填片名也能保存。

<p align="center">
  <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/harmony-wall.webp" width="29%" alt="按时间排列的海报墙，有《银河漫游》《雾港来信》和《夏日终曲》">
  &nbsp;
  <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/harmony-detail.webp" width="29%" alt="《雾港来信》上海场的海报和票根，记录了影院、座位和观后感">
  &nbsp;
  <img src="https://raw.githubusercontent.com/Cinema-Journal-App/.github/main/profile/images/harmony-screening.webp" width="29%" alt="放映模式里居中的《夏日终曲》海报和两侧相邻场次的海报">
</p>
<p align="center"><sub>海报墙　 /　 场次详情　 /　 放映模式</sub></p>

- **收票**　从相册、相机、粘贴或系统分享接收图片。Scan Kit 定位票码，Core Vision Kit 识别文字，保存前可以逐项核对。
- **自定义栏**　在新增或编辑记录时填写同行人、票类等信息。同名栏可重复添加，支持按栏名和内容搜索。分享票根时默认隐藏，点「显示自定义栏」逐项选择。
- **回看**　浏览海报墙和票根，按年份、影院或城市查找场次。在首页「更多」里分别设置窄屏和宽屏的海报列数。使用放映模式逐张回看，导出票根卡片和年度报告。
- **地图**　点首页的城市数，选一座城市。在地图右上角可切换华为地图、OpenStreetMap 和离线轮廓图。地图偏好只保存在本机。详见[自签安装与地图服务](#自签安装与地图服务)。
- **同步**　离线管理片库，按需连接 WebDAV。用系统文件选择器导入导出，凭据交给 Asset Store Kit 保存。

## 自签安装与地图服务

**自签版也能查看街道和搜索影院。** 进入城市地图，点右上角的地图名称或「华为地图未授权 · 切换」，选择「OpenStreetMap · Photon」，再点「使用并记住」。OpenStreetMap 提供街道图，Photon 负责地点检索，两者都无需华为地图授权。离线时可在轮廓图上手动落点或输入坐标。

如果拿到的是影见为你的设备签好的华为地图测试包，直接安装即可，无需改包名或重新签名。

### 用自己的开发者账号开通华为地图

用自己的证书给 `entry-default-unsigned.hap` 签名不会继承影见的 Map Kit 授权。要独立使用华为地图，需要用自己注册的包名从源码构建。

1. 用已实名认证的华为开发者账号[创建 HarmonyOS 应用](https://developer.huawei.com/consumer/cn/doc/App/agc-help-create-app-0000002247955506/)，注册一个唯一的包名。`app.yingjian.arkui` 已由影见使用。
2. 将 [AppScope/app.json5](AppScope/app.json5) 中的 `bundleName` 改为刚注册的包名。
3. 为该应用[开通地图服务](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/map-config-agc)，再用开发证书和测试设备[申请调试 Profile](https://developer.huawei.com/consumer/cn/doc/app/agc-help-add-debugprofile-0000001914423102/)。开通前生成的 Profile 需要重新申请。
4. 按[源码构建步骤](#从源码构建)准备工程，在 DevEco Studio 的 Signing Configs 中选用对应的证书和新 Profile，构建签名 HAP 并安装到已登记的设备。进入城市地图，选择「华为地图」，按[真机验证说明](docs/development.md#真机签名与地图服务)检查街道图和影院检索。

换包名后，系统会单独安装一份应用。原有片库和票根原图的处理见[数据与隐私](#数据与隐私)。

## 从源码构建

最低支持 HarmonyOS 6.1.0（API 23），包名 `app.yingjian.arkui`。macOS 上准备 DevEco Studio、HarmonyOS SDK 26、DevEco CLI、Python 3 和 Rust stable。使用自定义安装路径时，将 `DEVECO_CLI_STUDIO_PATH` 设为 DevEco Studio 的 `.app` 路径。

```sh
git clone https://github.com/Cinema-Journal-App/cinema-journal-core.git yingjian-core
git clone https://github.com/Cinema-Journal-App/cinema-journal-arkui.git yingjian-harmony
cd yingjian-harmony
studio="${DEVECO_CLI_STUDIO_PATH:-/Applications/DevEco-Studio.app}/Contents"
export PATH="$studio/sdk/default/openharmony/toolchains:$studio/tools/ohpm/bin:$studio/tools/node/bin:$PATH"
scripts/build.sh --build-mode release
```

产物为 `entry/build/default/outputs/default/entry-default-unsigned.hap`。模拟器可用未签名包，真机需要配置应用签名。首次构建会从同级目录 `yingjian-core` 生成两种 ABI 的动态库及 ArkTS 类型声明。构建 0.2 时，客户端和 `yingjian-core` 都使用对应的 0.2 分支。切换分支或修改 Rust 后，在核心仓库执行 `scripts/build-harmony.sh --build-only` 重新生成动态库和类型声明，再构建本项目。

## 从哪里读代码

| 入口 | 负责内容 |
| --- | --- |
| [Index](entry/src/main/ets/pages/Index.ets) · [Journal](entry/src/main/ets/model/Journal.ets) | 页面栈、片库状态与跨日更新 |
| [界面组件](entry/src/main/ets/components) | 海报墙、票根、观影统计、地图与放映 |
| [Library](entry/src/main/ets/model/Library.ets) · [Sync](entry/src/main/ets/model/Sync.ets) | TaskPool 调用 Rust，读写快照与合并同步 |
| [资源准备](scripts/prepare.py) · [界面测试](scripts/test-ui.sh) | 主题、图标、离线地图、N-API 绑定与测试包 |

[开发与验证指南](docs/development.md)包含模拟器安装、真机签名、界面测试、屏幕适配、键盘和性能采样。

## 数据与隐私

自定义栏随记录导出和同步。含自定义栏的完整备份和 WebDAV 快照采用 schema 6。多端同步前，请先把各端更新到支持自定义栏的版本。没有自定义栏时沿用 schema 3–5。

旧版 `app.yingjian.harmony` 和新版 `app.yingjian.arkui` 可以并存，片库各自独立。要迁移片库，在旧版「设置」导出完整备份，再在新版导入。票根原图不会随备份或同步迁移，请保留旧版。WebDAV 凭据和识票 Key 需在新版重新填写。

完整备份可能包含明文 TMDB 和 OMDb 密钥。票根原图只保存在本机。复现问题请优先使用[示例片库](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1/sample.json)，避免公开备份、票根和账号信息。

## 素材与许可

离线地图使用 [Natural Earth](https://www.naturalearthdata.com/) 数据。在线地图使用华为地图服务或 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright) 数据，后者的地点检索由 [Photon](https://photon.komoot.io/) 提供。影见图标、院线与制式标志、影片海报和服务商商标归各自权利人所有。详见[素材与许可说明](https://github.com/Cinema-Journal-App/.github/blob/main/ASSETS.md)。

本仓库未附通用代码许可证。第三方依赖遵循各自的许可。
