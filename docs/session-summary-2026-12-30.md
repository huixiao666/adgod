# AdGod 鸿蒙版会话整理

- 整理日期：2026-12-30
- 会话主题：将 Windows 桌面版 AdGod 改写为 HarmonyOS NEXT 独立应用，并与本机 sing-box 串联使用；持续进行界面精简、图标替换、功能鸿蒙化、统计补全与真机验证
- 工程目录：`E:\1\adgod-harmony`
- 原始桌面项目：`E:\AdGod\AdGod-main\AdGod-main`（图标：`E:\AdGod\icon.ico`）
- 最终包名：`com.adgod.harmony`，版本 `1.0.0 (1000000)`

---

## 1. 会话需求演进

1. 检查当前目录，并确认 `E:\1\dist\HarmonyOS-sing-box-1.1.5-unsigned.hap` 相关项目能否加入 AdGod。
2. 根据源码 `E:\AdGod\AdGod-main\AdGod-main`，把 AdGod 全部改写为鸿蒙系统独立软件，可单独安装。
3. 要求同时打开 sing-box 与 AdGod，并让两者形成可工作的连接。
4. 使用已连接真机、已登录的 DevEco Studio 中文版进行构建与验证。
5. 对照桌面版截图理解界面，开始修改界面。
6. 使用 `E:\AdGod\icon.ico` 作为应用图标。
7. 界面要求像电脑端一样精简，不要堆叠过多卡片。
8. 早期无法实现的功能也先做成可点击项并提示“不支持”，随后用户进一步要求：
   - 把不支持的 Windows 功能尽量全部改造成手机鸿蒙系统上的等价真实功能；
   - 不能用时才明确显示不支持；
   - 优化界面图标；
   - 检查并补齐每一个按钮、界面与统计；
   - 修复 AdGod，要求所有功能正常、统计完整。
9. 第四轮继续把 Windows 桌面专属能力改为鸿蒙能力，覆盖 DNS、HTTPS、WinDivert、系统代理、根证书、浏览器扩展、关于页等。
10. 用户反馈 DNS 页“这么多上游，怎么只有三个”，随后将 DNS 上游从 3 个补齐到桌面版同款 8 个，并分别实现 DoH / DoT / UDP 真实检测。

---

## 2. 最终架构与串联方式

### 2.1 进程链路

```text
手机应用联网请求
   │
   ▼
sing-box（系统 VPN / TUN 入站 tun-in）
   │ route.rules：inbound=tun-in → outbound=ADGOD
   ▼
ADGOD outbound（HTTP，127.0.0.1:8888）
   ▼
AdGod 鸿蒙版本地过滤代理
   │ 解析 CONNECT Host / HTTP Host / TLS ClientHello SNI
   │ 按域名后缀匹配：强制透传 → 自定义放行 → 高敏域名放行 → 自定义拦截 → 分类规则
   ├─ 命中拦截：CONNECT 返回 403 / HTTP 返回 403，断开连接
   └─ 放行：转发到上游 HTTP 代理 127.0.0.1:7890
                ▼
          sing-box mixed-in（127.0.0.1:7890）
                ▼
          sing-box 原有规则 / 节点出站 → 互联网
```

### 2.2 设计边界

- 仅做域名级过滤：不解密 HTTPS、不安装根证书、不做页面 DOM / 脚本注入。
- AdGod 作为 sing-box 的 HTTP 出站过滤层，本身不接管系统 VPN；系统流量由 sing-box TUN 承接。
- 广告拦截、追踪保护、浏览安全等规则库保存在本地并支持在线订阅更新。
- 统计按域名维度记录，不识别请求归属的 App。

### 2.3 串联配置

- 交付配置：`E:\1\dist\singbox-adgod-chain-config.json`
- 关键改动：
  - `outbounds` 追加：`{"type":"http","tag":"ADGOD","server":"127.0.0.1","server_port":8888}`
  - `route.rules` 在 `route-options` 之后、业务分流规则之前插入：`{"inbound":["tun-in"],"outbound":"ADGOD"}`
