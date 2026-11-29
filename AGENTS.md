# AGENTS.md — JustLyric v4 开发约定

macOS 原生逐字歌词应用（对标 Lyricify 4 的歌词体验）。**私有仓库，个人使用，不公开分发。**
路线与当前阶段见 `ROADMAP.md`；验收标准见 `docs/acceptance/验收歌单.md`。

## 1. 工作方式

- 只做 `ROADMAP.md` 中**当前阶段**的内容；不做清单里的东西一律不写，包括“顺手”的花样。
- 每个阶段的出口 = 用户用验收歌单 + Lyricify Mobile 并排听歌签字。自动化测试是前置条件，不是验收。
- 过程文档只有三份：本文件、`ROADMAP.md`、验收歌单。不要新建裁定/决策编号体系或总监文档。
- 学到新坑：追加到本文件 §5。

## 2. 构建与测试

```
scripts/bootstrap-adapter.sh                 # 首次：拉取并构建 mediaremote-adapter v0.8.0（需 cmake）
swift build && swift test                    # 核心包；LIVE_TESTS=1 swift test 跑联网用例
xcodegen generate && xcodebuild -project JustLyric.xcodeproj -scheme JustLyric -configuration Debug build
.build/debug/jlctl now [--seconds N]         # 无界面：融合后的播放器/时钟，每 250ms 一行
.build/debug/jlctl lyrics --title T --artist A [--album X] [--duration-ms N]   # 候选打分 + 取词
```
- 回溯：每个阶段完成点打 annotated tag（`git tag -n1` 查看）；`scripts/build-version.sh <tag>` 在临时 worktree 里构建任意版本到 `dist/JustLyric-<tag>.app`，不动工作区。
- 要求零警告（上游 adapter 自身的警告除外）。证据（日志/截图）放 `build/`（不入库）；截图只截本 App 窗口。
- `spikes/` 是 P0 一次性代码，只作参考。

## 3. 架构与边界（P1 起生效）

- 最低 macOS 15，Swift 6 工具链；App 模块默认 MainActor，核心包严格并发。
- `project.yml`（XcodeGen）生成 App；核心逻辑在本地 SwiftPM 包，单向依赖：
  `App → LyricsUI / NowPlaying / LyricsSources → LyricsKit`。
- `LyricsKit` 纯逻辑无 UI 无网络；View 不直接访问网络或播放器。
- 单文件 ≤ 400 行；禁止上帝对象（尝试 1 的 900 行 AppModel 是反例）。
- 时钟：单调时钟 + 锚点 (position, timestamp, rate)；渲染每帧读时钟；暂停/seek/切歌/倍速只重置锚点；
  用代次令牌防旧歌词覆盖新歌词。

- 歌词缓存存的是**清洗后的文档**：改动解析/清洗/选源逻辑时必须递增 `LyricsPipeline.cacheVersion`，否则旧缓存继续生效。
- 歌曲身份（缓存/手动校正/单曲偏移的键）= 规范化歌名 + 艺人集合，与播放器无关；时长只做 ±3.5s 校验。

## 4. 移植来源（只读，不要修改）

- `~/Projects/Test/1`（LyricMac，XcodeGen+SwiftUI）：匹配启发式、艺人别名表、AM 页布局经验（`DEVELOPMENT.md §6`）。
- `~/Projects/Test/2`（SwiftPM）：QQ QRC / 网易 eapi YRC / 酷狗 KRC 协议与解密、翻译合并、Dynamic Notch 规格。
  注意：该目录有未提交改动，保持原样。
- `~/Projects/Test/3`（JustLyric v1，SwiftPM）：`LyricsCore` 解析/生成 + `Fixtures/*.golden.json`、取色、填充几何。
  其 `research/`、`reference/` 为反编译材料，只作事实参考，不复制代码。
- 移植以模块为单位，**随测试一起搬入**；移植前核对来源许可（Lyricify-Lyrics-Helper Apache-2.0、
  mediaremote-adapter BSD-3），在 `THIRD_PARTY_NOTICES.md` 登记。

