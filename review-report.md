# 空盒子.伴侣 2.3 build 94 — 全面审查、修复与自检报告

> 审查对象：`D:\QQ\-v2.3-build94-\emptybox-companion-ios-v2.3-build94`（本机源码，非 Git 工作树；未复制、未提交、未推送）
> 审查方式：源码逐文件阅读 + 浏览器夹具复现 + 静态结构校验。当前 Windows 主机没有 `swiftc` / `xcodebuild`，原生编译、真机行为、真实第三方账号/密钥未执行，报告内单独标注。
> 进度：阶段一（审查）完成；阶段二（修复）完成；阶段三（自检）完成，原生编译与真机验收为未执行项。

## 1. 结论摘要

- **未发现 P0（数据不可恢复丢失、明确安全密钥泄露）问题**。`tools/check_project.py` 的凭据字面量扫描通过。
- 已修复 **15 项确定缺陷（7 项 UI/状态 + 8 项逻辑 Bug）**：语音识别旧回调污染输入框、录音授权取消竞态、网易云切歌竞态、伴侣页存档占用标记泄漏、非法生日、背景音乐角标不更新、重新开启主动消息后丢失每日提醒、约会/群聊 busy 锁异常不释放、伴侣页 `#home` 空白、聊天头部被角色简介撑成三行、约会“正在想”指示器被立即清掉、网易云空歌单文案错误、封面/清空列表在 IndexedDB 失败时无反馈、`sleep-lite` 切后台/卸载丢计时、失效的“聊天立绘全屏”开关。
- 已清理一个**真实死控件**：统一设置里的“聊天立绘全屏”在 build77 已停用，但设置页仍生成、保存、展示；现已从可见 UI 移除（历史配置字段保留，后续如要恢复需接回运行时）。
- **样式治理结论保守**：全部 60 个 CSS 均至少被一个 HTML 直接引用，无完全重复文件；因此没有删除或合并任何 CSS，也没有改动任何 CSS（治理说明保留在本报告，避免破坏 `tools/check_project.py` 对原始 Web 资源的 SHA-256 校验）。大量版本补丁确实存在同选择器重复覆盖，已列出高重复项和后续合并候选。
- 既有浏览器套件存在**测试/文档漂移**：`tools/web-tests.cjs` 仍断言 13 个功能宫格（当前为 10 个），`tools/companion-tests.cjs` 仍点击当前响应式布局隐藏的 `#lookBtn`；这是测试维护问题，不是本次修改引入的回归。
- 原生 Swift 改动只做了静态审阅与分隔符校验，**未编译**；真机上的录音、网易云、跨控制器背景音乐需在 macOS/Xcode 与 iPhone 上补验。

## 2. 阶段一：全面审查

### 2.1 项目结构与关键入口

| 层 | 入口/目录 | 作用 | 关键文件 |
|---|---|---|---|
| 原生壳 | `EmptyBox/AppDelegate.swift` → `EmptyBox/WebViewController.swift` | 创建 WKWebView、注入桥、展示日常主页；按 `companionRoute` 以全屏模态展示伴侣扩展页；处理音乐、录音、通知、语音、存档、导出 | `WebViewController.swift`、`DurableStateStore.swift`、`MediaPlaybackService.swift`、`BackgroundMusicService.swift`、`RecordingService.swift`、`ProactiveService.swift`、`NotificationService.swift`、`NetEaseMusicService.swift` |
| 日常主界面 | `EmptyBox/Resources/Web/index.html` | 引导页、v23 沉浸主页、旧聊天/设置 DOM、统一设置、人设广场、修罗场、扭蛋等 | `js/unified-ui.js`、`js/app.js`、`js/engine.js`、`js/ai.js`、`js/store.js`、`js/v94-date.js`、`js/three-person-*.js` |
| 伴侣扩展页 | `EmptyBox/Resources/Web/Companion/index.html` | `#home`、`#screen-chat`、`#screen-date`、`#screen-group`，以及换装/记忆/音乐/贴纸/来电浮层 | `Companion/app.js`、`ios-adapter.js`、`v40-inject.js`、`v41-a.js`、`../js/v41-b.js`、`../js/v56-c.js`、`../js/v90-fix.js`、`../js/v91-fix.js` |
| 听歌页 | `Companion/listen.html`（可 iframe 嵌入，也可独立） | 本地歌单、网易云登录/同步/播放、封面、聊天侧栏、睡眠联动 | `Companion/listen.html`、`Companion/ios-adapter.js`、`../js/v81-lip.js`、`v48-fix.js`、`v69-fix.js` |
| 睡眠页 | `Companion/sleep.html`、`sleep-lite.html`、`sleep-lite-standalone.html` | 选人、真实时间、本次/累计睡眠、壁纸、横屏提示、兼容版 | 各自内联脚本、`sleep/*.jpg`、`ios-adapter.js` |
| 共享样式 | `EmptyBox/Resources/Web/css/` 60 个 CSS + `Companion/styles.css`、`ios-companion.css` | 基础样式 + v23 到 v94 的版本补丁，加载顺序敏感 | `v23.css`、`v36-*.css`、`v37/v38/v40-calib.css`、`v41-*.css`、`v56-*.css`、`v90/v91/v94` |
| 状态与桥 | `DurableStateStore` + `durable-storage.js` + `ios-bridge.js` + `ios-adapter.js` | 唯一业务根 `emptybox.daily.v3`；原生存档 `EmptyBoxState/daily-v3.json` + `previous` + `migration`；伴侣页把 `eb_*` 映射回 canonical | `DurableStateStore.swift`、`Resources/durable-storage.js`、`Resources/ios-bridge.js`、`Companion/ios-adapter.js` |

