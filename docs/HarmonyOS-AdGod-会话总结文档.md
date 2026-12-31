# HarmonyOS AdGod 项目会话总结文档

**副标题：** AdGuard 规则合并 · 规则明细查看器 · 安全审核 · 真机验证

| 项目 | 内容 |
| --- | --- |
| 会话日期 | 2026-12-31（Asia/Shanghai） |
| 当前工作目录 | `E:\Program Files\1` |
| 鸿蒙源码工程 | `E:\1\adgod-harmony` |
| AdGuard 规则源 | `E:\Program Files\AdGuard\default.adg` |
| 最终内置规则 | **197,929 条**（广告 74,433 / 隐私 121,298 / 安全 1,969 / 骚扰 229） |
| 最终签名包 | `HarmonyOS-AdGod-1.0.0-AdGuardRules-signed.hap`（6,096,345 字节） |
| 最终签名包 SHA-256 | `05bf52fb1017967f148e60039db8d177f85479cca9feef152cff25e0a2a7b372` |
| 验证设备 | HarmonyOS 设备 `7NZBB26907001385`（API 26） |

---

## 目录

1. 会话概览
2. 初始检查与项目发现
3. AdGuard 规则合并
4. 规则明细查看器
5. 安全审核
6. 版本记录与最终交付物
7. 源码与工程变更
8. 构建、安装与验证命令
9. 已知限制与后续建议
10. 附录：关键数据与文件路径

---

## 1. 会话概览

### 1.1 需求演进

| 阶段 | 用户需求 | 完成结果 |
| --- | --- | --- |
| 1 | 检查当前目录 | 确认目录内有 4 个原始 HAP / SHA-256 文件，两个校验和均匹配 |
| 2 | 把 `E:\Program Files\AdGuard` 中的广告、隐私、安全等规则加入 signed HAP | 定位到源码工程，编写规则导入脚本，合并规则并从源码重新构建 |
| 3 | 添加按钮，打开小窗口查看每条规则 | 实现分类切换、搜索、LazyForEach 懒加载的规则明细小窗口 |
| 4 | 对新增规则进行安全审核 | 补做自动化安全审核，发现并修复 87 条解析误收/高影响规则，重新构建验证 |
| 5 | 整理本会话为文档 | 本总结文档（单个 Markdown 文件） |

### 1.2 最终结论

- **可以加入，但只能加入可等价表示为整域名/整主机拦截的规则。** AdGod 是域名级 HTTP 过滤代理，不能执行 AdGuard 的元素隐藏、脚本片段、路径级 URL 规则和条件修饰规则。
- 最终内置规则共 **197,929 条**，全部来自原有 261 条基线 + AdGuard 官方 `default.adg` 中 43 个过滤器的可用整域规则。
- 新增了规则明细小窗口，可在真机上浏览、搜索、分页滚动查看全部内置规则。
- 自动化安全审核确认：规则文件只含域名/IP 数据，不含可执行内容；格式、重复、私有 IP、公网后缀、来源等检查通过。
- 主要剩余风险是**误杀正规第三方服务**（统计、推送、风控等），不是恶意代码风险；可按需加入自定义放行或关闭分类。
- 原始 4 个 HAP / SHA-256 文件未改动；新版本以 `-AdGuardRules-` 命名保存在当前目录。

![规则明细小窗口真机截图](<E:\Program Files\1\AdGod-rules-viewer-preview.jpg>)

---

## 2. 初始检查与项目发现

### 2.1 工作目录初始状态

| 文件 | 大小（字节） | SHA-256 | 说明 |
| --- | ---: | --- | --- |
| `HarmonyOS-AdGod-1.0.0-signed.hap` | 1,511,948 | `4c86286d956bbc7292a3f8bdcb50b257bb9d09908ff5333f61489e30292c6ad2` | 原始本机调试签名包 |
| `HarmonyOS-AdGod-1.0.0-unsigned.hap` | 1,462,721 | `7b335830bf8ded25e2ed06eabb076054ce5706e653d67f6f9582a54aaeb27c4a` | 原始未签名包 |
| `HarmonyOS-AdGod-1.0.0-signed.hap.sha256` | 100 | — | 与 signed HAP 校验一致 |
| `HarmonyOS-AdGod-1.0.0-unsigned.hap.sha256` | 102 | — | 与 unsigned HAP 校验一致 |

### 2.2 原始 HAP 结构

- 类型：HarmonyOS ArkTS 应用，bundleName `com.adgod.harmony`，versionName `1.0.0`，versionCode `1000000`，API 26。
- 原始 HAP 约 1.5 MB，`ets/modules.abc` 为 ArkTS 字节码，`ets/sourceMaps.map` 包含源文件名映射。
- 应用权限：`INTERNET`、`GET_NETWORK_INFO`、`KEEP_BACKGROUND_RUNNING`。
- 内置规则文件：`resources/rawfile/adgod_rules.json`（原始 6,115 字节）。
- 原始内置规则统计：广告 19、隐私 221、安全 20、骚扰 1，共 **261 条**。

### 2.3 AdGuard 目录与规则数据

`E:\Program Files\AdGuard` 是 Windows 版 AdGuard 安装目录，主要包含 `.exe` / `.dll`、Sciter 前端资源以及规则备份文件 `default.adg`。

`default.adg`（25,198,458 字节）是 ZIP 容器，关键内容：

| 条目 | 大小（字节） | 作用 |
| --- | ---: | --- |
| `settings.json` | 17,928,076 | AdGuard 设置、`PublicSuffixes`、`DomainsLists`、`Trackers` 等元数据 |
| `FLM/agflm_standard.db` | 37,978,112 | 标准过滤器规则库（SQLite） |
| `FLM/agflm_dns.db` | 5,038,080 | DNS 过滤器规则库（SQLite） |
| `Userscripts/*.json` | — | 扩展脚本，未导入（AdGod 不支持脚本） |