## 5. 踩坑清单（三次尝试提炼，持续追加）

- MediaRemote 位置必须用 `elapsed + (now − timestamp) × rate`；不要把 elapsed 当实时值（尝试 3 漂移 626ms 的根因）。
- macOS 15.4+ 第三方进程读不到 MediaRemote 正在播放信息；用 `ungive/mediaremote-adapter`（`/usr/bin/perl` 宿主），stream 加 `--micros`。
- **Spotify 写入 MR 的 (elapsed, timestamp) 配对本身不准**：每个锚点偏 −2.1s…+0.2s 不等，切歌/seek 边缘最差，
  还会出现“elapsed 不变、timestamp 刷新”的重盖章、以及 elapsed=0 挂旧 timestamp。Spotify/Music 的位置以 AppleScript
  `player position` 轮询为准（往返取中点，RTT≈25ms，后台也会走），MR 只用于事件/元数据/其它播放器。
- 防“重盖章”规则只能在**上一锚点也在播放**时生效：网易云恢复播放会重发暂停时的同一 elapsed + 新 timestamp，这是真锚点（误判后歌词冻结在暂停处）。
- adapter stream 在连续播放中不推送位置，只在状态变化时推送；暂停/恢复事件约晚 1s，seek 约 0.1s；首次输出约 1.5s。
- Spotify 的 `contentItemIdentifier` 每个 diff 都变，不能作曲目键。
- 读取子进程管道用 `availableData`，不要用 `read(upToCount:)`（会阻塞）。
- TextRenderer 每音节时间靠 `Text(...).customAttribute(...)` 拼接传递；`Text + Text` 在 macOS 26 已弃用，P3 需准备替代。
- 测帧时不要在主线程做截图/`cacheDisplay`（引入 40–55ms 卡顿）。
- `NSAppleScript` 非线程安全：所有脚本调用走同一串行队列/主线程；变量名避开 `st`、`result` 等 AppleScript 保留字。
- `NSHostingView` 托管视图必须注入环境对象；不要把含 `GeometryReader` 的 overlay 当遮罩（会导致文本空白）。
- `String(format:)` 不要用 `%s` 传 Swift String（野指针崩溃），用 `%@`。
- `@Observable` 类里不要在属性的 `didSet` 中给自己赋值做钳制（会无限递归崩溃）；用私有存储 + 计算属性。
- 状态栏项/面板的控制器必须被 AppDelegate 这类长寿对象持有：写进 `App.init` 里捕获的 `@State` 会被丢弃，控制器一释放，状态栏项就消失。
- `NSWindow.ignoresMouseEvents` 等窗口属性只在值变化时赋值：轮询里无条件 set 会每次推 WindowServer 更新（10Hz ≈ 18% CPU）。`sample` 里 `NSDisplayCycleFlush` 占满但 body 不重算时，先查这类窗口属性写入。
- 用户开着**台前调度**：App 失去焦点时窗口会缩成约 110×103 的侧边缩略图，不是窗口 bug；截图/测量前先让窗口回到前台（AX 点 Dock 图标最可靠）。
- SwiftPM 库目标不编译 `.metal`（也没有可用的 `Bundle.module` 着色器库）：扭曲等效果用 Core Image 预先烘焙，或放到 App 目标里。
- 不要在 `onHover` 里同步 `setFrame`；NSPanel 设 `sizingOptions = []`；工具窗口设 `tabbingMode = .disallowed`。
- 渐隐遮罩要加在**视口**上并用固定点数：加在比视口高得多的内容 VStack 上时，按视口算的比例会被拉伸到整列，长歌词的可见行整体落进半透明带（当前行实测只有 ~25% 不透明度，Playground 的短歌词看不出来）。验证画面要量**真实主窗**的像素，不能只看日志或 Playground。
- 不要用 PreferenceKey 把尺寸写回 `@State`（双次布局、拉伸卡顿）；会换行的歌词行不要包 `Button`。
- **禁止发明逐字时间**：只有 LRC 时整句点亮；起点近似等差的“均匀网格”判为假逐字丢弃；不要用 `600/字数` 造时长。
- 假逐字判定阈值：起点间隔变异系数 < 0.03 才算机器网格（实测真人打轴 ≥0.05，说唱 0.08–0.2）；尝试 1 的 0.20 会把说唱逐字大面积降成行级。
- 制作人员行按“角色前缀 + 冒号”识别，不做子串匹配（`tme` 会命中 apartment/statement）；拉丁角色须在行首或紧贴冒号前。
- 拉词失败不能静默保留旧内容；每个源的结果（命中/无结果/报错/淘汰原因）必须可见。
- 第一个候选常常是错的（验收歌单 12 首里 6 次）：Live 版、降调/翻唱版、同名同艺人同时长的另一首、外语版（LRCLIB 的 IF YOU 是日文版）、
  英文译词上传（LRCLIB 的“哪里都是你”）。候选要按 标题/艺人含 feat/时长/版本关键词/语言 打分，跨源行时间差 >1s 视为可疑。
