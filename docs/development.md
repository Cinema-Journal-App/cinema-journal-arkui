# HarmonyOS NEXT 开发与验证

[返回项目首页](../README.md) · [共享核心](https://github.com/Cinema-Journal-App/cinema-journal-core)

## 安装到模拟器

按[构建说明](../README.md)配置工具链，启动一台手机模拟器。将 `OHOS_DEVICE` 替换为 `hdc list targets` 显示的目标地址。

```sh
scripts/build.sh --build-mode release
hdc list targets
export OHOS_DEVICE='127.0.0.1:15226'
devecocli device app install --device "$OHOS_DEVICE" --replace \
  "$PWD/entry/build/default/outputs/default/entry-default-unsigned.hap"
hdc -t "$OHOS_DEVICE" shell aa start -b app.yingjian.arkui -a EntryAbility
```

`scripts/prepare.py` 从共享核心复制接口声明、动态库和主题资源。首次用 IDE 打开前先执行一次完整构建。

## 真机签名与地图服务

影见的包名是 `app.yingjian.arkui`。从源码构建自己的应用时，将 `AppScope/app.json5` 的 `bundleName` 改为自己在 AppGallery Connect 注册的包名，启动命令也要使用相同的包名。

为对应应用[开通地图服务](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/map-config-agc)，再用开发证书和测试设备生成调试 Profile。若 Profile 早于服务开通时间，重新生成并在 DevEco Studio 的 Signing Configs 中选用新文件。签名材料仅保存在本机。安装步骤见[真机复测说明](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.7/harmony-device.md)。

用[示例片库](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1/sample.json)复测时，点首页城市数进入上海，选择「华为地图」，点选五角场店，核对街道、影院标记和地址。进入北京的影院详情，点「查看或校正影院位置」验证地点检索。分店名称有变化时可从候选地址中确认位置。独立测试包使用其他包名，需单独开通服务和签名。

## 实现

- `EntryAbility` 开启全屏布局。`model/WindowLayout.ets` 监听系统栏、挖孔、导航条和键盘的避让区，将像素换算为 vp。键盘弹出时，窗口缩至键盘上沿，表单停止额外预留手势区。首页、详情和地图铺满窗口，工具栏和浮动按钮单独避让。放映期间隐藏系统栏，回到片库后恢复主题配色和控件位置。
- 应用以 API 26 为目标，最低支持 API 23。`entry/src/main/module.json5` 开启[系统沉浸光感](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-enable/)。设备支持时，首页、详情、搜索、统计、片名和地图通过[原生标题栏](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-component-adaptation/)使用薄材质，首页「更多」使用系统菜单的厚材质。「减少动态效果」保留材质，关闭额外交互光效。
- `components/Design.ets` 的 `FloatingMaterial` 用于搜索框、表单按钮、年份滑块和地图切换键。浮层使用半透明主题底色与局部磨砂。放映底部的播放键组位于横向 `Tabs` 的底栏内，支持[沉浸光感](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sense-component-adaptation/)的设备使用深色系统材质，白色图标和琥珀色选中态固定。其余设备和原图查看使用深色的 `MediaMaterial`。原图双击以触点为中心缩放，捏合或拖动可接管当前画面。
- `entry/src/main/ets/pages/Index.ets` 管理导航、启动错误与跨日刷新。`model/Journal.ets` 管理编辑、详情范围和 6 秒撤销。`model/Library.ets` 在 TaskPool 调用 N-API，对快照执行读写、准备和提交。成功写入应用私有目录的 `snapshot.json` 后再更新界面。
- 首页「更多」通过 `bindMenu` 打开原生 `Menu`。按压反馈、子菜单展开和收起由系统处理。布局、海报列数和主题的勾选状态取自当前偏好。
- `components/Home.ets` 和 `model/HomeFeed.ets` 按扣除安全区后的可用宽度排版。小于 600 vp 时可选自动或 2 到 4 列，达到 600 vp 时可选自动或 3 到 8 列。两套选择只保存在本机。窗口变窄或字号变大时，按可容纳列数显示，空间恢复后重新使用原设置。重排保留首个可见场次和行偏移，详情打开期间优先保留当前场次。
- `components/SearchPage.ets` 和首页共用 `TileLayout`，以 `Repeat` 按可见范围加载结果。`model/Discovery.ets` 通过 TaskPool 搜索和计算片名建议。点首页「部电影」打开 `Titles`，可预览、纠错和恢复忽略项。
- `FormSheet` 统一处理表单的进退场。手机上全屏表单从底部进出，宽屏表单居中淡入淡出，嵌套时共用一层遮罩。普通子页从侧面进出。应用跟随鸿蒙的「减少动态效果」设置，开启时跳过这两类转场。
- `StatsPage` 点选年份时直接跳到目标页。横滑超过半页就预选相邻年份，松手后以实际落页为准。窗口缩放时保持选中年份可见。页面按年份创建，按可见范围排版榜单和日历。`model/Statistics.ets` 在 TaskPool 调用 Rust 的 `computeStats`，按榜单中各影院的最近观影日期选取标识。影院、二刷榜和具体日期都可下钻。
- `ShareArt` 在离屏画布排版，`Share` 使用 Image Kit 输出 1200 像素宽的 PNG。切换样式保留预览位置，横竖版按各自宽高比交接。当前图片解码后启用 SaveButton 和 Share Kit，保存与分享使用预览中的同一文件。
- `Detail` 和 `TicketMotion` 以场次海报框为基准，同步缩放背景和海报。票根先撕开副券，封面按实时宽高比裁切。首页标识与详情页码按展开进度交替淡入淡出。收回时，渐变、标识和按钮保持在海报上方，海报落位后一起交还首页。正文、影片资料和相邻页分帧排版。左缘 36 vp 内右滑返回，其他位置横滑翻页。详情展开时也能下拉，正文滚动后仍可从顶部下拉。翻页后点返回，若需滚动列表露出相邻行，读到当前场次卡片位置的第一帧就开始收回。落点不可见时在原处淡出。系统开启「减少动态效果」时直接切换页面。
- 详情和放映共用 `model/MotionClock.ets` 的显示时钟。前台动画按显示帧的时间戳推进，自动请求当前屏幕支持的最高刷新率。最后一个动画结束或应用进入后台时停止请求。实际刷新率由系统调节。
- `ScreeningPage` 仅在前台放映时计时、保持常亮。键盘和触摸共用当前放映位置。翻面按实际转角切换海报和票根，再次点按从当前角度折返。放映和详情按横向滑动距离混合相邻海报的背景色。
- `FilmSection` 显示影片资料和评分，点海报进入 `PosterChooser`。`FilmCatalog` 在应用缓存目录保留海报与资料。自动搜索最多并发 3 次，提交前对照最新片库保留手选结果。
- 片库可离线编辑。`model/Accounts.ets` 用 [Asset Store Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/asset-js-add) 分开存储同步配置、影片服务与各识票服务的 Key，`journal` 偏好保存非敏感设置和上次同步时间。`model/Transfer.ets` 通过 [DocumentViewPicker](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-file-picker) 选择文件，在 TaskPool 解析预览、合并或替换、写入备份。
- 长按首页同步按钮进入设置，配置后轻点或下拉同步。`model/Sync.ets` 复用 `RemoteTransport`，网络请求期间允许编辑。`Journal` 串行合并本机改动，切账号时停止旧轮次。主模块声明 `ohos.permission.INTERNET`，无需共享存储权限。
- 首页「家影院」进入 `components/Cinemas.ets`，可筛选、整理和批量修改。点「座城市」进入 `Footprints.ets`。`MapCanvas.ets` 用 Natural Earth 数据绘制城市总览，拖动时一并移动底图和标记。默认街道图和地点检索需要为签名应用[开通 Map Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/map-config-agc)。底图加载期间和服务不可用时，离线图可直接操作。
- 在城市或校正页右上角选择「OpenStreetMap · Photon」并确认，或切换到「离线轮廓图」。地图偏好和自动匹配结果只保存在本机。选择离线后停止请求街道图和搜索地点，已保存的手动位置始终优先。
- `OpenStreetMap.ets` 按当前视口申请图块，使用[应用标识、HTTP 缓存和地图署名](https://operations.osmfoundation.org/policies/tiles/)。`PlaceSearch.ets` 通过共享核心访问 Photon，串行请求至少间隔 1.1 秒。街道图、地点候选和片库存储统一使用 WGS‑84，仅在华为地图接口边界转换大陆坐标。未开通时仍可查看城市与影院、输入坐标、手动落点和同步，应用无需获取设备位置。
- `EntryAbility` 从 `onCreate` 和 `onNewWant` 接收系统分享的单张图片，`TicketInbox` 在授权有效时复制到缓存。长按首页加号可选择相册或系统相机，粘贴通过 `PasteButton` 临时授权。
- `TicketReader` 用 Scan Kit 定位票码，Core Vision Kit 串行识别文字，共享核心解析票面、校正名称并查找可补全的记录。`TicketForm` 持有草稿和核对状态。`TicketPhotos` 在 `filesDir/TicketPhotos` 留档，编辑时更换或移除原图随保存生效。

## 屏幕与键盘复测

使用 [36 场示例片库](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1/sample.json)，在主应用中分别切换浅色和深色。

- 浅色界面的状态栏图标为黑色，深色界面和票根原图使用白色。滚动海报墙，打开「更多」。标题栏图标在深浅海报上都应清晰。放映或查看原图后退出，系统栏恢复当前主题，场次保持不变。
- 打开「更多」，按住任意菜单项，应只有当前行出现圆角高亮。分别切换主题和布局，重新打开菜单应勾选当前值。票根视图不显示海报列数。
- 点「+」和「更多 → 设置」，底页应留在原位。进入 WebDAV 设置再返回，宽屏弹窗外的背景亮度保持不变。打开统计，横屏选最早的年份再转回竖屏，选中标签应完整显示在两条分隔线之间。
- 在「更多 → 窄屏海报列数」把外屏设为 2 列，展开折叠屏，在「宽屏海报列数」把内屏设为 5 列。滚到年中再折叠、展开，原场次应留在视口内，重启后两种选择各自保留。在内屏点开靠下的海报，合回外屏再返回，应能看到原海报。搜索、统计场次和影院详情使用相同列数。票根按宽度自动排列。
- 分别滚动海报墙和票根列表，直到顶栏出现「影见」。点开紧贴顶栏下沿的场次，分别点返回和下拉退出。页码消失后，标识应渐显，左右按钮全程可见，图标颜色稳定。展开中也能从顶栏下拉返回。再次点开，短拉松手后横翻下一场再下拉。列表中的海报应归位，票根圆角外没有矩形底边。
- 从左边缘慢速短滑松手，页码应保持不变。再从正文中部右滑翻到上一场。滚动正文后从顶栏下拉或从左边缘长滑，应回到对应场次。
- 统计页连续点选不相邻的年份，再切回同一年。核对选中标签、观影场次、花费和年度报告年份。
- 首页点「座城市」，横屏点北京标记。返回全部城市，把标记拖向标题栏。引线指向原位置，标记留在标题栏下方，仍能进入北京的影院列表。
- 回到首页顶部，新增一条记录。用系统键盘输入片名和备注，保留键盘切换横竖屏。末尾按钮可滚到键盘上方，收起键盘后底部只保留一份手势区。取消录入，首页统计位于工具栏下方。切换年份后点「回到顶部」，统计行应回到同一位置。

## 界面测试

设置上面的 `OHOS_DEVICE` 后执行 `scripts/test-ui.sh`。UiTest 使用 `app.yingjian.arkui.uitest`，覆盖新增和连续录入、删除撤销、编辑翻页、展开中下拉和侧滑返回、菜单选中状态、海报列数与布局持久化、校正数据保留、读取保护、写入重试、按月直达、跳年与布局定位，以及日期和票价的无障碍标签。设备使用中文界面，标签测试通过 `hidumper` 读取 ArkUI 窗口树。调试测试包用 ArkUI 的 `TextInputController` 输入片名，主应用保留系统输入法。

`scripts/test-ui.sh --data` 运行备份、密钥和同步专项测试。每个用例重新安装独立的 `app.yingjian.arkui.data`，通过 hdc 转发到本机临时网盘。样本从该包的 filesDir 读写，在原生表单执行确认、保存、重新打开和同步。专项包的「另存样本」和「回读文件」可通过系统选择器与主应用交换文件。发布包只含正常的文件选择入口。

`scripts/test-ui.sh --discovery` 验证组合搜索、长列表返回、范围内翻页和编辑、原图筛选、手动换图、过期缓存、错误 Key 复测与片名迁移。该命令复用 `.data` 专项包，影片和图片请求由 `scripts/DeviceFilms.ets` 读取[本机样本](https://github.com/Cinema-Journal-App/cinema-journal-core/tree/main/fixtures/discovery)。主应用使用 Remote Communication Kit。

`scripts/test-ui.sh --review` 使用 `.data` 独立包验证快速点选年份、横滑时的标签高亮、币种统计、趋势、制式、影院、二刷、按日下钻、六种分享图、长票、海报墙、键盘放映、前后台计时与常亮。测试需要能执行 `hidumper` 的设备。

`scripts/test-ui.sh --cinemas` 复用 `.data` 测试包。覆盖院线与城市筛选、同城并入、批量改名与迁移、补填缺项、地图联动、离线落点、四城导出和接收 Android 密文后恢复自动匹配。该包用固定图片和共享核心的 Photon 响应验证地图切换、图块与标记同步移动、校正坐标和偏好留存。联网图块和华为授权另行复验。

`scripts/test-ui.sh --tickets` 在独立的 `app.yingjian.arkui.tickets` 中测试补全、原图重试、别名、旋转、遮码、云端失败和取消。模拟器重放[样票与行框](https://github.com/Cinema-Journal-App/cinema-journal-core/tree/main/fixtures/tickets)，Scan Kit、图片解码、ArkUI 表单、文件读写和本机 HTTP 请求走实际实现。像素断言使用 macOS 的 Swift 和 ImageIO。该命令只重装识票专项包。

## 性能采样

在前述 `OHOS_DEVICE` 指定的模拟器上，执行

```sh
python3 scripts/measure.py --output build/measure.json
```

脚本构建、安装独立 Release 包 `app.yingjian.arkui.benchmark`，分别写入 1,000 与 5,000 场合成片库，结束后卸载。每档采集三次冷启动、两种布局各六次滑动、布局切换、五次组合搜索、统计首屏和 2026 年度长图。海报墙与票根各打开详情三次，每次快翻四页后返回。结果包含首帧延迟、窗口相邻重绘间隔、布局 P95、耗时和进程 PSS。真机可用 `--hap` 指定已签名的测量包。

要单独采集滚动明细，可用 `python3 scripts/test-project.py uitest --release` 编译。进入片库后连续滑动海报墙与横票。该包按滚动开始和停止记录窗口 `frameMetricsMeasured`，记录在测试包的 `files/scroll.txt`。`dt` 是相邻重绘的 VSYNC 间隔，`layout` 是布局耗时，单位为微秒。

## 设备能力验证

```sh
for kind in probe sender; do
  python3 scripts/test-project.py "$kind"
  devecocli device app install --device "$OHOS_DEVICE" --replace \
    "$PWD/build/$kind/entry/build/default/outputs/default/entry-default-unsigned.hap"
done
hdc -t "$OHOS_DEVICE" shell aa start -b app.yingjian.arkui.sender -a EntryAbility
```

在「影见样票」分享合成图片，系统面板选「影见」。保持表单打开并再分享一次，完成或取消后自动接收下一张。可在样票应用复制图片，回到新增页点「粘贴」。单独验证底层能力时在系统面板选「影见验票」。分别确认首次接收和运行中再次接收，检查码框、文本和票面字段。联网后选择「查询北京影院」。Core Vision Kit 验证需要支持的真机，Map Kit 需为验证包完成服务开通和认证。

核对相册文件时，在主应用中保存一张票，再到「影见样票」点「选回相册原图」。选中的图片会原样复制到样票应用的 `files/saved.png`，可用 hdc 取回，与主应用 `cache/Cards` 中对应的 PNG 直接比较。

## 已知问题

SDK 26 的设备检查器会把 `BaseEvent.timestamp` 误判为仅手表支持的 `CrownEvent.timestamp`。两者在 `common.d.ts` 中的字段声明相同。SDK 的 `api-version/ArkUI.json` 标明手机和平板从 API 12 起支持触摸时间戳。详情使用它计算松手速度，避免把界面排版耗时计入手势。

[P2.0 界面与交互](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p2.0/README.md) · [P1.7 双端内测](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.7/README.md) · [P1.6 统计、分享与放映](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.6/README.md) · [P1.5 影院与观影地图](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.5/README.md) · [P1.4 识票与原图留档](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.4/README.md) · [P1.3 查找与资料](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.3/README.md) · [P1.2 数据接入与四端互通](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.2/README.md) · [P1.1 离线片库与性能](https://github.com/Cinema-Journal-App/cinema-journal-core/blob/main/docs/p1.1/README.md)
