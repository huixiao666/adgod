# HarmonyOS AdGod 1.0.1 实测与统计详情优化文档

**副标题：** 1.0.1 包真机功能测试 · sing-box 串联修复 · 出境易 Chrome 实测 · 统计下钻与按钮优化

| 项目 | 内容 |
| --- | --- |
| 会话日期 | 2026-12-31（20:27 – 21:45，Asia/Shanghai） |
| 交付目录 | `E:\Program Files\1` |
| 鸿蒙源码工程 | `E:\1\adgod-harmony` |
| 测试设备 | HarmonyOS 设备 `7NZBB26907001385`（API 26） |
| 被测应用 | `com.adgod.harmony` 1.0.1（versionCode 1000001） |
| 串联应用 | sing-box `com.singuedene.singbox` 1.1.22（内核 1.15.0-beta.6） |
| 浏览器 | 出境易 `com.easy.hmos.abroad` 容器内 Chrome（桌面快捷方式） |
| 最终交付包 | `HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap`（6,191,980 字节） |
| 最终 SHA-256 | `50b40aac34556d9bd88e246d9009a45479f26ed375f54aa4265ae65886d53390` |

---

## 目录

1. 结论摘要
2. 环境与工具
3. 1.0.1 安装包校验与安装
4. 功能测试
   - 4.1 保护启动与代理监听
   - 4.2 四类规则拦截测试
   - 4.3 分类开关测试（未完成说明）
   - 4.4 自定义规则测试
   - 4.5 规则查看器（1.0.1 状态说明）
5. 重要发现：PC 侧 AdGuard 对代理测试的干扰
6. sing-box + AdGod 串联：问题、修复与验证
7. 出境易 Chrome 实测
8. 统计详情下钻与按钮优化（代码改动）
   - 8.1 需求与设计
   - 8.2 统计详情弹窗覆盖的入口
   - 8.3 代码位置索引
   - 8.4 StatsStore 改动
   - 8.5 构建结果
   - 8.6 真机验证记录
9. 交付物与校验
10. 已知问题、副作用与后续建议
11. 附录：关键路径与命令速查

---

## 1. 结论摘要

- **1.0.1 应用可正常安装、启动、开启保护**，本地过滤代理监听 `127.0.0.1:8888`；广告拦截、跟踪保护、浏览安全、烦人元素四类规则在代理层均能命中并拦截，日志分类与命中规则正确。
- **发现并定位了 PC 侧测试干扰**：Windows 上运行的 AdGuard for Windows（`Adguard.exe` / `AdguardSvc.exe`）会拦截发往 `127.0.0.1` 代理端口的明文 HTTP 请求，对部分广告域名直接返回 `500 Request Blocked`（即使 AdGod 已停）。此前会话中“500 由 AdGod 返回”的判断不准确，本次已用“停掉 AdGod 仍返 500”的对照实验证实，并在测试中改用宿主不拦截的干净域名规避。
- **修复了 sing-box 与 AdGod 的串联**：手机上的「配置 1」只有 `ADGOD` 出站（http 127.0.0.1:8888），缺少路由规则 `{"inbound":["tun-in"],"outbound":"ADGOD"}`，导致 sing-box VPN 启动后流量完全绕过 AdGod。本次基于「配置 1」补上该规则生成新配置并导入为「导入 2」，实测 `tun-in → ADGOD → mixed-in(7890) → 节点/DIRECT` 全链路生效，AdGod 日志出现真实手机流量并正确拦截。
- **出境易 Chrome 实测通过**：Chrome 新标签页经链路正常加载；`doubleclick.net` 被拦截（HTTPS 隧道 403 + HTTP 拦截，Chrome 页面空白）；`www.sina.com.cn` 首次超时、重试后正常加载，加载过程中 `beacon.sina.com.cn` 被按 SNI 拦截（隐私与追踪）。
- **完成统计下钻与按钮优化并已真机验证**：新增统一的「统计详情」弹窗，统计页/首页/日志页/应用页的所有统计信息均可点击查看明细；域名详情支持实时规则判定展示与「加入放行/拦截列表」操作；首页统计胶囊、日志卡片、可点行均补齐 `›` 提示与点击热区。

---

## 2. 环境与工具

| 项 | 值 |
| --- | --- |
| hdc | `E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe` |
| 构建命令 | `hvigorw.js assembleHap --mode module -p product=default --no-daemon`（node/hvigor 位于 DevEco Studio 目录） |
| 设备连接 | USB，`hdc list targets` 返回 `7NZBB26907001385` |
| UI 自动化 | `uitest uiInput click/swipe/inputText/dumpLayout`、`snapshot_display` 截图 |
| 文件传输 | 本环境 git-bash 下 `hdc file recv` 会将远端路径拼到自己的 cwd 导致失败，改用 PowerShell 执行 `hdc file recv/send` 正常 |

> 注意：手机曾两次断开 hdc 连接（`list targets` 为空、USB 设备消失），重连后恢复；会话中出现 `hdc kill/start` 后需重新执行 `hdc fport`。

---

## 3. 1.0.1 安装包校验与安装

### 3.1 初始 1.0.1 包（优化前）

| 文件 | 大小（字节） | SHA-256 |
| --- | ---: | --- |
| `HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap` | 6,096,342 | `7628988091dc1239c6ff49f0b6d882800749476226dce57da43a450991c6cc55` |
| `HarmonyOS-AdGod-1.0.1-AdGuardRules-unsigned.hap` | 6,037,358 | — |

与同名 `.sha256` 文件一致；包内 `resources/rawfile/adgod_rules.json` 为 197,929 条规则的最终版（ads 74,433 / privacy 121,298 / security 1,969 / annoyances 229），`entry/src/main/ets` 编译为 `ets/modules.abc`，应用版本 1.0.1 / versionCode 1000001。