- 配置已通过 sing-box 1.15.0-alpha.12 内核 `sing-box check` 校验。

---

## 3. 最终功能清单

### 3.1 界面与导航

- 桌面风格深色灰绿极简界面，另支持浅色主题。
- 底部 5 个 Tab：首页、保护、统计、应用、设置。
- 应用图标来自 `E:\AdGod\icon.ico`。
- 全局图标已替换为自绘 SVG（`entry\src\main\resources\base\media\ic_*.svg`）：
  - 底部导航：`ic_home`、`ic_shield`、`ic_chart`、`ic_grid`、`ic_sliders`
  - 分类与功能：`ic_ads`、`ic_privacy`、`ic_annoyance`、`ic_edit`、`ic_network`、`ic_extension`、`ic_search`、`ic_lock`

### 3.2 首页

- 极简保护开关与状态展示。
- 启动后自动开启保护可配置。
- 显示累计拦截 / 放行统计。

### 3.3 保护页

- 在浏览器中控制 AdGod（配套扩展说明与复制安装步骤）
- 广告拦截
- 跟踪保护
- 浏览安全
- 烦人元素
- 自定义规则
- 鸿蒙增强与诊断：
  - HTTPS 域名级过滤（SNI/Host）
  - DNS 安全检测

#### 广告拦截

- 本地分类规则开关。
- 在线规则订阅：支持 hosts、AdGuard、EasyList、OpenPhish 等文本源解析域名。
- 实测添加 `https://openphish.com/feed.txt` 解析 262 条域名，可刷新、开关、删除。
- 内置离线规则共 523 条（统计口径随 OpenPhish 更新变化，关于页实时显示）。

#### 跟踪保护

- 7 项明文 HTTP 改写开关：
  - 剥离 URL 跟踪参数
  - 隐藏搜索查询来源
  - DNT / Sec-GPC
  - 隐藏第三方 Referer
  - 移除 X-Client-Data
  - 伪装 User-Agent
  - 自动清理第三方 Cookie
- 自定义跟踪参数增删。
- Cookie TTL 持久化。
- HTTPS 仅域名级拦截；上述明文改写仅对 HTTP 生效。

#### 浏览安全

- 在线更新 OpenPhish 威胁库：曾从 20 条更新至 282 条。
- 安全警示页预览。
- 15 分钟临时放行列表与取消。

#### 自定义规则与放行

- 自定义拦截域名增删。
- 自定义放行域名增删。
- 证书锁定 / 强制透传域名增删清空，并实际参与放行判定。
- 高敏域名自动放行开关 `safeExclude`：银行、支付宝、微信支付、Apple、Microsoft、Steam、GitHub 等域名参与放行判定。

#### HTTPS 域名级过滤

- 使用 TLS ClientHello 的 SNI 与 HTTP Host 做域名识别。
- 不安装根证书、不导出证书、不做 MITM。
- 提供“复制原理说明”和“测试浏览安全”入口。

#### DNS 安全检测（最终补齐 8 个上游）

1. AdGuard DNS (DoH)：`https://dns.adguard-dns.com/dns-query`，RFC 8484 二进制 POST 查询并解析 A 记录
2. AdGuard DNS (DoT)：`dns.adguard-dns.com:853`，检测 TCP 853 端口连接与握手延迟
3. 阿里公共 DNS (DoH)：`https://dns.alidns.com/resolve?...`，JSON API 查询
4. DNSPod 腾讯 DNS (DoH)：`https://doh.pub/dns-query?...`，JSON API 查询
5. Cloudflare 1.1.1.1 (DoH)：`https://cloudflare-dns.com/dns-query`，RFC 8484 二进制 POST
6. Quad9 (DoH)：`https://dns.quad9.net/dns-query`，RFC 8484 二进制 POST
7. Google DNS (DoH)：`https://dns.google/dns-query`，RFC 8484 二进制 POST
8. 阿里公共 DNS (UDP)：`223.5.5.5:53`，真实 UDP DNS 查询并解析应答