### 2.2 页面、组件、路由、脚本、样式清单

- **页面/屏幕**：日常引导 `#screen-onboard`；日常主页 `#screen-home`（v23）；日常设置 `#screen-settings`；旧日常聊天 `#screen-chat`（新流程通过 `UnifiedUI.openChat → IOSBridge.request('companion.open')` 打开伴侣页）；伴侣页 home/chat/date/group；听歌、睡眠、睡眠兼容版。
- **路由**：日常 `UnifiedUI.openRoute(route)` → 原生 `companion.open` → 子 `WebViewController(companionRoute:)` → 加载 `Companion/index.html#<route>`；`bootTabs()` 解析 `group`、`date`、`date-<char>`、`chat-<char>`、`memory-<char>`、`look-<char>`、`voice-<char>`、`sticker-<char>`、`listen`、`sleep`、`call-<char>` 等；`listen.html?char=` 支持指定角色。
- **组件/浮层**：首页三张角色卡、未读角标、BGM 条、功能抽屉（当前 10 项：群聊、修罗场、约会、听歌、记忆、换装、睡眠、扭蛋、人设广场、设置）、聊天工具条（当前 9 个 `data-tool`：music、memory、look、listen、date、sleep、proactive、shura、incoming）、来电/通话浮层、换装/记忆/音乐面板、贴纸面板、听歌黑胶/进度/音量/来源页签、睡眠 gate/room。
- **脚本清单（关键）**：34 个 Swift 文件；Web 下 56 个 JS、60 个 CSS、6 个 HTML；伴侣页主脚本 `Companion/app.js` 约 4.5k 行，日常 `js/app.js` 约 2.4k 行，`js/engine.js` 约 3.3k 行，`js/unified-ui.js` 约 0.7k 行。
- **资源**：30 首 BGM（`Companion/bgm/*.mp3`）、三套背景/服装/表情立绘、睡眠背景、图标；`Companion/background.js` 为 Android Capacitor BackgroundRunner 脚本，不在 iOS 运行路径。
- **测试/证据**：`Tests/`（Swift 单测）、`UITests/`、`tools/*.cjs`（Playwright 夹具回归）、`tools/check_project.py`、`analysis/` 历史报告与浏览器结果。

### 2.3 UI 缺失、占位、空状态与未接入入口（表 1）

> 先说明：源码中**没有** `TODO/FIXME/待实现/coming soon` 一类可执行占位页面或按钮；发现的问题集中在“空状态文案错误、加载态被清掉、错误态缺失、死控件、统一路由空白”。