### 3.2 安装与启动

```powershell
Set-Location 'E:\Program Files\1'
& $hdc install -r 'E:\Program Files\1\HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap'
& $hdc shell "aa force-stop com.adgod.harmony; aa start -a EntryAbility -b com.adgod.harmony"
```

结果：`install bundle successfully`、`start ability successfully`。`bm dump` 确认设备版本 1.0.1（1000001）。

---

## 4. 功能测试

### 4.1 保护启动与代理监听

1. 首次打开为「保护已暂停」。
2. 点击首页圆形总开关 → 显示「保护已启用」，底部提示 `sing-box 串联 · 127.0.0.1:8888 → 7890`。
3. 设备侧验证监听：

```text
tcp  0  0  127.0.0.1:8888  0.0.0.0:*  LISTEN  uid=20020219(com.adgod.harmony)
```

4. 安装新 HAP 或强杀应用后保护不会自动恢复（`启动自动保护` 默认关闭），需要重新点开总开关；此时 sing-box VPN 仍在运行，会导致手机流量短暂全部失败（见第 10 节建议）。

### 4.2 四类规则拦截测试

测试方式：PC 侧 `curl` / Python socket 经 `hdc fport tcp:18888 tcp:8888` 访问设备上的 AdGod 代理，分别发 **明文 HTTP（绝对 URI）** 与 **HTTPS CONNECT** 请求；同时查看 AdGod 请求日志与内核/应用日志确认由 AdGod 自身做出判定。

#### 4.2.1 有效的判定结果（HTTPS CONNECT 403 / 干净域名 HTTP）

| 分类 | 测试域名 | HTTP 明文 | HTTPS CONNECT | AdGod 日志分类 / 命中规则 |
| --- | --- | --- | --- | --- |
| 广告拦截（ads） | `ads.pubmatic.com` | 受宿主干扰（见 5 节） | `403 Forbidden` | 广告域名 · `ads.pubmatic.com` |
| 广告拦截（ads） | `pubads.g.doubleclick.net` | 受宿主干扰 | `403 Forbidden` | 广告域名 |
| 跟踪保护（privacy） | `doubleclick.net` | `204 No Content` | `403 Forbidden` | 隐私与追踪 · `doubleclick.net` |
| 跟踪保护（privacy） | `www.google-analytics.com` | 受宿主干扰 | `403 Forbidden` | 隐私与追踪 · `google-analytics.com` |
| 浏览安全（security，IP 规则） | `1.61.203.231` | `403 Forbidden` | `502`（无 SNI，连接上游失败） | 安全防护 · `1.61.203.231` |
| 浏览安全（security，主机规则） | `198-macros.com` | `403 Forbidden` | `403 Forbidden` | 安全防护 · `198-macros.com` |
| 烦人元素（annoyances） | `ads.linkedin.com` | 受宿主干扰 | `403 Forbidden` | 骚扰拦截 · `ads.linkedin.com` |
| 烦人元素（annoyances） | `ad.chatpad.jp` | 受宿主干扰 | `403 Forbidden` | 骚扰拦截 · `ad.chatpad.jp` |
| 正常放行 | `example.com` / `baidu.com` / `www.bing.com` | `502 Bad Gateway` | `502 Bad Gateway` | 放行，上游 127.0.0.1:7890（上游未启动故 502） |

说明：

- AdGod 对命中规则的非安全类**明文 HTTP** 请求返回 `204 No Content`，对安全类或 `CONNECT` 请求返回 `403 Forbidden`；放行请求转发上游代理，上游未运行时返回 `502 Bad Gateway`。
- `198-macros.com`、`22qq-client.com` 等主机名来自 1.0.1 新增的安全分类 522 条主机规则；IP 规则 1,427 条均为公网单播地址。
- 规则判定优先级在实测中表现正确：`doubleclick.net` 命中「隐私与追踪」、`ads.pubmatic.com` 命中「广告域名」、`1.61.203.231` 命中「安全防护」、`ads.linkedin.com` 命中「骚扰拦截」。

#### 4.2.2 设备日志（请求日志页）验证

- 日志页「拦截 / 放行 / 错误」筛选与计数正常；每条记录显示动作、分类标签、时间、域名、命中规则、详情（`HTTPS 隧道已拦截` / `HTTP 请求已拦截` / `放行，上游 127.0.0.1:7890`）和端口。
- 日志最多保留最新 300 条；「清空」可用。

### 4.3 分类开关测试（未完成，需复测）

- 在「保护 → 广告拦截」详情页关闭开关后，页面正确显示「已关闭」「广告拦截 已关闭」。
- 但随后用 PC `curl` 测得的 `ads.pubmatic.com` / `pubads.g.doubleclick.net` 仍为 `500 Request Blocked`，**无法区分是 AdGod 没生效还是宿主 AdGuard 注入**（5 节证实是后者）。AdGod 日志中该时间段没有这两条域名的记录，倾向于是宿主侧返回。
- **结论：分类开关对拦截判定的实际影响本次未取得干净证据，需在关闭 PC 端 AdGuard 或直接在手机端用 Chrome 访问受控域名后复测。** 关闭后已重新打开广告拦截开关。
- 自定义规则、统计详情、单域名放行/拦截的优先级与生效已在手机端（经 sing-box 真实流量）验证通过（见 8.6）。

### 4.4 自定义规则测试

通过「统计 → 域名详情 → 加入放行列表」完成端到端验证（8.6 有记录）：