数据库关键事实：

- `agflm_standard.db`：`filter` 表 87 个过滤器条目；`rules_list` 表 43 个带规则文本的过滤器。AdGuard 默认配置中仅 **AdGuard Base filter（id 2）** 启用，其余 41 个仅下载未启用。
- `agflm_dns.db`：仅有 **AdGuard DNS filter（id 1）** 的规则文本，启用；约 18.4 万条整域规则。
- `settings.json` 中 `DomainsLists[3]` 启用，共 4,289 条域名记录；`PublicSuffixes` 共 10,366 条公网后缀。
- 源规则是 AdGuard 过滤器文本，不是 AdGod 可直接使用的域名列表；因此必须进行格式转换与语义筛选。

### 2.4 定位源码与签名配置

- 通过 DevEco 最近项目记录找到完整源码工程：`E:\1\adgod-harmony`。
- 工程包含 `entry/src/main/ets/pages/Index.ets`（约 20 万字节 UI 代码）、`common/AdBlockStore.ets`、`common/FilterProxy.ets`、`common/StatsStore.ets`、`common/KeepAlive.ets` 等。
- 工程根目录 `.sign/sign-config.json5` 保存本机测试签名配置（证书、Profile、加密的 keystore/key 密码）。
- 通过 DevEco 工具链 `hvigorw.js assembleHap --mode module -p product=default --no-daemon` 重新构建；构建过程自动产出 signed 与 unsigned HAP。

### 2.5 AdGod 规则引擎特性（合并兼容性的依据）

- **仅整域名/主机名匹配**：应用解析 HTTP `Host`、`CONNECT host:port` 和 TLS SNI；`findInSet` 从完整域名依次去掉最左标签进行后缀匹配，即规则 `example.com` 会拦截 `example.com` 及其所有子域。
- `normalizeDomain` 规则：转小写、去首尾空白、去 `||` 前缀、去尾部 `^`、截断 `/` 后内容、去尾点；长度 1–253、必须包含 `.` 且满足 `^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$`。
- 内置规则 JSON 结构：`version`、`generatedFrom`、`ads[]`、`privacy[]`、`security[]`、`annoyances[]`；加载时直接按字符串放入 `Set`，因此必须是已规范化的小写域名/IP。
- 判定顺序：临时放行 → 强制透传（pinned allow）→ 高敏域名放行（SAFE_DOMAINS）→ 自定义放行 → 自定义拦截 → 广告分类下的用户订阅 → 分类规则 `security > ads > privacy > annoyances`。
- 用户订阅单次最多解析 3000 个域名，且跳过以 `@@` 开头或包含 `$` 的行；因此不能依赖应用内订阅来完整导入 AdGuard 规则。
- 应用不做 HTTPS 内容解密、DOM 注入、元素隐藏、脚本执行，因此 AdGuard 的 cosmetic/scriptlet/replace/removeparam 等规则无法表达。

---

## 3. AdGuard 规则合并

### 3.1 兼容策略：导入什么、排除什么

| 类型 | 处理 | 说明 |
| --- | --- | --- |
| `\|\|域名^`（无修饰符） | 导入 | 整域拦截，等价于 AdGod 后缀匹配 |
| `\|\|域名^$all`、`\|\|域名^$all,important` | 导入 | 对所有请求类型生效，等价于整域拦截 |
| hosts 条目 `0.0.0.0 域名` / `127.0.0.1 域名` | 导入 | 经典 hosts 格式 |
| `\|\|域名^` 后接路径/通配符/正则 | 排除 | 如 `\|\|amazon.com^*/impress.html` 是路径规则，不能整域拦截 |
| `$domain=`、`$cookie`、`$third-party`、`$popup`、`$removeparam` 等条件修饰 | 排除 | AdGod 无法做资源类型/来源域/请求头判断 |
| 元素隐藏 `##`、`#@#`、`#?#`、`#$#`、`#%#`、`#@?#` 等 | 排除 | DOM/脚本级规则，AdGod 仅做域名级过滤 |
| scriptlet、`$replace`、正则 URL 规则、通配符 TLD | 排除 | 无法等价表达 |
| 尾部带点通配规则（如 `\|\|analytics.ahrefs.`、`\|\|142.91.159.`） | 排除 | AdGuard 的泛 TLD/前缀通配语法，不是字面域名 |
| 网络过滤器中的裸行（如 `468x15.h`、`com.nxtras.banner.ImageRotator`） | 排除 | AdGuard 中按 URL 子串匹配，非 hosts 主机名 |
| 等于 `PublicSuffixes` 公网后缀的规则（如 `servebbs.net`） | 排除 | 整域拦截会影响整个后缀的全部子域，高影响 |
| `@@\|\|域名^` 等无条件整域放行规则 | 从新增候选中移除 | 共 242 个；避免与 AdGuard 自身放行冲突 |

### 3.2 分类映射与去重

| AdGuard 过滤器组 | AdGod 分类 |
| --- | --- |
| Ad blocking（组 1）、Language-specific（组 7） | ads 广告 |
| Privacy（组 2）、AdGuard DNS filter（DNS 库 id 1） | privacy 隐私 |
| Security（组 5） | security 安全 |
| Social widgets（组 3）、Annoyances（组 4） | annoyances 骚扰 |
| Other（组 6） | 跳过 |

去重优先级与 AdGod 判定顺序一致：`security > ads > privacy > annoyances`。原始 261 条基线始终保留，新候选先减去基线与放行例外，再按优先级归入唯一分类。

### 3.3 解析缺陷与修复过程

导入经历了多轮“导入 → 抽查 → 修复 → 恢复基线重导”的迭代：