| 编号 | 文件 | 行号 | 级别 | 现状 / 问题 | 已做修复或建议 | 验证方式 |
|---|---|---|---|---|---|---|
| U1 | `Companion/app.js`；`css/unified.css` | app.js 4536–4553；unified.css 46 | P1 | 统一路由模式下 `#screen-home` 与 `#tabbar` 被 CSS 隐藏；若 `companion.open` 传 `home`、缺省 route 或未知 route，页面只剩顶栏，整页空白 | **已修复**：`bootTabs` 记录 `routeHandled`，统一宿主下未命中任何子路由时调用 `IOSCompanion.close()` 返回日常主页 | Playwright 回归：`#home`、`#does-not-exist` 均只触发一次 `companion.close` |
| U2 | `Companion/app.js`；`css/v63-fix.css` | app.js 2473；v63-fix.css 1–54 | P2 | 聊天头部状态文本拼接了 `c.sub` 角色简介；v63 为“完整显示在线文案”允许换行，导致 414px 宽下变成三行并挤压立绘舞台 | **已修复**：状态行只保留“AI · 模型名”或“本地对话 · 去设置填 Key”，角色简介不再重复塞进顶栏 | 回归：`#chatSub` 高度 < 30px，文本不含角色简介；截图复核 |
| U3 | `Companion/app.js` | 4199–4239 | P2 | `dateSend` 在 `datePush` 之前创建并插入“他正在想”打字指示器；`datePush → dateRenderLines()` 会清空 `#dateLines` 重建列表，指示器立即消失，AI 等待期间无加载反馈 | **已修复**：先 `datePush` 再插入指示器，并用 `try/finally` 确保回复、异常、渲染失败时都移除指示器并解锁按钮 | `date_probe.cjs`：延迟 450ms 的模型夹具下，请求中 `typing=1` 且按钮禁用；回复后 `typing=0`、按钮恢复 |
| U4 | `js/unified-ui.js`；`Companion/index.html`；`Companion/app.js` | unified-ui.js 36/55/87；index.html 303；app.js 411 | P2 | 统一设置生成并保存“聊天立绘全屏”开关，但 build77 已停用全屏，`normalizeProfile` 强制 `spriteFull=false`，运行时没有消费路径；属于会误导用户的死控件 | **已修复**：从统一设置行为组移除该开关及其读写；伴侣页模态中的旧复选框加 `hidden` 保留节点兼容旧保存代码；历史字段不删除 | 回归：根设置无 `#profile-spriteFull`，`#profile-jealousy` 仍在，保存提示“已保存…”且无异常 |
| U5 | `Companion/listen.html` | 534–536 | P2 | 切到“网易云 · 我喜欢”且歌单为空时，`resetPlaybackUI` 已写对文案，但随后 `renderTracks` 空列表分支又覆盖为“还没有导入歌曲 / 本地音频”，与当前来源矛盾 | **已修复**：空列表标题/副标题按 `musicSource` 区分“还没有同步的歌曲 / 网易云 · 我喜欢”与“还没有导入歌曲 / 本地音频” | 回归：点击 `#sourceNetEase` 后标题、副标题、空态正文均正确 |
| U6 | `Companion/listen.html` | 738–763；791–806 | P2 | 选封面、清空列表在 IndexedDB 打开/写入失败时未捕获 Promise，界面无错误反馈；封面只改内存但无提示，清空列表可能停在旧状态 | **已修复**：封面读取/存储异常均有反馈，IndexedDB 不可用时保留本次内存封面并提示“重启后需重新选择”；清空列表失败也清当前内存列表并提示“重启后可能恢复” | 回归：强制 `indexedDB.open` 抛错，导入一首歌后可设封面、清空列表，气泡分别提示无法写入/清理失败，无 pageerror |
| U7 | `Companion/sleep-lite.html` | 182–183 | P2 | 兼容版只在 `beforeunload` 持久化；iOS 进入后台/被系统回收时 `beforeunload` 不保证触发，累计睡眠时间可能丢失；`visibilitychange` 隐藏时也未保存 | **已修复**：补 `pagehide` 持久化，`visibilitychange` 隐藏时 `persist()`、可见时 `tick()` | 回归：进入睡眠后派发 `pagehide`，canonical 中 `eb_sleep_v1.load > 0` |
| U8 | `Companion/app.js` | 4018–4085 | P2 | 约会选项生成 `dateGenerateChoices`、随机事件 `dateGenerateEvent` 失败时静默回退/返回空，没有“生成中/已回退本地”的可视状态；用户不知道是等待还是失败 | **建议（未改）**：增加选项区的轻量 loading/“本地选项”状态；事件失败给出可忽略提示，不改核心剧情逻辑 | 静态审查 + 手动延迟/失败夹具；当前无异常抛出 |
| U9 | `README.md`；`tools/web-tests.cjs`；`tools/companion-tests.cjs` | README 1/40；web-tests 19；companion-tests 75/123/141 | P2 | 文档标题仍为 build 36、产物写 build35；测试仍断言 13 个宫格、直接等 `#screen-chat.active`、点击 `#lookBtn`；与当前 10 宫格、`companion.open` 路由、响应式隐藏顶栏不一致 | **建议（未改）**：统一到 build94；浏览器套件按当前路由与可见工具按钮更新；把本次针对性回归脚本纳入 `tools/` | 基线复跑：见 4.3，属于测试/文档漂移而非本次引入 |

### 2.4 逻辑 Bug（确定 / 疑似，表 2）