1. `beacons.gcp.gvt2.com` 原判定为「拦截 · 广告域名 · 命中规则 gvt2.com」。
2. 点击「加入放行列表」→ toast「已加入自定义放行：beacons.gcp.gvt2.com」；详情刷新为「当前规则判定：放行 · 自定义放行 · beacons.gcp.gvt2.com」，按钮变为「已在放行列表」。
3. 进入「保护 → 自定义规则」：自定义放行显示 1 个域名 `beacons.gcp.gvt2.com`；点击「移除」后恢复 0 个域名，自定义拦截 0 个域名。
4. 该页提示支持粘贴 AdGuard 规则行（`||ads.example.com^`）自动提取域名，本次未重复验证（此前版本已验证）。

### 4.5 规则查看器（1.0.1 状态说明）

- 1.0.1 的规则查看器代码与规则数据未做改动；上一会话已在真机验证入口、分类切换、搜索、滚动、关闭、分类页按钮均正常（见《HarmonyOS-AdGod-会话总结文档.md》）。
- 本会话重点为测试与统计优化，未对规则查看器做回归操作；安装新 HAP 后应用数据保留，设备安全分类仍为 2,490 条（含历史 OpenPhish 持久化的 521 条），总规则显示 198,450 条。

---

## 5. 重要发现：PC 侧 AdGuard 对代理测试的干扰

### 5.1 现象

- 用 PC `curl --proxy http://127.0.0.1:18888 http://ads.pubmatic.com/` 得到：

```http
HTTP/1.1 500 Request Blocked
Connection: close
Content-Type: text/plain
Content-Length: 0
Access-Control-Allow-Origin: http://ads.pubmatic.com/
Access-Control-Allow-Credentials: true
```

- 该响应带 CORS 头、正文为空、固定为 `500 Request Blocked`，而 `doubleclick.net` 却返回 AdGod 风格的 `204 No Content`。

### 5.2 对照实验

1. `hdc shell "aa force-stop com.adgod.harmony"` 停掉设备端 AdGod（8888 无 LISTEN）。
2. 仍经 `hdc fport` 的 `127.0.0.1:19999`（映射设备 8888）请求 `http://ads.pubmatic.com/` → **仍返回 `500 Request Blocked`**；而 `doubleclick.net` / `example.com` 返回 `000`（连接被关闭，说明请求到达 hdc 后因设备端无监听被断开）。
3. 宿主进程列表存在 `Adguard.exe`（PID 4604 服务 `AdguardSvc.exe`、PID 8500 界面）。
4. 结论：**PC 上的 AdGuard for Windows 在网络层拦截了本机代理连接里的部分广告域名**，与 AdGod 无关；`500 Request Blocked` 是宿主 AdGuard 的拦截响应，不是 AdGod 的。

### 5.3 受影响与不受影响的测试

- 宿主 AdGuard 会拦截（宿主单独测试即返回 500）：`ads.pubmatic.com`、`pubads.g.doubleclick.net`、`www.google-analytics.com`、`ads.linkedin.com`、`ad.chatpad.jp`、`cmp.quantcast.com` 等常见广告/追踪域。
- 宿主不拦截（宿主单独测试为 000，可用于 PC 侧干净测试）：`doubleclick.net`、`scorecardresearch.com`、`hotjar.com`、`mixpanel.com`、`segment.io`、`amplitude.com`、`bugsnag.com`、`newrelic.com`、`adjust.com`、`1.61.203.231`、`1.92.101.221`、`4eclient.com`、`65512.cfd`、`198-macros.com`、`22qq-client.com`、`2goelectricity.cloud`、`123.ywxww.net`、`mediavisor.doubleclick.net`、`ad.tehno-rating.ru`、`instagram.astv.ru`、`knopka.fishurl.ru`、`example.com`、`baidu.com` 等。

### 5.4 后续测试建议

- 在 PC 侧做代理对照测试前，暂停 AdGuard for Windows 的保护（托盘 → 暂停保护），或改用**手机端浏览器**发起测试流量（手机上的 AdGod → sing-box 链路不受宿主影响）。
- 修正历史认知：上一会话文档中“`500 Request Blocked` 是本应用返回”的说明应以此节为准。

---

## 6. sing-box + AdGod 串联：问题、修复与验证

### 6.1 初始状态与问题现象

| 步骤 | 结果 |
| --- | --- |
| AdGod 开启保护 | 正常，监听 127.0.0.1:8888 |
| 打开 sing-box（`com.singuedene.singbox`，1.1.22）点击启动 | VPN 启动成功：状态栏 VPN 图标、节点测速正常（约 179 ms）、上传/下载有速率、`vpn-tun` 接口 30.0.0.1 |
| 检查 AdGod 首页计数（原 27/12） | 未变化；请求日志无新记录 |
| 查看 sing-box `kernel.log` | 只有启动日志和 urltest 测速，没有任何 `outbound/http[ADGOD]` 连接 |
| 结论 | **流量没有进入 AdGod**，sing-box 启动不代表已串联 |

### 6.2 根因

- 读取 sing-box 当前启用配置「配置 1」的原文（1,072 行，24,282 字节，位于设备 `/data/app/el2/100/base/com.singuedene.singbox/haps/entry/files/official/配置 1.json`）：
  - `inbounds`：`tun-in`（tun，auto_route）+ `mixed-in`（127.0.0.1:7890）。
  - `outbounds`：已包含 `{"type":"http","tag":"ADGOD","server":"127.0.0.1","server_port":8888}`。
  - `route.rules`：`ADGOD` 只在出站定义中出现 1 次，**没有任何路由规则把流量指向 ADGOD**。
- 对照仓库 `dist/singbox-adgod-chain-config.json` 与「导入 1」：正确串联需要在 `route-options` 规则之后插入：