- 支持自定义 DoH JSON 接口输入与测试。
- 检测结果框显示可达/失败、延迟、示例域名 `example.com` 的解析结果与 TTL。

### 3.4 统计页

- 时间范围：24h / 7d / 30d / 全部。
- 概览：请求总数、拦截数、放行数、广告/追踪器分类、节省流量估算、拦截比例。
- 三标签：
  - 趋势与构成：柱状趋势、分类构成比例条与计数
  - 公司/组织排行：请求数、拦截率、节省流量
  - 域名排行：请求数、拦截数、节省流量
- 持久化文件：`adgod_stats.json`（最近 48 小时、最近 365 天，重启保留）。
- 统计页右上角“请求日志”入口。
- 支持一键清空全部统计。
- 按小时 / 按天持久化，公司/组织按注册域名归并。

### 3.5 请求日志

- 显示经代理请求的域名、分类、命中规则、拦截/放行状态。
- 支持清空日志。
- 域名级真实记录，包括 `httpdns-browser.platform.dbankcloud.cn`、`hpd.baidu.com`、`psstatic.cdn.bcebos.com` 等。

### 3.6 应用页

- 诚实说明鸿蒙版无法识别请求所属应用，统一归入“未知应用”。
- “＋ 添加应用”已改为“查看日志”，点击跳转到请求日志。
- 顶部说明已改为按域名维度统计全部经代理请求。

### 3.7 配套扩展弹窗

- 展示 Chrome/Edge 与 Firefox 扩展路径、加载步骤。
- 手机端由本地过滤代理接管，无法安装桌面浏览器扩展。
- Chrome/Edge、Firefox 的“打开目录 / 定位 .xpi”改为“复制步骤”，复制完整安装步骤到剪贴板，便于电脑联动。

### 3.8 设置页

设置页分三标签：

#### 应用设置

- 深色 / 浅色主题真实切换、持久化，并同步系统栏颜色。
- 界面语言：简体中文静态显示（已移除假 English 按钮）。
- 启动 App 后自动开启保护，持久化并生效。
- 后台保持代理运行：接入 `dataTransfer` 长时任务保活。
- 后台自动更新过滤规则：关闭 / 每 12 小时 / 每 24 小时，实际执行订阅 + 威胁库更新。
- 重新运行配置向导：打开可交互配置向导弹窗，可直接开启保护。

#### 网络与 HTTPS

- HTTPS 过滤方式说明：SNI 域名级，无需根证书。
- “复制原理说明”“测试浏览安全”按钮可用。
- 启用 HTTPS 域名级过滤开关，绑定保护总开关。
- 自动放行银行 / 支付 / 登录高敏域名真实开关（`safeExclude`）。
- 代理软件防冲突（自动串联）：
  - 重新检测上游
  - 启用上游代理串联（sing-box）
  - 上游主机 / 端口保存并应用
  - 恢复默认上游 `127.0.0.1:7890`
  - 测试连通性：真实 TCP 探测并显示可达/不可达
- 流量接管方式：sing-box TUN（系统 VPN）说明。
  - 复制串联配置
  - 打开配置向导
- 本地代理监听端口：`8888`，可保存并重启代理。
- HTTPS 排除与放行域名增删。
- 证书锁定 / 强制透传域名增删清空。
- 已移除 Windows 根 CA、导出 .crt、重新生成 CA、Firefox 信任根证书、MITM、仅主流浏览器解密、绕过局域网、自动回退直连、DoH 走上游、WinDivert、Windows 系统代理等旧占位块。

#### 支持与关于