- 检索前做繁→简、去标点的重试（酷狗搜不到“愛錯”“花,太阳,彩虹,你”）；酷狗对英文/韩文基本无结果。
- QQ 部分歌词由“krc转qrc工具”生成：中文译文行夹在正文、`[Verse]` 段落标记混入（Self Aware）；制作人员行可达 10+ 行，按内容识别。
- 不同源同一首歌行起点差 0–470ms，没有天然准的源；按源/按曲偏移都要能存。
- “全部 LRCLIB 兜底”不算通过：逐字命中率是第一指标（尝试 2 的假验收教训）。
- 调用头文件里没有的 API 前先查文档（曾虚构 `CAGradientLayer.ditheringAmount`）；CA 渐变 `locations` 必须单调递增。
- QQ 解密后的内层 XML **不转义** `LyricContent` 里的双引号（After Hours 作词行 `Jason "DaHeala"`），取值要截到最后一个 `"/>`；按第一个引号截断会只剩两行（尝试 1/2 都有此 bug）。
- QQ QRC 用的是**非标准 DES 变体**（含 `0xfffffff0` 掩码），CommonCrypto 3DES 解不出来；网易 eapi 为大写 hex；
  酷狗 KRC 词元组是 3 段 `<rel,dur,0>`。
- Spotify OAuth 回调必须用 `127.0.0.1`，`localhost` 自 2025-04 起不被接受。
- 未签名二进制里跑 `NSAppleScript` 会在 TCC 授权弹窗上**永久卡死**（tccd 里 responsible 是宿主进程）。改用常驻
  `osascript -l JavaScript` 助手读 stdin 命令/写 stdout JSON（`console.log` 走 stderr），脚本内用
  `t0/t1` 包住 Apple Event 取中点：往返 ~33ms、偏差 ~±5ms；若用进程启停当时间戳会早 ~100ms。
- JXA 里 ObjC 的数值属性会桥接成**字符串**（`NSData.length` 是 `"0"`）：比较前先 `Number(...)`，否则助手读到 EOF 也不退出，父进程异常退出后空转 100% CPU。
- `DispatchSource` 信号源必须持有引用：局部变量一出作用域即释放=取消，SIGINT 处理器永远不触发。
- 子进程退出不自动级联：适配器 perl/osascript 助手需要 `SIGTERM→等待→SIGKILL` 的同步 terminate，
  在 `applicationWillTerminate` / 信号处理器里同步调用，否则 App/CLI 退出后留孤儿进程。
- **Spotify Connect 陷阱**：网页播放器接管后桌面客户端会冒充 MR now-playing 并谎报 AS `playing`
  （镜像位置落后 0.4–1.1s）；必须用 CoreAudio `kAudioProcessPropertyIsRunningOutput` 仲裁真实发声方，
  远端用 `get --bundle-id` 维持自己的锚点。