```json
{ "inbound": ["tun-in"], "outbound": "ADGOD" }
```

- 为什么不能直接用「导入 1」：该配置来自 sing-box 1.1.5 基础模板，规则集路径仍是 `__RULES_DIR__` 占位符未解析，proxy 出站只有 `DIRECT`，不能作为可用日常配置。

### 6.3 修复过程（未改动原「配置 1」）

1. 通过 `hdc file recv` 取回 `配置 1.json`，本地备份为 `E:\1\adgod-harmony\.hvigor\sbcfg\cfg1_orig.json`。
2. 用脚本在 `route-options`（原索引 2）之后插入 `{"inbound":["tun-in"],"outbound":"ADGOD"}`，得到新配置（24,418 字节，规则数 26 → 27），保存为 `E:\1\adgod-harmony\.hvigor\sbcfg\AdGod-chain.json`。
3. 由于手机应用沙箱目录对 shell 不可写（`cp` / `hdc file send` 均 permission denied），改用公开目录中转：`hdc file send` 把 `AdGod-chain.json` 送到设备 `/storage/media/100/local/files/Docs/Download/AdGod-chain.json`。
4. 在 sing-box 应用内：配置列表 →「从文件导入配置」→ 文件选择器 →「下载」→ 选择 `AdGod-chain.json` → 导入成功并自动切换为「导入 2」。设备端 `official/导入 2.json` 经核对包含 `ADGOD` 规则（索引 3）与出站定义。
5. 在 sing-box 中点击启动。

> 曾尝试的其它导入途径：新建配置并填远程 URL 被应用拒绝（要求 `https://`，禁止明文 http）；「配置 1」自身未能直接写入，故保留为原始备份。

### 6.4 修复后的验证

| 验证点 | 结果 |
| --- | --- |
| sing-box VPN | `com.singuedene.singbox:vpn` 进程运行，`vpn-tun` 30.0.0.1 |
| 内核日志（`official/kernel.log`） | `inbound/tun[tun-in]: inbound connection to 113.96.130.61:443` → `outbound/http[ADGOD]: outbound connection to 113.96.130.61:443`；随后出现 `inbound/mixed[mixed-in]: inbound connection to www.sina.com.cn:443` → `outbound/direct[DIRECT]`（国内域名直连）或经节点出站 |
| 放行链路 | AdGod 日志：`放行，上游 127.0.0.1:7890`；`traffic.json` 中 `chains: ["ADGOD"]`，回注后 `chains: ["🐟 AnyTLS","📦 sing-box","🚦 FINAL"]`（例：example.com）、`["DIRECT","🇨🇳 国内流量"]`（例：dbankcloud 域名） |
| HTTP 明文 / HTTPS | 华为浏览器与出境易 Chrome 请求均进入 AdGod 日志，出现真实域名（如 `android.googleapis.com`、`beacons.gcp.gvt2.com`、`newsfeed-drcn.cloud.dbankcloud.cn`、`www.google.com`、`www.sina.com.cn`） |
| 拦截生效 | AdGod 统计从 402/26/376（总/放行/拦截）涨到 617/26/591，随后 799/170/629；日志出现 `拦截 · 隐私与追踪 · beacon.sina.com.cn · HTTPS 隧道已拦截（按 SNI 域名）` |

### 6.5 关键注意点

- 规则必须位于 `route-options` 之后、业务分流规则之前，且只匹配 `tun-in`（不能包含 `mixed-in`，否则 AdGod 回注流量会再次进入 ADGOD 形成回环）。
- 启动顺序：先开 AdGod 保护（8888 监听），再启动 sing-box VPN；AdGod 停止时 VPN 内所有流量会失败。
- 新装 HAP / 强杀 AdGod 后保护默认暂停，建议在 AdGod 设置里打开「启动自动保护」，或在安装后第一时间手动开启保护。

---

## 7. 出境易 Chrome 实测

### 7.1 环境说明

- 设备上**没有独立安装的 Chrome / Google 浏览器包**（`bm dump -a` 共 216 个包，无 `com.google.*`、`chrome` 相关包）。Chrome 运行在出境易 `com.easy.hmos.abroad` 容器内，用户把桌面快捷方式「Chrome」拉出后，可通过桌面图标直接进入。
- 通过 `uitest uiInput click 700 1230` 点击桌面 Chrome 快捷方式启动，Chrome 以新标签页打开，状态栏显示 VPN 图标。

### 7.2 测试结果

| 测试项 | 结果 |
| --- | --- |
| 新标签页加载 | 正常（Google 搜索框、发现内容加载）；AdGod 日志出现 Chrome 的 `android.googleapis.com`、`notifications-pa.googleapis.com`、`discover-pa.googleapis.com`、`beacons3.gvt2.com` 等放行记录 |
| 访问 `doubleclick.net` | HTTPS 隧道被 AdGod 拦截（403），Chrome 先显示「此网站不支持安全连接」；点「继续访问网站」走 HTTP 后页面空白；AdGod 统计 `doubleclick.net` 拦截 9 次 |
| 访问 `www.sina.com.cn` | 首次出现 `ERR_TIMED_OUT`；重试/后续加载成功，显示新浪移动页面；加载过程中 AdGod 多次拦截 `beacon.sina.com.cn`（隐私与追踪，按 SNI 的 HTTPS 隧道拦截），同时放行 `beacons.gcp.gvt2.com` 等 |
| 访问 `https://example.com/` | 通过华为浏览器验证页面正常显示；Chrome 侧同域名链路在日志中经 `ADGOD → mixed-in → AnyTLS` 放行成功 |
| 请求日志 | 日志页显示 Chrome/系统真实请求：300 条中拦截 55、放行 245、错误 0（截至当时） |