| 问题 | 现象 | 根因与修复 |
| --- | --- | --- |
| 路径规则被误当域名 | `bing.com`、`baidu.com`、`amazon.com`、`facebook.com`、`googleapis.com` 等大站进入拦截集 | 旧正则把 `\|\|amazon.com^*/impress.html` 中 `^` 当作域名边界；改为要求主机后必须是字符串结束、`\|` 或 `$options`，`^` 后必须没有路径/通配内容 |
| cosmetic 规则泄漏为主机规则 | `bing.com`、`facebook.com`、`twitter.com`、`bilibili.com`、`zhihu.com`、`weibo.com` 等被误拦 | `#@?#`、`#$?#` 等修饰变体被 `split('#')[0]` 当成裸域名；改为先识别 hosts 行、任何剩余 `#` 一律视为 cosmetic/scriptlet 并跳过；裸行不再从网络过滤器中提取 |
| 安全规则大量为路径级 | `Online Malicious URL Blocklist` 有 24,520 条规则，仅 1,949 条整域/IP 可导入 | 其余 22,571 条为带路径的下载/URL 规则，AdGod 无法表达，审计报告中已说明覆盖范围 |
| 尾部带点通配 | 生成 `analytics.ahrefs`、`142.91.159` 等无效条目共 61 条 | 识别 `raw_host.endswith('.')` 并跳过 |
| 裸 URL 模式 | 生成 `468x15.h` 等 25 条无效条目 | 裸行只允许 hosts 文件条目，其余按 URL 模式跳过 |
| 公网后缀级规则 | `servebbs.net` 等于公网后缀，会拦截所有子域 | 读取 `PublicSuffixes` 并排除，共 1 条 |

### 3.4 最终规则统计

| 分类 | 原始内置 | 新增自 AdGuard | 合并后 |
| --- | ---: | ---: | ---: |
| ads 广告 | 19 | 74,414 | **74,433** |
| privacy 隐私 | 221 | 121,077 | **121,298** |
| security 安全/恶意 | 20 | 1,949 | **1,969** |
| annoyances 骚扰 | 1 | 228 | **229** |
| **合计** | **261** | **197,668** | **197,929** |

- 规则文件：`entry/src/main/resources/rawfile/adgod_rules.json`，4,525,996 字节，紧凑 JSON + 末尾换行，SHA-256 `f95f4c8b4a244a54eea73bc9fa74bf8c35e4193c86ff5bc881404f3e877cdef8`。
- 输入源 43 个过滤器中贡献最大的包括：AdGuard DNS filter（183,917 条）、AdGuard Tracking Protection filter（107,447 条）、AdGuard Base filter（59,989 条）、AdGuard Chinese filter（5,649 条）、AdGuard French filter（5,133 条）、Online Malicious URL Blocklist（1,949 条）等（过滤器之间重叠，统计为各过滤器自身可转换条数，非去重后的新增数）。
- `generatedFrom` 字段：`AdGod built-in desktop rules + AdGuard for Windows default.adg (whole-host blocking rules only; cosmetic/path/regex/wildcard-TLD/public-suffix/conditional rules excluded)`。

### 3.5 规则导入脚本

位置：`E:\1\adgod-harmony\tools\import-adguard-rules.py`，仅使用 Python 标准库（zipfile、sqlite3、json、re、ipaddress 等）。

主要流程：

1. 读取当前 `adgod_rules.json` 作为基线（保留旧 261 条）。
2. 解压 `default.adg` 内 `FLM/agflm_standard.db`、`FLM/agflm_dns.db` 到临时目录；读取 `settings.json` 的 `PublicSuffixes`。
3. 遍历 43 个 `rules_list`，按行解析并统计各类规则数量（exact_host_rule、safe_modifier_rule、modifier_rule_skipped、cosmetic_or_scriptlet、network_pattern_skipped、trailing_dot_wildcard_skipped、bare_pattern_skipped 等）。
4. 收集无条件整域放行 `@@||域名^` 共 242 个；收集并排除等于公网后缀的规则。
5. 对候选按 `security > ads > privacy > annoyances` 去重、减去基线和放行例外，合并进基线并排序。
6. 校验所有条目规范化后与自身相等、无跨分类重复；写出紧凑 JSON 和 `tools/adguard-import-report.json`。

备份与报告：

- `tools/adgod_rules.original.json`：原始 261 条基线备份。
- `tools/adguard-import-report.json`：逐过滤器统计、跳过原因、最终计数、排除的公网后缀等。
- `tools/adguard-security-audit-2026-12-31.md`：安全审核报告。

---

## 4. 规则明细查看器

### 4.1 需求

> 添加按钮，打开小窗口，可以查看每条规则是什么。

### 4.2 界面与交互

- **保护页**：在“自定义规则”入口下方新增“查看规则明细”卡片，描述为“逐条查看广告、隐私、安全与骚扰拦截的 N 条规则”。
- **分类详情页**：广告拦截、跟踪保护、浏览安全页头新增“查看全部 N 条规则 ›”按钮；烦人元素页的“内置域名（前 40 条）”卡片右上角新增“查看全部 N 条 ›”按钮。
- 点击后打开居中半透明遮罩上的小窗口（宽 94%、高 82%，最大 720×760 vp），不跳转页面。
- 小窗口结构：
  - 标题：`内置规则 · 分类名`，例如“内置规则 · 广告拦截”。
  - 副标题：`共 N 条`；搜索时追加 `· 匹配 M 条`。
  - 四个分类标签：广告、隐私、安全、骚扰，各自显示实时条数，可点击切换。
  - 搜索框：占位符“搜索规则域名或 IP，如 doubleclick”，输入后 180ms 防抖过滤；右侧“清空”按钮。
  - 说明行：`只读列表 · 每条规则是一个被整域拦截的域名（或 IP），命中该域名及其子域时会被拦截`。
  - 规则列表：每行显示序号 + 域名/IP，单行省略显示；`List + LazyForEach` 懒加载，`.cachedCount(12)`。
  - 底部：`当前显示 X / Y 条` + “关闭”按钮；右上角也有 ✕。