| 编号 | 文件 | 行号 | 级别 | 问题描述与复现路径 | 已做修复或建议 | 验证方式 |
|---|---|---|---|---|---|---|
| B1 | `Companion/app.js` | 2928–2946；3029–3058；2633 | P1 | **确定**：语音输入进行中直接点发送，`send()` 只调用 `stopRecording()` 取消原生录音，未中止 Web Speech 识别；旧 `onresult` 仍会写 `#input`，污染下一条输入。复现：开始录音→输入内容→发送→延迟触发识别结果，输入框被旧文本覆盖 | **已修复**：`stopRecording` 同步中止 `activeRecognition` 并递增 `recordingRun`；`onresult` 校验 `activeRecognition === rec`；`toggleRecording` 回调用 run 代次隔离，旧回调不能写输入/重置新录音状态 | 回归：录音中发送，延迟 final 回调后 `input=""`、`aborted=true`、`recording=false`；修复前复现为 `input='迟到的后半句'`、`aborted=false` |
| B2 | `EmptyBox/RecordingService.swift` | 8–75 | P1 | **确定**：`start()` 的权限回调没有代次校验；权限弹窗未结束时调用 `cancel()`，授权回调仍会创建 `AVAudioRecorder` 并开始录音；挂断/切后台可能仍录。旧代码也未在取消时完成挂起的 `record.start` 请求 | **已修复**：加入 `generation` 与 `pendingStart`；`start` 捕获 token，取消/停止/重复开始递增代次并以 `false` 完成旧请求；权限回调代次不匹配直接返回；失败路径清理临时文件并恢复 `.playback` 分类 | 静态审阅；无 `swiftc`，待 Xcode 编译与真机权限弹窗复现 |
| B3 | `EmptyBox/WebViewController.swift` | 50；129–132；431–449 | P1 | **确定**：`netease.play` 连续点两首歌时，先发请求若后返回会调用 `media.stream` 覆盖后选歌曲；关闭伴侣页后迟到的 `playable` 回调也可能启动播放 | **已修复**：加入 `mediaPlayEpoch`；每次 `netease.play`、`media.import`、`stopCompanionPlayback` 递增；`playable` 回调与 `media.stream` 完成回调均校验 epoch，过期请求返回“播放请求已被更新” | 静态审阅；待真机快速切歌/退出验证 |
| B4 | `EmptyBox/WebViewController.swift` | 311–316 | P1 | **确定**：`companion.open` 的 JS 先执行 `window.__companionOwnsState=true`，再 `JSON.parse` 存档；若存档读取/解析异常，标志保持 true，根页 `Store.flush()` 永远返回 false，之后打开伴侣页持续失败，只能重载 | **已修复**：先 `JSON.parse` 成功，再设置 `__companionOwnsState=true`；异常时不会占用根页写入权 | 静态审阅；错误路径无自动化（现有存储夹具测试可扩展） |
| B5 | `Companion/app.js` | 375–381 | P2 | **确定**：`normalizeBirthday` 只校验 1–12 月、1–31 日，接受 `02-31`、`04-31` 等不存在日期；后续生日通知会滚到错误日期 | **已修复**：用 `new Date(2000, month-1, day)` 回读年月日，非法日期归一为空；2000 为闰年，保留 `02-29` | 回归：预置 `birthday:'02-31'` 启动，原生 `notifications.schedule` 只收到新年 7200–7202，不含生日 7100–7102 |
| B6 | `Companion/app.js` | 2134–2145；2498；`Companion/index.html` 105 | P2 | **确定**：聊天工具条的背景音乐角标是静态“未选择”，`renderMusicPanel` 只更新面板内 `#musicNow`，从不更新 `#toolBgmBadge`；选了歌/重载后仍显示未选择 | **已修复**：新增 `renderBgmBadge()`，由 `renderMusicPanel` 与 `openChat` 调用，按 `state.profile.bgm` 显示曲名或“未选择” | 回归：选第一首后 `#toolBgmBadge` 从“未选择”变为“推理”，面板 `#musicNow` 为“正在播放：推理” |
| B7 | `EmptyBox/ProactiveService.swift` | 42–52 | P2 | **确定**：关闭主动消息会调用 `NotificationService.cancelAutomatic()` 一并移除每日 20:00 提醒；重新开启只 `schedule()` BG 任务，不恢复每日提醒，导致通知永久少一条直到重新请求权限 | **已修复**：启用时在已授权情况下调用 `NotificationService.scheduleDaily()` 重新登记每日提醒 | 静态审阅；待 Xcode 编译/真机通知中心核对 |
| B8 | `Companion/app.js` | 4199–4239；4412–4449 | P2 | **确定**：`groupSend` 把解锁写在函数尾部，注释声称“点击处理器 catch 会重置”，但实际绑定 `addEventListener('click', groupSend)` 没有 catch；`dateSend` 同样无 finally。渲染/意外异常会让按钮永久 disabled、busy 锁不释放 | **已修复**：两函数改为 `try/finally`；群聊 finally 安全清理 typing/成员高亮并解锁；约会 finally 移除 typing、解锁按钮、清 busy；更新注释 | `node --check`；`date_probe` 正常/延迟路径通过；异常路径静态确认 finally 覆盖 |
| B9 | `WebViewController.swift`；`Companion/ios-adapter.js` | WebViewController 39–49；ios-adapter 176–197 | P2 | **确定（代码链路）/待真机**：根页与伴侣页各自创建 `BackgroundMusicService`、`MediaPlaybackService`；根页开始播放 BGM 后打开伴侣页，子页 facade 初始 `paused:true`，面板可能显示“已暂停”；在子页点暂停只发到子控制器空服务，根页播放器仍在响。`bgm-lifecycle` 测试只覆盖“关闭页面清理”，未覆盖跨控制器控制 | **建议（未改）**：把 BGM 做成进程级协调器（共享单例/命令转发 + 状态订阅），或在打开子页时把父控制器当前播放状态注入并转发 `bgm.command`；涉及原生音频所有权，未做小步硬改 | 静态链路复核；真机复现：根页选曲播放→打开聊天→打开背景音乐面板观察状态/暂停 |
| B10 | `Companion/listen.html` | 422–460（`deleteTrack`） | P2 | **疑似/边界**：IndexedDB 曾失败时歌曲进入 `sessionTracks` 内存歌单；之后 IndexedDB 恢复，删除任意曲目会 `loadTracks()` 只读回 IDB，不重新拼接 `sessionTracks`，内存歌可能整批从界面消失（文件并未删除） | **建议（未改）**：`loadTracks` 后始终合并 `sessionTracks`（按 id 去重），或在删除后保留内存列表；需要真机 IndexedDB 恢复场景复现 | 代码路径推演；未在本次改动范围 |