### 7.3 测试中观察到的副作用

1. **国内站点首次打开偏慢**：`www.sina.com.cn` 首次解析/直连耗时约 1.5～10 秒（sing-box `dns: optimistic/refreshed`、`outbound/direct[DIRECT] 1.58s`），Chrome 首次报超时、重试后正常。
2. **微信一次提示网络不可用**：测试期间微信悬浮窗出现过「当前网络不可用，请检查你的网络设置」，可能是 VPN 启动或路由切换时已有连接被重置；后续需观察稳定性。
3. **华为浏览器配置域名被误拦**：`browsercfg-drcn.cloud.dbankcloud.cn` 被隐私规则整域拦截，统计中被拦 601 次（华为浏览器反复重试）。该域名不在 Chrome 链路中，Chrome 不受影响；如常用华为浏览器，建议在 AdGod「自定义规则 → 放行列表」加入该域名。
4. **统计噪声**：`127.0.0.1` 在放行排行中出现 219 次（出境易容器内 Chrome 的本地回环请求经代理统计），导致公司排行第一为 `127.0.0.1`，可在统计中过滤或忽略。

---

## 8. 统计详情下钻与按钮优化（代码改动）

### 8.1 需求与设计

需求：**每一个按钮都要优化可用；统计的每一个信息都可以点击查看详细信息。**

设计：新增统一的底部「统计详情」弹窗，状态与内容在 `Index.ets` 内管理，所有统计元素点击后进入同一弹窗并按 `detailKind` 展示不同明细；域名/日志/时段等支持继续下钻或复制。

新增类型与状态（`Index.ets`）：

```ts
class StatDetailItem {
  label: string = ''; value: string = ''; desc: string = ''; color: string = '';
  host: string = '';   // 非空表示可下钻到域名详情
  constructor(label, value, desc, color, host) { ... }
}

@State detailOpen: boolean = false;
@State detailKind: string = '';        // overview / metric / blocked / allowed / saved / trend / org / domain / log
@State detailTitle: string = '';
@State detailSubtitle: string = '';
@State detailItems: StatDetailItem[] = [];   // 明细卡片
@State detailListTitle: string = '';         // 列表标题
@State detailList: StatDetailItem[] = [];    // 域名列表（可点进域名详情）
@State detailNote: string = '';
@State detailHost: string = '';
```

弹窗结构：半透明遮罩 + 居中卡片（宽 94%、高 76%、最大 720×760vp）；标题/副标题/✕；可滚动内容（明细卡片 + 可选域名列表 + 说明）；底部按钮「复制详情」「加入放行/拦截列表（仅域名详情）」「关闭」。

### 8.2 统计详情弹窗覆盖的入口

| 入口（位置） | detailKind | 弹窗内容 |
| --- | --- | --- |
| 首页「已拦截 X · 已放行 Y ›」胶囊 | `overview` | 总请求、已拦截、已放行、拦截率、预估节省、错误（>0 时） + 拦截最多域名 Top 10 |
| 统计页 请求卡片「广告」指标 | `metric`（metricAds） | 该分类拦截次数、占全部请求、占全部拦截、预估节省 + 该分类拦截域名 Top 10 |
| 统计页 请求卡片「追踪器」指标 | `metric`（metricPrivacy） | 同上（隐私与追踪） |
| 统计页 请求卡片「总计」指标 | `metric`（metricTotal） | 总请求、已拦截、已放行、拦截率、节省 + 请求量最多域名 Top 10 |
| 统计页「已拦截 X ›」标签 | `blocked` | 拦截总数、各分类拆解（广告域名/隐私与追踪/安全防护/骚扰拦截/自定义拦截/其他）、节省 + Top 10 |
| 统计页「已放行 X ›」标签 | `allowed` | 放行数、放行占比、对比拦截数 + 放行最多域名 Top 10 |
| 统计页「节省 X ›」标签 | `saved` | 预估节省、拦截次数、单次 2 KB、折算字节 + 贡献节省最多域名 Top 10 + 估算说明 |
| 统计页「拦截构成」6 行（行尾 `›`） | `metric`（comp_ads/privacy/security/annoyances/custom/other） | 该分类拦截次数、占全部拦截、占全部请求、节省 + 该分类拦截域名 Top 20 |
| 统计页「拦截趋势」柱状图每个柱子 | `trend` | 时段、拦截次数、总请求、已放行、拦截率 |
| 统计页「公司/组织」每行（行尾 `›`） | `org` | 组织名、主要分类、请求总数、已拦截（含拦截率）、已放行、节省 + 该组织下域名列表 |
| 统计页「域名排行」每行（行尾 `›`） | `domain` | 总请求、已拦截、已放行、拦截率、预估节省、统计分类、**当前规则判定**（拦截/放行、分类、命中规则） |
| 详情弹窗中的域名列表项 | `domain` | 同上，可连续下钻 |
| 请求日志页每张日志卡片（行尾 `›`） | `log` | 动作、域名/主机、分类、命中规则、详情、方法、端口、时间 |
| 应用页「未知应用」卡片 | `overview` | 原为仅弹 toast 提示，现改为打开防护概览 |
| 首页底部「sing-box 串联…」/「定时保护…」文字 | — | 跳转到 设置 → 网络与 HTTPS（`settingsTab='network'`） |

域名详情底部额外提供：

- 当前判定为拦截 → 「加入放行列表」；当前判定为放行 → 「加入拦截列表」；已在自定义规则中 → 显示「已在放行列表 / 已在拦截列表」，点击仅提示。
- 执行后立即刷新详情（当前规则判定、按钮文案变化）并弹出 toast。