- 检查规则与威胁库更新：真实刷新已启用订阅并拉取 OpenPhish。
- 使用帮助：打开使用帮助弹窗，说明 sing-box 串联步骤、过滤原理与诊断信息，并可复制诊断信息。
- 复制诊断信息：复制保护状态、规则数量、端口、累计请求。
- 关于信息：版本、运行模式、规则总数、规则来源。
- 鸿蒙版已替代的桌面能力列表，均可点击跳转：
  - DNS 保护 → DNS 安全检测
  - HTTPS 过滤 → SNI 域名级过滤
  - 扩展脚本 → 在线规则订阅
  - 浏览器扩展 → 手机端本地代理

---

## 4. 源码文件与职责

| 文件 | 作用 |
| --- | --- |
| `entry\src\main\ets\pages\Index.ets` | 全部页面、弹窗、状态、按钮逻辑、DNS 检测、设置页等，约 204 KB |
| `entry\src\main\ets\common\AdBlockStore.ets` | 规则加载、分类开关、自定义拦截/放行、强制透传、`safeExclude`、主题/自动启动/保活/自动更新偏好、订阅与威胁库更新 |
| `entry\src\main\ets\common\FilterProxy.ets` | 本地 HTTP 过滤代理、CONNECT / Host / TLS SNI 嗅探、明文 HTTP 改写、跟踪参数与 Cookie TTL、统计上报 |
| `entry\src\main\ets\common\StatsStore.ets` | 按小时/按天统计持久化、公司/域名聚合、清空统计 |
| `entry\src\main\ets\common\KeepAlive.ets` | `dataTransfer` 长时任务保活封装 |
| `entry\src\main\ets\entryability\EntryAbility.ets` | 应用入口、沉浸式全屏与透明系统栏 |
| `entry\src\main\resources\rawfile\adgod_rules.json` | 编译后的内置规则库 |
| `entry\src\main\resources\base\media\ic_*.svg` | 13 个自绘矢量图标 |
| `README.md` | 工程说明、架构、安装、验证与差异说明 |

---

## 5. 关键实现细节与踩坑记录

- 包信息：`bundleName=com.adgod.harmony`，`versionName=1.0.0`，`versionCode=1000000`，compileSdk `26.0.1`，compatible/targetSdk `26.0.0`。
- 权限：`INTERNET`、`GET_NETWORK_INFO`、`KEEP_BACKGROUND_RUNNING`，`EntryAbility` 配置 `backgroundModes: ["dataTransfer"]`。
- ArkTS 约束：
  - 禁止 `any` / `unknown`；
  - 禁止参数解构；
  - 状态变量与 `@Builder` 方法不能同名；
  - `@Builder` 调用后不能直接链式 `.width()`，需包裹 Row/Column；
  - 模块级颜色变量用 `let`，通过主题分支重建根组件刷新颜色。
- 代理细节：
  - 支持 CONNECT 首包早到的 TLS 数据在 200 后补发；
  - 普通 HTTP 先发原始请求头再转发排队数据；
  - 拦截的 CONNECT 返回 403，普通 HTTP 返回 403/204（按路径），错误路径 502。
- 上游直连风险：关闭 AdGod 上游代理时，在 sing-box VPN 开启状态下 AdGod 直连外联可能再次进入 tun 造成回环，因此直连模式只建议单独使用 AdGod 时开启。
- 真机连接问题：PC 上 curl 仅测试国内可通接口，国外 DoH 需通过手机实际 VPN 网络测试；最终以真机实测为准。
- DNS 检测：
  - `buildDnsQuery()` 手工构造 `example.com` A 查询报文；
  - `skipDnsName()` 处理 DNS 名称压缩指针；
  - `parseDnsAnswer()` 从应答中解析第一个 A 记录及 TTL；
  - DoH 二进制通道使用 `POST application/dns-message`，`expectDataType: ARRAY_BUFFER`；
  - DoT 通过 `connection.getAddressesByName` 解析域名后 `socket.TCPSocket.connect` 到 853；
  - UDP 通过 `socket.UDPSocket` 绑定随机端口、发送 DNS 查询并监听 `message` 事件，5 秒超时保护。