- 搜索采用小写子串匹配，范围仅当前分类的全部规则；清空后恢复该分类全部规则；切换分类时自动清空搜索词。

### 4.3 代码实现

| 文件 | 位置/变更 | 作用 |
| --- | --- | --- |
| `entry/src/main/ets/common/RuleListDataSource.ets` | 新增文件 | 实现 `IDataSource`，维护 `data`、`listeners`；`totalCount()`、`getData(index)`、`registerDataChangeListener()`、`unregisterDataChangeListener()`、`setData(data)`；`setData` 遍历 listener 调用 `onDataReloaded()` |
| `entry/src/main/ets/common/AdBlockStore.ets` | 第 714 行附近新增 `getAllRules(id)` | 返回某个分类的完整规则数组（通过 `setToArray`），供弹窗查看 |
| `entry/src/main/ets/pages/Index.ets` | 第 9 行 import，11 行 `RULE_CATEGORIES` 常量 | 接入新数据源与四分类顺序 |
| `Index.ets` | 约 225–236 行新增状态 | `ruleModal`、`ruleModalCat`、`ruleModalQuery`、`ruleModalTotal`、`ruleModalFilteredCount`、`ruleModalSource`、`ruleModalAll`、`ruleModalSearchTimer` |
| `Index.ets` | 约 997–1069 行新增方法 | `openRuleModal`、`switchRuleCategory`、`loadRuleModalRules`、`applyRuleModalFilter`、`onRuleModalQueryChange`、`closeRuleModal`、`ruleTabLabel` |
| `Index.ets` | 约 2390–2640 行新增 Builder | `rulesViewerEntry`、`ruleViewButton`、`rulesModal` |
| `Index.ets` | 2655 行 | 保护页插入 `rulesViewerEntry` 入口 |
| `Index.ets` | 2814 行、2931 行、3247 行、3504 行 | 烦人元素预览卡、广告、隐私、安全页的查看按钮 |
| `Index.ets` | 6605–6606 行 | 根 Stack 挂载 `if (this.ruleModal) { this.rulesModal() }` |

### 4.4 开发中遇到的问题

**LazyForEach 数据源替换后列表不刷新。** 第一版每次筛选/切换分类都执行 `this.ruleModalSource = new RuleListDataSource(filtered)`，弹窗标题和计数会更新，但列表仍显示上一个分类的数据。原因是 LazyForEach 依赖已注册的数据源监听通知；仅仅替换 `@State` 对象未触发其刷新。

修复：`RuleListDataSource` 改为在同一实例内维护 `listeners`，新增 `setData(data)` 并在设置新数据后逐一调用 `listener.onDataReloaded()`；`Index.ets` 中筛选与关闭都改为调用 `this.ruleModalSource.setData(...)`。修复后重新构建、安装验证。

### 4.5 真机验证结果

| 验证项 | 结果 |
| --- | --- |
| 保护页“查看规则明细”入口 | 正常显示，显示总规则数 |
| 点击入口打开小窗口 | 标题“内置规则 · 广告拦截”，共 74,433 条；列表显示 1 000491b06a.com 等 |
| 切换“隐私”标签 | 标题变为“内置规则 · 跟踪保护”，列表首行变为 0.avmarket.rs（修复后刷新正常） |
| 搜索 `doubleclick` | 快捷匹配 7 条，如 `ad.doubleclick.net`、`cm.g.doubleclick.net`，标题显示“共 121,345 条 · 匹配 7 条” |
| 清空搜索 | 恢复当前分类全部规则 |
| 切换“安全”标签 | 显示 2,490 条（含设备额外 OpenPhish 威胁库），列表显示 IP 规则如 `1.61.203.231` |
| 向上滑动列表 | 懒加载正常，滚动后显示序号 11–22 等后续规则 |
| 关闭小窗口 | 正常返回分类详情页 |
| 广告详情页“查看全部 74,433 条规则 ›” | 点击可打开广告拦截分类弹窗 |

> 说明：设备上安全分类比内置 JSON 多 521 条，是此前 OpenPhish 在线更新持久化保存在偏好设置中的额外威胁库；`install -r` 更新保留应用数据，所以 UI 显示安全 2,490 条、总规则 198,450 条。内置规则文件本身仍是 197,929 条（安全 1,969）。

---

## 5. 安全审核

### 5.1 审核背景与诚实说明

在用户提出“有没有安全审核一遍”之前，实际做的是：

- 规则格式与去重校验；
- 关键大站（google/baidu/bing/amazon/bilibili 等）是否被误拦的抽查；
- 真机代理拦截/放行测试。

当时**没有**对约 19.8 万条域名逐条人工访问或信誉审核。收到用户追问后，补做了自动化安全审核，并实际发现、修复了 87 条问题规则。

### 5.2 审核方法

1. **全量格式校验**：与 App `normalizeDomain` 同规则，检查小写、长度≤253、仅含 `a-z0-9.-`、含点、无通配符/协议/空白。
2. **重复性检查**：分类内与跨分类重复检测。
3. **来源追踪**：将每条新增规则追溯到具体 AdGuard 数据库、过滤器 ID 与原始规则行格式。
4. **可执行内容检查**：仅保留域名/IP 字符串，排除 JavaScript、HTML、CSS、scriptlet 等。
5. **IP 分类审计**：使用 `ipaddress` 判断 global/private/loopback/link-local/multicast/reserved。
6. **公网后缀审计**：与 `settings.json` 的 `PublicSuffixes` 比对，排除等于公网后缀的整域规则。
7. **放行/配置冲突检查**：与 AdGuard 242 条无条件整域放行规则、`DomainsLists[3]` 的 4,289 条启用记录比对。
8. **高流量误杀评估**：下载 Tranco Top 1M（list_id `WNVV9`，created 2026-12-30）做注册域整域拦截统计。