### 2.5 UX 优化（按价值排序，表 3）

| 编号 | 文件 | 行号 | 级别 | 问题 / 机会 | 已做修复或建议 | 验证方式 |
|---|---|---|---|---|---|---|
| X1 | `Companion/app.js` | 4209–4228；4430–4447 | P2 | 群聊/约会 AI 失败只弹 toast 并回退本地，没有像私聊错误气泡那样的持久提示/重试入口；断网或 429 时用户很快不知道刚才用的是本地回复 | **建议（未改）**：在对应消息区追加“AI 未连接，已用本地剧情 · 重试”行内条，复用 `v90-retry` 样式；不要改变现有本地回退逻辑 | UX 走查 + 断网夹具；当前逻辑不抛异常 |
| X2 | `Companion/index.html`；`css/v36-chat.css` | index.html 105；v36-chat.css 76–78 | P2 | 聊天工具条横向滚动且被渐隐 mask 裁切，右侧工具只露出一部分；没有滚动提示/吸附，新用户不一定发现“睡眠/主动/来电”等入口 | **建议（未改）**：给工具条加 `scroll-snap-type:x proximity`、首项留白/末尾滚动提示，或把低频工具收进“更多” | 414px 截图复核；当前工具条可滚动，非阻断 |
| X3 | `Companion/index.html` | 33；105–132 | P2 | 部分图标按钮只有 `title`，没有 `aria-label`（如 `#installBtn`）；动态生成的工具按钮/面板按钮标签依赖标题 | **建议（未改）**：统一在 `bind()`/`ios-adapter` 初始化时为无文本按钮补 `aria-label`；已为 `loop` 补 `aria-pressed` | 静态无障碍扫描；不阻断功能 |
| X4 | `Companion/app.js`；`Companion/index.html` | app.js 2134–2145；index.html 105 | P2 | 背景音乐在主页、伴侣聊天面板、统一设置三处显示状态，状态源不统一；本次只修了伴侣页角标本地状态，跨控制器仍见 B9 | **建议（未改）**：与 B9 的共享 BGM 协调器一起处理，避免三处各自维护 `paused` | 与 B9 同一真机路径 |
| X5 | `README.md`；`tools/web-tests.cjs`；`tools/companion-tests.cjs` | README 1/40；web-tests 19；companion-tests 75/123/141 | P2 | 回归套件/文档停留在 build36、13 宫格和旧 `#lookBtn` 布局，CI 会持续红；新人无法区分真实回归与过期断言 | **建议（未改）**：更新为 build94；13→10 宫格；聊天导航改为断言 `companion.open` 路由请求；换装改用 `#chatTools [data-tool="look"]` | 本次基线复跑见 4.3 |
| X6 | `Companion/index.html`；`EmptyBox/Resources/Web/css/` | index.html 12–19；全目录 | P2 | 伴侣页一次加载 41 个 CSS（含 38 个版本补丁），日常主页 38 个；首屏请求多、级联难排查、压缩收益低 | **建议（未改）**：先做逐屏视觉快照，再合并为 1 个基础层 + 1 个当前补丁层；不要在无视觉基线时直接删文件 | 样式引用扫描：60/60 有引用；无完全重复文件 |
| X7 | `Companion/listen.html` | 689–728；738–764 | P2 | 网易云登录/同步只有一行状态文字，按钮 busy 反馈弱；封面保存失败已有气泡但无重试按钮 | **建议（未改）**：登录/同步期间按钮文案改“正在…”、统一禁用同组按钮；封面失败气泡可加“重新选择” | 手动/夹具走查；现有功能不阻断 |

### 2.6 样式治理结论（versioned CSS）