---

## 6. 构建与安装命令

```powershell
$DevEco='E:\Program Files\Huawei\DevEco Studio'
$env:DEVECO_SDK_HOME="$DevEco\sdk"
$env:JAVA_HOME="$DevEco\jbr"
$env:PATH="$DevEco\jbr\bin;$DevEco\tools\node;$env:PATH"
Set-Location 'E:\1\adgod-harmony'
& "$DevEco\tools\node\node.exe" "$DevEco\tools\hvigor\bin\hvigorw.js" assembleHap --mode module -p product=default --no-daemon
```

产物：

- `entry\build\default\outputs\default\entry-default-signed.hap`
- `entry\build\default\outputs\default\entry-default-unsigned.hap`

安装与启动（真机 `7NZBB26907001385`，CAS-AL50，API 26）：

```powershell
$hdc='E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdc install -r 'E:\1\adgod-harmony\entry\build\default\outputs\default\entry-default-signed.hap'
& $hdc shell aa start -a EntryAbility -b com.adgod.harmony
```

---

## 7. 最终交付产物

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `E:\1\dist\HarmonyOS-AdGod-1.0.0-signed.hap` | 1,511,948 字节 | `4c86286d956bbc7292a3f8bdcb50b257bb9d09908ff5333f61489e30292c6ad2` |
| `E:\1\dist\HarmonyOS-AdGod-1.0.0-unsigned.hap` | 1,462,721 字节 | `7b335830bf8ded25e2ed06eabb076054ce5706e653d67f6f9582a54aaeb27c4a` |
| `E:\1\dist\HarmonyOS-AdGod-1.0.0-signed.hap.sha256` | 100 字节 | 同上 signed |
| `E:\1\dist\HarmonyOS-AdGod-1.0.0-unsigned.hap.sha256` | 102 字节 | 同上 unsigned |
| `E:\1\dist\singbox-adgod-chain-config.json` | 14,820 字节 | sing-box 1.1.5 串联配置 |

- signed 为本机 DevEco 调试签名包，仅用于本机/已登记测试设备。
- unsigned 供接收方使用自有开发者证书与 Profile 重签后安装。

---

## 8. 真机验证记录

### 8.1 构建与安装

- 最终版本 `assembleHap`：`BUILD SUCCESSFUL`。
- 真机安装：`install bundle successfully`，启动 `EntryAbility` 成功。
- 最终真机验证了设置页、网络与 HTTPS 页、支持与关于页、使用帮助弹窗、DNS 安全检测页。

### 8.2 串联与过滤

- `hdc fport tcp:18888 tcp:8888` 后 PC 通过 AdGod 代理访问 `example.com` 返回 HTTP 200。
- 域名拦截实测命中：`pubads.g.doubleclick.net`、`gm.mmstat.com`、`settings-win.data.microsoft.com`、`www.google-analytics.com`、`aax.amazon-adsystem.com` 等。
- 放行实测：`example.com`、`www.baidu.com`、`www.bilibili.com`、`www.cloudflare.com`。
- 请求日志显示真实 SNI/Host 域名与命中规则。

### 8.3 统计

- `adgod_stats.json` 正常落盘，force-stop 重启后统计数据保留。
- 当时验证值：已拦截 8、已放行 7、总计 15；广告 2、追踪器 6、节省 16 KB；域名排行 9 个、公司排行 8 个组织，合计与总请求一致。
- 统计页原地刷新、公司/域名排行聚合与清空按钮验证通过。

### 8.4 功能验证

