# ROADMAP

> 原则：先打通薄主干，再逐层加深；每阶段一个真人闸门（验收歌单 + Lyricify Mobile 并排听歌）。
> 不给日期，只给闸门。

## 当前阶段：P0 · 整理与技术验证

## 阶段与闸门

| 阶段 | 内容 | 闸门 | 状态 |
|---|---|---|---|
| P0 | 新仓 + 三份文档；Spike A（mediaremote-adapter）、B（国内词源可用性）、C（TextRenderer 性能） | 三个 Spike 有可复现命令与结果；验收歌单在 Lyricify Mobile 上的表现已登记 | 进行中 |
| P1 | 薄主干：任意播放器 + 正确时钟 + 单源行级歌词 + 调试 HUD | 5 首 × Spotify/网易云/浏览器各 30 分钟；换行肉眼无差；切歌 1s 内出词；seek/暂停/恢复不跳不倒退 | 未开始 |
| P2 | 多源逐字管线：移植 LyricsCore + 源协议 + 匹配经验；缓存；手动校正；`lyricsctl eval` | 逐字命中率 ≥ Lyricify Mobile；配错 0；翻译无杂质；源失败全可见 | 未开始 |
| P3 | AM 风主窗歌词页（先 Playground 调质感） | 并排录屏质感认可；120Hz 无掉帧；拉伸不卡；无裁字/白块/重影 | 未开始 |
| P4 | 按设备输出延迟、四层偏移、跟拍校准、稳定性、最小设置窗 | 连续 1 周日常使用无需重启或手动修正 | 未开始 |
| P5 | 菜单栏 → 桌面歌词 → 灵动词岛（共用 LyricsUI） | 各自独立闸门 | 未开始 |
| P6 | Spotify 账号：OAuth PKCE、曲库/歌单/搜索、Connect | 待定 | 未开始 |
| P7 | 打包（ad-hoc）、可选自动更新、i18n | 待定 | 未开始 |

## P0 明细

- [x] 新建私有仓库 `~/Projects/JustLyric-v4`，AGENTS.md / ROADMAP.md / 验收歌单草稿
- [x] Spike A：`spikes/mediaremote` — adapter v0.8.0 可用（Spotify 元数据/封面/事件全通）。**结论：Spotify 的 MR 锚点 (elapsed, timestamp) 每次偏 −2.1s…+0.2s 不等，不能作绝对位置**；Spotify/Music 以 AppleScript 轮询为位置主源，MR 负责事件与其它播放器
- [ ] Spike A 补测（需用户）：网易云、浏览器播放时的 MR 锚点精度
- [x] Spike B：`spikes/lyricsctl` — 4 源今日全部可用；6 首测试歌每首都有 ≥1 个逐字源（QQ 6/6 逐字）。待办：候选需打分排序（取首条会配到旧版/翻唱）
- [x] Spike C：`spikes/karaoke` — TextRenderer 可行：12 行场景 draw() 均值 0.52ms、p99 1.1ms，60fps 稳定，CPU ≈11%（本机屏幕仅 60Hz，120Hz 未测）。风险：`Text + Text` 在 macOS 26 已弃用
- [ ] 用户：补全验收歌单并登记 Lyricify Mobile 表现

## 不做清单（至少到 P5 之前）

手写/海报/翻页等实验样式、Windows 彩蛋、年度报告、工具箱、Lyricify settings.json 兼容、
公开发布/公证/Sparkle、App Sandbox / MAS、裁定编号体系、Spotify 账号功能（P6 前）。