1. **引用核对**：`EmptyBox/Resources/Web` 下共 60 个 CSS；6 个 HTML 的 `<link rel="stylesheet">` 直接引用覆盖全部 60 个，**没有“零引用可安全删除”的 CSS 文件**；按归一化文本比较也**没有完全重复文件**。因此本次不删除、不合并、也不改动任何 CSS；治理说明只写入本报告。`tools/check_project.py` 会对原始 APK 的 Web 资源做逐字节哈希校验，直接给 `css/style.css` 加注释会破坏该校验，故未在 CSS 内落注释。
2. **加载规模**：`Companion/index.html` 引 41 个 CSS（`styles.css`、`ios-companion.css`、`unified.css` + 38 个版本补丁）；`index.html` 引 38 个；`listen.html` 22 个；`sleep.html` 11 个；`sleep-lite.html` 9 个。
3. **重复覆盖热点（同选择器出现次数，来自静态扫描）**：
   - `body.v23-main #screen-settings .settings-save.v36-save-bar`：13 次（`v36-settings`、`v37-calib`、`v38-calib`、`v40-calib`、`v41-c`、`v49-fix`、`v67-fix`×2、`v71-fix`、`v72-fix`、`v80-fix`×3）。
   - `body.v23-companion #callOverlay.v36-call #callTranscript`：12 次（`v36-chat`、`v40-calib`、`v41-a`、`v58-fix`×3、`v59-fix`×4、`v60-fix`×2）。
   - `body.v23-main #screen-settings .settings-body`：12 次（`v36-settings`×2、`v37-calib`、`v40-calib`、`v41-c`、`v49-fix`、`v50-fix`、`v67-fix`、`v71-fix`、`v72-fix`、`v80-fix`×2）。
   - `body.v23-companion .chat-head`：11 次（`v23`×3、`v36-chat`、`v37-calib`、`v40-calib`×2、`v43-fix`、`v44-fix`、`v63-fix`×2）。
   - `body.v23-listen .vinyl`：11 次（`v23`×2、`v36-screens`×2、`v37-calib`×2、`v38-calib`、`v40-calib`、`v48-fix`、`v68-fix`、`v70-fix`）。
4. **确认的死选择器/死代码**：
   - `css/v36-chat.css:428–434` 的 `#v36-mode-full`、`#v36-mode-topwin`、`#v36-mode-half`、`#v36-mode-face` 选择器在 HTML/JS 中均无对应控件；属于历史样式残留，未删除（需视觉回归）。
   - `js/v46-fix.js` 未被任何 HTML/JS 引用（仅 `analysis/v670` 的说明提及）；为死脚本，未删除。
   - `Companion/background.js` 未被 Web 层引用，但它是 Android Capacitor BackgroundRunner 脚本，不属于 iOS 路径，**不应按死代码删除**。
   - `Companion/sleep-lite-standalone.html` 未被其他页面引用，是独立备用页，保留。
   - `Companion/app.js:411` 强制 `spriteFull=false`，`applySpriteMode`/`toggleSpriteMode` 相关路径在 build77 后基本不可达；可见死控件已移除，JS 死路径留待后续清理。
5. **后续合并候选（未执行）**：`v42/v43/v44`（仅伴侣首页）、`v58–v66`（来电/通话补丁链）、`v68–v70`（听歌补丁链）、`v37/v38/v40-calib`（校准覆盖层）。合并前必须保存逐屏截图与 `prefers-reduced-motion`、浅色、横屏、小屏基线。

## 3. 阶段二：修复记录（文件 + 位置 + 改了什么 + 为什么）

| 文件 | 位置 | 改动 | 原因 |
|---|---|---|---|
| `EmptyBox/Resources/Web/Companion/app.js` | 375–381 | `normalizeBirthday` 增加真实日期回读校验 | 阻止 `02-31` 等非法生日进入持久化与通知 |
| 同上 | 2134–2145；2498 | 新增 `renderBgmBadge()`；`renderMusicPanel`、`openChat` 调用 | 修复聊天工具条 BGM 角标永远“未选择” |
| 同上 | 2473 | `#chatSubText` 只显示 AI/本地状态，不再拼角色简介 | 避免 v63 允许换行后把顶栏撑成三行 |
| 同上 | 2928–2946；3029–3058 | 新增 `recordingRun`、`onresult` 活跃识别校验；重写 `stopRecording`/`toggleRecording` 取消路径 | 发送/停止/重复开始录音时隔离旧回调，防止旧识别文本覆盖输入框 |
| 同上 | 4199–4239 | `dateSend` 把 typing 插入移到 `datePush` 后，包 `try/finally` | 修复“他正在想”被 `dateRenderLines` 清掉，并保证异常时解锁按钮 |
| 同上 | 4412–4449 | `groupSend` 包 `try/finally` 释放 `groupBusy` 与按钮 | 兑现注释所称的异常保护，避免渲染异常导致永久禁用 |
| 同上 | 4536–4553 | `routeHandled` 跟踪路由；统一宿主下未命中路由时 `IOSCompanion.close()` | 修复 `#home`/未知路由空白页，回到日常主页 |
| `EmptyBox/Resources/Web/Companion/listen.html` | 534–536 | 空歌单标题/副标题按来源区分 | 修复网易云空歌单误显示本地导入文案 |
| 同上 | 738–763 | 封面选择增加扩展名兜底、IndexedDB 失败保留内存封面并提示 | 消除未捕获 Promise、无反馈和“看似没反应” |
| 同上 | 784–806 | `loop` 同步 `aria-pressed`；清空列表捕获 IDB 异常并给当前内存清理提示 | 无障碍状态一致；存储失败时 UI 仍可预期 |
| `EmptyBox/Resources/Web/Companion/sleep-lite.html` | 182–183 | 增加 `pagehide`；`visibilitychange` 隐藏时持久化 | 避免兼容版切后台/被回收时丢累计睡眠 |
| `EmptyBox/Resources/Web/Companion/index.html` | 303 | 给 `f-spritefull` 旧复选框加 `hidden` | 保留旧节点/保存代码兼容，但不展示已失效的全屏开关 |
| `EmptyBox/Resources/Web/js/unified-ui.js` | 36、55、87 | 从统一设置读写/行为组移除 `spriteFull` | 清理实际不工作的“聊天立绘全屏”控件；历史字段仍由 profile 合并保留 |
| `EmptyBox/WebViewController.swift` | 50；129–132；431–449 | 新增 `mediaPlayEpoch`；`stopCompanionPlayback`、`netease.play`、`media.import` 递增并校验 epoch | 阻止迟到的网易云音源回调覆盖新歌或关闭后启动播放 |
| 同上 | 311–316 | `companion.open` 改为先解析成功再置 `__companionOwnsState=true` | 解析失败不再永久锁死根页存档写入 |
| `EmptyBox/RecordingService.swift` | 8–75 | 新增 `generation`、`pendingStart`；取消/停止完成挂起请求；权限回调校验代次；统一清理临时文件/会话 | 修复授权弹窗期间挂断仍开始录音，以及旧请求悬挂 |
| `EmptyBox/ProactiveService.swift` | 42–52 | 重新启用主动消息时，已授权则重新 `scheduleDaily()` | 修复关→开主动消息后每日 20:00 提醒消失 |
| `review-report.md` | 新建 | 本报告 | 交付审查、修复、验证与后续清单 |