- 深色/浅色主题切换正常并持久化；浅色截图确认浅色背景、绿色图标、黑色状态栏文字。
- 启动自动保护、后台保活、自动更新周期均接入真实持久化与执行逻辑。
- 威胁库更新：OpenPhish 从 20 条更新至 282 条。
- 规则订阅：添加 OpenPhish 源解析 262 条域名，测试后已删除测试订阅。
- 临时放行、配置向导、帮助弹窗、复制诊断信息等弹窗/按钮均验证。
- DNS 安全检测最终真机结果：
  - AdGuard DoH：可达，2006ms，`example.com → 104.20.23.154 (TTL 170s)`
  - AdGuard DoT：TCP 853 端口可达，握手延迟 12ms
  - 阿里公共 DNS UDP：可达，209ms，`example.com → 104.20.23.154 (TTL 300s)`
  - Quad9 DoH：可达，2081ms，`example.com → 104.20.23.154 (TTL 219s)`
- 其余 4 个上游（阿里 DoH JSON、DNSPod DoH JSON、Cloudflare DoH、Google DoH）与已验证通道实现一致；其中阿里 DoH JSON 早先在真机验证 162ms，后续只改列表/通道未破坏其逻辑。

---

## 9. 当前限制与未验证项

- 不做 HTTPS MITM / 根证书 / 页面 DOM 屏蔽 / 扩展脚本注入：鸿蒙第三方应用无法给其他 App 安装证书或注入脚本。
- 应用归属统计无法识别具体 App，只按域名维度统计。
- DoT 检测目前是 TCP 853 端口连通性与握手延迟，不是完整 TLS + DNS 查询；DoH / UDP 为真实 DNS 查询并解析 A 记录。
- 未逐一真机复测 Cloudflare、Google DoH（两者使用与 AdGuard/Quad9 相同的 RFC 8484 通道）；国外服务受当前网络与 VPN 节点质量影响可能有波动。
- 内置规则为离线规则，数量会随 OpenPhish 威胁库更新变化；关于页显示实时规则总数。
- 直连模式下与 sing-box VPN 同时开启可能回环，建议保持上游代理串联开启。

---

## 10. 关键目录结构

```text
E:\1\adgod-harmony\
├─ AppScope\、build-profile.json5、oh-package.json5、hvigorfile.ts、local.properties
├─ .sign\sign-config.json5                # 本机测试签名配置（不打包）
├─ README.md
├─ entry\
│  ├─ build-profile.json5、oh-package.json5、hvigorfile.ts
│  └─ src\main\
│     ├─ module.json5
│     ├─ ets\entryability\EntryAbility.ets
│     ├─ ets\common\AdBlockStore.ets
│     ├─ ets\common\FilterProxy.ets
│     ├─ ets\common\StatsStore.ets
│     ├─ ets\common\KeepAlive.ets
│     ├─ ets\pages\Index.ets
│     └─ resources\
│        ├─ rawfile\adgod_rules.json
│        └─ base\media\ic_*.svg
├─ tools\build-rules.ps1
└─ singbox\
   ├─ make-chain-config.mjs
   ├─ singbox-1.1.5-base-config.json
   ├─ singbox-adgod-chain-config.json
   └─ singbox-adgod-snippet.json

E:\1\dist\
├─ HarmonyOS-AdGod-1.0.0-signed.hap
├─ HarmonyOS-AdGod-1.0.0-signed.hap.sha256
├─ HarmonyOS-AdGod-1.0.0-unsigned.hap
├─ HarmonyOS-AdGod-1.0.0-unsigned.hap.sha256
├─ singbox-adgod-chain-config.json
└─ HarmonyOS-sing-box-1.1.5-unsigned.hap（既有 sing-box 交付包）
```

---

## 11. 结论

AdGod 已作为 HarmonyOS NEXT 独立应用完成重写，具备 5 Tab 桌面风极简界面、完整统计与日志、广告拦截/跟踪保护/浏览安全/烦人元素/自定义规则、规则订阅、后台保活、自动更新、主题切换、网络与 HTTPS 设置、8 个上游 DNS 安全检测、帮助弹窗与诊断信息复制等能力。最终 HAP 已完成构建、真机安装与关键功能验证，交付包与哈希已同步到 `E:\1\dist`。