### 5.3 审核发现并修复的 87 条

| 问题类型 | 数量 | 示例 | 处理 |
| --- | ---: | --- | --- |
| 尾部点通配规则误解析 | 61 | `\|\|analytics.ahrefs.`、`\|\|142.91.159.`、`\|\|advertising.civitai.` | 跳过；不再生成 `analytics.ahrefs`、`142.91.159` 等无效字面量 |
| 裸 URL 子串模式误当主机 | 25 | `468x15.h`、`com.nxtras.banner.ImageRotator`、`com.snowplowanalytics.iglu` | 跳过；裸行不再作为主机规则导入 |
| 等于公网后缀的规则 | 1 | `servebbs.net` | 移除，避免拦截整个后缀下全部子域 |
| **合计** | **87** | — | 规则从 198,016 条降为 **197,929 条** |

对应脚本改动：

- `parse_rules_text` 中 `raw_host.endswith('.')` 直接计入 `trailing_dot_wildcard_skipped` 并跳过；
- 网络过滤器中的裸主机样行计入 `bare_pattern_skipped` 并跳过；
- 读取 `settings.json` 的 `PublicSuffixes`，在候选阶段剔除等于公网后缀的规则，报告新增 `publicSuffixRuleCountExcluded`、`publicSuffixRulesExcluded` 字段；
- `generatedFrom` 与报告排除策略同步加入 wildcard-TLD/public-suffix 说明。

### 5.4 审核通过项（最终数据）

| 审核项 | 结果 |
| --- | --- |
| 格式非法条目 | 0 条 |
| 分类内/跨分类重复 | 0 条 |
| 可执行内容（JS/HTML/CSS/scriptlet） | 0；规则文件只有域名/IP 字符串（数据） |
| 规则来源 | 43 个 AdGuard 官方过滤器；无外部或自定义来源 |
| IPv4 字面量规则总数 | 1,605 条：广告 121、隐私 57、安全 1,427、骚扰 0 |
| 非公网 IPv4（私有/回环/链路本地/组播/保留） | 0 条；全部为全球可路由单播 |
| 等于公网后缀的规则 | 0 条（修复后） |
| 与 AdGuard 242 条无条件整域放行规则冲突的新增规则 | 0 条 |
| 新增规则总数 | 197,668 条，全部可以追溯到源过滤器 |
| 来源启用情况 | 188,590 条来自至少一个 AdGuard 默认启用的过滤器；9,078 条仅来自默认未启用过滤器 |
| 仅来自未启用过滤器的分布 | 广告 6,374、隐私 527、安全 1,949、骚扰 228 |

### 5.5 误杀与兼容性评估（Tranco Top 1M）

| 范围 | 原始基线拦截 | 新增规则拦截 | 合计 |
| --- | ---: | ---: | ---: |
| Top 1,000 | 52 | 47 | 99 |
| Top 10,000 | 83 | 454 | 537 |
| Top 100,000 | 111 | 2,009 | 2,120 |
| Top 1,000,000 | 135 | 4,888 | 5,023 |

分析：

- 绝大多数命中目标是广告、统计、归因、风控、追踪基础设施，属于广告拦截器的预期行为，不是恶意规则。
- 但确有一些正规第三方服务会被整域拦截，可能造成网站/App 功能异常，例如：`crashlytics.com`、`app-measurement.com`、`bugsnag.com`、`newrelic.com`、`onesignal.com`、`forter.com`、`online-metrix.net`、`conviva.com`、`contentsquare.net`、`go-mpulse.net`、`ioam.de`、`mixpanel.com`、`hotjar.com`、`clarity.ms`、`amplitude.com` 等。
- 如遇具体应用/网站异常，可在 AdGod“自定义规则 → 放行列表”加入对应域名，或关闭对应分类。

### 5.6 其他残余风险与限制

- **过滤器启用范围差异**：AdGuard 默认只启用 Base filter 与 DNS filter；本次导入全部 43 个带规则过滤器。其中 9,078 条新增规则仅来自默认未启用的过滤器（包括全部新增安全 1,949 条与骚扰 228 条），这些列表更激进，误杀概率高于默认配置。
- **旧基线与放行例外重合**：原始基线 261 条中有 1 条 `sax.sina.com.cn` 与 AdGuard 的无条件整域放行重合；为保证旧功能不回归未删除，仅作标记。
- **配置列表重合**：新增规则 `alpari.ru` 与 AdGuard 配置中启用的 `DomainsLists[3]`（4,289 条）重合 1 条，已标记但未自动删除；如异常可加入自定义放行。
- **安全覆盖有限**：安全分类新增 1,949 条来自 `Online Malicious URL Blocklist` 的整域/IP 规则（1,427 个 IP + 522 个主机名）；该列表另有 22,571 条路径级规则因 AdGod 只能整域拦截而未导入，不能视为完整 URL 级防护。
- **审核性质**：自动化静态/数据审核，未对每个域名进行人工访问、实时恶意性扫描或信誉验证；Tranco 统计只用于评估高流量误杀，不判定域名合法性。
- **数据新鲜度**：规则来自本机 `default.adg`（2026-12-01 构建），未来 AdGuard 过滤列表更新不会自动同步到此离线规则集。
- **签发限制**：带签名的 HAP 沿用本机 DevEco 调试证书/Profile，仅适用于本机或已登记测试设备；其他设备需使用 unsigned 包配合自己的证书重签。

### 5.7 审核结论

- 可以确认：新增规则无可执行内容、格式全部合法、无私有 IP、无公网后缀级误收，来源均为 AdGuard 官方规则库。
- 不能保证：19.8 万条规则零误杀；主要剩余风险是正规第三方统计/推送/风控服务被整域拦截导致功能异常，以及默认未启用过滤器的激进规则。
- 审核修复 87 条问题规则后，已重新构建、安装并验证通过。