> 未改动 `project.yml`、版本号、产品核心剧情/模型协议、`NetEaseMusicService` 接口、密钥配置，也未改动任何 CSS 文件；未写入任何 API Key / 私密配置；未执行 git commit / push。

## 4. 阶段三：自检与验证

### 4.1 已执行检查

| 检查 | 命令 / 方式 | 结果 |
|---|---|---|
| 修改 JS 语法 | `node --check EmptyBox/Resources/Web/Companion/app.js`、`.../js/unified-ui.js`、`.../Companion/ios-adapter.js` | PASS |
| 内联脚本语法 | 提取 `listen.html`、`sleep.html`、`sleep-lite.html` 的 `<script>` 后 `node --check` | PASS |
| 项目自带检查 | `python tools/check_project.py` | PASS；56 个 JS 语法、5 个内联脚本、索引引用存在、plist/entitlements、凭据字面量扫描均通过 |
| HTML/CSS/Swift 结构 | Python `lxml` 解析 6 个关键 HTML（无重复 id）；60 个 CSS 做去注释/字符串后的括号平衡；3 个改动 Swift 做粗粒度分隔符平衡 | PASS（仅结构校验，不等于编译） |
| 定向回归 | 临时 Playwright（Chromium + 本机 Chrome，非项目内复制）：统一 home/未知路由、BGM 角标、录音中发送、非法生日、根设置死控件、sleep-lite `pagehide`、听歌空态/IDB 失败兜底 | **6/6 PASS**（`C:/Users/Lenovo/AppData/Local/Temp/dsh-review/regression-results.json`） |
| 约会加载态 | 临时 Playwright `date_probe.cjs`：450ms 延迟模型夹具 | PASS：请求中 typing=1/按钮禁用；回复后 typing=0/按钮恢复 |
| BGM 生命周期静态回归 | `node tools/bgm-lifecycle-tests.cjs` | PASS：关闭页面释放音频、弱桥接、过期请求保护 |
| 语音流水线单测 | `node tools/speech-latency-tests.cjs` | PASS：两行预取、显式播放、取消、缓存隔离、错误 |
| 持久化夹具 | `NODE_PATH=... TEST_ENGINE=chromium node tools/durable-storage-tests.cjs` | 8 个功能断言 PASS；最后 `no page exceptions` FAIL，错误数组为 3 条预期内的“存档读取失败（测试夹具）”（读失败夹具故意触发的 pageerror，非本次改动；建议修测试夹具） |

### 4.2 未执行 / 限制

- **Swift 编译未执行**：本机 `where swiftc`、`where xcodebuild` 均为 `NO_SWIFTC` / `NO_XCODEBUILD`，Windows 无法编译 iOS 16 目标；`RecordingService`、`ProactiveService`、`WebViewController` 改动仅静态审阅。
- **真机/模拟器未执行**：未在 iPhone 11 / iOS 16.6 或 TrollStore 安装包上验证；录音权限取消、网易云快速切歌、通知开关恢复、跨控制器 BGM 需真机补验。
- **真实第三方服务未验证**：无真实 AI / MiniMax / 网易云账号与密钥，浏览器夹具仅验证应用协议/状态机。
- **`WKWebView` 与桌面 Chromium 差异**：浏览器夹具能验证 DOM/JS 状态机，不代替 iOS WebKit 的权限、音频会话、键盘和生命周期验收。