### 8.3 代码位置索引（最终版 `Index.ets` 共 7,402 行）

| 行号 | 内容 |
| ---: | --- |
| 170 | `class StatDetailItem` |
| 269 | 详情弹窗相关 `@State` 字段（detailOpen 等） |
| 1243 起 | `pct()`、`catTitleOfTag()`、`tagMatch()`、`listDomainsByMode()` 等辅助方法 |
| 1320 | `closeDetail()` |
| 1323 | `detailPlainText()`（拼装复制文本） |
| 1354 | `openOverviewDetail()` |
| 1377 | `openStatDetail(kind)`（metricAds/metricPrivacy/metricTotal/blocked/allowed/saved/comp_*） |
| 1531 | `openDomainDetail(host)` |
| 1572 | `detailDomainActionLabel()` |
| 1583 | `applyDetailDomainAction()`（加入自定义放行/拦截列表） |
| 1614 | `openOrgDetail(org)` |
| 1659 | `openTrendDetail(item)` |
| 1678 | `openLogDetail(item)` |
| 3130 | `@Builder detailRowItem(it)`（详情行卡片） |
| 3164 | `@Builder detailListRow(it)`（可下钻域名行） |
| 3194 | `@Builder detailModal()`（统计详情弹窗） |
| 7381 | `build()` 中挂载：`if (this.detailOpen) { this.detailModal() }` |

同时修改的 Builder：

| Builder | 改动 |
| --- | --- |
| `homePage()` | 统计胶囊加 `›`、加 `.onClick` 打开概览；状态说明文字加 `.onClick` 跳设置网络页 |
| `statMetric(kind,label,color)` | 标签加 `›`、热区加内边距、`.onClick` 打开对应指标详情 |
| `compositionRow(label,color,kind)` | 行尾加 `›`、行高 5→7、`.onClick` 打开 `comp_<kind>` 详情 |
| `orgRow(item)` / `domainRow(item)` | 列宽微调（58/52/58 与 40/36/58）、行尾加 `›`、`.onClick` 下钻 |
| 趋势图 ForEach 内柱子 Column | 增加 `.onClick(() => this.openTrendDetail(item))` |
| `logCard(item)` | 详情行尾加 `›`、整卡 `.onClick` 打开日志详情 |
| `appsPage()` 未知应用卡片 | `.onClick` 改为 `openOverviewDetail()` |
| 统计页 请求卡片底部 | 原三段静态文字改为三个可点小标签（已拦截/已放行/节省），各带 `›` |

### 8.4 `StatsStore.ets` 改动（最终 661 行）

| 行号 | 改动 |
| ---: | --- |
| 190–198 | 新增导出 `statsCategoryTag(category)`（中文分类 → 统计标签）与 `orgOfHost(host)`（域名 → 公司/组织名），供详情页按分类筛选、按组织聚合域名列表 |
| 210–211 | `categoryTag('骚扰拦截')` 由 `General` 改为 `Annoyance`（旧数据中的 `General` 在 `tagMatch` 中与 `Annoyance` 一并兼容展示） |

`Index.ets` 顶部 import 同步加入 `BlockDecision`、`orgOfHost`、`statsCategoryTag`。

### 8.5 构建结果

```powershell
$DevEco = 'E:\Program Files\Huawei\DevEco Studio'
$env:DEVECO_SDK_HOME = "$DevEco\sdk"; $env:JAVA_HOME = "$DevEco\jbr"
$env:PATH = "$DevEco\jbr\bin;$DevEco\tools\node;$env:PATH"
Set-Location 'E:\1\adgod-harmony'
& "$DevEco\tools\node\node.exe" "$DevEco\tools\hvigor\bin\hvigorw.js" assembleHap --mode module -p product=default --no-daemon
```

- 首次全量构建：`BUILD SUCCESSFUL in 31 s 469 ms`；二次增量构建：`BUILD SUCCESSFUL in 16 s 977 ms`。
- 仅既有 ArkTS 警告（`getContext`、`px2vp` 弃用，以及 `AdBlockStore.ets:466` 的 “Function may throw exceptions” 提示）。
- 构建产物：`entry/build/default/outputs/default/entry-default-signed.hap`（6,191,980 字节）与 `entry-default-unsigned.hap`（6,147,846 字节）。

### 8.6 真机验证记录

安装 `install -r` 新签名包后，先开启保护（8888 LISTEN），sing-box「导入 2」VPN 运行中；以下各项均截图核对（截图存于 `E:\1\adgod-harmony\.hvigor\v*.jpeg`）：