---

## 6. 版本记录与最终交付物

### 6.1 版本演进

| 版本阶段 | 规则数 | signed HAP 大小/字节 | signed SHA-256 | unsigned HAP 大小/字节 | unsigned SHA-256 |
| --- | ---: | ---: | --- | ---: | --- |
| 原始版本（未改动） | 261 | 1,511,948 | `4c86286d956bbc7292a3f8bdcb50b257bb9d09908ff5333f61489e30292c6ad2` | 1,462,721 | `7b335830bf8ded25e2ed06eabb076054ce5706e653d67f6f9582a54aaeb27c4a` |
| AdGuard 规则首次合并（无查看器） | 198,016 | 6,033,931 | `441f52a066cfaff6d2bb5c2a89964f5802ec429acccdf5d0e81f92d813e32b6a` | 5,984,010 | `58e4cec693c1f699c12a0b1b127fbf58691b408ba13d7a9abc216833fe7f811c` |
| 增加规则查看器后 | 198,016 | 6,080,728 | `f8faee77270ab4e90e7c4d224c38f14eaeff85f43073db5ed37c7b4ef09f19f3` | 6,038,766 | `2a64901165ba848bd78cf297be333953ba1590c53ac32080f8154c1c428d9af3` |
| **安全审核加固后（最终）** | **197,929** | **6,096,345** | **`05bf52fb1017967f148e60039db8d177f85479cca9feef152cff25e0a2a7b372`** | **6,037,358** | **`7e94921cbcac33fc1839f9831ab38be7d735425c47a66b4e3ae1849c7dc21cfe`** |

### 6.2 最终交付物（当前目录 `E:\Program Files\1`）

| 文件 | 大小（字节） | SHA-256 | 说明 |
| --- | ---: | --- | --- |
| `HarmonyOS-AdGod-1.0.0-AdGuardRules-signed.hap` | 6,096,345 | `05bf52fb1017967f148e60039db8d177f85479cca9feef152cff25e0a2a7b372` | 最终签名版，已安装到测试设备验证 |
| `HarmonyOS-AdGod-1.0.0-AdGuardRules-signed.hap.sha256` | 112 | — | 对应校验值文件 |
| `HarmonyOS-AdGod-1.0.0-AdGuardRules-unsigned.hap` | 6,037,358 | `7e94921cbcac33fc1839f9831ab38be7d735425c47a66b4e3ae1849c7dc21cfe` | 最终未签名版，供其他证书重签 |
| `HarmonyOS-AdGod-1.0.0-AdGuardRules-unsigned.hap.sha256` | 114 | — | 对应校验值文件 |
| `adgod_rules-AdGuard.json` | 4,525,996 | `f95f4c8b4a244a54eea73bc9fa74bf8c35e4193c86ff5bc881404f3e877cdef8` | 审核修正后的内置规则文件 |
| `AdGuard-rules-import-report.json` | 26,444 | `3cb82974f014e1ad044142cbcff3212389c8eccb8d05b74ee07d824b32cb5842` | 逐过滤器导入报告 |
| `AdGuard-rules-security-audit.md` | 5,005 | `0a5a665a824696562d2be23575f0c44c1e841bd91f74a214c5a0d0660cd6eb80` | 安全审核报告 |
| `AdGod-rules-viewer-preview.jpg` | 154,944 | `4ef5006b48c67ccebe617786df336b152c62d889eac7d057333f12386e128269` | 最终规则查看器真机截图（含最终计数） |
| `HarmonyOS-AdGod-1.0.0-signed.hap` 等 4 个原始文件 | — | 见 2.1 | **未改动** |

### 6.3 HAP 内部核对

- 最终 signed HAP 为 ZIP 容器，共 27 个条目，`zipfile.testzip()` 返回 None（完整性通过）。
- 包内 `resources/rawfile/adgod_rules.json` 4,525,996 字节，SHA-256 与源码规则一致：`f95f4c8b4a244a54eea73bc9fa74bf8c35e4193c86ff5bc881404f3e877cdef8`。
- 包内规则计数：ads 74,433 / privacy 121,298 / security 1,969 / annoyances 229，合计 197,929。
- `ets/modules.abc` 中存在规则查看器代码标记（`ruleModal` 等）。
- 包内未包含 `.p12`、`.p7b`、`.cer`、`.sign` 等签名材料。
- 应用版本仍为 `1.0.0` / versionCode `1000000`，安装时用 `-r` 更新并保留数据。

---

## 7. 源码与工程变更

### 7.1 源码工程文件变更

| 路径（相对 `E:\1\adgod-harmony`） | 变更类型 | 内容 |
| --- | --- | --- |
| `entry/src/main/resources/rawfile/adgod_rules.json` | 修改 | 规则由 261 条扩展为 197,929 条（最终安全加固版） |
| `entry/src/main/ets/common/AdBlockStore.ets` | 修改 | 新增 `getAllRules(id)`，返回分类全部规则数组 |
| `entry/src/main/ets/common/RuleListDataSource.ets` | 新增 | `IDataSource` 实现，支持 `setData` + `onDataReloaded` 监听通知 |
| `entry/src/main/ets/pages/Index.ets` | 修改 | 规则查看器状态、方法、三个 Builder、入口按钮、分类按钮、根挂载弹窗 |
| `tools/import-adguard-rules.py` | 新增 | AdGuard `default.adg` → AdGod 域名规则导入器（含多轮解析修复与公网后缀防护） |
| `tools/adgod_rules.original.json` | 新增 | 原始 261 条规则备份 |
| `tools/adguard-import-report.json` | 新增 | 最终导入报告（43 个过滤器统计、排除规则、最终计数等） |
| `tools/adguard-security-audit-2026-12-31.md` | 新增 | 安全审核报告（已复制到当前目录） |
| `README.md` | 修改 | 更新规则来源统计、安全审核说明、规则明细小窗口说明 |
| `entry/build/default/outputs/default/entry-default-signed.hap` 等 | 构建产物 | 最终重新构建产物，已复制到当前目录 |