### 4.3 既有套件基线失败（未由本次改动引入）

1. `NODE_PATH=... TEST_ENGINE=chromium node tools/web-tests.cjs`
   - `chromium:first-launch` PASS。
   - `chromium:onboarding-home` FAIL：`10 !== 13`。当前 `js/unified-ui.js:351–361` 的 `actions` 数组为 10 项（群聊、修罗场、约会、听歌、记忆、换装、睡眠、扭蛋、人设广场、设置），测试/README 仍按 13 项旧宫格断言。
   - 旧 `chromium:chat-navigation` 期望根页 `#screen-chat.active`，现流程是通过 `companion.open` 打开子页（历史 `analysis/browser-tests/webkit-failure.json` 同样记录该失败）。
2. `NODE_PATH=... TEST_ENGINE=chromium node tools/companion-tests.cjs`
   - `boot-shared-state`、`three-enhanced-chats-offline`、`voice-prepares-during-chat-reveal-and-prefetches-next-line`、`canonical-round-trip-preserves-legacy` 均 PASS。
   - 随后在 `outfits-background-and-memory` 等待 `#lookBtn` 时超时：当前响应式顶栏把该按钮隐藏，可见入口是 `#chatTools [data-tool="look"]`；测试选择器过期。未把此失败当作产品回归，也未修改测试文件（避免用改测试掩盖问题）。

## 5. 后续建议改动清单（按优先级）

| 优先级 | 事项 | 涉及文件 | 说明 |
|---|---|---|---|
| P1 | 在 macOS + Xcode 16 生成工程并编译，跑 `EmptyBoxTests`/`EmptyBoxUITests`；真机验证录音取消、网易云快速切歌、通知开关、BGM 跨页 | `RecordingService.swift`、`WebViewController.swift`、`ProactiveService.swift`、`Tests/` | 本次唯一未完成的验证层级；任何 Swift 编译告警/行为差异先修再发 build |
| P1 | 统一 BGM 所有权：根页/伴侣页共享一个协调器或把子页 `bgm.play/pause/command` 转发到活动服务，并订阅状态 | `WebViewController.swift`、`BackgroundMusicService.swift`、`Companion/ios-adapter.js`、`Companion/app.js` | 解决 B9 跨页状态错、子页暂停无效；不要只做 UI 假同步 |
| P2 | 把本次临时定向回归落盘到 `tools/`，并更新 `web-tests.cjs`/`companion-tests.cjs` 的过时断言（10 宫格、`companion.open`、可见 `data-tool="look"`） | `tools/*.cjs`、`README.md` | 让 CI 恢复“失败即真回归”；同时把 README 标题/产物版本更新到 build94 |
| P2 | 群聊/约会 AI 失败增加行内“本地剧情/重试”提示；约会选项/事件生成加轻量 loading/本地回退状态 | `Companion/app.js` | 提升断网/429 时的可解释性和可恢复性，不改变核心剧情方向 |
| P2 | 样式收敛：先建立逐屏视觉快照，再合并 `v42/v43/v44`、`v58–v66`、`v68–v70`、`v37/v38/v40-calib` 补丁；确认后删除 `js/v46-fix.js` 与 `css/v36-chat.css:428–434` 死选择器 | `EmptyBox/Resources/Web/css/`、`js/v46-fix.js` | 当前 60 个 CSS 全部有引用，不能盲删；合并需覆盖浅色、横屏、小屏、大字号、减少动态效果 |
| P2 | 给所有仅 `title` 的图标按钮补 `aria-label`；听歌网易云登录/同步增加明确 busy 文案与同组按钮禁用；封面失败提供重新选择入口 | `Companion/index.html`、`Companion/listen.html`、`Companion/app.js` | 无障碍与状态反馈；`loop` 的 `aria-pressed` 已补 |
| P2 | 处理 `listen.html` 内存歌单在 IndexedDB 恢复后删除时的合并边界（B10） | `Companion/listen.html` | `loadTracks()` 后合并 `sessionTracks`（按 id 去重），补一个“先失败后恢复”夹具 |
| P3 | 统一 `sleep.html` 与 `sleep-lite.html` 计时/持久化模块，减少双实现漂移；删除 build77 遗留的 `spriteFull` 不可达代码 | `Companion/sleep*.html`、`Companion/app.js`、`css/v36-chat.css` | 行为已部分修复，重构前保留当前可用路径 |
| P3 | 为 `tools/durable-storage-tests.cjs` 的读失败夹具明确预期 pageerror，或把预期错误从 `errors` 中分离 | `tools/durable-storage-tests.cjs` | 当前 8 个功能断言通过，仅最后“无异常”断言被夹具故意错误干扰 |