| # | 操作 | 结果 |
| ---: | --- | --- |
| 1 | 首页统计胶囊（显示「已拦截 39 · 已放行 336 ›」） | 弹出「防护概览」：总请求 375、已拦截 39、已放行 336、拦截率 10.4%、预估节省 78 KB、拦截最多域名 Top 10（beacons.gcp.gvt2.com 11、browsercfg-drcn.cloud.dbankcloud.cn 10、beacons.gvt2.com 8…） |
| 2 | 概览弹窗内点 `beacons.gcp.gvt2.com` | 进入域名详情：总请求 11 / 已拦截 11 / 已放行 0 / 拦截率 100% / 节省 22 KB / 统计分类 广告域名 / 当前规则判定「拦截 · 广告域名 · 命中规则 gvt2.com」；底部「复制详情 / 加入放行列表 / 关闭」 |
| 3 | 域名详情点「加入放行列表」 | toast「已加入自定义放行：beacons.gcp.gvt2.com」，当前规则判定变为「放行 · 自定义放行 · beacons.gcp.gvt2.com」，按钮变为「已在放行列表」 |
| 4 | 保护 → 自定义规则 | 自定义放行 1 个域名（beacons.gcp.gvt2.com），点「移除」后恢复 0 个；自定义拦截 0 个 |
| 5 | 统计页点「广告 29」指标 | 「广告拦截 · 详细统计」：拦截次数 29、占全部请求 7.7%、占全部拦截 74.4%、节省 58 KB、该分类拦截 Top 10（4 个 gvt2.com 域名） |
| 6 | 统计页点「已拦截 39」标签 | 「已拦截 · 详细统计」：广告域名 29（74.4%）、隐私与追踪 10（25.6%）、安全防护 0、骚扰拦截 0、自定义拦截 0、节省 78 KB + Top 10 |
| 7 | 统计页点「已放行 336」标签 | 「已放行 · 详细统计」：放行 336（89.6%）、对比拦截 39（10.4%）+ 放行 Top 10（127.0.0.1 219、chrome.cloudflare-dns.com 14、dns.google 12…） |
| 8 | 统计页点「节省 78 KB」标签 | 「节省流量 · 估算明细」：拦截 39、单次 2 KB、折算 79,872 B + 贡献节省 Top 10 + 估算说明 |
| 9 | 统计页点拦截构成「广告域名」行 | 「广告域名 · 拦截构成明细」：拦截 29、占全部拦截 74.4%、占全部请求 7.7%、节省 58 KB + Top 20 域名列表 |
| 10 | 统计页点趋势柱（21:00） | 「时段 21:00」：拦截 39、总请求 375、已放行 336、拦截率 10.4% |
| 11 | 统计页切「公司」Tab 后点 `gvt2.com` 行 | 公司详情：gvt2.com、主要分类 广告域名、请求 29、已拦截 29（100%）、已放行 0、节省 58 KB + 该组织域名 Top 4；再点其中域名可进入域名详情 |
| 12 | 请求日志页点一条日志卡片 | 「请求日志详情」：动作 放行、域名 store-drcn.hispace.dbankcloud.com、分类 —、命中规则 —、详情「放行，上游 127.0.0.1:7890」、方法 CONNECT、端口 :443、时间；可复制详情 |
| 13 | 任意详情弹窗点「复制详情」 | toast「统计详情 已复制到剪贴板」 |
| 14 | 详情弹窗点 ✕ / 关闭 | 正常关闭回到原页面 |

补充说明：布局 dump（`uitest dumpLayout`）返回的节点坐标与截图缩放坐标存在换算差异，自动化点击应按 dump 的 bounds 定位；本环境通过 PowerShell 执行 `hdc file recv` 获取布局与截图。

---

## 9. 交付物与校验

### 9.1 交付目录 `E:\Program Files\1`

