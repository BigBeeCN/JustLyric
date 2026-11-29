# ROADMAP

> 原则：先打通薄主干，再逐层加深；每阶段一个真人闸门（验收歌单 + Lyricify Mobile 并排听歌）。
> 不给日期，只给闸门。

## 当前阶段：P3 · AM 风主窗歌词页（P2 验收合并到 P3 闸门）

## 阶段与闸门

| 阶段 | 内容 | 闸门 | 状态 |
|---|---|---|---|
| P0 | 新仓 + 三份文档；Spike A（mediaremote-adapter）、B（国内词源可用性）、C（TextRenderer 性能） | 三个 Spike 有可复现命令与结果；验收歌单在 Lyricify Mobile 上的表现已登记 | 完成（余项并入 P1 闸门） |
| P1 | 薄主干：任意播放器 + 正确时钟 + 单源行级歌词 + 调试 HUD | 5 首 × Spotify/网易云/浏览器各 30 分钟；换行肉眼无差；切歌 1s 内出词；seek/暂停/恢复不跳不倒退 | 完成（用户签收；时间轴精度留待 P3 逐字后判） |
| P2 | 多源逐字管线：移植 LyricsCore + 源协议 + 匹配经验；缓存；手动校正；`lyricsctl eval` | 逐字命中率 ≥ Lyricify Mobile；配错 0；翻译无杂质；源失败全可见 | 开发完成，用户决定与 P3 合并验收 |
| P3 | AM 风主窗歌词页（先 Playground 调质感） | 并排录屏质感认可；120Hz 无掉帧；拉伸不卡；无裁字/白块/重影 | 进行中 |
| P4 | 按设备输出延迟、四层偏移、跟拍校准、稳定性、最小设置窗 | 连续 1 周日常使用无需重启或手动修正 | 未开始 |
| P5 | 菜单栏 → 桌面歌词 → 灵动词岛（共用 LyricsUI） | 各自独立闸门 | 未开始 |
| P6 | Spotify 账号：OAuth PKCE、曲库/歌单/搜索、Connect | 待定 | 未开始 |
| P7 | 打包（ad-hoc）、可选自动更新、i18n | 待定 | 未开始 |

## P0 明细

- [x] 新建私有仓库 `~/Projects/JustLyric-v4`，AGENTS.md / ROADMAP.md / 验收歌单草稿
- [x] Spike A：`spikes/mediaremote` — adapter v0.8.0 可用（Spotify 元数据/封面/事件全通）。**结论：Spotify 的 MR 锚点 (elapsed, timestamp) 每次偏 −2.1s…+0.2s 不等，不能作绝对位置**；Spotify/Music 以 AppleScript 轮询为位置主源，MR 负责事件与其它播放器
- [→P1] Spike A 补测（需用户）：网易云、浏览器播放时的 MR 锚点精度
- [x] Spike B：`spikes/lyricsctl` — 4 源今日全部可用；6 首测试歌每首都有 ≥1 个逐字源（QQ 6/6 逐字）。待办：候选需打分排序（取首条会配到旧版/翻唱）
- [x] Spike C：`spikes/karaoke` — TextRenderer 可行：12 行场景 draw() 均值 0.52ms、p99 1.1ms，60fps 稳定，CPU ≈11%（本机屏幕仅 60Hz，120Hz 未测）。风险：`Text + Text` 在 macOS 26 已弃用
- [x] 第一轮词源实测 12 首（`spikes/lyricsctl/RESULTS.md` 末节）：12/12 有逐字源；6 次首候选配错
- [→P1] 用户：补全验收歌单剩余 8 类并登记 Lyricify Mobile 时间轴

## P1 明细

范围：播放器 → 时钟 → QQ 单源（只按行显示）→ 主窗 + 调试 HUD。不做：逐字填色、多源、缓存、封面、设置窗。

- 工程：根 `Package.swift`（Swift 6 严格并发，macOS 15）含 `LyricsKit` / `NowPlaying` / `LyricsSources` / `LyricsUI` / `jlctl`；
  `project.yml` 生成 `JustLyric.app`（`com.bigbeecn.justlyric4`，无沙盒，ad-hoc 签名）；`scripts/bootstrap-adapter.sh` 拉取并构建 adapter v0.8.0
- 时钟：`PlaybackClock` 锚点 + 外推；误差 >300ms 直接跳（seek），否则 ±5% 变速在 ~1s 内收敛（播放中显示位置永不倒退）
- 位置来源：Spotify / Music 用 AppleScript 轮询（专用串行队列，播放中 1Hz，MR 事件触发立即轮询，不运行时不发 AppleScript）；
  其它播放器用 MR 锚点（防重盖章、防 elapsed=0 挂旧 timestamp）；MR 挂掉时 Spotify/Music 仍可用