### 7.2 关键代码位置（最终行号）

- `Index.ets` 第 11 行：`RULE_CATEGORIES = ['ads', 'privacy', 'security', 'annoyances']`
- `Index.ets` 第 225–236 行：规则弹窗相关 `@State` 字段
- `Index.ets` 第 997 行：`openRuleModal`；第 1044 行：`this.ruleModalSource.setData(filtered)`
- `Index.ets` 第 2390 行：`rulesViewerEntry`；第 2436 行：`ruleViewButton`；第 2450 行：`rulesModal`；第 2557 行：`LazyForEach`
- `Index.ets` 第 2655 行：保护页注册 `rulesViewerEntry`；第 2814 行：烦人元素预览卡“查看全部”；第 2931 / 3247 / 3504 行：广告 / 隐私 / 安全页按钮；第 6605 行：弹窗挂载
- `AdBlockStore.ets` 第 699 行：已有 `getRulesPreview`；第 714 行：新增 `getAllRules`
- `RuleListDataSource.ets` 第 4 行：类声明；第 20 / 26 行：监听注册/注销；第 33 行：`setData`；第 36 行：`onDataReloaded` 通知

### 7.3 规则文件格式

```json
{
  "version": 1,
  "generatedFrom": "AdGod built-in desktop rules + AdGuard for Windows default.adg (whole-host blocking rules only; ...)",
  "ads": ["example-ad.com", "..."],
  "privacy": ["example-tracker.com", "..."],
  "security": ["1.61.203.231", "example-malware.com", "..."],
  "annoyances": ["example-popup.com", "..."]
}
```

分类顺序在 UI 中为 `ads / privacy / security / annoyances`；匹配优先级为 `security > ads > privacy > annoyances`。

---

## 8. 构建、安装与验证命令

### 8.1 重新构建 HAP（PowerShell）

```powershell
$DevEco = 'E:\Program Files\Huawei\DevEco Studio'
$env:DEVECO_SDK_HOME = "$DevEco\sdk"
$env:JAVA_HOME = "$DevEco\jbr"
$env:PATH = "$DevEco\jbr\bin;$DevEco\tools\node;$env:PATH"
Set-Location 'E:\1\adgod-harmony'
& "$DevEco\tools\node\node.exe" "$DevEco\tools\hvigor\bin\hvigorw.js" assembleHap --mode module -p product=default --no-daemon
```

产物：`entry\build\default\outputs\default\entry-default-signed.hap` 与 `entry-default-unsigned.hap`。构建仅出现既有的 ArkTS 弃用警告（`getContext`、`px2vp` 等），最终均 `BUILD SUCCESSFUL`。

### 8.2 重新导入 AdGuard 规则

```powershell
cd 'E:\1\adgod-harmony'
python .\tools\import-adguard-rules.py --adg 'E:\Program Files\AdGuard\default.adg'
# 仅检查不写文件：
python .\tools\import-adguard-rules.py --dry-run
```

脚本仅依赖 Python 3 标准库；本会话使用 DSH 随附的 Python 运行。

### 8.3 安装、启动与代理验证

```powershell
$hdc = 'E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdc install -r 'E:\Program Files\1\HarmonyOS-AdGod-1.0.0-AdGuardRules-signed.hap'
& $hdc shell 'aa force-stop com.adgod.harmony'
& $hdc shell 'aa start -a EntryAbility -b com.adgod.harmony'
& $hdc fport tcp:18888 tcp:8888
# 走设备代理测试（Windows 侧）：
curl.exe --proxy http://127.0.0.1:18888 --max-time 10 -s -o NUL -w "%{http_code}" http://ads.pubmatic.com/
```

真机 UI 自动化调试命令（本会话用于验证规则查看器）：

```powershell
& $hdc shell 'uitest uiInput click 345 2310'       # 进入保护页
& $hdc shell 'uitest dumpLayout -p /data/local/tmp/ui-layout.json'
& $hdc file recv /data/local/tmp/ui-layout.json 'E:\1\adgod-harmony\.hvigor\ui-layout.json'
& $hdc shell 'uitest uiInput inputText 500 572 doubleclick'  # 在搜索框输入
& $hdc shell 'uitest uiInput swipe 550 1850 550 900 900'    # 滚动列表
```

### 8.4 真机验证汇总

| 验证项 | 结果 |
| --- | --- |
| 安装最终 signed HAP | `install bundle successfully` |
| 启动应用 | `start ability successfully`；进程 `com.adgod.harmony` 运行 |
| 保护开关 | 点击首页开关后显示“保护已启用”，代理监听 `127.0.0.1:8888` |
| 新广告规则 `ads.pubmatic.com` / `adnxs.net` | 代理返回 500 Request Blocked（plain HTTP） |
| 新隐私规则 `ade.googlesyndication.com` | 代理返回 500 Request Blocked |
| 新安全 IP 规则 `1.61.203.231` | 代理返回 403 |
| 旧规则 `aax.amazon-adsystem.com` | 仍拦截（500） |
| 放行域名 `example.com` | 返回 502（允许但没有可用上游/目标；未命中拦截） |
| 大站 `baidu.com` / `bing.com` / `amazon.com` / `bilibili.com` | 未被拦截（204/502 等，由上游可用性决定） |
| 规则查看器 | 入口、分类切换、搜索、清空、滚动、关闭、分类页按钮全部正常 |