| 文件 | 大小（字节） | SHA-256 | 说明 |
| --- | ---: | --- | --- |
| `HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap` | 6,191,980 | `50b40aac34556d9bd88e246d9009a45479f26ed375f54aa4265ae65886d53390` | 优化后签名包，已安装到设备验证 |
| `HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap.sha256` | 112 | — | 与签名包一致（`sha256sum -c` 通过） |
| `HarmonyOS-AdGod-1.0.1-AdGuardRules-unsigned.hap` | 6,147,846 | `20041ad4575d80d447653877affc049148cf244b263629574a0114e3bd699cba` | 优化后未签名包 |
| `HarmonyOS-AdGod-1.0.1-AdGuardRules-unsigned.hap.sha256` | 114 | — | 与未签名包一致 |
| `新建文件夹\` | — | — | 之前会话移入的 1.0.0/1.0.1 旧包、规则 JSON、报告、截图与会话总结文档（本次未改动） |

### 9.2 工程内产物与备份

| 路径 | 说明 |
| --- | --- |
| `E:\1\adgod-harmony\entry\build\default\outputs\default\entry-default-signed.hap` | 最新构建产物（与交付签名包一致） |
| `E:\1\adgod-harmony\.hvigor\backup-hap-before-detail\` | 优化前的 1.0.1 signed / unsigned HAP 备份 |
| `E:\1\adgod-harmony\.hvigor\sbcfg\cfg1_orig.json` | 设备「配置 1」原始配置备份（24,282 字节） |
| `E:\1\adgod-harmony\.hvigor\sbcfg\AdGod-chain.json` | 补上 ADGOD 路由规则的新配置（24,418 字节），导入为「导入 2」 |
| `E:\1\adgod-harmony\.hvigor\sbcfg\imported2.json` | 设备端 `official/导入 2.json` 回读核对 |
| `E:\1\adgod-harmony\.hvigor\sbcfg\vpn-active2.json` | 串联生效时设备 `vpn-active.json` 回读 |
| `E:\1\adgod-harmony\.hvigor\sbcfg\kernel.log` | 串联启动时的内核日志样本 |
| 设备 `/storage/media/100/local/files/Docs/Download/AdGod-chain.json` | 导入用的中转文件（24,418 字节） |
| 设备 `.../com.singuedene.singbox/haps/entry/files/official/导入 2.json` | 新导入的 sing-box 串联配置（当前启用） |

### 9.3 源码改动文件

| 路径 | 改动 |
| --- | --- |
| `entry/src/main/ets/pages/Index.ets` | 统计详情下钻（类型/状态/方法/Builder/入口绑定/弹窗挂载）；共 7,402 行 |
| `entry/src/main/ets/common/StatsStore.ets` | 导出 `statsCategoryTag`、`orgOfHost`；「骚扰拦截」标签改为 `Annoyance`；共 661 行 |
| `entry/src/main/resources/rawfile/adgod_rules.json` | 未改动（197,929 条，SHA-256 `f95f4c8b4a244a54eea73bc9fa74bf8c35e4193c86ff5bc881404f3e877cdef8`） |

---

## 10. 已知问题、副作用与后续建议

1. **PC 侧测试受宿主 AdGuard 干扰**（5 节）：后续在 PC 上做拦截对照测试前先暂停 AdGuard for Windows；或直接用手机浏览器测试。
2. **分类开关（广告/跟踪/安全/烦人元素）的实际拦截效果未完成干净复测**（4.3 节）：建议在手机端用 Chrome 访问对应分类的域名并开关开关验证（例如 `doubleclick.net` 对应跟踪保护、`1.61.203.231` 对应浏览安全、`ads.linkedin.com` 对应烦人元素、`mediavisor.doubleclick.net` 对应广告拦截），同时观察请求日志中“已关闭”后是否变为放行。
3. **sing-box 配置**：原「配置 1」未改动，继续使用「导入 2」即可；若要让「配置 1」本身生效，在 sing-box 的「配置 1 → 编辑」中把 `{"inbound":["tun-in"],"outbound":"ADGOD"}` 加到 `route-options` 之后，或直接导入 `E:\1\adgod-harmony\.hvigor\sbcfg\AdGod-chain.json`。不要用明文 http 的远程订阅 URL（sing-box 只接受 https）。
4. **启动顺序与自启**：先 AdGod 保护、后 sing-box VPN；AdGod 重装/强杀后保护默认暂停会导致 VPN 流量全断。建议在 AdGod 设置中打开「启动自动保护」，可避免安装更新后忘记重开。
5. **华为浏览器放行建议**：`browsercfg-drcn.cloud.dbankcloud.cn` 被隐私规则拦截（601 次），常用华为浏览器时把它加入「自定义规则 → 放行列表」。
6. **统计噪声**：`127.0.0.1` 在放行/公司统计中排第一（219 次，来自出境易容器内 Chrome 的回环请求），后续可在 `StatsStore.record` 或展示层过滤回环地址。
7. **国内站点首开慢 / 微信短暂提示无网络**：首次 DNS 解析与直连建立偏慢（1.5–10 秒），微信在路由切换时可能短暂提示网络不可用；需继续观察。
8. **骚扰拦截统计兼容**：`StatsStore` 新标签为 `Annoyance`，旧数据为 `General`，详情页筛选已兼容，但历史「General」中也包含放行记录，因此骚扰拦截明细只展示 `blocked > 0` 的域名。
9. **规则查看器与 1.0.1 其它页面**：本次未回归；如需可在关闭宿主干扰后补测。

---

## 11. 附录：关键路径与命令速查

### 11.1 关键路径

| 项 | 路径 |
| --- | --- |
| 交付签名包 | `E:\Program Files\1\HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap` |
| 源码工程 | `E:\1\adgod-harmony` |
| hdc | `E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe` |
| 构建脚本 | `E:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.js` |
| 设备规则源（adgod_stats） | 设备 `/data/app/el2/100/base/com.adgod.harmony/haps/entry/files/adgod_stats.json` |
| sing-box 配置目录 | 设备 `/data/app/el2/100/base/com.singuedene.singbox/haps/entry/files/official/` |
| 串联配置源码 | `E:\1\adgod-harmony\singbox\make-chain-config.mjs`、`dist\singbox-adgod-chain-config.json` |

### 11.2 常用命令

```powershell
$hdc = 'E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'

# 安装并启动
Set-Location 'E:\Program Files\1'
& $hdc install -r 'E:\Program Files\1\HarmonyOS-AdGod-1.0.1-AdGuardRules-signed.hap'
& $hdc shell "aa force-stop com.adgod.harmony; aa start -a EntryAbility -b com.adgod.harmony"

# 客户端代理测试
& $hdc fport tcp:18888 tcp:8888
curl.exe -s -i --max-time 8 --proxy http://127.0.0.1:18888 http://doubleclick.net/
curl.exe -s -o NUL -w "%{http_code}" --max-time 8 --proxy http://127.0.0.1:18888 https://doubleclick.net/

# 设备状态查看
& $hdc shell "cat /proc/net/tcp | grep 22B8 | grep ' 0A '"
& $hdc shell "tail -30 '/data/app/el2/100/base/com.singuedene.singbox/haps/entry/files/official/kernel.log'"
& $hdc shell "cat /data/app/el2/100/base/com.adgod.harmony/haps/entry/files/adgod_stats.json" > stats.json

# 截图与 UI 布局
& $hdc shell "snapshot_display -f /data/local/tmp/s.jpeg"; & $hdc file recv /data/local/tmp/s.jpeg 'E:\1\adgod-harmony\.hvigor\s.jpeg'
& $hdc shell "uitest dumpLayout -p /data/local/tmp/ui-layout.json"; & $hdc file recv /data/local/tmp/ui-layout.json 'E:\1\adgod-harmony\.hvigor\ui-layout.json'
```

### 11.3 本次先证伪/更正的历史结论

| 历史说法 | 本次更正 |
| --- | --- |
| `500 Request Blocked` 是 AdGod 对被拦截明文 HTTP 的返回 | 该响应来自 PC 宿主 AdGuard；AdGod 自身对被拦截明文 HTTP 返回 `204 No Content`、对安全类/CONNECT 返回 `403 Forbidden` |
| sing-box 启动后即与 AdGod 串联（依据 UI 提示） | 仅当 sing-box 配置包含 `{"inbound":["tun-in"],"outbound":"ADGOD"}` 才会串联；原「配置 1」缺该规则，流量实际绕过 AdGod |

---

*文档生成时间：2026-12-31 21:45（Asia/Shanghai）；内容依据本会话实际执行的命令、日志、截图与最终交付文件整理。*