- adapter 子进程：diff 合并（null 删除）、退避重启 1→30s、健康状态进 HUD
- 歌词：QQ 搜索 → 简单打分选候选（去括号后缀比标题、艺人交集、时长、版本词淘汰）→ QRC 取行级；代次令牌防旧词覆盖；
  每次结果（命中/无结果/报错/淘汰原因）进 HUD
- 主窗：当前行高亮居中滚动；HUD 显示播放器、位置来源、位置、样本误差、AS 往返、MR 健康、候选与打分、诊断偏移
- `jlctl now`（无界面打印融合后的状态与时钟）、`jlctl lyrics`（搜索+选择+取词，打印候选打分）

## P2 明细

分三步，每步审阅后再进下一步；最后用 `jlctl eval` 跑验收歌单，再交用户闸门。

- **P2a 歌词清洗（LyricsKit，纯逻辑）**：YRC/KRC 解析；翻译合并（同时间戳优先，否则 ±1.5s 就近）与翻译去杂
  （`//`、TME 版权行、与原文相同的行）；按内容识别制作人员行/标题行（不按位置）；去段落标记；拆出夹在正文里的译文行
  （Self Aware 型）；拉丁音节并词；假等差网格降为行级（尝试 1 `looksEvenlySplit`）；`clipHolds`；完整性评估（覆盖率/截断）。
  QQ 译文接入，主窗显示译文。
- **P2b 多源管线（LyricsSources）**：网易云/酷狗/LRCLIB 接入；检索词变体（简体、艺人别名表（尝试 1，英文名→中文名）、
  MV 标题清洗）；打分移植尝试 3 的匹配算法（源自 Lyricify-Lyrics-Helper，Apache-2.0）+ 版本词预过滤；四源并行，
  逐字优先、截断/假逐字降权，跨源对时校验版本；源结果全部可见；时长差大时提示“可能非原版音频”；`jlctl eval`。
- **P2c 缓存与手动校正**：SQLite 缓存（按歌曲身份，不按播放器）；手动换候选并记住；单曲偏移持久化；
  HUD 显示每个源的状态；主窗“歌词来源”面板。

## P3 明细

- **P3a 逐字渲染 + 歌词布局 + Playground**：LyricsUI 里的 TextRenderer 逐字填色（未唱暗、已唱亮、柔边扫光、
  长音发光、逐词轻微上浮）；行级歌词整句点亮（不造逐字时间）；AM 式列表（左对齐大字、当前行在上 1/3、
  非当前行按距离变暗变糊、弹簧滚动 + 逐行错峰）；译文；手动滚动暂停跟随 3 秒；参数集中在一个样式结构里，
  Playground 窗口（合成歌词 + 假时钟 + 参数滑杆 + 帧时间）调参，主窗共用同一套参数。
- **P3b AM 视觉**：封面（Spotify/Music 用 AppleScript，其它用 MR）→ 取色 → 动态网格渐变模糊背景；
  间奏三点呼吸；括号行（和声）缩小；窗口无边框标题栏；最终调参与性能测量 → 闸门。
- 闸门同时验收 P2：逐字命中率 ≥ LM、配错 0、译文干净、失败可见。

### P1 闸门记录

- 网易云：暂停→恢复后歌词冻结（防重盖章规则误伤恢复锚点）→ 已修 `32664c6`，用户复测正常。
- 网易云：After Hours 只显示 2 行（QQ 内层 XML 未转义双引号导致截断）→ 已修。
- 网易云：Scarlet – LWSIC 显示“未找到”——QQ/酷狗/LRCLIB 都没有，只有网易云有行级词。P1 只接 QQ，行为符合设计（明确显示未找到）；
  列为验收歌单 #20，P2 多源后必须命中。
- 浏览器 Spotify 网页端 + 桌面端开着（同账号 Connect）：桌面端抢占 MR 并镜像进度（晚 0.4–1.1s）→ 已修：
  CoreAudio「谁在出声」仲裁 + 粘性远程会话（暂停/切歌间隙不回退）；远程模式切歌约 1.7s 反映（受网页端数据刷新所限）。
- YouTube MV：音频含剧情/对白，与录音室版对不上——不修；P2 做“时长差大 → 提示可能非原版/不配词”与标题清洗。
- 用户决定：时间轴是否精确（含蓝牙耳机延迟）留到逐字填色启用后再判；P1 只验收切歌/seek/暂停/恢复的行为。
- 带入 P2：歌词完整性检查——末行时间远早于曲长（如覆盖 < 50%）视为截断，标记并换源。

## 不做清单（至少到 P5 之前）

手写/海报/翻页等实验样式、Windows 彩蛋、年度报告、工具箱、Lyricify settings.json 兼容、
公开发布/公证/Sparkle、App Sandbox / MAS、裁定编号体系、Spotify 账号功能（P6 前）。