> 说明：`http_code` 500 是本应用对被拦截明文 HTTP 请求返回的 `HTTP/1.1 500 Request Blocked`；403 是 CONNECT/IP 拦截返回。`example.com` 的 502 是因为设备端 AdGod 上游代理（sing-box 7890）当时未运行，并非规则命中。

---

## 9. 已知限制与后续建议

### 9.1 功能与规则限制

- AdGod 只做主机名级过滤，**不能**使用 AdGuard 的页面元素隐藏、脚本注入、HTTPS 内容改写、URL 路径/参数级规则、资源类型/来源域条件等；本次导入是“域名级子集”，不是把完整 AdGuard 引擎搬进 HAP。
- 用户在线订阅仍受每源最多 3000 条域名限制，且解析时跳过以 `@@` 开头或包含 `$` 的行；因此不适合作为大规模 AdGuard 规则导入通道。
- 本次规则来自 `default.adg` 快照（AdGuard build 2026-12-01），未实现在线同步；AdGuard 过滤器更新后需重新运行导入脚本并重新构建。
- 包名/版本仍为 `com.adgod.harmony` / 1.0.0；若需应用商店升级管理，建议后续递增 versionCode/versionName。

### 9.2 安全与兼容性建议

1. 若某个 App/网站出现推送、登录风控、崩溃统计异常，优先在“自定义规则 → 放行列表”添加对应第三方域名（如 `crashlytics.com`、`onesignal.com`、`forter.com`），或关闭相关分类。
2. 如需更保守的规则集，可考虑只导入 AdGuard 默认启用的 Base filter 与 DNS filter（本次导入了全部 43 个带规则过滤器，其中 9,078 条仅来自默认未启用的过滤器）。
3. `alpari.ru` 与启用 `DomainsLists[3]` 重合并未自动删除；若使用该域名异常可手动放行。
4. 安全分类仅含 1,949 条新增整域/IP URLhaus 规则，不能替代专业安全软件；不要把它当作完整的钓鱼/恶意 URL 防护。
5. 签名包仅适用于本机/已登记测试设备；其他设备请使用 unsigned HAP 并重签。
6. 每次从新 `default.adg` 导入后，建议重新跑安全审核（格式、公网后缀、IP 私有段、热门域误杀）并验证真机。

---

## 10. 附录：关键数据与文件路径

### 10.1 快速索引

| 项 | 路径 |
| --- | --- |
| 当前交付目录 | `E:\Program Files\1` |
| 最终 signed HAP | `E:\Program Files\1\HarmonyOS-AdGod-1.0.0-AdGuardRules-signed.hap` |
| 最终 unsigned HAP | `E:\Program Files\1\HarmonyOS-AdGod-1.0.0-AdGuardRules-unsigned.hap` |
| 最终规则 JSON | `E:\Program Files\1\adgod_rules-AdGuard.json` |
| 导入报告 | `E:\Program Files\1\AdGuard-rules-import-report.json` |
| 安全审核报告 | `E:\Program Files\1\AdGuard-rules-security-audit.md` |
| 规则查看器截图 | `E:\Program Files\1\AdGod-rules-viewer-preview.jpg` |
| 源码工程 | `E:\1\adgod-harmony` |
| 源码内置规则 | `E:\1\adgod-harmony\entry\src\main\resources\rawfile\adgod_rules.json` |
| 导入脚本 | `E:\1\adgod-harmony\tools\import-adguard-rules.py` |
| 原始规则备份 | `E:\1\adgod-harmony\tools\adgod_rules.original.json` |
| 导入报告（工程内） | `E:\1\adgod-harmony\tools\adguard-import-report.json` |
| 安全审核报告（工程内） | `E:\1\adgod-harmony\tools\adguard-security-audit-2026-12-31.md` |
| AdGuard 规则源 | `E:\Program Files\AdGuard\default.adg` |
| 签名配置 | `E:\1\adgod-harmony\.sign\sign-config.json5` |
| 构建工具 | `E:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.js` |
| hdc 工具 | `E:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe` |

### 10.2 关键数字速查

| 指标 | 数值 |
| --- | ---: |
| 原始内置规则 | 261 |
| AdGuard 导入源过滤器数 | 43（标准 42 + DNS 1） |
| 排除的无条件放行域名 | 242 |
| 最终内置规则 | 197,929 |
| 新增规则 | 197,668 |
| 安全审核移除的规则 | 87（61 尾部点通配 + 25 裸 URL 模式 + 1 公网后缀） |
| IPv4 字面量规则 | 1,605（全部公网单播） |
| 规则文件大小 | 4,525,996 字节 |
| HAP 内 rawfile SHA-256 | `f95f4c8b4a244a54eea73bc9fa74bf8c35e4193c86ff5bc881404f3e877cdef8` |
| 最终 signed HAP 大小 / SHA-256 | 6,096,345 字节 / `05bf52fb1017967f148e60039db8d177f85479cca9feef152cff25e0a2a7b372` |
| 最终 unsigned HAP 大小 / SHA-256 | 6,037,358 字节 / `7e94921cbcac33fc1839f9831ab38be7d735425c47a66b4e3ae1849c7dc21cfe` |
| Tranco Top 1M 被整域拦截 | 5,023（新增贡献 4,888，原基线 135） |
| 设备端额外安全威胁库 | 521 条（OpenPhish 在线更新持久化，非内置 JSON 内容） |

### 10.3 本次会话使用的审核外部数据

- Tranco 最新列表 API：`https://tranco-list.eu/api/lists/date/latest` → list_id `WNVV9`，created 2026-12-30。
- 下载地址：`https://tranco-list.eu/download/WNVV9/1000000`（Top 1M CSV，22,697,979 字节）。
- 该临时文件仅用于审核，已从工程 `.hvigor` 临时目录清理，未随交付物分发。

---

*文档生成时间：2026-12-31（Asia/Shanghai）；内容依据本会话实际执行的命令、构建输出、真机测试结果及最终交付文件整理。*
