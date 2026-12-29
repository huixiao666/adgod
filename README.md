# AdGod for HarmonyOS（鸿蒙独立版）v1.0.0

把 Windows 桌面广告拦截项目 AdGod 的核心能力（域名级过滤）改写为 HarmonyOS NEXT 独立应用，可与已安装的 sing-box（`com.singedene.singbox`）串联：**sing-box 负责建连与出站，AdGod 负责域名过滤**。

> 这是原生重写版，不是把 Windows 版 AdGod（Tauri v2 + Rust + WinDivert）整体打包进 HAP。

- 本仓库：<https://github.com/huixiao666/adgod>
- 原项目（源码作者）：<https://github.com/IHaveForgetten/AdGod/>
- 发布下载：[Releases v1.0.0](https://github.com/huixiao666/adgod/releases/tag/v1.0.0)

## 致谢

- 衷心感谢 **[IHaveForgetten/AdGod](https://github.com/IHaveForgetten/AdGod/)** 原作者开源并设计了这个优秀的 Windows 广告拦截与隐私防护项目。本项目的功能设计、规则来源、界面思路与拦截理念均来自原项目，鸿蒙版是在其基础上的独立重写与移植，并非原作者官方项目。
- 感谢原作者提供的离线规则、威胁库、过滤策略和桌面版功能参考，使鸿蒙版本能够在手机端延续 AdGod 的核心体验。
- 原项目及原项目素材的知识产权归原作者所有；如原作者认为本移植仓库有任何不妥，可联系删除或调整。

## 1. 交付产物

| 文件 | 说明 |
| --- | --- |
| `dist/HarmonyOS-AdGod-1.0.0-unsigned.hap` | 未签名 HAP（1,462,721 字节），由接收方自有开发者证书/Profile 重签后安装 |
| `dist/HarmonyOS-AdGod-1.0.0-unsigned.hap.sha256` | `7b335830bf8ded25e2ed06eabb076054ce5706e653d67f6f9582a54aaeb27c4a` |
| `dist/HarmonyOS-AdGod-1.0.0-signed.hap` | 本机 DevEco 调试签名 HAP（1,511,948 字节），仅用于本机/已登记测试设备 |
| `dist/HarmonyOS-AdGod-1.0.0-signed.hap.sha256` | `4c86286d956bbc7292a3f8bdcb50b257bb9d09908ff5333f61489e30292c6ad2` |
| `dist/singbox-adgod-chain-config.json` | 基于 sing-box 1.1.5 内置配置改造的串联配置（保留 `__RULES_DIR__` / `__FILES_DIR__` 占位符） |
| `docs/session-summary-2026-12-30.md` | 本次鸿蒙化开发的会话整理与验证记录 |
| 仓库根目录 | 完整 ArkTS 工程源码（DevEco / hvigor 可直接构建） |

包信息：`bundleName=com.adgod.harmony`，`versionName=1.0.0`，`versionCode=1000000`，deviceTypes `default/tablet`，compileSdk `26.0.1`，compatible/targetSdk `26.0.0`，runtimeOS HarmonyOS。
权限：`INTERNET`、`GET_NETWORK_INFO`、`KEEP_BACKGROUND_RUNNING`；`EntryAbility` 带 `backgroundModes: ["dataTransfer"]` 长时任务保活。

## 2. 工作原理（串联链路）

```
手机 App（任意联网应用）
   │ 系统VPN tun
   ▼
sing-box（已签名安装的 1.1.5 / 1.1.20 等）
   │ tun-in → route.rules 第 6 条（新增）：inbound=tun-in → outbound=ADGOD
   ▼
ADGOD outbound（type=http, 127.0.0.1:8888）
   ▼
AdGod 鸿蒙版（本地 HTTP 过滤代理，仅看域名，不解密 HTTPS）
   │ 解析 CONNECT / Host 头 / TLS ClientHello SNI；后缀匹配：
   │ 自定义放行 > 自定义拦截 > 分类规则
   ├─ 命中拦截 → CONNECT 返回 403 / 普通 HTTP 返回 403，连接断开（不连上游）
   └─ 放行 → 转发到上游 HTTP 代理 127.0.0.1:7890
                ▼
        sing-box 内置 mixed-in（127.0.0.1:7890，不是 tun 入站）
                ▼
        sing-box 原有规则/节点出站 → 互联网
```

为什么这样不打架、不回环：

- sing-box 的 `mixed-in` 以独立入站标签接收 AdGod 转发的流量，不会再次命中「`inbound: tun-in → ADGOD`」这条规则，继续走原有分流与节点。
- AdGod 访问 `127.0.0.1:7890` 是回环地址，不经过 tun；AdGod 自身外联（如 DoH）也走回环上游，不会再次进入 VPN。
- 系统 DNS 由 sing-box 的 `hijack-dns` 规则接管，不经过 AdGod。
- SNI 识别：sing-box `http` 出站转发时只传 IP，因此 AdGod 会读取 CONNECT 隧道首包的 TLS ClientHello SNI；普通 HTTP 优先使用 Host 头。真机日志已能显示 `httpdns-browser.platform.dbankcloud.cn`、`hpd.baidu.com`、`psstatic.cdn.bcebos.com` 等真实域名。
- 注意：如果**关闭 AdGod 的上游代理**（直连模式），在 sing-box VPN 开启时 AdGod 的直连外联会进入 tun 再次被送往 AdGod，可能形成回环；直连模式只建议单独使用 AdGod（不连 sing-box）时开启。

## 3. 规则来源与统计

规则编译脚本：`E:\1\adgod-harmony\tools\build-rules.ps1`，读取原 Windows 项目：

- `src-tauri\assets\starter_filters.txt`、`starter_dns_filters.txt`、`starter_threats.txt`
- `extensions\chrome\rules\*.json`（ads / privacy / security / annoyances 静态 DNR 规则）

按 `security > privacy > annoyances > ads` 优先级去重，输出 `entry\src\main\resources\rawfile\adgod_rules.json`（已打包进 HAP）：

| 分类 | 数量 |
| --- | --- |
| ads 广告 | 19 |
| privacy 隐私 | 221 |
| security 安全/恶意 | 20 |
| annoyances 骚扰 | 1 |
| **合计** | **261** |

> privacy 占大头是因为上游 `starter_filters.txt` 本身以隐私追踪域名为多，且与扩展规则高度重叠；脚本按优先级归并后得到 221/19/20/1 的分类口径。

## 4. 应用功能与界面

- 严格参照 Windows 桌面版 AdGod 的极简深色灰绿界面，图标取自 `E:\AdGod\icon.ico`（绿色盾牌白勾）。
- 5 个底部 Tab：
  - 首页：居中极简保护页，仅保留 4 个绿色图标、大标题“保护已启用/保护已暂停”、大号绿色开关（白色圆钮+对勾）和“已拦截 · 已放行”胶囊；无卡片堆叠。
  - 保护：单行卡片列表，对应桌面版“在浏览器中控制 AdGod / 广告拦截 / 跟踪保护 / 浏览安全 / 烦人元素 / 自定义规则”，每行左侧图标 + 标题 + 说明，右侧开关或箭头；桌面版专属的 DNS 保护、HTTPS 过滤、扩展脚本以同款卡片展示，点击整行弹出“为桌面版专属能力，鸿蒙版暂不支持”。
  - 在浏览器中控制 AdGod：点击保护页首行卡片弹出桌面版同款“AdGod 配套浏览器扩展”弹窗，展示联动模式说明、已连接浏览器扩展区域、Chrome/Edge（E:\AdGod\extensions\chrome）与 Firefox（E:\AdGod\extensions\adgod-firefox.xpi）扩展路径及加载步骤，扩展路径的“复制路径”按钮已接入鸿蒙系统剪贴板，打开目录/定位 .xpi 仍因桌面专属提示不支持，OK/✕ 可关闭弹窗。
  - 广告拦截详情页：点击保护页“广告拦截”进入，参照桌面版实现标题、总开关、“规则订阅 / 用户规则 / 白名单”标签、检查更新 / 添加订阅 / 后台自动更新按钮，以及 AdGod 内置基础规则、AdGuard 基础/中文/跟踪保护/烦人元素/社交媒体过滤器和 EasyList China 共 7 个订阅卡片；内置规则开关实际控制广告分类（261 条离线规则），其余订阅刷新、删除、开关与在线更新按钮均可点击并提示桌面版专属、暂不支持，用户规则/白名单标签提供跳转自定义规则入口。
  - 跟踪保护详情页：点击保护页“跟踪保护”进入，参照桌面版实现总开关、“常规隐私防护 / 请求头与指纹防护 / Cookie 与 WebRTC 防护”分组，包含拦截追踪器与统计脚本、剥离 URL 跟踪参数（16 个参数标签 + 新增输入与添加按钮）、隐藏搜索查询来源、发送 DNT 与 Sec-GPC、隐藏第三方 Referer、移除 X-Client-Data、伪装 User-Agent、自动清理第三方 Cookie（TTL 0）、阻止 WebRTC IP 泄漏；其中总开关与“拦截追踪器与统计脚本”控制隐私分类；剥离 URL 跟踪参数、隐藏搜索查询来源、DNT/Sec-GPC、隐藏第三方 Referer、移除 X-Client-Data、伪装 User-Agent、自动清理第三方 Cookie 均已接入真实持久化开关，并对明文 HTTP 请求执行对应 URL/请求头改写（HTTPS 仅域名级拦截，不解密改写）；WebRTC 脚本注入与自定义 Cookie TTL 仍提示暂不支持。
  - 浏览安全详情页：点击保护页“浏览安全”进入，参照桌面版实现标题、总开关、“本地威胁域名数”卡片（红色盾牌图标、20 条内置威胁域名、Source urlhaus 地址、更新威胁库按钮）、“验证拦截警示页效果”卡片（打开测试页面按钮）与“临时放行的域名（15 分钟）”空状态；“更新威胁库”按钮会真实请求 OpenPhish（https://openphish.com/feed.txt）并解析钓鱼域名，最多新增 5000 条并持久化（实测 20 → 282 条）；“打开测试页面”弹出可交互的红色盾牌拦截警示预览，支持对 test-malware.adgod.local 执行 15 分钟临时放行并展示/取消临时放行列表。
  - DNS 保护详情页：点击保护页“DNS 保护”进入，参照桌面版界面实现「DNS 保护」标题与开关、全部测速/自定义服务器按钮、8 个上游加密 DNS 服务器卡片（AdGuard DoH/DoT、阿里 DoH、DNSPod、Cloudflare、Quad9、Google、阿里 UDP，每个带测速按钮）、DNS 缓存与性能（缓存条目/命中次数/命中率/拦截响应模式/清空缓存）、监听端口与系统接管（127.0.0.1:5353、Standard User、接管系统网卡 DNS Port 53）、自定义 DNS 规则（148 active rules、规则示例、保存更改）；页内所有按钮与卡片均可点击并提示 DNS 保护为桌面版专属能力、鸿蒙暂不支持。
  - 统计：完整统计页，顶部时间范围胶囊（24h / 7d / 30d / 全部），“请求”概览（广告 / 追踪器 / 总计 + 进度条 + 已拦截/已放行/节省流量），未知应用汇总，三标签“趋势与构成 / 公司 / 域名排行”：趋势柱状图、六分类拦截构成比例条与计数占比、公司/组织聚合（请求数、拦截率、节省）、域名排行（请求数、拦截、节省）。数据按小时/按天持久化到应用文件目录 `adgod_stats.json`（最近 48 小时、最近 365 天），重启保留；节省流量按每次拦截约 2 KB 估算；公司按注册域名映射常见组织归并，并按拦截请求数最多的分类打标签。统计页原地刷新，右上角“请求日志 ›”进入日志页，范围行右侧“清空”可重置全部按小时/按天与域名排行统计。
  - 应用：仿桌面版应用管理列表，顶部有“＋ 添加应用”按钮和搜索框（点击提示不支持），鸿蒙版无法识别请求所属应用，统一显示“未知应用”汇总，并诚实说明按应用管理为桌面版专属；提供“查看请求日志”入口。
  - 设置：参照桌面版三标签布局——“应用设置”中“重新运行配置向导”按钮现会打开可交互配置向导弹窗（展示当前端口、规则数、上游并可直接开启保护）；“网络与 HTTPS”保留鸿蒙版实际生效的监听端口、上游代理开关/主机/端口与保存并应用，“↻ 重新检测 / ⌁ 测试连通性”会用真实 TCP 探测上游并显示可达/不可达结果。其余桌面专属项（WinDivert、Windows 系统代理、HTTPS MITM、根证书、托盘/开机自启等）仍保持可点击并明确提示暂不支持。
- 仅做**域名（主机名）级**过滤：解析 `CONNECT host:port`、普通 HTTP `Host` 头及 TLS SNI，后缀匹配拦截；**不解密 HTTPS 内容**，不做页面元素/DOM 级屏蔽（HarmonyOS 第三方应用无法注入其他 App 的 WebView）。
- 后台保活：启动保护时申请 `dataTransfer` 长时任务，停止保护时释放；申请失败（如用户关闭通知权限）不阻断代理本身，仅退化为前台运行。
- 代理细节：支持 CONNECT 首包早到的 TLS 数据（earlyData）在 200 后补发；非 CONNECT 请求先发原始请求头再转发排队数据；被拦截的 CONNECT 返回 403；错误路径 502 后关闭。

## 5. 安装与串联步骤（真机）

1. **签名**：通用分发使用 `HarmonyOS-AdGod-1.0.0-unsigned.hap`，用接收方开发者证书 + Profile 重签；本机测试设备可直接安装 `HarmonyOS-AdGod-1.0.0-signed.hap`。
2. **安装两个应用**：分别安装 AdGod 与 `HarmonyOS-sing-box-1.1.5-unsigned.hap`（同样需签名）或更新版本的 sing-box。
3. **配置串联**：把 `singbox-adgod-chain-config.json` 导入/替换为 sing-box 使用的配置（注意 sing-box 应用会替换 `__RULES_DIR__` = 应用 rawfile 的 `abc` 目录、`__FILES_DIR__` = 应用文件目录；若在应用内导入配置，需使用支持相同占位符的导入入口，或手动把占位符改写成手机上的实际路径）。
   - 改动只有两处：`outbounds` 追加 `{"type":"http","tag":"ADGOD","server":"127.0.0.1","server_port":8888}`；`route.rules` 在 `route-options` 规则之后（索引 6）、业务分流规则之前插入 `{"inbound":["tun-in"],"outbound":"ADGOD"}`。
   - 该配置已用 sing-box 1.15.0-alpha.12 内核 `sing-box check` 校验通过（本地把占位符指向从 1.1.5 HAP 解出的 `rawfile/abc` 与临时文件目录）。
4. **启动顺序**：先打开 **AdGod** → 点首页圆形按钮「启动保护」（提示已启动：sing-box 可将出站指向 127.0.0.1:8888）；再打开 **sing-box** → 启动 VPN。
5. **验证**：在 AdGod「日志」里应能看到各应用的域名连接：放行的显示放行并转发到上游；命中规则的域名显示拦截。其他应用上网应正常。

## 6. 构建与再生成

- 本机 DevEco 自动签名：工程根目录 `.sign\sign-config.json5` 指向测试设备 Profile，执行下方命令会同时产出 signed / unsigned HAP；仓库 `build-profile.json5` 的 `signingConfigs` 保持空数组，且 `.sign` 目录不会打包进 HAP。
- 构建（本机 DevEco 工具链）：
  ```powershell
  $DevEco='E:\Program Files\Huawei\DevEco Studio'
  $env:DEVECO_SDK_HOME="$DevEco\sdk"; $env:JAVA_HOME="$DevEco\jbr"; $env:PATH="$DevEco\jbr\bin;$DevEco\tools\node;$env:PATH"
  Set-Location 'E:\1\adgod-harmony'
  & "$DevEco\tools\node\node.exe" "$DevEco\tools\hvigor\bin\hvigorw.js" assembleHap --mode module -p product=default --no-daemon
  ```
  产物：`entry\build\default\outputs\default\entry-default-unsigned.hap`、`entry-default-signed.hap`（仅有 `getContext` / `px2vp` deprecated 警告）。
- 安装与启动（真机）：
  ```powershell
  $hdc='E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
  & $hdc install -r 'E:\1\adgod-harmony\entry\build\default\outputs\default\entry-default-signed.hap'
  & $hdc shell "aa start -a EntryAbility -b com.adgod.harmony"
  ```
- 重新生成规则：`powershell -File E:\1\adgod-harmony\tools\build-rules.ps1`。
- 重新生成 sing-box 串联配置：`& 'E:\Program Files\Huawei\DevEco Studio\tools\node\node.exe' E:\1\adgod-harmony\singbox\make-chain-config.mjs`（底稿为 `singbox\singbox-1.1.5-base-config.json`，取自 1.1.5 HAP 的 `resources/rawfile/config.json`）。

## 7. 已验证 / 未验证与限制

**已验证（真机 CAS-AL50，API 26）**

- 构建 `BUILD SUCCESSFUL`，新 HAP 已签名并安装到真机；应用桌面图标与顶栏 Logo 为 icon.ico 的绿色盾牌白勾。
- 安装、启动、极简桌面风五页（首页/保护/统计/应用/设置）、分类详情、自定义规则页、请求日志页均正常显示；首页大开关可启动/停止保护，启动后显示“保护已启用”和绿色开启态。
- 分类判定顺序（运行时）：`安全防护 > 广告域名 > 隐私与追踪 > 骚扰拦截`；自定义规则仍为 放行 > 拦截 > 分类规则。
- 保护已正常启动并实测串联：`hdc fport 18888→8888` 后经 PC curl 走 AdGod 代理出网，放行 `example.com` / `www.baidu.com` / `www.bilibili.com` / `www.cloudflare.com` 返回正常状态码；命中内置规则的 `pubads.g.doubleclick.net`（CONNECT 403 / HTTP 204）、`gm.mmstat.com`、`settings-win.data.microsoft.com`、`www.google-analytics.com`、`aax.amazon-adsystem.com` 均被拦截（204），日志记录真实域名、分类与命中规则，且 `pubads.g.doubleclick.net` 正确计入广告而非父域隐私规则。
- 统计持久化与重启保留已验证：`adgod_stats.json` 落盘正常，force-stop 重启后统计页保留“已拦截 8 · 已放行 7 / 总计 15”，广告 2、追踪器 6、节省 16 KB；域名排行 9 个域名、公司排行 8 个组织合计与总请求一致（Google 4/100%/8 KB/Advertising），原地新增拦截请求时公司页数值与分类实时刷新。
- 保护页分类开关可联动并弹出 Toast；自定义规则增删正常，测试域名已清理（当前自定义规则 0 个）。
- HAP 内确认包含 `module.json`（三项权限、`backgroundModes: ["dataTransfer"]`）、`resources/rawfile/adgod_rules.json`（261 个域名：19/221/20/1）；无 `.sign`、p7b、cer、p12 等签名材料被打包。
- 本轮真机验证（2026-12-30）：跟踪保护页真实开关与说明正常显示；浏览安全点击“更新威胁库”显示“更新中…”后真实更新为 282 条；测试页面警示预览、临时放行 15 分钟及列表显示正常；配置向导弹窗正常打开；应用启动与页面切换无崩溃。
- 第二轮 UI 与功能优化（2026-12-30）：底部导航、首页顶部与保护页分类图标全部替换为自绘 SVG 矢量图标（`resources/base/media/ic_*.svg`）；新增并真机验证规则订阅下载（成功添加 OpenPhish 源 262 条域名并可刷新/开关/删除）、自定义跟踪参数添加/删除、第三方 Cookie TTL 持久化、HTTPS 排除/放行域名增删、应用搜索、上游代理启用开关与恢复默认、一键探测上游；统计页清空可重置全部统计。
- 第三轮补全（2026-12-30）：深色/浅色主题真实切换并持久化（系统栏同步适配）；启动 App 后自动开启保护开关真实生效；后台保持代理运行开关接入长时任务保活；后台自动更新过滤规则支持关闭/每 12 小时/每 24 小时循环并实际执行订阅+威胁库更新；证书锁定/强制透传域名改为真实可增删清空并参与放行判定。
- 最新 SHA256（2026-12-30 第四轮补全）：unsigned `7b335830bf8ded25e2ed06eabb076054ce5706e653d67f6f9582a54aaeb27c4a`，signed `4c86286d956bbc7292a3f8bdcb50b257bb9d09908ff5333f61489e30292c6ad2`。
- DNS 安全检测补齐为 8 个上游（与桌面版一致）：AdGuard DNS (DoH)、AdGuard DNS (DoT)、阿里公共 DNS (DoH)、DNSPod 腾讯 DNS (DoH)、Cloudflare 1.1.1.1 (DoH)、Quad9 (DoH)、Google DNS (DoH)、阿里公共 DNS (UDP)。DoH 使用 RFC 8484 二进制 POST 查询并解析 A 记录；DoT 检测 TCP 853 端口；UDP 实际发送 DNS 查询并解析应答。真机已验证 AdGuard DoH（2006ms，104.20.23.154）、AdGuard DoT（12ms）、阿里 UDP（209ms，104.20.23.154）、Quad9 DoH（2081ms，104.20.23.154）。
- 第四轮“Windows 功能 → 鸿蒙等价功能”已完成并真机验证：保护页新增真实 DNS 安全检测页（DoH JSON 连通性与解析测试，实测阿里云公共 DNS 可达 162ms、example.com → 104.20.23.154）；HTTPS 过滤改为 SNI/Host 域名级说明与启用开关，不再保留根证书/MITM 占位；新增“自动放行银行/支付/登录高敏域名”真实开关并参与过滤判定（AdBlockStore `safeExclude`）；“网络与 HTTPS”页移除 Windows 根 CA、Firefox 信任、MITM、WinDivert、系统代理等占位块，改为 SNI 过滤、sing-box TUN 流量接管、复制串联配置与配置向导；扩展弹窗复制安装步骤；应用页改为“查看日志”；“支持与关于”页改为真实的规则/威胁库更新、使用帮助弹窗、复制诊断信息，并列出 DNS 安全检测、SNI 过滤、在线规则订阅、手机端本地代理等替代能力。

**未完全验证 / 说明**

- 未在真机上实测各站点实际广告拦截效果（仅以域名级请求验证规则命中）；规则只覆盖 261 个主域（后缀匹配覆盖其子域），不含元素级屏蔽。
- 鸿蒙版无法识别请求所属应用，应用归属统计统一归入“未知应用”；公司/组织聚合为常见组织域名映射 + 注册域名归并，未命中的网站以注册域名展示。
- 统计页已提供“清空”按钮（调用 StatsStore.clearAll 并立即刷新）。

**与 Windows 桌面版的差异（有意为之）**

| 桌面版 AdGod 能力 | 鸿蒙版 |
| --- | --- |
| WinDivert 驱动级流量接管、全系统透明代理 | 改为本地 HTTP 过滤代理：需与 sing-box VPN 串联；单独使用时需应用支持 HTTP 代理或由其他 VPN 转发到 8888 |
| HTTPS MITM 内容过滤 / DOM Shield / 页面元素隐藏 | 不做（鸿蒙无法给其他 App 注入证书/脚本），只做 TLS 外层域名过滤 |
| Chrome / Firefox 浏览器扩展 | 无（鸿蒙无桌面浏览器扩展体系） |
| Windows 系统服务/开机自启/托盘 | 改为鸿蒙长时任务后台保活 + 应用内 5 Tab 界面 |
| 历史统计 | 改为本地 JSON 按小时/按天持久化统计（24h/7d/30d/全部、广告/追踪器/分类构成、公司、域名排行、节省流量估算）；无在线订阅更新 |
| Win32 API（系统代理/WinINet/IPHelper） | 不适用，已移除 |

## 8. 目录结构

```
E:\1\adgod-harmony\
├─ AppScope\、build-profile.json5、oh-package.json5、hvigorfile.ts、local.properties
├─ .sign\sign-config.json5               # 本机测试签名配置（不打包）
├─ entry\
│  ├─ build-profile.json5、oh-package.json5、hvigorfile.ts
│  └─ src\main\
│     ├─ module.json5
│     ├─ ets\entryability\EntryAbility.ets   # 沉浸式全屏 + 透明系统栏
│     ├─ ets\common\AdBlockStore.ets         # 规则加载、分类开关、自定义拦截/放行、预览规则
│     ├─ ets\common\FilterProxy.ets          # TCP 过滤代理 + SNI 嗅探 + 统计记录
│     ├─ ets\common\StatsStore.ets           # 按小时/按天持久化统计、公司/域名聚合
│     ├─ ets\common\KeepAlive.ets            # dataTransfer 长时任务封装
│     ├─ ets\pages\Index.ets                 # 首页/保护/统计/日志/设置
│     └─ resources\rawfile\adgod_rules.json
├─ tools\build-rules.ps1                 # 从 E:\AdGod 编译规则
└─ singbox\
   ├─ make-chain-config.mjs
   ├─ singbox-1.1.5-base-config.json
   ├─ singbox-adgod-chain-config.json    # 完整串联配置（同 dist 副本）
   └─ singbox-adgod-snippet.json         # 仅两处改动的最小片段说明
```