import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { socket, connection, http } from '@kit.NetworkKit';
import { window } from '@kit.ArkUI';
import { adRuleStore, CategoryInfo, UserSubscription } from '../common/AdBlockStore';
import { filterProxyService, FilterLogEntry, ProxySnapshot } from '../common/FilterProxy';
import { statsStore, StatsView, StatsTotals, TrendPoint, DomainStatView, OrgStatView } from '../common/StatsStore';
import { keepAliveHelper } from '../common/KeepAlive';

// 深色主题（参考 Windows 桌面版 AdGod 的极简深色灰绿界面）
let C_BG: string = '#101513';
let C_NAV: string = '#151B19';
let C_CARD: string = '#1B211F';
let C_INNER: string = '#242C29';
let C_BORDER: string = '#2B3430';
let C_TEXT: string = '#F2F6F3';
let C_DIM: string = '#98A69F';
let C_FAINT: string = '#68766F';
let C_GREEN: string = '#4CC38A';
let C_GREEN_DARK: string = '#173D29';
let C_RED: string = '#FF6B6B';
let C_AMBER: string = '#F5B942';
let C_BLUE: string = '#5AA9FF';
let C_PURPLE: string = '#B58CFF';
let C_ORANGE: string = '#FF9F6B';
let C_ICON_BG: string = '#233129';

function applyPalette(light: boolean): void {
  if (light) {
    C_BG = '#F3F6F4';
    C_NAV = '#FFFFFF';
    C_CARD = '#FFFFFF';
    C_INNER = '#E8EEEA';
    C_BORDER = '#D7E1DB';
    C_TEXT = '#16211B';
    C_DIM = '#56675D';
    C_FAINT = '#819187';
    C_GREEN = '#1D9460';
    C_GREEN_DARK = '#DBF1E5';
    C_RED = '#CC4141';
    C_AMBER = '#B07014';
    C_BLUE = '#2878CC';
    C_PURPLE = '#7551C9';
    C_ORANGE = '#CC6424';
    C_ICON_BG = '#E3F4EA';
  } else {
    C_BG = '#101513';
    C_NAV = '#151B19';
    C_CARD = '#1B211F';
    C_INNER = '#242C29';
    C_BORDER = '#2B3430';
    C_TEXT = '#F2F6F3';
    C_DIM = '#98A69F';
    C_FAINT = '#68766F';
    C_GREEN = '#4CC38A';
    C_GREEN_DARK = '#173D29';
    C_RED = '#FF6B6B';
    C_AMBER = '#F5B942';
    C_BLUE = '#5AA9FF';
    C_PURPLE = '#B58CFF';
    C_ORANGE = '#FF9F6B';
    C_ICON_BG = '#233129';
  }
}

function actionLabel(action: string): string {
  if (action === 'blocked') {
    return '拦截';
  }
  if (action === 'allowed') {
    return '放行';
  }
  if (action === 'error') {
    return '错误';
  }
  return '信息';
}

function actionColor(action: string): string {
  if (action === 'blocked') {
    return C_RED;
  }
  if (action === 'allowed') {
    return C_GREEN;
  }
  if (action === 'error') {
    return C_AMBER;
  }
  return C_DIM;
}

function categoryGlyph(id: string): string {
  if (id === 'ads') {
    return '广';
  }
  if (id === 'privacy') {
    return '踪';
  }
  if (id === 'security') {
    return '安';
  }
  if (id === 'annoyances') {
    return '烦';
  }
  return '自';
}

function categoryColor(id: string): string {
  if (id === 'ads') {
    return C_GREEN;
  }
  if (id === 'privacy') {
    return C_BLUE;
  }
  if (id === 'security') {
    return C_AMBER;
  }
  if (id === 'annoyances') {
    return C_PURPLE;
  }
  return C_ORANGE;
}

function categoryTitle(id: string): string {
  if (id === 'ads') {
    return '广告拦截';
  }
  if (id === 'privacy') {
    return '跟踪保护';
  }
  if (id === 'security') {
    return '浏览安全';
  }
  if (id === 'annoyances') {
    return '烦人元素';
  }
  if (id === 'custom') {
    return '自定义规则';
  }
  return '保护';
}

interface DohAnswer {
  name?: string;
  type?: number;
  TTL?: number;
  data?: string;
}

interface DohResponse {
  Status?: number;
  Answer?: DohAnswer[];
}

interface RuleSubscriptionItem {
  id: string;
  name: string;
  tag: string;
  tagColor: string;
  desc: string;
  meta: string;
  on: boolean;
  builtIn: boolean;
}

@Entry
@Component
struct Index {
  @State currentTab: number = 0;
  @State snap: ProxySnapshot = new ProxySnapshot();
  @State logs: FilterLogEntry[] = [];
  @State categories: CategoryInfo[] = [];
  @State customBlock: string[] = [];
  @State customAllow: string[] = [];
  @State totalRules: number = 0;
  @State sourceDesc: string = '';
  @State busy: boolean = false;
  @State toast: string = '';
  @State toastIsError: boolean = false;
  // 配套浏览器扩展弹窗
  @State extModal: boolean = false;
  // 配置向导 / 安全警示页预览 / 临时放行列表
  @State wizardModal: boolean = false;
  @State secPreview: boolean = false;
  @State tempAllows: string[] = [];
  @State probeText: string = '当前未检测上游代理（点击右侧“重新检测”）';
  @State newTrackParam: string = '';
  @State editCookieTtl: string = '0';
  @State appQuery: string = '';
  @State newExcludeDomain: string = '';
  @State subs: UserSubscription[] = [];
  @State subModal: boolean = false;
  @State newSubUrl: string = '';
  @State newSubName: string = '';
  @State themeMode: string = 'dark';
  @State autoStart: boolean = false;
  @State bgKeepAlive: boolean = true;
  @State autoUpdateHours: number = 0;
  @State pinnedList: string[] = [];
  @State newPinned: string = '';
  @State dohBusy: boolean = false;
  @State dohResult: string = '尚未检测：点击上方 DoH 服务可测试加密 DNS 连通性与解析结果';
  @State customDohUrl: string = '';
  @State helpModal: boolean = false;
  @State safeExclude: boolean = true;
  private cookieTtlInited: boolean = false;

  // 设置页编辑中的值（与运行态分离，点“保存并应用”才生效）
  @State editPort: string = '8888';
  @State editUpEnabled: boolean = true;
  @State editUpHost: string = '127.0.0.1';
  @State editUpPort: string = '7890';
  @State settingsInited: boolean = false;
  // 设置页标签：app / network / about
  @State settingsTab: string = 'app';

  // 规则输入
  @State newBlock: string = '';
  @State newAllow: string = '';

  // 保护页二级详情：'' 为列表，其余为 ads/privacy/security/annoyances/custom/dns
  @State protectSub: string = '';
  // 广告拦截桌面页标签：subs / user / allow
  @State adsTab: string = 'subs';

  // 统计页二级页面：'' 为统计，'logs' 为请求日志
  @State statsSub: string = '';
  // 统计时间范围：24h / 7d / 30d / all
  @State statsRange: string = '24h';
  // 统计分区：trend / orgs / domains
  @State statsSection: string = 'trend';
  @State statsView: StatsView = new StatsView();
  @State allTotals: StatsTotals = new StatsTotals();

  // 日志筛选：all / blocked / allowed / error
  @State logFilter: string = 'all';

  // 沉浸式全屏下的系统栏避让高度（vp）
  @State topInset: number = 0;
  @State bottomInset: number = 0;

  private timer: number = -1;
  private toastTimer: number = -1;
  private abilityContext: common.UIAbilityContext | null = null;

  aboutToAppear(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    this.abilityContext = ctx;
    adRuleStore.init(ctx);
    filterProxyService.loadSettings(ctx);
    statsStore.init(ctx);
    this.themeMode = adRuleStore.getThemeMode();
    applyPalette(this.themeMode === 'light');
    this.updateSystemBars(this.themeMode === 'light');
    this.autoStart = adRuleStore.getAutoStartProtect();
    this.bgKeepAlive = adRuleStore.getBgKeepAlive();
    this.safeExclude = adRuleStore.getSafeExclude();
    this.autoUpdateHours = adRuleStore.getAutoUpdateHours();
    this.updateInsets(ctx);
    this.refresh();
    this.syncEditFromSnapshot();
    this.timer = setInterval(() => {
      this.refresh();
    }, 800);
    setTimeout(() => {
      if (this.autoStart && !this.snap.running && !this.busy) {
        this.toggleProtect();
      }
      this.runAutoUpdate();
    }, 600);
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = -1;
    }
    statsStore.persistNow();
  }

  private updateInsets(ctx: common.UIAbilityContext): void {
    window.getLastWindow(ctx).then((win: window.Window) => {
      try {
        const sys: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        this.topInset = px2vp(sys.topRect.height);
        const bh: number = px2vp(sys.bottomRect.height);
        this.bottomInset = bh > 0 ? bh : 12;
      } catch (e) {
        this.topInset = 38;
        this.bottomInset = 12;
      }
    }).catch((e: Error) => {
      this.topInset = 38;
      this.bottomInset = 12;
    });
  }

  private syncEditFromSnapshot(): void {
    const s: ProxySnapshot = filterProxyService.getSnapshot();
    this.editPort = s.port.toString();
    this.editUpEnabled = s.upstreamEnabled;
    this.editUpHost = s.upstreamHost;
    this.editUpPort = s.upstreamPort.toString();
    this.settingsInited = true;
  }

  private refresh(): void {
    this.snap = filterProxyService.getSnapshot();
    this.logs = filterProxyService.getLogs();
    this.categories = adRuleStore.getCategories();
    this.customBlock = adRuleStore.getCustomBlock();
    this.customAllow = adRuleStore.getCustomAllow();
    this.totalRules = adRuleStore.getTotalRuleCount();
    this.sourceDesc = adRuleStore.getSourceDesc();
    this.tempAllows = adRuleStore.getTempAllowHosts();
    this.subs = adRuleStore.getSubscriptions();
    this.pinnedList = adRuleStore.getPinnedAllowHosts();
    if (!this.cookieTtlInited) {
      this.editCookieTtl = this.snap.cookieTtlMin.toString();
      this.cookieTtlInited = true;
    }
    this.allTotals = statsStore.getTotals('all');
    if (this.currentTab === 2 && this.statsSub === '') {
      this.statsView = statsStore.query(this.statsRange);
    }
  }

  private showToast(msg: string, isError: boolean): void {
    this.toast = msg;
    this.toastIsError = isError;
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    this.toastTimer = setTimeout(() => {
      this.toast = '';
      this.toastTimer = -1;
    }, 2600);
  }

  private updateSystemBars(light: boolean): void {
    const ctx: common.UIAbilityContext | null = this.abilityContext;
    if (ctx === null) {
      return;
    }
    window.getLastWindow(ctx).then((win: window.Window) => {
      try {
        win.setWindowSystemBarProperties({
          statusBarContentColor: light ? '#16211B' : '#FFFFFF',
          navigationBarContentColor: light ? '#16211B' : '#FFFFFF'
        });
      } catch (e) {
        // 忽略系统栏颜色设置失败
      }
    }).catch((e: Error) => {
      // 忽略窗口获取失败
    });
  }

  private setTheme(mode: string): void {
    this.themeMode = mode;
    adRuleStore.setThemeMode(mode);
    applyPalette(mode === 'light');
    this.updateSystemBars(mode === 'light');
    this.refresh();
    this.showToast(mode === 'light' ? '已切换到浅色模式' : '已切换到深色模式', false);
  }

  private async runAutoUpdate(): Promise<void> {
    if (this.autoUpdateHours <= 0) {
      return;
    }
    const msg: string = await adRuleStore.runScheduledUpdate();
    if (msg.length > 0) {
      this.refresh();
      this.showToast(msg, false);
    }
  }

  private toggleAutoUpdate(): void {
    const next: number = this.autoUpdateHours === 0 ? 12 : (this.autoUpdateHours === 12 ? 24 : 0);
    this.autoUpdateHours = next;
    adRuleStore.setAutoUpdateHours(next);
    this.showToast(next === 0 ? '已关闭后台自动更新' : '已开启每 ' + next.toString() + ' 小时自动更新过滤规则', false);
    if (next > 0) {
      this.runAutoUpdate();
    }
  }

  private setBgKeepAlive(on: boolean): void {
    this.bgKeepAlive = on;
    adRuleStore.setBgKeepAlive(on);
    const ctx: common.UIAbilityContext | null = this.abilityContext;
    if (ctx !== null) {
      if (on && this.snap.running) {
        keepAliveHelper.start(ctx);
      } else if (!on) {
        keepAliveHelper.stop(ctx);
      }
    }
    this.showToast(on ? '已开启后台保持代理运行' : '已关闭后台保活（仅前台运行）', false);
  }

  private async toggleProtect(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    if (this.snap.running) {
      await filterProxyService.stop();
      const ctx: common.UIAbilityContext | null = this.abilityContext;
      if (ctx !== null) {
        await keepAliveHelper.stop(ctx);
      }
      this.showToast('保护已停止', false);
    } else {
      if (!this.settingsInited) {
        this.syncEditFromSnapshot();
      }
      const port: number = parseInt(this.editPort.trim(), 10);
      const upPort: number = parseInt(this.editUpPort.trim(), 10);
      if (isNaN(port) || port < 1024 || port > 65535) {
        this.showToast('监听端口无效：请输入 1024-65535', true);
      } else if (this.editUpEnabled && (isNaN(upPort) || upPort < 1 || upPort > 65535)) {
        this.showToast('上游端口无效：请输入 1-65535', true);
      } else {
        const err: string = await filterProxyService.start(port, this.editUpEnabled,
          this.editUpHost.trim(), upPort);
        if (err.length === 0) {
          const ctx: common.UIAbilityContext | null = this.abilityContext;
          if (ctx !== null && this.bgKeepAlive) {
            await keepAliveHelper.start(ctx);
          }
          this.showToast('保护已启动：sing-box 出站指向 127.0.0.1:' + port, false);
        } else {
          this.showToast(err, true);
        }
      }
    }
    this.busy = false;
    this.refresh();
  }

  private async applySettings(): Promise<void> {
    if (this.busy) {
      return;
    }
    const port: number = parseInt(this.editPort.trim(), 10);
    const upPort: number = parseInt(this.editUpPort.trim(), 10);
    const upHost: string = this.editUpHost.trim();
    if (isNaN(port) || port < 1024 || port > 65535) {
      this.showToast('监听端口无效：请输入 1024-65535', true);
      return;
    }
    if (this.editUpEnabled) {
      if (upHost.length === 0) {
        this.showToast('上游主机不能为空', true);
        return;
      }
      if (isNaN(upPort) || upPort < 1 || upPort > 65535) {
        this.showToast('上游端口无效：请输入 1-65535', true);
        return;
      }
    }
    this.busy = true;
    const wasRunning: boolean = this.snap.running;
    if (wasRunning) {
      await filterProxyService.stop();
    }
    if (wasRunning) {
      const err: string = await filterProxyService.start(port, this.editUpEnabled, upHost, upPort);
      if (err.length === 0) {
        this.showToast('设置已生效，代理已重启', false);
      } else {
        this.showToast(err, true);
      }
    } else {
      filterProxyService.saveSettingsOnly(port, this.editUpEnabled, upHost, upPort);
      this.showToast('设置已保存，下次启动保护时生效', false);
    }
    this.busy = false;
    this.refresh();
    this.syncEditFromSnapshot();
  }

  private addBlockRule(): void {
    const err: string = adRuleStore.addCustomBlock(this.newBlock);
    if (err.length === 0) {
      this.newBlock = '';
      this.refresh();
      this.showToast('已添加自定义拦截域名', false);
    } else {
      this.showToast(err, true);
    }
  }

  private addAllowRule(): void {
    const err: string = adRuleStore.addCustomAllow(this.newAllow);
    if (err.length === 0) {
      this.newAllow = '';
      this.refresh();
      this.showToast('已添加自定义放行域名', false);
    } else {
      this.showToast(err, true);
    }
  }

  private async copyToClipboard(text: string, label: string): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      this.showToast(label + ' 已复制到剪贴板', false);
    } catch (e) {
      const err: Error = e as Error;
      this.showToast('复制失败：' + err.message, true);
    }
  }

  private async probeUpstream(): Promise<void> {
    const host: string = this.editUpHost.trim();
    const port: number = parseInt(this.editUpPort.trim(), 10);
    if (host.length === 0 || isNaN(port) || port < 1 || port > 65535) {
      this.showToast('请先填写有效的上游主机与端口', true);
      return;
    }
    const ipv4: RegExp = /^[0-9]{1,3}(\.[0-9]{1,3}){3}$/;
    let dest: string = host;
    let family: number = host.indexOf(':') >= 0 ? 2 : 1;
    try {
      if (!ipv4.test(host) && host.indexOf(':') < 0) {
        const addrs: connection.NetAddress[] = await connection.getAddressesByName(host);
        if (addrs !== undefined && addrs !== null && addrs.length > 0) {
          dest = addrs[0].address;
          if (addrs[0].family !== undefined) {
            family = addrs[0].family;
          }
        }
      }
      const sock: socket.TCPSocket = socket.constructTCPSocketInstance();
      this.probeText = '正在检测 ' + host + ':' + port.toString() + ' …';
      await sock.connect({ address: { address: dest, port: port, family: family }, timeout: 2500 });
      try {
        await sock.close();
      } catch (e) {
        // 忽略关闭异常
      }
      this.probeText = '上游可达：' + host + ':' + port.toString() + '（可串联）';
      this.showToast('上游代理可达：' + host + ':' + port.toString(), false);
    } catch (e) {
      const err: Error = e as Error;
      this.probeText = '上游不可达：' + host + ':' + port.toString() + '（可关闭上游直连）';
      this.showToast('上游代理不可达：' + err.message, true);
    }
  }

  private async updateThreatLibrary(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.showToast('正在从 OpenPhish 更新威胁库…', false);
    const msg: string = await adRuleStore.updateThreatLibrary();
    this.busy = false;
    this.refresh();
    this.showToast(msg, !msg.startsWith('威胁库已更新'));
  }

  private allowSecurityTestTemp(): void {
    const testHost: string = 'test-malware.adgod.local';
    if (adRuleStore.allowTemporarily(testHost, 15)) {
      this.secPreview = false;
      this.refresh();
      this.showToast('已临时放行 ' + testHost + '（15 分钟）', false);
    } else {
      this.showToast('临时放行失败', true);
    }
  }

  private removeTempAllow(host: string): void {
    adRuleStore.removeTempAllow(host);
    this.refresh();
    this.showToast('已取消临时放行 ' + host, false);
  }

  private addTrackingParam(): void {
    const err: string = filterProxyService.addTrackingParam(this.newTrackParam);
    if (err.length === 0) {
      this.showToast('已添加跟踪参数 ' + this.newTrackParam.trim().toLowerCase(), false);
      this.newTrackParam = '';
      this.refresh();
    } else {
      this.showToast(err, true);
    }
  }

  private removeTrackingParam(p: string): void {
    filterProxyService.removeTrackingParam(p);
    this.refresh();
    this.showToast('已移除跟踪参数 ' + p, false);
  }

  private async submitSubscription(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.showToast('正在下载并解析订阅…', false);
    const msg: string = await adRuleStore.addSubscription(this.newSubUrl, this.newSubName);
    this.busy = false;
    if (msg.startsWith('已添加')) {
      this.subModal = false;
      this.newSubUrl = '';
      this.newSubName = '';
    }
    this.refresh();
    this.showToast(msg, !msg.startsWith('已添加'));
  }

  private async refreshAllSubs(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.subs.length === 0) {
      this.showToast('内置规则为离线版本，无需在线更新；可先添加自定义订阅', false);
      return;
    }
    this.busy = true;
    this.showToast('正在更新已启用订阅…', false);
    const msg: string = await adRuleStore.refreshAllSubscriptions();
    this.busy = false;
    this.refresh();
    this.showToast(msg, msg.indexOf('没有') === 0);
  }

  private async refreshOneSub(id: string, name: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const msg: string = await adRuleStore.refreshSubscription(id);
    this.busy = false;
    this.refresh();
    this.showToast(msg, msg.indexOf('失败') >= 0);
  }

  private addExcludeDomain(): void {
    const err: string = adRuleStore.addCustomAllow(this.newExcludeDomain);
    if (err.length === 0) {
      this.showToast('已添加放行域名 ' + this.newExcludeDomain.trim(), false);
      this.newExcludeDomain = '';
      this.refresh();
    } else {
      this.showToast(err, true);
    }
  }

  private removeExcludeDomain(d: string): void {
    adRuleStore.removeCustomAllow(d);
    this.refresh();
    this.showToast('已移除放行域名 ' + d, false);
  }

  private async runDohCheck(label: string, url: string): Promise<void> {
    if (this.dohBusy) {
      return;
    }
    if (url.trim().length === 0) {
      this.showToast('请输入 DoH 服务地址', true);
      return;
    }
    this.dohBusy = true;
    this.dohResult = '正在连接 ' + label + '：' + url;
    const start: number = new Date().getTime();
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url.trim(), {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 12000,
        header: { 'Accept': 'application/dns-json' }
      });
      const cost: number = new Date().getTime() - start;
      if (resp.responseCode !== 200) {
        this.dohResult = label + ' 检测失败：HTTP ' + resp.responseCode.toString() + '（' + cost.toString() + 'ms）';
        this.showToast('DoH 检测失败：HTTP ' + resp.responseCode.toString(), true);
      } else {
        const body: string = typeof resp.result === 'string' ? resp.result : '';
        let detail: string = '';
        try {
          const parsed: DohResponse = JSON.parse(body) as DohResponse;
          const ans: DohAnswer[] | undefined = parsed.Answer;
          if (ans !== undefined && ans !== null && ans.length > 0) {
            const a: DohAnswer = ans[0];
            detail = '示例域名 example.com 解析为 ' + (a.data !== undefined ? a.data : '-') +
              '（TTL ' + (a.TTL !== undefined ? a.TTL.toString() : '-') + 's）';
          } else {
            detail = '服务响应正常，但未返回示例域名解析答案';
          }
        } catch (e) {
          detail = '服务响应 HTTP 200，但返回内容不是标准 DoH JSON';
        }
        this.dohResult = '✓ ' + label + ' 可达 · 延迟 ' + cost.toString() + 'ms · ' + detail;
        this.showToast('DoH 检测成功：' + label + ' ' + cost.toString() + 'ms', false);
      }
    } catch (e) {
      const err: Error = e as Error;
      this.dohResult = '✕ ' + label + ' 不可达：' + err.message;
      this.showToast('DoH 检测失败：' + err.message, true);
    } finally {
      req.destroy();
    }
    this.dohBusy = false;
  }

  private async submitCustomDoh(): Promise<void> {
    let url: string = this.customDohUrl.trim();
    if (url.length === 0) {
      this.showToast('请输入自定义 DoH JSON 接口地址', true);
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://' + url;
    }
    await this.runDohCheck('自定义 DoH', url);
  }

  private buildDnsQuery(): ArrayBuffer {
    const bytes: number[] = [
      0xAB, 0xCD, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      7, 101, 120, 97, 109, 112, 108, 101, 3, 99, 111, 109, 0, 0, 1, 0, 1
    ];
    return new Uint8Array(bytes).buffer as ArrayBuffer;
  }

  private skipDnsName(b: Uint8Array, start: number): number {
    let off: number = start;
    while (off < b.length) {
      const len: number = b[off];
      if (len === 0) {
        return off + 1;
      }
      if ((len & 0xC0) === 0xC0) {
        return off + 2;
      }
      off += 1 + len;
    }
    return off;
  }

  private parseDnsAnswer(buf: ArrayBuffer): string {
    const b: Uint8Array = new Uint8Array(buf);
    if (b.length < 12) {
      return '';
    }
    const qd: number = (b[4] << 8) | b[5];
    const an: number = (b[6] << 8) | b[7];
    let off: number = 12;
    for (let i = 0; i < qd && off < b.length; i++) {
      off = this.skipDnsName(b, off) + 4;
    }
    for (let i = 0; i < an && off + 10 <= b.length; i++) {
      off = this.skipDnsName(b, off);
      if (off + 10 > b.length) {
        break;
      }
      const type: number = (b[off] << 8) | b[off + 1];
      const ttl: number = ((b[off + 4] << 24) | (b[off + 5] << 16) | (b[off + 6] << 8) | b[off + 7]) >>> 0;
      const rdlen: number = (b[off + 8] << 8) | b[off + 9];
      off += 10;
      if (type === 1 && rdlen === 4 && off + 4 <= b.length) {
        return b[off].toString() + '.' + b[off + 1].toString() + '.' + b[off + 2].toString() + '.' + b[off + 3].toString() + '（TTL ' + ttl.toString() + 's）';
      }
      off += rdlen;
    }
    return '';
  }

  private async runDohWireCheck(label: string, url: string): Promise<void> {
    if (this.dohBusy) {
      return;
    }
    this.dohBusy = true;
    this.dohResult = '正在通过 DoH 查询 ' + label + '：' + url;
    const start: number = new Date().getTime();
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url.trim(), {
        method: http.RequestMethod.POST,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 8000,
        readTimeout: 12000,
        header: {
          'Content-Type': 'application/dns-message',
          'Accept': 'application/dns-message'
        },
        extraData: this.buildDnsQuery()
      });
      const cost: number = new Date().getTime() - start;
      if (resp.responseCode !== 200) {
        this.dohResult = '✕ ' + label + ' 检测失败：HTTP ' + resp.responseCode.toString() + '（' + cost.toString() + 'ms）';
        this.showToast('DoH 检测失败：HTTP ' + resp.responseCode.toString(), true);
      } else {
        let detail: string = '';
        if (resp.result instanceof ArrayBuffer) {
          detail = this.parseDnsAnswer(resp.result as ArrayBuffer);
        }
        if (detail.length === 0) {
          detail = '服务响应正常，但未解析到示例域名的 A 记录';
        } else {
          detail = '示例域名 example.com 解析为 ' + detail;
        }
        this.dohResult = '✓ ' + label + ' 可达 · 延迟 ' + cost.toString() + 'ms · ' + detail;
        this.showToast('DoH 检测成功：' + label + ' ' + cost.toString() + 'ms', false);
      }
    } catch (e) {
      const err: Error = e as Error;
      this.dohResult = '✕ ' + label + ' 不可达：' + err.message;
      this.showToast('DoH 检测失败：' + err.message, true);
    } finally {
      req.destroy();
    }
    this.dohBusy = false;
  }

  private async runDotCheck(label: string, host: string, port: number): Promise<void> {
    if (this.dohBusy) {
      return;
    }
    this.dohBusy = true;
    this.dohResult = '正在检测 ' + label + '：' + host + ':' + port.toString() + '（TCP）';
    const start: number = new Date().getTime();
    try {
      const ipv4: RegExp = /^[0-9]{1,3}(\.[0-9]{1,3}){3}$/;
      let dest: string = host;
      let family: number = 1;
      if (!ipv4.test(host)) {
        const addrs: connection.NetAddress[] = await connection.getAddressesByName(host);
        if (addrs !== undefined && addrs !== null && addrs.length > 0) {
          dest = addrs[0].address;
          if (addrs[0].family !== undefined) {
            family = addrs[0].family;
          }
        }
      }
      const sock: socket.TCPSocket = socket.constructTCPSocketInstance();
      await sock.connect({ address: { address: dest, port: port, family: family }, timeout: 8000 });
      const cost: number = new Date().getTime() - start;
      try {
        await sock.close();
      } catch (e) {
        // 忽略关闭异常
      }
      this.dohResult = '✓ ' + label + ' 端口可达 · 握手延迟 ' + cost.toString() + 'ms · ' + host + ':' + port.toString() + '（TCP 853）';
      this.showToast('DoT 端口检测成功：' + label + ' ' + cost.toString() + 'ms', false);
    } catch (e) {
      const err: Error = e as Error;
      this.dohResult = '✕ ' + label + ' 不可达：' + err.message;
      this.showToast('DoT 检测失败：' + err.message, true);
    }
    this.dohBusy = false;
  }

  private runUdpDnsCheck(label: string, host: string): void {
    if (this.dohBusy) {
      return;
    }
    this.dohBusy = true;
    this.dohResult = '正在通过 UDP 53 查询 ' + label + '：' + host;
    const start: number = new Date().getTime();
    let udp: socket.UDPSocket;
    try {
      udp = socket.constructUDPSocketInstance();
    } catch (e) {
      const err: Error = e as Error;
      this.dohBusy = false;
      this.dohResult = '✕ ' + label + ' 初始化失败：' + err.message;
      return;
    }
    let settled: boolean = false;
    let timer: number = -1;
    const finish = (ok: boolean, msg: string): void => {
      if (settled) {
        return;
      }
      settled = true;
      if (timer >= 0) {
        clearTimeout(timer);
      }
      this.dohBusy = false;
      this.dohResult = (ok ? '✓ ' : '✕ ') + label + ' ' + msg;
      this.showToast(ok ? 'UDP DNS 检测成功：' + label : 'UDP DNS 检测失败：' + msg, !ok);
      try {
        udp.close();
      } catch (e) {
        // 忽略关闭异常
      }
    };
    timer = setTimeout(() => {
      finish(false, '查询超时（5 秒内无响应）');
    }, 5000);
    udp.on('message', (info: socket.SocketMessageInfo) => {
      const cost: number = new Date().getTime() - start;
      const ans: string = this.parseDnsAnswer(info.message);
      finish(true, '可达 · 延迟 ' + cost.toString() + 'ms · 示例域名 example.com 解析为 ' + (ans.length > 0 ? ans : '已返回 DNS 应答'));
    });
    udp.bind({ address: '0.0.0.0', port: 0, family: 1 }).then(() => {
      udp.send({
        data: this.buildDnsQuery(),
        address: { address: host, port: 53, family: 1 }
      }).catch((err: Error) => {
        finish(false, '发送失败：' + err.message);
      });
    }).catch((err: Error) => {
      finish(false, '绑定本地端口失败：' + err.message);
    });
  }

  private addPinnedDomain(): void {
    const err: string = adRuleStore.addPinnedAllow(this.newPinned);
    if (err.length === 0) {
      this.showToast('已添加强制透传域名 ' + this.newPinned.trim(), false);
      this.newPinned = '';
      this.refresh();
    } else {
      this.showToast(err, true);
    }
  }

  private findCategory(id: string): CategoryInfo {
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].id === id) {
        return this.categories[i];
      }
    }
    return new CategoryInfo(id, '', 0, true);
  }

  private countLogAction(action: string): number {
    let n: number = 0;
    for (let i = 0; i < this.logs.length; i++) {
      if (this.logs[i].action === action) {
        n += 1;
      }
    }
    return n;
  }

  private getFilteredLogs(): FilterLogEntry[] {
    const out: FilterLogEntry[] = [];
    for (let i = 0; i < this.logs.length; i++) {
      const item: FilterLogEntry = this.logs[i];
      if (this.logFilter === 'all' || item.action === this.logFilter) {
        out.push(item);
      }
    }
    return out;
  }

  private getPreviewRules(id: string): string[] {
    return adRuleStore.getRulesPreview(id, 40);
  }

  private progressWidth(count: number, max: number): string {
    if (max <= 0 || count <= 0) {
      return '0%';
    }
    const p: number = Math.max(4, Math.round(count * 100 / max));
    return p.toString() + '%';
  }

  private setTab(index: number): void {
    this.currentTab = index;
    this.protectSub = '';
    this.statsSub = '';
    if (index === 2) {
      this.statsView = statsStore.query(this.statsRange);
    }
  }

  private setStatsRange(range: string): void {
    this.statsRange = range;
    this.statsView = statsStore.query(range);
  }

  private clearStats(): void {
    statsStore.clearAll();
    this.statsView = statsStore.query(this.statsRange);
    this.refresh();
    this.showToast('统计已清空（包括按小时/按天与域名排行）', false);
  }

  private rangeText(): string {
    if (this.statsRange === '24h') {
      return '最近 24 小时';
    }
    if (this.statsRange === '7d') {
      return '最近 7 天';
    }
    if (this.statsRange === '30d') {
      return '最近 30 天';
    }
    return '全部时间';
  }

  private formatNum(n: number): string {
    const s: string = Math.round(n).toString();
    let out: string = '';
    let count: number = 0;
    for (let i = s.length - 1; i >= 0; i--) {
      out = s.charAt(i) + out;
      count += 1;
      if (count % 3 === 0 && i > 0) {
        out = ',' + out;
      }
    }
    return out;
  }

  private formatBytes(bytes: number): string {
    if (bytes < 1024) {
      return bytes.toString() + ' B';
    }
    if (bytes < 1024 * 1024) {
      const kb: number = bytes / 1024;
      const v: number = kb >= 100 ? Math.round(kb) : Math.round(kb * 10) / 10;
      return v.toString() + ' KB';
    }
    const mb: number = bytes / (1024 * 1024);
    return (Math.round(mb * 100) / 100).toString() + ' MB';
  }

  private savedText(blocked: number): string {
    return this.formatBytes(blocked * 2048);
  }

  private metricText(kind: string): string {
    const t: StatsTotals = this.statsView.totals;
    if (kind === 'ads') {
      return this.formatNum(t.ads);
    }
    if (kind === 'privacy') {
      return this.formatNum(t.privacy);
    }
    if (kind === 'blocked') {
      return this.formatNum(t.blocked);
    }
    return this.formatNum(t.total);
  }

  private statsMetricWidth(kind: string): string {
    const total: number = this.statsView.totals.total;
    if (total <= 0) {
      return '0%';
    }
    let v: number = total;
    if (kind === 'ads') {
      v = this.statsView.totals.ads;
    } else if (kind === 'privacy') {
      v = this.statsView.totals.privacy;
    }
    return this.progressWidth(v, total);
  }

  private compositionCount(kind: string): number {
    const t: StatsTotals = this.statsView.totals;
    if (kind === 'ads') {
      return t.ads;
    }
    if (kind === 'privacy') {
      return t.privacy;
    }
    if (kind === 'security') {
      return t.security;
    }
    if (kind === 'annoyances') {
      return t.annoyances;
    }
    if (kind === 'custom') {
      return t.custom;
    }
    return t.other;
  }

  private compositionWidth(kind: string): string {
    const blocked: number = this.statsView.totals.blocked;
    if (blocked <= 0) {
      return '0%';
    }
    const v: number = this.compositionCount(kind);
    if (v <= 0) {
      return '0%';
    }
    return Math.max(2, Math.round(v * 100 / blocked)).toString() + '%';
  }

  private compositionPercent(kind: string): string {
    const blocked: number = this.statsView.totals.blocked;
    if (blocked <= 0) {
      return '0%';
    }
    return Math.round(this.compositionCount(kind) * 100 / blocked).toString() + '%';
  }

  private trendMax(): number {
    let m: number = 0;
    for (let i = 0; i < this.statsView.trend.length; i++) {
      const v: number = this.statsView.trend[i].blocked;
      if (v > m) {
        m = v;
      }
    }
    return m;
  }

  private trendHeight(v: number): number {
    const max: number = this.trendMax();
    if (max <= 0) {
      return 5;
    }
    return Math.max(5, Math.round(v * 62 / max));
  }

  private trendFirstLabel(): string {
    if (this.statsView.trend.length === 0) {
      return '';
    }
    return this.statsView.trend[0].label;
  }

  private trendLastLabel(): string {
    if (this.statsView.trend.length === 0) {
      return '';
    }
    return this.statsView.trend[this.statsView.trend.length - 1].label;
  }

  private blockRateText(blocked: number, total: number): string {
    if (total <= 0) {
      return '0%';
    }
    return Math.round(blocked * 100 / total).toString() + '%';
  }

  private orgCategoryColor(cat: string): string {
    if (cat === 'Analytics') {
      return C_BLUE;
    }
    if (cat === 'Advertising') {
      return C_GREEN;
    }
    if (cat === 'Security') {
      return C_AMBER;
    }
    if (cat === 'Custom') {
      return C_ORANGE;
    }
    return C_DIM;
  }

  private unsupportedToast(name: string): void {
    this.showToast(name + ' 为桌面版专属能力，鸿蒙版暂不支持', true);
  }

  private dnsUnsupported(label: string): void {
    this.showToast(label + '：DNS 保护为桌面版专属能力，鸿蒙版暂不支持', true);
  }

  private chipCount(id: string): number {
    if (id === 'all') {
      return this.logs.length;
    }
    return this.countLogAction(id);
  }

  private infoValue(label: string): string {
    if (label === '版本') {
      return '1.0.0 (1000000)';
    }
    if (label === '运行模式') {
      return '本地 HTTP 过滤代理（域名级）';
    }
    if (label === '规则总数') {
      return this.totalRules.toString() + ' 条';
    }
    return this.sourceDesc;
  }

  // ---------------------------------------------------------------- 通用组件

  @Builder
  pageHeader(title: string, subtitle: string) {
    Column() {
      Text(title)
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_TEXT)
      Text(subtitle)
        .fontSize(11)
        .fontColor(C_DIM)
        .margin({ top: 3 })
        .lineHeight(16)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 14, bottom: 8 })
  }

  @Builder
  pill(text: string, color: string) {
    Text(text)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(color)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .backgroundColor(C_INNER)
      .borderRadius(12)
      .border({ width: 1, color: C_BORDER })
  }

  @Builder
  fakeSwitch(on: boolean) {
    Row() {
      Row()
        .width(18)
        .height(18)
        .borderRadius(9)
        .backgroundColor('#FFFFFF')
    }
    .width(44)
    .height(26)
    .borderRadius(13)
    .padding(4)
    .justifyContent(on ? FlexAlign.End : FlexAlign.Start)
    .backgroundColor(on ? C_GREEN : C_INNER)
    .border({ width: 1, color: on ? C_GREEN : C_BORDER })
  }

  @Builder
  subHeader(title: string) {
    Row() {
      Text('‹ 返回')
        .fontSize(13)
        .fontColor(C_GREEN)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(C_CARD)
        .borderRadius(10)
        .border({ width: 1, color: C_BORDER })
        .onClick(() => {
          this.protectSub = '';
        })
      Text(title)
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_TEXT)
        .margin({ left: 12 })
      Blank()
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 6 })
  }

  // ---------------------------------------------------------------- 首页（桌面版极简居中）

  @Builder
  homePage() {
    Column() {
      Row({ space: 26 }) {
        Image($r('app.media.ic_shield')).width(22).height(22).fillColor(C_GREEN)
        Image($r('app.media.ic_privacy')).width(22).height(22).fillColor(C_GREEN)
        Image($r('app.media.ic_chart')).width(22).height(22).fillColor(C_GREEN)
        Image($r('app.media.ic_lock')).width(22).height(22).fillColor(C_GREEN)
      }

      Text(this.snap.running ? '保护已启用' : '保护已暂停')
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_TEXT)
        .margin({ top: 18 })

      Text('安心畅游网络 — 我们为您保驾护航')
        .fontSize(13)
        .fontColor(C_DIM)
        .margin({ top: 8 })

      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(52)
            .height(52)
            .borderRadius(26)
            .backgroundColor('#FFFFFF')
          Text('✓')
            .fontSize(25)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.snap.running ? C_GREEN : '#A8B5AE')
        }
      }
      .width(132)
      .height(64)
      .borderRadius(32)
      .padding(6)
      .justifyContent(this.snap.running ? FlexAlign.End : FlexAlign.Start)
      .backgroundColor(this.snap.running ? C_GREEN : C_INNER)
      .border({ width: 1, color: this.snap.running ? C_GREEN : C_BORDER })
      .margin({ top: 34 })
      .onClick(() => {
        this.toggleProtect();
      })

      Row() {
        Text('▤')
          .fontSize(11)
          .fontColor(C_DIM)
        Text('已拦截 ' + this.allTotals.blocked.toString() + ' · 已放行 ' + this.allTotals.allowed.toString())
          .fontSize(12)
          .fontColor(C_DIM)
          .margin({ left: 6 })
      }
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .backgroundColor(C_CARD)
      .borderRadius(16)
      .border({ width: 1, color: C_BORDER })
      .margin({ top: 30 })

      Text(this.snap.running
        ? 'sing-box 串联 · 127.0.0.1:' + this.snap.port.toString() + ' → ' + this.snap.upstreamPort.toString()
        : '定时保护 · 点击上方开关启动')
        .fontSize(10)
        .fontColor(C_FAINT)
        .margin({ top: 16 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 24, right: 24, bottom: 30 })
    .onClick(() => {
      // 空白区域不响应，保持界面稳定
    })
  }

  // ---------------------------------------------------------------- 保护页

  @Builder
  protectRow(id: string, title: string, desc: string) {
    Row() {
      Row() {
        Row() {
          this.categoryIcon(id, categoryColor(id))
        }
        .width(38)
        .height(38)
        .borderRadius(10)
        .backgroundColor(C_ICON_BG)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        Column() {
          Text(title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text(desc + ' · ' + this.findCategory(id).count.toString() + ' 条规则')
            .fontSize(11)
            .fontColor(C_DIM)
            .margin({ top: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 12 })
      }
      .layoutWeight(1)
      .onClick(() => {
        this.protectSub = id;
      })

      Toggle({ type: ToggleType.Switch, isOn: this.findCategory(id).enabled })
        .selectedColor(C_GREEN)
        .scale({ x: 0.9, y: 0.9 })
        .margin({ left: 8 })
        .onChange((isOn: boolean) => {
          adRuleStore.setCategoryEnabled(id, isOn);
          this.refresh();
          this.showToast(title + (isOn ? ' 已开启' : ' 已关闭'), false);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  categoryIcon(id: string, color: string) {
    if (id === 'ads') {
      Image($r('app.media.ic_ads')).width(20).height(20).fillColor(color)
    } else if (id === 'privacy') {
      Image($r('app.media.ic_privacy')).width(20).height(20).fillColor(color)
    } else if (id === 'security') {
      Image($r('app.media.ic_shield')).width(20).height(20).fillColor(color)
    } else if (id === 'annoyances') {
      Image($r('app.media.ic_annoyance')).width(20).height(20).fillColor(color)
    } else {
      Image($r('app.media.ic_edit')).width(19).height(19).fillColor(color)
    }
  }

  @Builder
  customRow() {
    Row() {
      Row() {
        Image($r('app.media.ic_edit')).width(19).height(19).fillColor(C_ORANGE)
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .backgroundColor(C_ICON_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      Column() {
        Row() {
          Text('自定义规则')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text('+')
            .fontSize(13)
            .fontColor(C_GREEN)
            .margin({ left: 5 })
        }
        Text('手动拦截或放行指定域名 · ' + (this.customBlock.length + this.customAllow.length).toString() + ' 个')
          .fontSize(11)
          .fontColor(C_DIM)
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
      Text('›')
        .fontSize(22)
        .fontColor(C_FAINT)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.protectSub = 'custom';
    })
  }

  @Builder
  unsupportedRow(title: string, desc: string) {
    Row() {
      Row() {
        Image($r('app.media.ic_lock')).width(18).height(18).fillColor(C_FAINT)
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .backgroundColor(C_INNER)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_DIM)
        Text(desc)
          .fontSize(10)
          .fontColor(C_FAINT)
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
      this.fakeSwitch(false)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.unsupportedToast(title);
    })
  }

  @Builder
  dnsEntryRow() {
    Row() {
      Row() {
        Image($r('app.media.ic_network')).width(20).height(20).fillColor(C_BLUE)
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .backgroundColor('#1B2A38')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      Column() {
        Text('DNS 安全检测')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text('DoH 加密解析连通性测试 · 鸿蒙版 DNS 诊断')
          .fontSize(10)
          .fontColor(C_DIM)
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
      Text('›')
        .fontSize(20)
        .fontColor(C_FAINT)
    }
    .width('100%')
    .padding({ left: 14, right: 10, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.protectSub = 'dns';
    })
  }

  @Builder
  httpsSniRow() {
    Row() {
      Row() {
        Image($r('app.media.ic_shield')).width(20).height(20).fillColor(C_GREEN)
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .backgroundColor(C_ICON_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      Column() {
        Text('HTTPS 域名级过滤')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text('通过 SNI/Host 识别域名，无需安装根证书、不解密内容')
          .fontSize(10)
          .fontColor(C_DIM)
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
      Toggle({ type: ToggleType.Switch, isOn: this.snap.running })
        .selectedColor(C_GREEN)
        .scale({ x: 0.9, y: 0.9 })
        .margin({ left: 8 })
        .onChange((isOn: boolean) => {
          if (isOn !== this.snap.running && !this.busy) {
            this.toggleProtect();
          }
        })
    }
    .width('100%')
    .padding({ left: 14, right: 10, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  dnsProbeCard(title: string, desc: string, tag: string, mode: string, target: string) {
    Row({ space: 8 }) {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(title)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text(tag)
            .fontSize(8)
            .fontColor(tag === 'UDP' ? C_DIM : C_GREEN)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .backgroundColor(tag === 'UDP' ? C_INNER : C_ICON_BG)
            .borderRadius(5)
        }
        .width('100%')

        Text(desc)
          .fontSize(10)
          .fontColor(C_DIM)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.dohBusy ? '…' : '测试')
        .fontSize(11)
        .fontColor(this.dohBusy ? C_FAINT : C_GREEN)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(C_INNER)
        .borderRadius(8)
        .border({ width: 1, color: C_BORDER })
        .onClick(() => {
          if (mode === 'wire') {
            this.runDohWireCheck(title, target);
          } else if (mode === 'json') {
            this.runDohCheck(title, target);
          } else if (mode === 'dot') {
            const idx: number = target.lastIndexOf(':');
            const host: string = idx > 0 ? target.substring(0, idx) : target;
            const port: number = idx > 0 ? parseInt(target.substring(idx + 1), 10) : 853;
            this.runDotCheck(title, host, port);
          } else {
            this.runUdpDnsCheck(title, target);
          }
        })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  dnsDiagPage() {
    List({ space: 10 }) {
      ListItem() {
        this.subHeader('DNS 安全检测')
      }
      ListItem() {
        Column({ space: 8 }) {
          Text('加密 DNS 诊断（DoH / DoT / UDP）')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .width('100%')
          Text('鸿蒙版无需接管系统 53 端口，直接向各上游 DNS 发起真实查询：DoH 走 RFC 8484 二进制查询并解析 A 记录，DoT 检测 TCP 853 端口，UDP 检测 53 端口查询。')
            .fontSize(10)
            .fontColor(C_DIM)
            .lineHeight(15)
            .width('100%')
          Text(this.dohBusy ? '检测中，请稍候…' : this.dohResult)
            .fontSize(11)
            .fontColor(this.dohResult.startsWith('✓') ? C_GREEN : (this.dohResult.startsWith('✕') ? C_RED : C_DIM))
            .lineHeight(17)
            .width('100%')
            .padding(10)
            .backgroundColor(C_INNER)
            .borderRadius(9)
            .border({ width: 1, color: C_BORDER })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Text('上游加密 DNS 服务器（8 个）')
          .fontSize(12)
          .fontColor(C_DIM)
          .width('100%')
          .padding({ left: 2, top: 4 })
      }
      ListItem() {
        this.dnsProbeCard('AdGuard DNS (DoH)', '默认加密 DNS，兼顾广告与追踪域名拦截 · dns.adguard-dns.com', 'DOH', 'wire', 'https://dns.adguard-dns.com/dns-query')
      }
      ListItem() {
        this.dnsProbeCard('AdGuard DNS (DoT)', '通过 TLS 853 端口加密的 AdGuard DNS · dns.adguard-dns.com', 'DOT', 'dot', 'dns.adguard-dns.com:853')
      }
      ListItem() {
        this.dnsProbeCard('阿里公共 DNS (DoH)', '国内低延迟 HTTPS 加密解析 · dns.alidns.com', 'DOH', 'json', 'https://dns.alidns.com/resolve?name=example.com&type=1')
      }
      ListItem() {
        this.dnsProbeCard('DNSPod 腾讯 DNS (DoH)', '国内稳定可靠的 HTTPS 加密解析 · doh.pub', 'DOH', 'json', 'https://doh.pub/dns-query?name=example.com&type=1')
      }
      ListItem() {
        this.dnsProbeCard('Cloudflare 1.1.1.1 (DoH)', '注重隐私保护的全球高速加密 DNS · cloudflare-dns.com', 'DOH', 'wire', 'https://cloudflare-dns.com/dns-query')
      }
      ListItem() {
        this.dnsProbeCard('Quad9 (DoH)', '自带恶意域名安全拦截的加密 DNS · dns.quad9.net', 'DOH', 'wire', 'https://dns.quad9.net/dns-query')
      }
      ListItem() {
        this.dnsProbeCard('Google DNS (DoH)', '全球覆盖广泛的公共 HTTPS DNS · dns.google', 'DOH', 'wire', 'https://dns.google/dns-query')
      }
      ListItem() {
        this.dnsProbeCard('阿里公共 DNS (UDP)', '传统 UDP 53 端口极速解析（未加密）· 223.5.5.5', 'UDP', 'udp', '223.5.5.5')
      }
      ListItem() {
        Column({ space: 8 }) {
          Text('自定义 DoH JSON 接口')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .width('100%')
          Row({ space: 6 }) {
            TextInput({ text: this.customDohUrl, placeholder: 'https://dns.example.com/resolve?name=example.com&type=1' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(10)
              .backgroundColor(C_BG)
              .borderRadius(8)
              .height(38)
              .layoutWeight(1)
              .padding({ left: 8, right: 8 })
              .caretColor(C_GREEN)
              .onChange((value: string) => {
                this.customDohUrl = value;
              })
            Text(this.dohBusy ? '检测中' : '测试')
              .fontSize(11)
              .fontColor('#06130C')
              .fontWeight(FontWeight.Medium)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .backgroundColor(this.dohBusy ? C_FAINT : C_GREEN)
              .borderRadius(8)
              .onClick(() => {
                this.submitCustomDoh();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(12)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Text('说明：DoH / DoT / UDP 检测仅用于验证上游 DNS 服务真实连通性与解析结果；广告/追踪域名拦截仍由 AdGod 本地过滤代理与规则库完成。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 20 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  browserControlRow() {
    Row() {
      Row() {
        Image($r('app.media.ic_extension')).width(20).height(20).fillColor(C_GREEN)
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .backgroundColor(C_ICON_BG)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      Column() {
        Text('在浏览器中控制 AdGod')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_DIM)
        Text('安装配套浏览器扩展，快捷管理过滤')
          .fontSize(10)
          .fontColor(C_FAINT)
          .margin({ top: 2 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 12 })
      Text('联动服务 :18081')
        .fontSize(10)
        .fontColor(C_FAINT)
        .margin({ right: 4 })
      Text('›')
        .fontSize(20)
        .fontColor(C_FAINT)
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.extModal = true;
    })
  }

  @Builder
  extensionModal() {
    Column() {
      Column() {
        Row() {
          Text('AdGod 配套浏览器扩展')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor(C_DIM)
            .padding(6)
            .onClick(() => {
              this.extModal = false;
            })
        }
        .width('100%')
        .padding({ bottom: 10 })

        Row()
          .width('100%')
          .height(1)
          .backgroundColor(C_BORDER)

        Text('安装配套 Manifest V3 扩展后，启动 AdGod 桌面端将自动进入一体化联动模式；桌面端关闭时插件仍可 100% 独立过滤。')
          .fontSize(11)
          .fontColor(C_DIM)
          .lineHeight(17)
          .width('100%')
          .margin({ top: 12, bottom: 12 })

        Column({ space: 6 }) {
          Row() {
            Text('▣')
              .fontSize(14)
              .fontColor(C_GREEN)
            Text('已连接的浏览器扩展')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
              .margin({ left: 8 })
            Blank()
            Text('桌面版联动服务 (127.0.0.1:18081)')
              .fontSize(9)
              .fontColor(C_GREEN)
          }
          .width('100%')

          Text('手机端由 AdGod 本地过滤代理直接接管请求，无法安装桌面浏览器扩展；如需在电脑浏览器联动，可复制下方路径在已安装 AdGod 的电脑端加载扩展。')
            .fontSize(10)
            .fontColor(C_FAINT)
            .lineHeight(15)
            .width('100%')
        }
        .width('100%')
        .padding(12)
        .backgroundColor(C_CARD)
        .borderRadius(10)
        .border({ width: 1, color: C_BORDER })

        Row() {
          Text('Chrome / Edge (Manifest V3)')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .layoutWeight(1)
          Text('复制路径')
            .fontSize(10)
            .fontColor(C_DIM)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor(C_INNER)
            .borderRadius(7)
            .border({ width: 1, color: C_BORDER })
            .margin({ right: 6 })
            .onClick(() => {
              this.copyToClipboard('E:\\AdGod\\extensions\\chrome', 'Chrome / Edge 扩展路径');
            })
          Text('复制步骤')
            .fontSize(10)
            .fontColor(C_GREEN)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor(C_GREEN_DARK)
            .borderRadius(7)
            .onClick(() => {
              this.copyToClipboard('打开 chrome://extensions 或 edge://extensions → 开启“开发者模式”→ 点击“加载已解压的扩展程序”→ 选择目录 E:\\AdGod\\extensions\\chrome', 'Chrome / Edge 扩展安装步骤');
            })
        }
        .width('100%')
        .margin({ top: 14 })

        Text('E:\\AdGod\\extensions\\chrome')
          .fontSize(10)
          .fontColor(C_GREEN)
          .width('100%')
          .margin({ top: 5 })
        Text('打开 chrome://extensions 或 edge://extensions → 开启「开发者模式」→「加载已解压的扩展程序」选择此目录')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .margin({ top: 4 })

        Row() {
          Text('Firefox (Manifest V3)')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .layoutWeight(1)
          Text('复制路径')
            .fontSize(10)
            .fontColor(C_DIM)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor(C_INNER)
            .borderRadius(7)
            .border({ width: 1, color: C_BORDER })
            .margin({ right: 6 })
            .onClick(() => {
              this.copyToClipboard('E:\\AdGod\\extensions\\firefox', 'Firefox 扩展路径');
            })
          Text('复制步骤')
            .fontSize(10)
            .fontColor(C_GREEN)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor(C_GREEN_DARK)
            .borderRadius(7)
            .onClick(() => {
              this.copyToClipboard('打开 about:debugging#/runtime/this-firefox → 点击“临时载入附加组件”→ 选择 E:\\AdGod\\extensions\\adgod-firefox.xpi', 'Firefox 扩展安装步骤');
            })
        }
        .width('100%')
        .margin({ top: 14 })

        Text('E:\\AdGod\\extensions\\adgod-firefox.xpi')
          .fontSize(10)
          .fontColor(C_GREEN)
          .width('100%')
          .margin({ top: 5 })
        Text('打开 about:debugging#/runtime/this-firefox →「临时载入附加组件」选择此 .xpi 文件（或拖入安装）')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .margin({ top: 4 })

        Row() {
          Row().width(1).height(1)
          Text('OK')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 18, right: 18, top: 8, bottom: 8 })
            .backgroundColor(C_GREEN)
            .borderRadius(8)
            .onClick(() => {
              this.extModal = false;
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .margin({ top: 16 })
      }
      .width('90%')
      .padding(16)
      .backgroundColor(C_NAV)
      .borderRadius(16)
      .border({ width: 1, color: C_BORDER })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#B3000000')
    .onClick(() => {
      // 阻止点击穿透
    })
  }

  @Builder
  wizardModalView() {
    Column() {
      Column() {
        Row() {
          Text('配置向导')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor(C_DIM)
            .padding(6)
            .onClick(() => {
              this.wizardModal = false;
            })
        }
        .width('100%')
        .padding({ bottom: 10 })

        Row()
          .width('100%')
          .height(1)
          .backgroundColor(C_BORDER)

        Column({ space: 8 }) {
          this.wizardStep('1', '本地过滤代理', '监听 127.0.0.1:' + this.editPort + '，直接接管应用请求并执行域名级拦截')
          this.wizardStep('2', '隐私与安全规则', '已加载广告 ' + this.findCategory('ads').count.toString() + ' · 追踪 ' + this.findCategory('privacy').count.toString() + ' · 安全 ' + this.findCategory('security').count.toString() + ' 条规则')
          this.wizardStep('3', '串联 sing-box', '上游 ' + (this.editUpEnabled ? (this.editUpHost.trim().length > 0 ? this.editUpHost.trim() : '127.0.0.1') + ':' + this.editUpPort : '已关闭（直连）'))
          this.wizardStep('4', '启动保护', '启动后请在 sing-box 中将出站指向 AdGod 本地端口')
        }
        .width('100%')
        .margin({ top: 12, bottom: 14 })

        Row({ space: 8 }) {
          Row().width(1).height(1)
          Text('稍后')
            .fontSize(12)
            .fontColor(C_DIM)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .backgroundColor(C_INNER)
            .borderRadius(8)
            .onClick(() => {
              this.wizardModal = false;
            })
          Text(this.snap.running ? '查看保护状态' : '开启保护')
            .fontSize(12)
            .fontColor('#06130C')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .backgroundColor(C_GREEN)
            .borderRadius(8)
            .onClick(() => {
              this.wizardModal = false;
              this.currentTab = 0;
              if (!this.snap.running) {
                this.toggleProtect();
              }
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
      .width('90%')
      .padding(16)
      .backgroundColor(C_NAV)
      .borderRadius(16)
      .border({ width: 1, color: C_BORDER })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#B3000000')
  }

  @Builder
  wizardStep(num: string, title: string, desc: string) {
    Row() {
      Text(num)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_GREEN)
        .width(24)
        .height(24)
        .textAlign(TextAlign.Center)
        .backgroundColor(C_GREEN_DARK)
        .borderRadius(12)
      Column() {
        Text(title)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text(desc)
          .fontSize(10)
          .fontColor(C_DIM)
          .margin({ top: 2 })
          .lineHeight(14)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 10 })
    }
    .width('100%')
    .padding(10)
    .backgroundColor(C_CARD)
    .borderRadius(10)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  securityPreviewModal() {
    Column() {
      Column() {
        Row() {
          Text('AdGod 安全拦截警示页预览')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor(C_DIM)
            .padding(6)
            .onClick(() => {
              this.secPreview = false;
            })
        }
        .width('100%')
        .padding({ bottom: 10 })

        Column() {
          Text('⛨')
            .fontSize(36)
            .fontColor(C_RED)
            .width(72)
            .height(72)
            .textAlign(TextAlign.Center)
            .backgroundColor('#332024')
            .borderRadius(36)
          Text('已阻止访问危险网站')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .margin({ top: 12 })
          Text('test-malware.adgod.local')
            .fontSize(12)
            .fontColor(C_RED)
            .margin({ top: 6 })
          Text('该域名命中恶意软件分发站 / 钓鱼威胁规则，AdGod 已拦截本次请求。若确认安全，可在 15 分钟内临时放行。')
            .fontSize(11)
            .fontColor(C_DIM)
            .textAlign(TextAlign.Center)
            .lineHeight(17)
            .margin({ top: 10 })
        }
        .width('100%')
        .padding({ top: 8, bottom: 12 })

        Row({ space: 8 }) {
          Row().width(1).height(1)
          Text('返回')
            .fontSize(12)
            .fontColor(C_DIM)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .backgroundColor(C_INNER)
            .borderRadius(8)
            .onClick(() => {
              this.secPreview = false;
            })
          Text('临时放行 15 分钟')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .backgroundColor(C_ORANGE)
            .borderRadius(8)
            .onClick(() => {
              this.allowSecurityTestTemp();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
      .width('90%')
      .padding(16)
      .backgroundColor(C_NAV)
      .borderRadius(16)
      .border({ width: 1, color: C_BORDER })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#B3000000')
  }

  @Builder
  subscriptionModal() {
    Column() {
      Column() {
        Row() {
          Text('添加规则订阅')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Blank()
          Text('✕')
            .fontSize(16)
            .fontColor(C_DIM)
            .padding(6)
            .onClick(() => {
              this.subModal = false;
            })
        }
        .width('100%')
        .padding({ bottom: 10 })

        Row().width('100%').height(1).backgroundColor(C_BORDER)

        Text('订阅地址（https:// 开头，支持 hosts / AdGuard / EasyList / OpenPhish 文本规则）')
          .fontSize(10)
          .fontColor(C_DIM)
          .width('100%')
          .margin({ top: 12, bottom: 5 })
          .lineHeight(15)
        TextInput({ text: this.newSubUrl, placeholder: 'https://example.com/filters.txt' })
          .placeholderColor(C_FAINT)
          .fontColor(C_TEXT)
          .fontSize(12)
          .backgroundColor(C_BG)
          .borderRadius(9)
          .height(40)
          .width('100%')
          .padding({ left: 10, right: 10 })
          .caretColor(C_GREEN)
          .onChange((value: string) => {
            this.newSubUrl = value;
          })

        Text('订阅名称（留空自动取域名）')
          .fontSize(10)
          .fontColor(C_DIM)
          .width('100%')
          .margin({ top: 10, bottom: 5 })
        TextInput({ text: this.newSubName, placeholder: '例如 EasyList China' })
          .placeholderColor(C_FAINT)
          .fontColor(C_TEXT)
          .fontSize(12)
          .backgroundColor(C_BG)
          .borderRadius(9)
          .height(40)
          .width('100%')
          .padding({ left: 10, right: 10 })
          .caretColor(C_GREEN)
          .onChange((value: string) => {
            this.newSubName = value;
          })

        Row({ space: 8 }) {
          Row().width(1).height(1)
          Text('取消')
            .fontSize(12)
            .fontColor(C_DIM)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .backgroundColor(C_INNER)
            .borderRadius(8)
            .onClick(() => {
              this.subModal = false;
            })
          Text(this.busy ? '下载中…' : '下载并添加')
            .fontSize(12)
            .fontColor('#06130C')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .backgroundColor(this.busy ? C_FAINT : C_GREEN)
            .borderRadius(8)
            .onClick(() => {
              this.submitSubscription();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .margin({ top: 16 })
      }
      .width('90%')
      .padding(16)
      .backgroundColor(C_NAV)
      .borderRadius(16)
      .border({ width: 1, color: C_BORDER })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#B3000000')
  }

  @Builder
  protectPage() {
    if (this.protectSub.length > 0) {
      this.protectDetailPage()
    } else {
      List({ space: 10 }) {
        ListItem() {
          this.pageHeader('保护', '管理广告拦截、跟踪保护与自定义规则')
        }
        ListItem() {
          this.browserControlRow()
        }
        ListItem() {
          this.protectRow('ads', '广告拦截', '拦截弹窗、横幅与广告联盟域名')
        }
        ListItem() {
          this.protectRow('privacy', '跟踪保护', '保护您的浏览活动与个人隐私')
        }
        ListItem() {
          this.protectRow('security', '浏览安全', '拦截钓鱼与恶意风险域名')
        }
        ListItem() {
          this.protectRow('annoyances', '烦人元素', '拦截弹窗、浮层与干扰类域名')
        }
        ListItem() {
          this.customRow()
        }
        ListItem() {
          Text('鸿蒙增强与诊断')
            .fontSize(11)
            .fontColor(C_DIM)
            .width('100%')
            .padding({ top: 6, left: 2 })
        }
        ListItem() {
          this.httpsSniRow()
        }
        ListItem() {
          this.dnsEntryRow()
        }
        ListItem() {
          Text('鸿蒙版基于 sing-box TUN + 本地 HTTP 过滤代理实现域名级拦截，HTTPS 通过 SNI/Host 识别域名，不安装根证书、不解密内容。')
            .fontSize(10)
            .fontColor(C_FAINT)
            .lineHeight(15)
            .width('100%')
            .padding({ top: 4, left: 2, bottom: 16 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
    }
  }

  @Builder
  protectDetailPage() {
    if (this.protectSub === 'custom') {
      List({ space: 10 }) {
        ListItem() {
          this.subHeader('自定义规则')
        }
        ListItem() {
          Text('自定义规则优先于所有内置分类：自定义放行 > 自定义拦截 > 安全防护 > 广告域名 > 隐私与追踪 > 骚扰拦截')
            .fontSize(11)
            .fontColor(C_DIM)
            .lineHeight(17)
            .width('100%')
            .padding(12)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
        }
        ListItem() {
          this.customRuleSection(true)
        }
        ListItem() {
          this.customRuleSection(false)
        }
        ListItem() {
          Text('提示：支持直接粘贴 AdGuard 规则行（如 ||ads.example.com^），会自动提取域名。')
            .fontSize(10)
            .fontColor(C_FAINT)
            .lineHeight(15)
            .width('100%')
            .padding({ left: 2, bottom: 16 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
    } else if (this.protectSub === 'dns') {
      this.dnsDiagPage()
    } else if (this.protectSub === 'ads') {
      this.adsDetailPage()
    } else if (this.protectSub === 'privacy') {
      this.privacyDetailPage()
    } else if (this.protectSub === 'security') {
      this.securityDetailPage()
    } else {
      List({ space: 10 }) {
        ListItem() {
          this.subHeader(categoryTitle(this.protectSub))
        }
        ListItem() {
          Row() {
            Row() {
              Text(categoryGlyph(this.protectSub))
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(categoryColor(this.protectSub))
                .width(40)
                .height(40)
                .textAlign(TextAlign.Center)
                .backgroundColor(C_ICON_BG)
                .borderRadius(10)
              Column() {
                Text(categoryTitle(this.protectSub))
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_TEXT)
                Text(this.findCategory(this.protectSub).count.toString() + ' 条内置域名规则')
                  .fontSize(11)
                  .fontColor(C_DIM)
                  .margin({ top: 2 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .margin({ left: 12 })
            }
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.findCategory(this.protectSub).enabled })
              .selectedColor(C_GREEN)
              .scale({ x: 0.9, y: 0.9 })
              .onChange((isOn: boolean) => {
                adRuleStore.setCategoryEnabled(this.protectSub, isOn);
                this.refresh();
                this.showToast(categoryTitle(this.protectSub) + (isOn ? ' 已开启' : ' 已关闭'), false);
              })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
        ListItem() {
          Column() {
            Text(this.findCategory(this.protectSub).enabled
              ? '已启用：命中该分类域名的请求由本地过滤代理拦截。'
              : '已关闭：该分类规则不参与匹配，请求将被放行。')
              .fontSize(11)
              .fontColor(this.findCategory(this.protectSub).enabled ? C_GREEN : C_DIM)
              .width('100%')
              .padding(10)
              .backgroundColor(C_INNER)
              .borderRadius(9)
          }
          .width('100%')
          .padding(12)
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
        ListItem() {
          Column({ space: 8 }) {
            Row() {
              Text('内置域名')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
              Blank()
              Text('展示前 40 条')
                .fontSize(10)
                .fontColor(C_DIM)
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.getPreviewRules(this.protectSub), (domain: string) => {
                Text(domain)
                  .fontSize(10)
                  .fontColor(C_TEXT)
                  .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                  .backgroundColor(C_INNER)
                  .borderRadius(7)
                  .margin({ right: 5, bottom: 5 })
              }, (domain: string) => domain)
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
        ListItem() {
          Text('规则来源：' + this.sourceDesc)
            .fontSize(10)
            .fontColor(C_FAINT)
            .width('100%')
            .lineHeight(15)
            .padding({ left: 2, bottom: 16 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
    }
  }

  private adsSubscriptions(): RuleSubscriptionItem[] {
    const list: RuleSubscriptionItem[] = [];
    const a: RuleSubscriptionItem = {
      id: 'builtin',
      name: 'AdGod 内置基础规则',
      tag: 'ads',
      tagColor: C_GREEN,
      desc: '开箱即用的离线规则集：广告、追踪器、安全与弹窗域名（已合并内置规则）',
      meta: this.totalRules.toString() + ' 条规则 · 内置离线规则',
      on: this.findCategory('ads').enabled,
      builtIn: true
    };
    list.push(a);
    for (let i = 0; i < this.subs.length; i++) {
      const s: UserSubscription = this.subs[i];
      const item: RuleSubscriptionItem = {
        id: s.id,
        name: s.name,
        tag: 'custom',
        tagColor: C_BLUE,
        desc: '自定义在线订阅：' + s.url,
        meta: s.domains.length.toString() + ' 条域名 · 自定义订阅',
        on: s.enabled,
        builtIn: false
      };
      list.push(item);
    }
    return list;
  }

  private trackParams(): string[] {
    const base: string[] = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content',
      'fbclid', 'gclid', 'msclkid', 'yclid', 'mc_cid', 'mc_eid', 'spm',
      'vd_source', 'share_source', '_hsenc', '_hsmi'];
    const out: string[] = [];
    for (let i = 0; i < base.length; i++) {
      out.push(base[i]);
    }
    for (let i = 0; i < this.snap.extraTrackParams.length; i++) {
      out.push(this.snap.extraTrackParams[i]);
    }
    return out;
  }

  private isCustomTrackParam(p: string): boolean {
    return this.snap.extraTrackParams.indexOf(p) >= 0;
  }

  private httpsExcludeDomains(): string[] {
    return this.customAllow;
  }

  private pinnedDomains(): string[] {
    return this.pinnedList;
  }

  // ---------------------------------------------------------------- 桌面版二级详情（广告拦截 / 跟踪保护）

  @Builder
  adsDetailPage() {
    List({ space: 10 }) {
      ListItem() {
        this.subHeader('广告拦截')
      }
      ListItem() {
        Row() {
          Column() {
            Text('广告拦截')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
            Text('兼容 AdGuard / EasyList 规则语法，多线程无锁热更新，内置离线规则与可视化向导')
              .fontSize(11)
              .fontColor(C_DIM)
              .margin({ top: 4 })
              .lineHeight(16)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.findCategory('ads').enabled })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              adRuleStore.setCategoryEnabled('ads', isOn);
              this.refresh();
              this.showToast('广告拦截' + (isOn ? ' 已开启' : ' 已关闭'), false);
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ left: 16, right: 16, top: 4, bottom: 2 })
      }
      ListItem() {
        Row({ space: 22 }) {
          Column() {
            Text('规则订阅')
              .fontSize(13)
              .fontWeight(this.adsTab === 'subs' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.adsTab === 'subs' ? C_TEXT : C_DIM)
            Row()
              .height(2)
              .width(48)
              .backgroundColor(this.adsTab === 'subs' ? C_GREEN : 'transparent')
              .margin({ top: 6 })
          }
          .onClick(() => {
            this.adsTab = 'subs';
          })
          Column() {
            Text('用户规则')
              .fontSize(13)
              .fontWeight(this.adsTab === 'user' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.adsTab === 'user' ? C_TEXT : C_DIM)
            Row()
              .height(2)
              .width(48)
              .backgroundColor(this.adsTab === 'user' ? C_GREEN : 'transparent')
              .margin({ top: 6 })
          }
          .onClick(() => {
            this.adsTab = 'user';
          })
          Column() {
            Text('白名单')
              .fontSize(13)
              .fontWeight(this.adsTab === 'allow' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.adsTab === 'allow' ? C_TEXT : C_DIM)
            Row()
              .height(2)
              .width(48)
              .backgroundColor(this.adsTab === 'allow' ? C_GREEN : 'transparent')
              .margin({ top: 6 })
          }
          .onClick(() => {
            this.adsTab = 'allow';
          })
          Blank()
        }
        .width('100%')
        .padding({ left: 18, right: 16, top: 4 })
      }
      if (this.adsTab === 'subs') {
        ListItem() {
          Row({ space: 8 }) {
            Text('↻ 检查更新')
              .fontSize(11)
              .fontColor(C_GREEN)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .backgroundColor(C_GREEN_DARK)
              .borderRadius(8)
              .onClick(() => {
                this.refreshAllSubs();
              })
            Text('＋ 添加订阅')
              .fontSize(11)
              .fontColor(C_TEXT)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .backgroundColor(C_CARD)
              .borderRadius(8)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.subModal = true;
              })
            Blank()
            Text('内置规则离线可用')
              .fontSize(9)
              .fontColor(C_GREEN)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .backgroundColor(C_GREEN_DARK)
              .borderRadius(9)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 2, bottom: 2 })
        }
        ForEach(this.adsSubscriptions(), (item: RuleSubscriptionItem) => {
          ListItem() {
            Column({ space: 4 }) {
              Row() {
                Text(item.name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C_TEXT)
                Text(item.tag)
                  .fontSize(9)
                  .fontColor(item.tagColor)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor(C_INNER)
                  .borderRadius(6)
                  .margin({ left: 6 })
                if (item.builtIn) {
                  Text('Built-in')
                    .fontSize(9)
                    .fontColor(C_BLUE)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor('#1D2C3B')
                    .borderRadius(6)
                    .margin({ left: 5 })
                }
              }
              .width('100%')

              Text(item.desc)
                .fontSize(11)
                .fontColor(C_DIM)
                .width('100%')
                .lineHeight(16)

              Row() {
                Text(item.meta)
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .layoutWeight(1)
                if (!item.builtIn) {
                  Text('↻')
                    .fontSize(16)
                    .fontColor(C_DIM)
                    .padding({ left: 8, right: 8 })
                    .onClick(() => {
                      this.refreshOneSub(item.id, item.name);
                    })
                  Text('✕')
                    .fontSize(13)
                    .fontColor(C_DIM)
                    .padding({ left: 4, right: 8 })
                    .onClick(() => {
                      adRuleStore.removeSubscription(item.id);
                      this.refresh();
                      this.showToast('已删除订阅 ' + item.name, false);
                    })
                }
                Row() {
                  if (item.builtIn) {
                    this.fakeSwitch(this.findCategory('ads').enabled)
                  } else {
                    Toggle({ type: ToggleType.Switch, isOn: item.on })
                      .selectedColor(C_GREEN)
                      .scale({ x: 0.9, y: 0.9 })
                  }
                }
                .onClick(() => {
                  if (item.builtIn) {
                    const next: boolean = !this.findCategory('ads').enabled;
                    adRuleStore.setCategoryEnabled('ads', next);
                    this.refresh();
                    this.showToast('广告拦截' + (next ? ' 已开启' : ' 已关闭'), false);
                  } else {
                    adRuleStore.setSubscriptionEnabled(item.id, !item.on);
                    this.refresh();
                    this.showToast('订阅 ' + item.name + (!item.on ? ' 已开启' : ' 已关闭'), false);
                  }
                })
              }
              .width('100%')
              .margin({ top: 4 })
            }
            .width('100%')
            .padding(14)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
          }
        }, (item: RuleSubscriptionItem) => item.id + '_' + (item.builtIn ? this.findCategory('ads').enabled.toString() : item.on.toString()) + '_' + item.meta)
      } else {
        ListItem() {
          Column({ space: 8 }) {
            Text(this.adsTab === 'user' ? '用户规则' : '白名单')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
              .width('100%')
            Text(this.adsTab === 'user'
              ? '桌面版可在此输入 AdGuard / EasyList 语法规则进行批量编辑与热更新。鸿蒙版暂不支持在线规则解析与订阅下载；域名级拦截/放行规则已统一放在「自定义规则」中管理。'
              : '桌面版白名单内的域名会跳过广告拦截、隐身改写与 HTML 注入。鸿蒙版暂不支持页面级注入，域名级放行规则可在「自定义规则 → 放行列表」中管理。')
              .fontSize(11)
              .fontColor(C_DIM)
              .lineHeight(17)
              .width('100%')
            Text('打开自定义规则 ›')
              .fontSize(12)
              .fontColor(C_GREEN)
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .backgroundColor(C_GREEN_DARK)
              .borderRadius(8)
              .onClick(() => {
                this.protectSub = 'custom';
              })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
      }
      ListItem() {
        Text('“＋ 添加订阅”支持粘贴 hosts、AdGuard/EasyList 域名规则或 OpenPhish 文本源地址，下载解析后按域名生效；“↻ 检查更新”会重新拉取全部已启用订阅。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  trackingRealCard(title: string, desc: string, key: string, on: boolean) {
    Row() {
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text(desc)
          .fontSize(11)
          .fontColor(C_DIM)
          .margin({ top: 3 })
          .lineHeight(16)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: on })
        .selectedColor(C_GREEN)
        .scale({ x: 0.9, y: 0.9 })
        .onChange((isOn: boolean) => {
          filterProxyService.setPrivacyOpt(key, isOn);
          this.refresh();
          this.showToast(title + (isOn ? ' 已开启' : ' 已关闭') + '（仅对明文 HTTP 生效）', false);
        })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  trackingFeatureCard(title: string, desc: string, on: boolean) {
    Row() {
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text(desc)
          .fontSize(11)
          .fontColor(C_DIM)
          .margin({ top: 3 })
          .lineHeight(16)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Row() {
        this.fakeSwitch(on)
      }
      .margin({ left: 10 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.unsupportedToast(title);
    })
  }

  @Builder
  privacyDetailPage() {
    List({ space: 10 }) {
      ListItem() {
        this.subHeader('跟踪保护')
      }
      ListItem() {
        Row() {
          Column() {
            Text('跟踪保护')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
            Text('阻止跨站追踪器、剥离 URL 跟踪参数并保护您的浏览器指纹与 Cookie 隐私')
              .fontSize(11)
              .fontColor(C_DIM)
              .margin({ top: 4 })
              .lineHeight(16)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.findCategory('privacy').enabled })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              adRuleStore.setCategoryEnabled('privacy', isOn);
              this.refresh();
              this.showToast('跟踪保护' + (isOn ? ' 已开启' : ' 已关闭'), false);
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ left: 16, right: 16, top: 4, bottom: 2 })
      }
      ListItem() {
        Text('常规隐私防护')
          .fontSize(12)
          .fontColor(C_DIM)
          .width('100%')
          .padding({ left: 2, top: 2 })
      }
      ListItem() {
        Row() {
          Column() {
            Text('拦截追踪器与统计脚本')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('阻断常见数据分析与行为画像请求')
              .fontSize(11)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(16)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.findCategory('privacy').enabled })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              adRuleStore.setCategoryEnabled('privacy', isOn);
              this.refresh();
              this.showToast('拦截追踪器与统计脚本' + (isOn ? ' 已开启' : ' 已关闭'), false);
            })
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Column({ space: 8 }) {
          Row() {
            Column() {
              Text('剥离 URL 跟踪参数')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('自动去除 utm_*、fbclid、gclid、spm、vd_source 等跟踪参数')
                .fontSize(11)
                .fontColor(C_DIM)
                .margin({ top: 3 })
                .lineHeight(16)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.snap.optStripTracking })
              .selectedColor(C_GREEN)
              .scale({ x: 0.9, y: 0.9 })
              .onChange((isOn: boolean) => {
                filterProxyService.setPrivacyOpt('strip', isOn);
                this.refresh();
                this.showToast('剥离 URL 跟踪参数' + (isOn ? ' 已开启' : ' 已关闭') + '（仅对明文 HTTP 生效）', false);
              })
          }
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.trackParams(), (p: string) => {
              Text(this.isCustomTrackParam(p) ? (p + ' ×') : p)
                .fontSize(10)
                .fontColor(this.isCustomTrackParam(p) ? C_ORANGE : C_TEXT)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor(C_INNER)
                .borderRadius(7)
                .margin({ right: 6, bottom: 6 })
                .onClick(() => {
                  if (this.isCustomTrackParam(p)) {
                    this.removeTrackingParam(p);
                  } else {
                    this.showToast(p + ' 为内置跟踪参数，固定启用', false);
                  }
                })
            }, (p: string) => p)
          }
          .width('100%')

          Row({ space: 8 }) {
            TextInput({ text: this.newTrackParam, placeholder: '新增参数名，如 ref_id' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(11)
              .backgroundColor(C_BG)
              .borderRadius(7)
              .height(34)
              .layoutWeight(1)
              .padding({ left: 8, right: 8 })
              .caretColor(C_GREEN)
              .onChange((value: string) => {
                this.newTrackParam = value;
              })
            Text('＋ 添加')
              .fontSize(11)
              .fontColor(C_TEXT)
              .padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .backgroundColor(C_INNER)
              .borderRadius(7)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.addTrackingParam();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        this.trackingRealCard('隐藏搜索查询来源', '访问搜索结果时不发送搜索引擎 Referer 查询词（明文 HTTP）', 'hideSearch', this.snap.optHideSearch)
      }
      ListItem() {
        this.trackingRealCard('发送 DNT 与 Sec-GPC 信号', '向网站请求“请勿追踪”与全球隐私控制声明（明文 HTTP）', 'dnt', this.snap.optSendDnt)
      }
      ListItem() {
        Text('请求头与指纹防护')
          .fontSize(12)
          .fontColor(C_DIM)
          .width('100%')
          .padding({ left: 2, top: 2 })
      }
      ListItem() {
        this.trackingRealCard('隐藏第三方 Referer', '跨站请求仅保留源站 Origin，避免暴露完整浏览路径（明文 HTTP）', 'referer', this.snap.optHideReferer)
      }
      ListItem() {
        this.trackingRealCard('移除 X-Client-Data 请求头', '阻止 Chromium 系列浏览器发送变体实验追踪标识（明文 HTTP）', 'xclient', this.snap.optStripXClient)
      }
      ListItem() {
        this.trackingRealCard('伪装 User-Agent', '以通用浏览器标识替换真实系统与浏览器版本（明文 HTTP）', 'ua', this.snap.optSpoofUa)
      }
      ListItem() {
        Text('Cookie 与 WebRTC 防护')
          .fontSize(12)
          .fontColor(C_DIM)
          .width('100%')
          .padding({ left: 2, top: 2 })
      }
      ListItem() {
        Row() {
          Column() {
            Text('自动清理第三方 Cookie')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('TTL 为 0 时直接拦截跨站 Cookie；大于 0 时保留跨站 Cookie（仅明文 HTTP）')
              .fontSize(11)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(16)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          TextInput({ text: this.editCookieTtl, placeholder: '0' })
            .placeholderColor(C_FAINT)
            .fontColor(C_TEXT)
            .fontSize(12)
            .backgroundColor(C_BG)
            .borderRadius(6)
            .height(34)
            .width(46)
            .textAlign(TextAlign.Center)
            .type(InputType.Number)
            .caretColor(C_GREEN)
            .margin({ left: 8, right: 8 })
            .onChange((value: string) => {
              this.editCookieTtl = value;
            })
            .onBlur(() => {
              const n: number = parseInt(this.editCookieTtl.trim(), 10);
              if (isNaN(n) || n < 0 || n > 525600) {
                this.editCookieTtl = this.snap.cookieTtlMin.toString();
                this.showToast('请输入 0-525600 的分钟数', true);
              } else {
                filterProxyService.setCookieTtl(n);
                this.editCookieTtl = n.toString();
                this.refresh();
                this.showToast('第三方 Cookie TTL 已设为 ' + n.toString() + ' 分钟', false);
              }
            })
          Toggle({ type: ToggleType.Switch, isOn: this.snap.optBlockThirdCookie })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              filterProxyService.setPrivacyOpt('cookie', isOn);
              this.refresh();
              this.showToast('自动清理第三方 Cookie' + (isOn ? ' 已开启' : ' 已关闭') + '（仅对明文 HTTP 生效）', false);
            })
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        this.trackingFeatureCard('阻止 WebRTC IP 泄漏', '向网页注入防护脚本以禁用非代理 WebRTC 本地地址探测', true)
      }
      ListItem() {
        Text('URL 参数剥离、DNT/Sec-GPC、Referer/X-Client-Data 清理、User-Agent 伪装与第三方 Cookie 清理已对明文 HTTP 请求生效；HTTPS 加密流量仅做域名级拦截，不会解密改写；WebRTC 防护需网页脚本注入，鸿蒙版暂不支持。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  securityDetailPage() {
    List({ space: 10 }) {
      ListItem() {
        this.subHeader('浏览安全')
      }
      ListItem() {
        Row() {
          Column() {
            Text('浏览安全')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
            Text('实时拦截恶意软件分发站、钓鱼网站与高危挖矿域名，保障上网安全')
              .fontSize(11)
              .fontColor(C_DIM)
              .margin({ top: 4 })
              .lineHeight(16)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.findCategory('security').enabled })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              adRuleStore.setCategoryEnabled('security', isOn);
              this.refresh();
              this.showToast('浏览安全' + (isOn ? ' 已开启' : ' 已关闭'), false);
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ left: 16, right: 16, top: 4, bottom: 2 })
      }
      ListItem() {
        Column({ space: 8 }) {
          Row() {
            Text('⛨')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_RED)
              .width(36)
              .height(36)
              .textAlign(TextAlign.Center)
              .backgroundColor('#332024')
              .borderRadius(9)
            Column() {
              Text('本地威胁域名数')
                .fontSize(10)
                .fontColor(C_DIM)
              Text(this.findCategory('security').count.toString())
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
                .margin({ top: 1 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .margin({ left: 8 })
            Text(this.busy ? '更新中…' : '↻ 更新威胁库')
              .fontSize(11)
              .fontColor('#FFFFFF')
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .backgroundColor(this.busy ? C_FAINT : C_GREEN)
              .borderRadius(8)
              .onClick(() => {
                this.updateThreatLibrary();
              })
          }
          .width('100%')

          Text('Source: https://openphish.com/feed.txt')
            .fontSize(9)
            .fontColor(C_FAINT)
            .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Column({ space: 6 }) {
          Text('验证拦截警示页效果')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .width('100%')
          Text('通过 AdGod 代理访问内置安全测试域名，可即时预览红色盾牌拦截警示页与 15 分钟临时放行流程。')
            .fontSize(11)
            .fontColor(C_DIM)
            .lineHeight(16)
            .width('100%')
          Text('↗ 打开测试页面')
            .fontSize(11)
            .fontColor(C_ORANGE)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor('#2E221A')
            .borderRadius(8)
            .border({ width: 1, color: '#6B3A2A' })
            .margin({ top: 4 })
            .onClick(() => {
              this.secPreview = true;
            })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Text('临时放行的域名（15 分钟）')
          .fontSize(12)
          .fontColor(C_DIM)
          .width('100%')
          .padding({ left: 2, top: 2 })
      }
      ListItem() {
        if (this.tempAllows.length === 0) {
          Text('当前没有临时放行的域名')
            .fontSize(12)
            .fontColor(C_FAINT)
            .width('100%')
            .padding(14)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
        } else {
          Column({ space: 6 }) {
            ForEach(this.tempAllows, (h: string) => {
              Row() {
                Text(h)
                  .fontSize(12)
                  .fontColor(C_TEXT)
                  .layoutWeight(1)
                Text('15 分钟内有效 ×')
                  .fontSize(10)
                  .fontColor(C_ORANGE)
                  .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                  .backgroundColor('#2E221A')
                  .borderRadius(7)
                  .onClick(() => {
                    this.removeTempAllow(h);
                  })
              }
              .width('100%')
            }, (h: string) => h)
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
      }
      ListItem() {
        Text('当前鸿蒙版使用内置威胁域名规则 + 在线更新的威胁库（当前 ' + this.findCategory('security').count.toString() + ' 条）进行域名级拦截；更新威胁库会真实请求 OpenPhish 钓鱼情报源，测试页面可预览拦截警示并执行 15 分钟临时放行。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  dnsServerCard(name: string, badge: string, desc: string, addr: string, badgeColor: string) {
    Column({ space: 4 }) {
      Row() {
        Text(name)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(badge)
          .fontSize(8)
          .fontColor(badgeColor)
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .backgroundColor(C_INNER)
          .borderRadius(6)
          .margin({ left: 4 })
      }
      .width('100%')

      Text(desc)
        .fontSize(9)
        .fontColor(C_DIM)
        .maxLines(2)
        .lineHeight(13)
        .width('100%')

      Text(addr)
        .fontSize(8)
        .fontColor(C_FAINT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 2 })

      Row() {
        Blank()
        Text('测速')
          .fontSize(10)
          .fontColor(C_GREEN)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(C_INNER)
          .borderRadius(8)
          .border({ width: 1, color: C_BORDER })
      }
      .width('100%')
      .margin({ top: 4 })
    }
    .width('48.5%')
    .height(122)
    .padding(10)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.dnsUnsupported(name + ' 测速');
    })
  }

  @Builder
  dnsDetailPage() {
    List({ space: 10 }) {
      ListItem() {
        this.subHeader('DNS 保护')
      }
      ListItem() {
        Row() {
          Column() {
            Text('DNS 保护')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
            Text('内置本地 DoH / DoT / UDP DNS 代理、高速域名后缀树过滤与 TTL 缓存')
              .fontSize(11)
              .fontColor(C_DIM)
              .lineHeight(16)
              .margin({ top: 4 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            this.fakeSwitch(false)
          }
          .margin({ left: 10 })
          .onClick(() => {
            this.dnsUnsupported('DNS 保护开关');
          })
        }
        .width('100%')
      }
      ListItem() {
        Row({ space: 8 }) {
          Text('全部测速')
            .fontSize(11)
            .fontColor(C_DIM)
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .backgroundColor(C_CARD)
            .borderRadius(9)
            .border({ width: 1, color: C_BORDER })
            .onClick(() => {
              this.dnsUnsupported('全部测速');
            })
          Blank()
          Text('＋ 自定义服务器')
            .fontSize(11)
            .fontColor('#06130C')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .backgroundColor(C_GREEN)
            .borderRadius(9)
            .onClick(() => {
              this.dnsUnsupported('自定义服务器');
            })
        }
        .width('100%')
      }
      ListItem() {
        Text('上游加密 DNS 服务器')
          .fontSize(12)
          .fontColor(C_DIM)
          .width('100%')
          .padding({ left: 2, top: 4 })
      }
      ListItem() {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          this.dnsServerCard('AdGuard DNS (DoH)', 'DOH', '默认加密 DNS，兼具广告与追踪域名拦截', 'https://dns.adguard-dns.com/dns-query', C_GREEN)
          this.dnsServerCard('AdGuard DNS (DoT)', 'DOT', '通过 TLS 853 端口加密的 AdGuard DNS', 'tls://dns.adguard-dns.com', C_PURPLE)
          this.dnsServerCard('阿里公共 DNS (DoH)', 'DOH', '国内高速低延迟 HTTPS 加密解析', 'https://dns.alidns.com/dns-query', C_GREEN)
          this.dnsServerCard('DNSPod 腾讯 DNS (DoH)', 'DOH', '国内稳定可靠的 HTTPS 加密解析', 'https://doh.pub/dns-query', C_GREEN)
          this.dnsServerCard('Cloudflare 1.1.1.1 (DoH)', 'DOH', '注重隐私保护的全球高速加密 DNS', 'https://cloudflare-dns.com/dns-query', C_GREEN)
          this.dnsServerCard('Quad9 (DoH)', 'DOH', '自带恶意域名安全拦截的加密 DNS', 'https://dns.quad9.net/dns-query', C_GREEN)
          this.dnsServerCard('Google DNS (DoH)', 'DOH', '全球覆盖广泛的公共 HTTPS DNS', 'https://dns.google/dns-query', C_GREEN)
          this.dnsServerCard('阿里公共 DNS (UDP)', 'UDP', '传统 UDP 53 端口极速解析（未加密）', '223.5.5.5:53', C_DIM)
        }
        .width('100%')
      }
      ListItem() {
        Column({ space: 8 }) {
          Text('DNS 缓存与性能')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .width('100%')
          Row() {
            Column() {
              Text('缓存条目')
                .fontSize(10)
                .fontColor(C_DIM)
              Text('0')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Column() {
              Text('命中次数')
                .fontSize(10)
                .fontColor(C_DIM)
              Text('0')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          Column() {
            Text('命中率')
              .fontSize(10)
              .fontColor(C_DIM)
            Text('0.0%')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          Row() {
            Text('拦截响应模式')
              .fontSize(10)
              .fontColor(C_DIM)
              .width(74)
            Text('0.0.0.0 / :: (推荐)  ▾')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 8, right: 8, top: 7, bottom: 7 })
              .backgroundColor(C_INNER)
              .borderRadius(8)
              .layoutWeight(1)
            Text('清空缓存')
              .fontSize(10)
              .fontColor(C_DIM)
              .padding({ left: 8, right: 8, top: 7, bottom: 7 })
              .backgroundColor(C_INNER)
              .borderRadius(8)
              .border({ width: 1, color: C_BORDER })
              .margin({ left: 8 })
          }
          .width('100%')
        }
        .width('100%')
        .padding(12)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
        .onClick(() => {
          this.dnsUnsupported('DNS 缓存与性能');
        })
      }
      ListItem() {
        Column({ space: 8 }) {
          Text('监听端口与系统接管')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .width('100%')
          Text('默认 5353 端口无需管理员权限，AdGod HTTP/HTTPS 代理自动调用本引擎进行 DoH/DoT 解析与广告拦截。')
            .fontSize(10)
            .fontColor(C_DIM)
            .lineHeight(15)
            .width('100%')
          Row({ space: 8 }) {
            Text('127.0.0.1:5353')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(C_INNER)
              .borderRadius(8)
            Text('Standard User')
              .fontSize(10)
              .fontColor(C_DIM)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(C_INNER)
              .borderRadius(8)
          }
          .width('100%')
          Text('接管系统网卡 DNS (Port 53)')
            .fontSize(11)
            .fontColor(C_DIM)
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .backgroundColor(C_INNER)
            .borderRadius(9)
            .border({ width: 1, color: C_BORDER })
            .onClick(() => {
              this.dnsUnsupported('接管系统网卡 DNS');
            })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
        .onClick(() => {
          this.dnsUnsupported('监听端口与系统接管');
        })
      }
      ListItem() {
        Column({ space: 8 }) {
          Row() {
            Row() {
              Text('自定义 DNS 规则')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
              Text('148 active rules')
                .fontSize(9)
                .fontColor(C_FAINT)
                .margin({ left: 6 })
            }
            Blank()
            Text('保存更改')
              .fontSize(11)
              .fontColor('#06130C')
              .fontWeight(FontWeight.Medium)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .backgroundColor(C_GREEN)
              .borderRadius(9)
              .onClick(() => {
                this.dnsUnsupported('保存自定义 DNS 规则');
              })
          }
          .width('100%')

          Text('每行一条规则，支持 ||domain^、@@||domain^ 与 0.0.0.0 domain 语法')
            .fontSize(10)
            .fontColor(C_DIM)
            .lineHeight(15)
            .width('100%')

          Column({ space: 4 }) {
            Text('||ads.example.com^')
              .fontSize(10)
              .fontColor(C_DIM)
              .width('100%')
            Text('@@||safe.example.com^')
              .fontSize(10)
              .fontColor(C_DIM)
              .width('100%')
            Text('0.0.0.0 telemetry.example')
              .fontSize(10)
              .fontColor(C_DIM)
              .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor(C_INNER)
          .borderRadius(9)
          .border({ width: 1, color: C_BORDER })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
        .onClick(() => {
          this.dnsUnsupported('自定义 DNS 规则');
        })
      }
      ListItem() {
        Text('DNS 保护为桌面版专属能力，鸿蒙版暂不支持；本页仅展示桌面版界面结构。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 20 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  customRuleSection(isBlock: boolean) {
    Column({ space: 8 }) {
      Row() {
        Text(isBlock ? '自定义拦截' : '自定义放行')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(isBlock ? C_RED : C_GREEN)
        Blank()
        Text((isBlock ? this.customBlock.length : this.customAllow.length).toString() + ' 个域名')
          .fontSize(10)
          .fontColor(C_DIM)
      }
      .width('100%')

      Row({ space: 8 }) {
        TextInput({
          text: isBlock ? this.newBlock : this.newAllow,
          placeholder: isBlock ? '输入要拦截的域名，如 ads.example.com' : '输入要放行的域名，如 example.com'
        })
          .placeholderColor(C_FAINT)
          .fontColor(C_TEXT)
          .fontSize(12)
          .backgroundColor(C_INNER)
          .borderRadius(9)
          .height(38)
          .layoutWeight(1)
          .caretColor(C_GREEN)
          .onChange((value: string) => {
            if (isBlock) {
              this.newBlock = value;
            } else {
              this.newAllow = value;
            }
          })
        Button('添加')
          .fontSize(12)
          .fontColor('#06130C')
          .fontWeight(FontWeight.Medium)
          .backgroundColor(C_GREEN)
          .height(38)
          .borderRadius(9)
          .onClick(() => {
            if (isBlock) {
              this.addBlockRule();
            } else {
              this.addAllowRule();
            }
          })
      }
      .width('100%')

      if ((isBlock ? this.customBlock.length : this.customAllow.length) === 0) {
        Text('暂无域名')
          .fontSize(12)
          .fontColor(C_FAINT)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      } else {
        Column({ space: 6 }) {
          ForEach(isBlock ? this.customBlock : this.customAllow, (domain: string) => {
            Row() {
              Text(domain)
                .fontSize(13)
                .fontColor(C_TEXT)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('移除')
                .fontSize(11)
                .fontColor(C_RED)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor('#2A1A1C')
                .borderRadius(8)
                .onClick(() => {
                  if (isBlock) {
                    adRuleStore.removeCustomBlock(domain);
                  } else {
                    adRuleStore.removeCustomAllow(domain);
                  }
                  this.refresh();
                  this.showToast('已移除 ' + domain, false);
                })
            }
            .width('100%')
            .padding({ left: 10, right: 8, top: 7, bottom: 7 })
            .backgroundColor(C_INNER)
            .borderRadius(9)
          }, (domain: string) => domain)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  // ---------------------------------------------------------------- 统计页（桌面版极简）

  @Builder
  statMetric(kind: string, label: string, color: string) {
    Column({ space: 5 }) {
      Text(this.metricText(kind))
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(color)
      Text(label)
        .fontSize(11)
        .fontColor(C_DIM)
      Row() {
        Row()
          .width(this.statsMetricWidth(kind))
          .height(3)
          .borderRadius(2)
          .backgroundColor(color)
      }
      .width('100%')
      .height(3)
      .backgroundColor(C_BORDER)
      .borderRadius(2)
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
  }

  @Builder
  rangeChip(id: string, label: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.statsRange === id ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.statsRange === id ? '#06130C' : C_DIM)
      .padding({ left: 13, right: 13, top: 6, bottom: 6 })
      .backgroundColor(this.statsRange === id ? C_GREEN : C_CARD)
      .borderRadius(10)
      .border({ width: 1, color: this.statsRange === id ? C_GREEN : C_BORDER })
      .onClick(() => {
        this.setStatsRange(id);
      })
  }

  @Builder
  statsSectionTab(id: string, label: string) {
    Column({ space: 6 }) {
      Text(label)
        .fontSize(13)
        .fontWeight(this.statsSection === id ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.statsSection === id ? C_TEXT : C_DIM)
      Row()
        .width('100%')
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.statsSection === id ? C_GREEN : '#00000000')
    }
    .layoutWeight(1)
    .onClick(() => {
      this.statsSection = id;
    })
  }

  @Builder
  compositionSegment(kind: string, color: string) {
    Row()
      .width(this.compositionWidth(kind))
      .height(10)
      .backgroundColor(color)
  }

  @Builder
  compositionRow(label: string, color: string, kind: string) {
    Row() {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor(color)
      Text(label)
        .fontSize(12)
        .fontColor(C_DIM)
        .layoutWeight(1)
        .margin({ left: 8 })
      Text(this.formatNum(this.compositionCount(kind)))
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.compositionCount(kind) > 0 ? C_TEXT : C_FAINT)
      Text(this.compositionPercent(kind))
        .fontSize(10)
        .fontColor(C_FAINT)
        .width(40)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ top: 5, bottom: 5 })
  }

  @Builder
  orgRow(item: OrgStatView) {
    Row() {
      Column({ space: 4 }) {
        Text(item.org)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.category)
          .fontSize(9)
          .fontColor(this.orgCategoryColor(item.category))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .backgroundColor(C_INNER)
          .borderRadius(6)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(this.formatNum(item.total))
        .fontSize(12)
        .fontColor(C_TEXT)
        .width(52)
        .textAlign(TextAlign.End)

      Column({ space: 3 }) {
        Text(this.blockRateText(item.blocked, item.total))
          .fontSize(11)
          .fontColor(item.blocked > 0 ? C_RED : C_FAINT)
        Row() {
          Row()
            .width(this.progressWidth(item.blocked, item.total))
            .height(3)
            .borderRadius(2)
            .backgroundColor(C_RED)
        }
        .width(44)
        .height(3)
        .backgroundColor(C_BORDER)
        .borderRadius(2)
      }
      .width(52)
      .alignItems(HorizontalAlign.End)

      Text(this.savedText(item.blocked))
        .fontSize(11)
        .fontColor(C_DIM)
        .width(64)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .border({ width: { bottom: 1 }, color: C_BORDER })
  }

  @Builder
  domainRow(item: DomainStatView) {
    Row() {
      Text(item.host)
        .fontSize(12)
        .fontColor(C_TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(this.formatNum(item.total))
        .fontSize(11)
        .fontColor(C_TEXT)
        .width(44)
        .textAlign(TextAlign.End)
      Text(this.formatNum(item.blocked))
        .fontSize(11)
        .fontColor(item.blocked > 0 ? C_RED : C_FAINT)
        .width(38)
        .textAlign(TextAlign.End)
      Text(this.savedText(item.blocked))
        .fontSize(11)
        .fontColor(C_DIM)
        .width(62)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .border({ width: { bottom: 1 }, color: C_BORDER })
  }

  @Builder
  statsPage() {
    if (this.statsSub === 'logs') {
      this.logsPage()
    } else {
      List({ space: 10 }) {
        ListItem() {
          Row() {
            Column() {
              Text('统计')
                .fontSize(28)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
              Text('过滤请求完整统计 · 按小时 / 按天持久保存')
                .fontSize(11)
                .fontColor(C_DIM)
                .margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text('请求日志 ›')
              .fontSize(12)
              .fontColor(C_GREEN)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .backgroundColor(C_CARD)
              .borderRadius(10)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.statsSub = 'logs';
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 6 })
        }

        ListItem() {
          Row({ space: 8 }) {
            this.rangeChip('24h', '24h')
            this.rangeChip('7d', '7d')
            this.rangeChip('30d', '30d')
            this.rangeChip('all', '全部')
            Blank()
            Text('清空')
              .fontSize(10)
              .fontColor(C_RED)
              .padding({ left: 9, right: 9, top: 6, bottom: 6 })
              .backgroundColor(C_CARD)
              .borderRadius(9)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.clearStats();
              })
          }
          .width('100%')
          .padding({ left: 2, right: 2, top: 2, bottom: 2 })
        }

        ListItem() {
          Column({ space: 8 }) {
            Row() {
              Text('请求')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
              Blank()
              Text(this.rangeText())
                .fontSize(10)
                .fontColor(C_FAINT)
            }
            .width('100%')

            Row({ space: 14 }) {
              this.statMetric('ads', '广告', C_GREEN)
              this.statMetric('privacy', '追踪器', C_BLUE)
              this.statMetric('total', '总计', C_TEXT)
            }
            .width('100%')

            Row() {
              Text('已拦截 ' + this.formatNum(this.statsView.totals.blocked))
                .fontSize(10)
                .fontColor(C_DIM)
              Text('  ·  已放行 ' + this.formatNum(this.statsView.totals.allowed))
                .fontSize(10)
                .fontColor(C_DIM)
              Blank()
              Text('节省 ' + this.savedText(this.statsView.totals.blocked))
                .fontSize(10)
                .fontColor(C_GREEN)
            }
            .width('100%')
            .margin({ top: 2 })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }

        ListItem() {
          Row() {
            Text('U')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_GREEN)
              .width(34)
              .height(34)
              .textAlign(TextAlign.Center)
              .backgroundColor(C_ICON_BG)
              .borderRadius(9)
            Column() {
              Text('未知应用')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('鸿蒙版统一归集 · 应用归属不支持')
                .fontSize(10)
                .fontColor(C_FAINT)
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .margin({ left: 10 })

            Column() {
              Text(this.formatNum(this.statsView.totals.blocked) + ' / ' + this.formatNum(this.statsView.totals.total))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('拦截 / 总请求')
                .fontSize(9)
                .fontColor(C_FAINT)
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.End)
            Text('›')
              .fontSize(20)
              .fontColor(C_FAINT)
              .margin({ left: 6 })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
          .onClick(() => {
            this.setTab(3);
          })
        }

        ListItem() {
          Row() {
            this.statsSectionTab('trend', '趋势与构成')
            this.statsSectionTab('orgs', '公司')
            this.statsSectionTab('domains', '域名排行')
          }
          .width('100%')
          .padding({ top: 4 })
        }

        if (this.statsSection === 'trend') {
          ListItem() {
            Column({ space: 8 }) {
              Row() {
                Text('拦截趋势')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_TEXT)
                Blank()
                Text(this.rangeText() + (this.statsRange === '24h' ? ' · 按小时' : ' · 按天'))
                  .fontSize(10)
                  .fontColor(C_DIM)
              }
              .width('100%')

              if (this.statsView.trend.length > 0) {
                Row() {
                  ForEach(this.statsView.trend, (item: TrendPoint, idx: number) => {
                    Column() {
                      Blank()
                      Row()
                        .width(this.statsView.trend.length > 16 ? 4 : 9)
                        .height(this.trendHeight(item.blocked))
                        .borderRadius(3)
                        .backgroundColor(item.blocked > 0 ? C_GREEN : '#2F3B35')
                    }
                    .height(66)
                    .layoutWeight(1)
                    .justifyContent(FlexAlign.End)
                    .alignItems(HorizontalAlign.Center)
                  }, (item: TrendPoint, idx: number) => idx.toString() + '_' + item.total.toString() + '_' + item.blocked.toString())
                }
                .width('100%')
                .height(70)
                .alignItems(VerticalAlign.Bottom)

                Row() {
                  Text(this.trendFirstLabel())
                    .fontSize(9)
                    .fontColor(C_FAINT)
                  Blank()
                  Text('峰值 ' + this.formatNum(this.trendMax()) + ' 次/时段')
                    .fontSize(9)
                    .fontColor(C_FAINT)
                  Blank()
                  Text(this.trendLastLabel())
                    .fontSize(9)
                    .fontColor(C_FAINT)
                }
                .width('100%')
              } else {
                Text('当前范围暂无拦截数据')
                  .fontSize(11)
                  .fontColor(C_FAINT)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 26, bottom: 26 })
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
          }

          ListItem() {
            Column({ space: 8 }) {
              Row() {
                Text('拦截构成')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_TEXT)
                Blank()
                Text('共 ' + this.formatNum(this.statsView.totals.blocked) + ' 次拦截')
                  .fontSize(10)
                  .fontColor(C_DIM)
              }
              .width('100%')

              if (this.statsView.totals.blocked > 0) {
                Row() {
                  this.compositionSegment('ads', C_GREEN)
                  this.compositionSegment('privacy', C_BLUE)
                  this.compositionSegment('security', C_AMBER)
                  this.compositionSegment('annoyances', C_PURPLE)
                  this.compositionSegment('custom', C_ORANGE)
                  this.compositionSegment('other', C_FAINT)
                }
                .width('100%')
                .height(10)
                .borderRadius(5)
                .clip(true)
                .backgroundColor(C_INNER)
              } else {
                Row()
                  .width('100%')
                  .height(10)
                  .borderRadius(5)
                  .backgroundColor(C_INNER)
              }

              this.compositionRow('广告域名', C_GREEN, 'ads')
              this.compositionRow('隐私与追踪', C_BLUE, 'privacy')
              this.compositionRow('安全防护', C_AMBER, 'security')
              this.compositionRow('骚扰拦截', C_PURPLE, 'annoyances')
              this.compositionRow('自定义拦截', C_ORANGE, 'custom')
              this.compositionRow('其他', C_FAINT, 'other')
            }
            .width('100%')
            .padding(12)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
          }
        } else if (this.statsSection === 'orgs') {
          ListItem() {
            Column({ space: 4 }) {
              Row() {
                Text('公司 / 组织')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_TEXT)
                  .layoutWeight(1)
                Text('请求')
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .width(52)
                  .textAlign(TextAlign.End)
                Text('拦截率')
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .width(52)
                  .textAlign(TextAlign.End)
                Text('节省')
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .width(64)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ bottom: 6 })

              if (this.statsView.orgs.length > 0) {
                ForEach(this.statsView.orgs, (item: OrgStatView) => {
                  this.orgRow(item)
                }, (item: OrgStatView) => item.org + '_' + item.total.toString() + '_' + item.blocked.toString() + '_' + item.category)
              } else {
                Text('当前范围暂无公司统计数据')
                  .fontSize(11)
                  .fontColor(C_FAINT)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 26, bottom: 26 })
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
          }
        } else {
          ListItem() {
            Column({ space: 4 }) {
              Row() {
                Text('域名')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_TEXT)
                  .layoutWeight(1)
                Text('请求数')
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .width(44)
                  .textAlign(TextAlign.End)
                Text('拦截')
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .width(38)
                  .textAlign(TextAlign.End)
                Text('节省')
                  .fontSize(10)
                  .fontColor(C_FAINT)
                  .width(62)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ bottom: 6 })

              if (this.statsView.domains.length > 0) {
                ForEach(this.statsView.domains, (item: DomainStatView) => {
                  this.domainRow(item)
                }, (item: DomainStatView) => item.host + '_' + item.total.toString() + '_' + item.blocked.toString())
              } else {
                Text('当前范围暂无域名统计数据')
                  .fontSize(11)
                  .fontColor(C_FAINT)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 26, bottom: 26 })
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor(C_CARD)
            .borderRadius(12)
            .border({ width: 1, color: C_BORDER })
          }
        }

        ListItem() {
          Text('统计按小时 / 按天持久保存；节省流量按每次拦截约 2 KB 估算；公司按域名归属自动归并，鸿蒙版无法识别请求所属应用。')
            .fontSize(10)
            .fontColor(C_FAINT)
            .lineHeight(15)
            .width('100%')
            .padding({ left: 2, bottom: 16 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
    }
  }

  // ---------------------------------------------------------------- 应用页（桌面版极简列表）

  @Builder
  appsPage() {
    List({ space: 10 }) {
      ListItem() {
        Row() {
          Column() {
            Text('应用管理')
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
            Text('鸿蒙版按域名维度统计全部经代理请求，无法识别请求归属应用')
              .fontSize(11)
              .fontColor(C_DIM)
              .margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row() {
            Text('查看日志')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#06130C')
          }
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(C_GREEN)
          .borderRadius(10)
          .margin({ left: 8 })
          .onClick(() => {
            this.setTab(2);
            this.statsSub = 'logs';
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      }
      ListItem() {
        Row() {
          Image($r('app.media.ic_search')).width(16).height(16).fillColor(C_FAINT).margin({ right: 8 })
          TextInput({ text: this.appQuery, placeholder: '搜索应用名称或路径…' })
            .placeholderColor(C_FAINT)
            .fontColor(C_TEXT)
            .fontSize(12)
            .backgroundColor(Color.Transparent)
            .height(30)
            .layoutWeight(1)
            .padding(0)
            .caretColor(C_GREEN)
            .onChange((value: string) => {
              this.appQuery = value;
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(C_CARD)
        .borderRadius(10)
        .border({ width: 1, color: C_BORDER })
      }
      if (this.appQuery.trim().length === 0 || '未知应用'.indexOf(this.appQuery.trim()) >= 0) {
        ListItem() {
          Row() {
            Row() {
              Text('U')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_GREEN)
            }
            .width(38)
            .height(38)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(C_ICON_BG)
            .borderRadius(10)
            Column() {
              Text('未知应用')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('经 sing-box 串联的全部请求 · ' + this.allTotals.blocked.toString() + ' 拦截 / ' + this.allTotals.total.toString() + ' 请求')
                .fontSize(11)
                .fontColor(C_DIM)
                .margin({ top: 2 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .margin({ left: 12 })
            Text('›')
              .fontSize(22)
              .fontColor(C_FAINT)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
          .onClick(() => {
            this.showToast('鸿蒙版无法识别请求所属应用', false);
          })
        }
      }
      ListItem() {
        Column({ space: 4 }) {
          Text('按应用管理为桌面版专属能力')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_DIM)
            .width('100%')
          Text('鸿蒙版无法读取其他应用的联网归属，当前统一显示为“未知应用”；可按域名在“保护”页管理规则。')
            .fontSize(11)
            .fontColor(C_FAINT)
            .lineHeight(17)
            .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Text('查看请求日志')
            .fontSize(14)
            .fontColor(C_GREEN)
          Blank()
          Text('›')
            .fontSize(22)
            .fontColor(C_FAINT)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 13, bottom: 13 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
        .onClick(() => {
          this.currentTab = 2;
          this.statsSub = 'logs';
        })
      }
      ListItem() {
        Text('列表为空？启动保护并让流量经过 sing-box → AdGod 后，这里会出现请求汇总。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  // ---------------------------------------------------------------- 日志页（统计页二级）

  @Builder
  filterChip(id: string, label: string) {
    Row() {
      Text(label)
        .fontSize(11)
        .fontColor(this.logFilter === id ? '#06130C' : C_DIM)
        .fontWeight(this.logFilter === id ? FontWeight.Medium : FontWeight.Normal)
      Text(this.chipCount(id).toString())
        .fontSize(9)
        .fontColor(this.logFilter === id ? '#0A2A18' : C_FAINT)
        .margin({ left: 3 })
    }
    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
    .backgroundColor(this.logFilter === id ? C_GREEN : C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: this.logFilter === id ? C_GREEN : C_BORDER })
    .onClick(() => {
      this.logFilter = id;
    })
  }

  @Builder
  logCard(item: FilterLogEntry) {
    Column({ space: 4 }) {
      Row() {
        Text(actionLabel(item.action))
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor(actionColor(item.action))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .backgroundColor(C_INNER)
          .borderRadius(7)
          .border({ width: 1, color: actionColor(item.action) })
        if (item.category.length > 0) {
          Text(item.category)
            .fontSize(9)
            .fontColor(C_DIM)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(C_INNER)
            .borderRadius(7)
            .margin({ left: 5 })
        }
        Blank()
        Text(item.time)
          .fontSize(9)
          .fontColor(C_FAINT)
      }
      .width('100%')

      Text(item.host.length > 0 ? item.host : '系统消息')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      if (item.rule.length > 0) {
        Text('命中规则 · ' + item.rule)
          .fontSize(10)
          .fontColor(C_AMBER)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row() {
        Text(item.detail)
          .fontSize(10)
          .fontColor(C_DIM)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (item.port > 0) {
          Text(':' + item.port.toString())
            .fontSize(9)
            .fontColor(C_FAINT)
            .margin({ left: 6 })
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(10)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  logsPage() {
    Column() {
      Row() {
        Text('‹ 返回')
          .fontSize(12)
          .fontColor(C_GREEN)
          .padding({ left: 9, right: 10, top: 5, bottom: 5 })
          .backgroundColor(C_CARD)
          .borderRadius(10)
          .border({ width: 1, color: C_BORDER })
          .onClick(() => {
            this.statsSub = '';
          })
        Text('请求日志')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .margin({ left: 10 })
        Blank()
        Text('清空')
          .fontSize(11)
          .fontColor(C_RED)
          .padding({ left: 6, right: 6, top: 5, bottom: 5 })
          .onClick(() => {
            filterProxyService.clearLogs();
            this.refresh();
            this.showToast('日志已清空', false);
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 6 })

      Text('最新请求记录，最多保留 300 条')
        .fontSize(11)
        .fontColor(C_DIM)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 6 })

      Scroll() {
        Row({ space: 6 }) {
          this.filterChip('all', '全部')
          this.filterChip('blocked', '拦截')
          this.filterChip('allowed', '放行')
          this.filterChip('error', '错误')
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .height(36)
      .margin({ bottom: 4 })

      if (this.getFilteredLogs().length === 0) {
        Column() {
          Text('暂无日志')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_DIM)
          Text('启动保护并让 sing-box 流量经过 AdGod 后，这里会实时显示请求记录。')
            .fontSize(11)
            .fontColor(C_FAINT)
            .textAlign(TextAlign.Center)
            .lineHeight(16)
            .margin({ top: 6 })
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 28, bottom: 28 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
        .margin({ left: 16, right: 16 })
      } else {
        List({ space: 8 }) {
          ForEach(this.getFilteredLogs(), (item: FilterLogEntry) => {
            ListItem() {
              this.logCard(item)
            }
            .width('100%')
          }, (item: FilterLogEntry, idx: number) => idx.toString() + '_' + item.time + '_' + item.host)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: 16 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .height('100%')
  }

  // ---------------------------------------------------------------- 设置页（桌面版极简单行卡片）

  @Builder
  settingInfoRow(label: string) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(C_DIM)
      Blank()
      Text(this.infoValue(label))
        .fontSize(12)
        .fontColor(C_TEXT)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
        .constraintSize({ maxWidth: '64%' })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
  }

  @Builder
  unavailableItem(title: string, desc: string) {
    Row() {
      Column() {
        Text(title)
          .fontSize(13)
          .fontColor(C_DIM)
        Text(desc)
          .fontSize(10)
          .fontColor(C_FAINT)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('不支持')
        .fontSize(9)
        .fontColor(C_FAINT)
        .padding({ left: 7, right: 7, top: 3, bottom: 3 })
        .backgroundColor(C_INNER)
        .borderRadius(8)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.unsupportedToast(title);
    })
  }

  @Builder
  settingUnsupportedToggle(title: string, desc: string) {
    Row() {
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_DIM)
        if (desc.length > 0) {
          Text(desc)
            .fontSize(10)
            .fontColor(C_FAINT)
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      this.fakeSwitch(false)
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.unsupportedToast(title);
    })
  }

  @Builder
  settingUnsupportedLink(title: string, desc: string, rightText: string) {
    Row() {
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_DIM)
        if (desc.length > 0) {
          Text(desc)
            .fontSize(10)
            .fontColor(C_FAINT)
            .margin({ top: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text(rightText)
        .fontSize(11)
        .fontColor(C_FAINT)
        .margin({ right: 6 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '34%' })
      Text('›')
        .fontSize(20)
        .fontColor(C_FAINT)
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.unsupportedToast(title);
    })
  }

  @Builder
  legacySettingsPage() {
    List({ space: 10 }) {
      ListItem() {
        this.pageHeader('设置', '管理外观主题、代理参数与诊断工具')
      }

      // 外观主题
      ListItem() {
        Row() {
          Column() {
            Text('外观主题')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('深色模式')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          this.pill('深色绿', C_GREEN)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }

      // 界面语言（桌面版专属）
      ListItem() {
        this.settingUnsupportedLink('界面语言', '鸿蒙版当前仅支持简体中文', '简体中文')
      }

      // 桌面版启动与托盘行为（可点击，提示不支持）
      ListItem() {
        this.settingUnsupportedToggle('开机自启动 AdGod', '')
      }
      ListItem() {
        this.settingUnsupportedToggle('点击关闭按钮时最小化到系统托盘', '')
      }
      ListItem() {
        this.settingUnsupportedToggle('启动时最小化到托盘', '')
      }
      ListItem() {
        this.settingUnsupportedLink('后台自动更新过滤规则', '按周期在后台静默检查并更新已启用的订阅规则列表', '每 12 小时')
      }
      ListItem() {
        this.settingUnsupportedLink('重新运行配置向导', '重新打开首次配置向导，快速调整防护规则', '重新运行')
      }

      // 本地监听端口
      ListItem() {
        Row() {
          Column() {
            Text('本地监听端口')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('1024 - 65535')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          TextInput({ text: this.editPort, placeholder: '8888' })
            .placeholderColor(C_FAINT)
            .fontColor(C_TEXT)
            .fontSize(13)
            .backgroundColor(C_INNER)
            .borderRadius(9)
            .height(38)
            .width(96)
            .textAlign(TextAlign.Center)
            .caretColor(C_GREEN)
            .type(InputType.Number)
            .onChange((value: string) => {
              this.editPort = value;
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 10, bottom: 10 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }

      // 上游代理开关
      ListItem() {
        Row() {
          Column() {
            Text('上游代理（sing-box 回环入站）')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('关闭后直连目标站点，不经过 sing-box')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.editUpEnabled })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              this.editUpEnabled = isOn;
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }

      if (this.editUpEnabled) {
        ListItem() {
          Row() {
            Text('上游主机')
              .fontSize(13)
              .fontColor(C_DIM)
              .layoutWeight(1)
            TextInput({ text: this.editUpHost, placeholder: '127.0.0.1' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(13)
              .backgroundColor(C_INNER)
              .borderRadius(9)
              .height(38)
              .width(150)
              .textAlign(TextAlign.Center)
              .caretColor(C_GREEN)
              .onChange((value: string) => {
                this.editUpHost = value;
              })
          }
          .width('100%')
          .padding({ left: 14, right: 12, top: 10, bottom: 10 })
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
        ListItem() {
          Row() {
            Text('上游端口')
              .fontSize(13)
              .fontColor(C_DIM)
              .layoutWeight(1)
            TextInput({ text: this.editUpPort, placeholder: '7890' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(13)
              .backgroundColor(C_INNER)
              .borderRadius(9)
              .height(38)
              .width(96)
              .textAlign(TextAlign.Center)
              .caretColor(C_GREEN)
              .type(InputType.Number)
              .onChange((value: string) => {
                this.editUpPort = value;
              })
          }
          .width('100%')
          .padding({ left: 14, right: 12, top: 10, bottom: 10 })
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
      }

      ListItem() {
        Button(this.busy ? '正在应用…' : '保存并应用')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#06130C')
          .backgroundColor(C_GREEN)
          .width('100%')
          .height(44)
          .borderRadius(12)
          .enabled(!this.busy)
          .onClick(() => {
            this.applySettings();
          })
      }

      ListItem() {
        Text('修改端口或上游会重启本地过滤代理；请确认 sing-box 串联配置中的 AdGod 出站端口与此一致。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 4 })
      }

      ListItem() {
        Text('关于 AdGod 鸿蒙版')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .width('100%')
          .padding({ top: 6, left: 2 })
      }
      ListItem() {
        this.settingInfoRow('版本')
      }
      ListItem() {
        this.settingInfoRow('运行模式')
      }
      ListItem() {
        this.settingInfoRow('规则总数')
      }
      ListItem() {
        this.settingInfoRow('规则来源')
      }

      ListItem() {
        Text('桌面版专属功能')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .width('100%')
          .padding({ top: 6, left: 2 })
      }
      ListItem() {
        this.unavailableItem('DNS 保护', '独立 53 端口 DNS 接管与加密 DNS')
      }
      ListItem() {
        this.unavailableItem('HTTPS 过滤', 'MITM 根证书、HTTPS 内容级过滤')
      }
      ListItem() {
        this.unavailableItem('扩展脚本', '用户脚本注入与扩展管理')
      }
      ListItem() {
        this.unavailableItem('浏览器扩展', '桌面浏览器配套扩展与弹窗拦截')
      }
      ListItem() {
        this.unavailableItem('检查更新', '内置在线更新通道')
      }
      ListItem() {
        Text('以上能力依赖 Windows 系统的 WinDivert、系统代理、根证书或浏览器扩展机制，鸿蒙版当前无法照搬。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 20 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  // ---------------------------------------------------------------- 设置页（桌面版三标签）

  @Builder
  settingsTabItem(id: string, label: string) {
    Column() {
      Text(label)
        .fontSize(13)
        .fontWeight(this.settingsTab === id ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.settingsTab === id ? C_TEXT : C_DIM)
      Row()
        .width(56)
        .height(2)
        .backgroundColor(this.settingsTab === id ? C_GREEN : 'transparent')
        .margin({ top: 5 })
    }
    .margin({ right: 16 })
    .onClick(() => {
      this.settingsTab = id;
    })
  }

  @Builder
  settingToggleVisual(title: string, desc: string, on: boolean) {
    Row() {
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        if (desc.length > 0) {
          Text(desc)
            .fontSize(10)
            .fontColor(C_DIM)
            .margin({ top: 3 })
            .lineHeight(15)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Row() {
        this.fakeSwitch(on)
      }
      .margin({ left: 10 })
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      this.unsupportedToast(title);
    })
  }

  @Builder
  settingsAppList() {
    List({ space: 10 }) {
      ListItem() {
        Row() {
          Column() {
            Text('外观主题')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text(this.themeMode === 'light' ? '当前为浅色模式' : '当前为深色模式')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Row() {
            Text('深色')
              .fontSize(9)
              .fontColor(this.themeMode === 'dark' ? C_TEXT : C_DIM)
              .padding({ left: 7, right: 7, top: 5, bottom: 5 })
              .backgroundColor(this.themeMode === 'dark' ? C_INNER : 'transparent')
              .borderRadius(6)
              .onClick(() => {
                this.setTheme('dark');
              })
            Text('浅色')
              .fontSize(9)
              .fontColor(this.themeMode === 'light' ? C_TEXT : C_DIM)
              .padding({ left: 7, right: 7, top: 5, bottom: 5 })
              .backgroundColor(this.themeMode === 'light' ? C_INNER : 'transparent')
              .borderRadius(6)
              .onClick(() => {
                this.setTheme('light');
              })
          }
          .padding(3)
          .backgroundColor(C_BG)
          .borderRadius(8)
          .border({ width: 1, color: C_BORDER })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 11, bottom: 11 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Text('界面语言')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .layoutWeight(1)
          Row() {
            Text('简体中文')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(C_INNER)
              .borderRadius(6)
              .border({ width: 1, color: C_BORDER })
          }
          .padding(3)
          .backgroundColor(C_BG)
          .borderRadius(8)
          .border({ width: 1, color: C_BORDER })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 11, bottom: 11 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('启动 App 后自动开启保护')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('打开 AdGod 后自动恢复本地过滤代理')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(15)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.autoStart })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .margin({ left: 10 })
            .onChange((isOn: boolean) => {
              this.autoStart = isOn;
              adRuleStore.setAutoStartProtect(isOn);
              this.showToast(isOn ? '已开启启动后自动保护' : '已关闭启动后自动保护', false);
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('后台保持代理运行')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('开启保护时申请长时任务保活，切到后台仍可继续过滤')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(15)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.bgKeepAlive })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .margin({ left: 10 })
            .onChange((isOn: boolean) => {
              this.setBgKeepAlive(isOn);
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('后台自动更新过滤规则')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('按周期在后台静默检查并更新已启用的订阅规则列表')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(15)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text(this.autoUpdateHours === 0 ? '已关闭' : '每 ' + this.autoUpdateHours.toString() + ' 小时 ∨')
            .fontSize(11)
            .fontColor(this.autoUpdateHours > 0 ? C_GREEN : C_DIM)
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .backgroundColor(C_BG)
            .borderRadius(8)
            .border({ width: 1, color: C_BORDER })
            .margin({ left: 8 })
            .onClick(() => {
              this.toggleAutoUpdate();
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('重新运行配置向导')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('重新打开首次配置向导以快速调整证书、防护规则、网络接管与浏览器扩展')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(15)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('↻ 重新运行配置向导')
            .fontSize(10)
            .fontColor(C_TEXT)
            .padding({ left: 9, right: 9, top: 6, bottom: 6 })
            .backgroundColor(C_BG)
            .borderRadius(8)
            .border({ width: 1, color: C_BORDER })
            .margin({ left: 8 })
            .onClick(() => {
              this.wizardModal = true;
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Text('深色/浅色主题、启动自动开启保护、后台保活、周期规则更新与配置向导均为真实可用设置；界面语言当前仅提供简体中文。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  settingsNetworkList() {
    List({ space: 10 }) {
      ListItem() {
        Column({ space: 8 }) {
          Row() {
            Row() {
              Image($r('app.media.ic_lock')).width(18).height(18).fillColor(C_GREEN)
            }
            .width(34)
            .height(34)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(C_ICON_BG)
            .borderRadius(9)
            Column() {
              Text('HTTPS 过滤方式：SNI 域名级')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('通过 TLS ClientHello 的 SNI 与 Host 识别域名，无需安装根证书、不解密 HTTPS 内容')
                .fontSize(10)
                .fontColor(C_DIM)
                .margin({ top: 2 })
                .lineHeight(14)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .margin({ left: 10 })
          }
          .width('100%')

          Text('鸿蒙版不生成、不导出、不信任根证书；所有 HTTPS 域名拦截均在域名层完成，兼容银行、支付与证书锁定应用。')
            .fontSize(9)
            .fontColor(C_FAINT)
            .width('100%')
            .lineHeight(14)

          Row({ space: 8 }) {
            Text('复制原理说明')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 9, right: 9, top: 6, bottom: 6 })
              .backgroundColor(C_BG)
              .borderRadius(8)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.copyToClipboard('AdGod 鸿蒙版使用 sing-box TUN + 本地 HTTP 过滤代理：HTTPS 通过 SNI/Host 做域名级拦截，不安装根证书、不解密流量、不注入页面脚本。', 'HTTPS 域名级过滤原理');
              })
            Text('测试浏览安全')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 9, right: 9, top: 6, bottom: 6 })
              .backgroundColor(C_BG)
              .borderRadius(8)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.setTab(1);
                this.protectSub = 'security';
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('启用 HTTPS 域名级过滤')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('由保护总开关控制：开启保护后对 HTTPS 通过 SNI 做域名级拦截，不需要根证书')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(15)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.snap.running })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .margin({ left: 10 })
            .onChange((isOn: boolean) => {
              if (isOn !== this.snap.running && !this.busy) {
                this.toggleProtect();
              }
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('自动放行银行 / 支付 / 登录高敏域名')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('自动放行银行、支付宝、微信支付、Apple、Microsoft 账号与更新、Steam、GitHub 等高敏域名')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 3 })
              .lineHeight(15)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.safeExclude })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .margin({ left: 10 })
            .onChange((isOn: boolean) => {
              this.safeExclude = isOn;
              adRuleStore.setSafeExclude(isOn);
              this.refresh();
              this.showToast(isOn ? '已开启高敏域名自动放行' : '已关闭高敏域名自动放行', false);
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Column({ space: 10 }) {
          Row() {
            Text('⚙')
              .fontSize(15)
              .fontColor(C_DIM)
              .width(30)
              .height(30)
              .textAlign(TextAlign.Center)
              .backgroundColor(C_INNER)
              .borderRadius(8)
            Column() {
              Text('代理软件防冲突（自动串联）')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('当前直连（鸿蒙版仅通过下方上游代理与 sing-box 串联）')
                .fontSize(10)
                .fontColor(C_DIM)
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .margin({ left: 10 })
            Text('↻ 重新检测')
              .fontSize(10)
              .fontColor(C_DIM)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .backgroundColor(C_INNER)
              .borderRadius(8)
              .onClick(() => {
                this.probeUpstream();
              })
          }
          .width('100%')

          Row() {
            Column() {
              Text('启用上游代理串联（sing-box）')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_TEXT)
              Text('开启后转发到下方上游主机和端口；关闭后直连目标站点')
                .fontSize(10)
                .fontColor(C_DIM)
                .margin({ top: 2 })
                .lineHeight(14)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.editUpEnabled })
              .selectedColor(C_GREEN)
              .scale({ x: 0.9, y: 0.9 })
              .margin({ left: 8 })
              .onChange((isOn: boolean) => {
                this.editUpEnabled = isOn;
              })
          }
          .width('100%')

          Row({ space: 6 }) {
            Text('恢复默认上游 127.0.0.1:7890')
              .fontSize(9)
              .fontColor(C_DIM)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 8, right: 8, top: 8, bottom: 8 })
              .backgroundColor(C_BG)
              .borderRadius(7)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.editUpEnabled = true;
                this.editUpHost = '127.0.0.1';
                this.editUpPort = '7890';
                this.showToast('已恢复默认上游，点击“保存更改”生效', false);
              })
            Text('保存更改')
              .fontSize(10)
              .fontColor(C_GREEN)
              .padding({ left: 7, right: 7, top: 6, bottom: 6 })
              .backgroundColor(C_GREEN_DARK)
              .borderRadius(7)
              .onClick(() => {
                this.applySettings();
              })
            Text('⌁ 测试连通性')
              .fontSize(10)
              .fontColor(C_DIM)
              .padding({ left: 6, right: 6, top: 6, bottom: 6 })
              .backgroundColor(C_INNER)
              .borderRadius(7)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.probeUpstream();
              })
          }
          .width('100%')

          Text(this.probeText)
            .fontSize(10)
            .fontColor(this.probeText.startsWith('上游可达') ? C_GREEN : (this.probeText.startsWith('上游不可达') ? C_RED : C_DIM))
            .lineHeight(15)
            .width('100%')

          Text('鸿蒙版由 sing-box TUN 接管应用流量，再由 AdGod 按域名过滤后回注 sing-box；无需 Windows 系统代理、WinDivert 或额外 DoH 同步设置。')
            .fontSize(10)
            .fontColor(C_FAINT)
            .lineHeight(15)
            .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Column({ space: 8 }) {
          Row() {
            Text('流量接管方式')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
              .layoutWeight(1)
            Text('sing-box TUN（系统 VPN）')
              .fontSize(9)
              .fontColor(C_GREEN)
              .padding({ left: 7, right: 7, top: 5, bottom: 5 })
              .backgroundColor(C_ICON_BG)
              .borderRadius(6)
          }
          .width('100%')

          Text('鸿蒙版通过系统 VPN 的 sing-box TUN 接管全部应用流量，AdGod 作为 HTTP 过滤出口按域名拦截，无需 Windows 系统代理、驱动或提权。')
            .fontSize(10)
            .fontColor(C_DIM)
            .lineHeight(15)
            .width('100%')

          Row({ space: 8 }) {
            Text('复制串联配置')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 9, right: 9, top: 6, bottom: 6 })
              .backgroundColor(C_BG)
              .borderRadius(8)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.copyToClipboard('sing-box: tun-in -> AdGod http outbound 127.0.0.1:' + this.editPort + ' -> AdGod 域名过滤 -> sing-box mixed-in 127.0.0.1:' + this.editUpPort + ' -> 上游节点', 'AdGod 串联配置');
              })
            Text('打开配置向导')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 9, right: 9, top: 6, bottom: 6 })
              .backgroundColor(C_BG)
              .borderRadius(8)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.wizardModal = true;
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Row() {
          Column() {
            Text('本地代理监听端口')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('当前代理: 127.0.0.1:' + this.editPort)
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          TextInput({ text: this.editPort, placeholder: '8888' })
            .placeholderColor(C_FAINT)
            .fontColor(C_TEXT)
            .fontSize(12)
            .backgroundColor(C_INNER)
            .borderRadius(8)
            .height(34)
            .width(64)
            .textAlign(TextAlign.Center)
            .caretColor(C_GREEN)
            .type(InputType.Number)
            .onChange((value: string) => {
              this.editPort = value;
            })
          Text('保存更改')
            .fontSize(10)
            .fontColor(C_GREEN)
            .padding({ left: 8, right: 8, top: 7, bottom: 7 })
            .backgroundColor(C_GREEN_DARK)
            .borderRadius(8)
            .margin({ left: 6 })
            .onClick(() => {
              this.applySettings();
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 11, bottom: 11 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Column({ space: 8 }) {
          Text('HTTPS 排除与放行域名')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .width('100%')
          Text('这些域名将跳过全部过滤规则直接放行（与自定义放行共用列表，支持子域后缀匹配）')
            .fontSize(10)
            .fontColor(C_DIM)
            .lineHeight(15)
            .width('100%')
          if (this.httpsExcludeDomains().length === 0) {
            Text('当前没有排除域名')
              .fontSize(10)
              .fontColor(C_FAINT)
              .width('100%')
          } else {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.httpsExcludeDomains(), (d: string) => {
                Text(d + ' ×')
                  .fontSize(10)
                  .fontColor(C_ORANGE)
                  .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                  .backgroundColor(C_INNER)
                  .borderRadius(7)
                  .margin({ right: 5, bottom: 5 })
                  .onClick(() => {
                    this.removeExcludeDomain(d);
                  })
              }, (d: string) => d)
            }
            .width('100%')
          }
          Row({ space: 6 }) {
            TextInput({ text: this.newExcludeDomain, placeholder: '如 bank.example.com' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(10)
              .backgroundColor(C_BG)
              .borderRadius(7)
              .height(34)
              .layoutWeight(1)
              .padding({ left: 8, right: 8 })
              .caretColor(C_GREEN)
              .onChange((value: string) => {
                this.newExcludeDomain = value;
              })
            Text('＋ 添加')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 9, right: 9, top: 9, bottom: 9 })
              .backgroundColor(C_INNER)
              .borderRadius(7)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.addExcludeDomain();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Column({ space: 6 }) {
          Row() {
            Text('证书锁定 / 强制透传域名 (' + this.pinnedList.length.toString() + ')')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
              .layoutWeight(1)
            Text('清空列表')
              .fontSize(9)
              .fontColor(C_DIM)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .backgroundColor(C_INNER)
              .borderRadius(7)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                adRuleStore.clearPinnedAllow();
                this.refresh();
                this.showToast('已清空强制透传域名', false);
              })
          }
          .width('100%')
          if (this.pinnedList.length === 0) {
            Text('当前没有强制透传域名；添加后该域名及子域始终放行，不参与拦截')
              .fontSize(10)
              .fontColor(C_FAINT)
              .lineHeight(15)
              .width('100%')
          } else {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.pinnedList, (d: string) => {
                Text(d + ' ×')
                  .fontSize(10)
                  .fontColor(C_GREEN)
                  .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                  .backgroundColor(C_INNER)
                  .borderRadius(7)
                  .margin({ right: 5, bottom: 5 })
                  .onClick(() => {
                    adRuleStore.removePinnedAllow(d);
                    this.refresh();
                    this.showToast('已移除强制透传域名 ' + d, false);
                  })
              }, (d: string) => d)
            }
            .width('100%')
          }
          Row({ space: 6 }) {
            TextInput({ text: this.newPinned, placeholder: '如 clients2.google.com' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(10)
              .backgroundColor(C_BG)
              .borderRadius(7)
              .height(34)
              .layoutWeight(1)
              .padding({ left: 8, right: 8 })
              .caretColor(C_GREEN)
              .onChange((value: string) => {
                this.newPinned = value;
              })
            Text('＋ 添加')
              .fontSize(10)
              .fontColor(C_TEXT)
              .padding({ left: 9, right: 9, top: 9, bottom: 9 })
              .backgroundColor(C_INNER)
              .borderRadius(7)
              .border({ width: 1, color: C_BORDER })
              .onClick(() => {
                this.addPinnedDomain();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      ListItem() {
        Text('鸿蒙版实际串联设置（sing-box）')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .width('100%')
          .padding({ top: 4, left: 2 })
      }
      ListItem() {
        Row() {
          Column() {
            Text('上游代理（sing-box 回环入站）')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
            Text('关闭后直连目标站点，不经过 sing-box')
              .fontSize(10)
              .fontColor(C_DIM)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.editUpEnabled })
            .selectedColor(C_GREEN)
            .scale({ x: 0.9, y: 0.9 })
            .onChange((isOn: boolean) => {
              this.editUpEnabled = isOn;
            })
        }
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .backgroundColor(C_CARD)
        .borderRadius(12)
        .border({ width: 1, color: C_BORDER })
      }
      if (this.editUpEnabled) {
        ListItem() {
          Row() {
            Text('上游主机')
              .fontSize(13)
              .fontColor(C_DIM)
              .layoutWeight(1)
            TextInput({ text: this.editUpHost, placeholder: '127.0.0.1' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(13)
              .backgroundColor(C_INNER)
              .borderRadius(9)
              .height(38)
              .width(150)
              .textAlign(TextAlign.Center)
              .caretColor(C_GREEN)
              .onChange((value: string) => {
                this.editUpHost = value;
              })
          }
          .width('100%')
          .padding({ left: 14, right: 12, top: 10, bottom: 10 })
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
        ListItem() {
          Row() {
            Text('上游端口')
              .fontSize(13)
              .fontColor(C_DIM)
              .layoutWeight(1)
            TextInput({ text: this.editUpPort, placeholder: '7890' })
              .placeholderColor(C_FAINT)
              .fontColor(C_TEXT)
              .fontSize(13)
              .backgroundColor(C_INNER)
              .borderRadius(9)
              .height(38)
              .width(96)
              .textAlign(TextAlign.Center)
              .caretColor(C_GREEN)
              .type(InputType.Number)
              .onChange((value: string) => {
                this.editUpPort = value;
              })
          }
          .width('100%')
          .padding({ left: 14, right: 12, top: 10, bottom: 10 })
          .backgroundColor(C_CARD)
          .borderRadius(12)
          .border({ width: 1, color: C_BORDER })
        }
      }
      ListItem() {
        Button(this.busy ? '正在应用…' : '保存并应用')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#06130C')
          .backgroundColor(C_GREEN)
          .width('100%')
          .height(44)
          .borderRadius(12)
          .enabled(!this.busy)
          .onClick(() => {
            this.applySettings();
          })
      }
      ListItem() {
        Text('修改端口或上游会重启本地过滤代理；请确认 sing-box 串联配置中的 AdGod 出站端口与此一致。HTTPS 仅做 SNI 域名级过滤，无需根证书与 MITM。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 16 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  aboutFeatureItem(title: string, desc: string, target: string, actionLabel: string) {
    Row() {
      Column() {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text(desc)
          .fontSize(10)
          .fontColor(C_DIM)
          .margin({ top: 3 })
          .lineHeight(15)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text(actionLabel)
        .fontSize(10)
        .fontColor(C_GREEN)
        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
        .backgroundColor(C_ICON_BG)
        .borderRadius(7)
        .margin({ left: 10 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(C_CARD)
    .borderRadius(12)
    .border({ width: 1, color: C_BORDER })
    .onClick(() => {
      if (target === 'dns') {
        this.setTab(1);
        this.protectSub = 'dns';
      } else if (target === 'https') {
        this.setTab(4);
        this.settingsTab = 'network';
      } else if (target === 'subs') {
        this.setTab(1);
        this.protectSub = 'ads';
      } else if (target === 'ext') {
        this.setTab(3);
        this.extModal = true;
      } else if (target === 'update') {
        this.refreshAllSubs();
        this.updateThreatLibrary();
      } else if (target === 'help') {
        this.helpModal = true;
      } else if (target === 'diag') {
        this.copyToClipboard('AdGod Harmony 1.0.0 | 保护:' + (this.snap.running ? '运行中' : '已停止') + ' | 规则:' + this.totalRules.toString() + ' | 监听:127.0.0.1:' + this.editPort + ' | 上游:127.0.0.1:' + this.editUpPort + ' | 累计请求:' + this.allTotals.total.toString(), '诊断信息');
      }
    })
  }

  @Builder
  helpModalView() {
    Column() {
      Column({ space: 10 }) {
        Row() {
          Text('AdGod 鸿蒙版使用帮助')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .layoutWeight(1)
          Text('关闭')
            .fontSize(12)
            .fontColor(C_GREEN)
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .onClick(() => {
              this.helpModal = false;
            })
        }
        .width('100%')

        Text('1. 在 sing-box 中启用 VPN，并让 tun-in 的出站指向 AdGod 的 HTTP 出站（127.0.0.1:' + this.editPort + '）。')
          .fontSize(12)
          .fontColor(C_TEXT)
          .lineHeight(18)
          .width('100%')
        Text('2. AdGod 过滤后将请求转发到上游 sing-box 的混合入站（127.0.0.1:' + this.editUpPort + '），再由节点出站。')
          .fontSize(12)
          .fontColor(C_TEXT)
          .lineHeight(18)
          .width('100%')
        Text('3. 在“保护”页开启广告拦截、跟踪保护、浏览安全等开关；在“设置 → 网络与 HTTPS”可测试上游与 DoH 连通性。')
          .fontSize(12)
          .fontColor(C_TEXT)
          .lineHeight(18)
          .width('100%')
        Text('4. HTTPS 仅做 SNI/Host 域名级拦截，不安装根证书、不解密内容；跟踪保护中的明文改写仅对 HTTP 生效。')
          .fontSize(12)
          .fontColor(C_DIM)
          .lineHeight(18)
          .width('100%')

        Text('复制诊断信息')
          .fontSize(12)
          .fontColor(C_TEXT)
          .textAlign(TextAlign.Center)
          .padding({ top: 9, bottom: 9 })
          .width('100%')
          .backgroundColor(C_BG)
          .borderRadius(9)
          .border({ width: 1, color: C_BORDER })
          .onClick(() => {
            this.copyToClipboard('AdGod Harmony 1.0.0 | 保护:' + (this.snap.running ? '运行中' : '已停止') + ' | 规则:' + this.totalRules.toString() + ' | 监听:127.0.0.1:' + this.editPort + ' | 上游:127.0.0.1:' + this.editUpPort + ' | 累计请求:' + this.allTotals.total.toString(), '诊断信息');
          })
      }
      .width('92%')
      .padding(16)
      .backgroundColor(C_CARD)
      .borderRadius(14)
      .border({ width: 1, color: C_BORDER })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#99000000')
  }

  @Builder
  settingsAboutList() {
    List({ space: 10 }) {
      ListItem() {
        Text('支持')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .width('100%')
          .padding({ top: 2, left: 2 })
      }
      ListItem() {
        this.aboutFeatureItem('检查规则与威胁库更新', '立即更新已启用的广告规则订阅，并拉取最新 OpenPhish 威胁库', 'update', '执行')
      }
      ListItem() {
        this.aboutFeatureItem('使用帮助', '查看鸿蒙版串联步骤、过滤原理与诊断信息', 'help', '打开')
      }
      ListItem() {
        this.aboutFeatureItem('复制诊断信息', '复制当前保护状态、规则数量、端口与请求统计，便于问题反馈', 'diag', '复制')
      }
      ListItem() {
        Text('关于 AdGod 鸿蒙版')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .width('100%')
          .padding({ top: 6, left: 2 })
      }
      ListItem() {
        this.settingInfoRow('版本')
      }
      ListItem() {
        this.settingInfoRow('运行模式')
      }
      ListItem() {
        this.settingInfoRow('规则总数')
      }
      ListItem() {
        this.settingInfoRow('规则来源')
      }
      ListItem() {
        Text('鸿蒙版已替代的桌面能力')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .width('100%')
          .padding({ top: 6, left: 2 })
      }
      ListItem() {
        this.aboutFeatureItem('DNS 保护 → DNS 安全检测', 'DoH 加密解析连通性与延迟测试，支持阿里、腾讯、Cloudflare 与自定义 DoH', 'dns', '查看')
      }
      ListItem() {
        this.aboutFeatureItem('HTTPS 过滤 → SNI 域名级过滤', '无需根证书与 MITM，直接通过 TLS SNI / Host 做域名级拦截', 'https', '查看')
      }
      ListItem() {
        this.aboutFeatureItem('扩展脚本 → 在线规则订阅', '支持 hosts / AdGuard / EasyList / OpenPhish 文本源，解析为域名规则', 'subs', '查看')
      }
      ListItem() {
        this.aboutFeatureItem('浏览器扩展 → 手机端本地代理', '手机端由本地过滤代理直接接管，扩展加载步骤可复制到电脑联动使用', 'ext', '查看')
      }
      ListItem() {
        Text('以上能力均已按鸿蒙系统机制重新实现；需要真机 TUN、系统 VPN 授权或第三方 sing-box 配合的部分由系统能力边界决定。')
          .fontSize(10)
          .fontColor(C_FAINT)
          .lineHeight(15)
          .width('100%')
          .padding({ left: 2, bottom: 20 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
  }

  @Builder
  settingsPage() {
    Column() {
      this.pageHeader('设置', '管理外观主题、代理参数与诊断工具')
      Row() {
        this.settingsTabItem('app', '应用设置')
        this.settingsTabItem('network', '网络与 HTTPS')
        this.settingsTabItem('about', '支持与关于')
        Blank()
      }
      .width('100%')
      .padding({ left: 18, right: 16, bottom: 8 })
      if (this.settingsTab === 'app') {
        this.settingsAppList()
      } else if (this.settingsTab === 'network') {
        this.settingsNetworkList()
      } else {
        this.settingsAboutList()
      }
    }
    .width('100%')
    .layoutWeight(1)
    .height('100%')
  }

  // ---------------------------------------------------------------- 底部导航

  @Builder
  navItem(index: number, label: string, icon: Resource) {
    Column() {
      Image(icon)
        .width(22)
        .height(22)
        .fillColor(this.currentTab === index ? C_GREEN : '#6C8577')
      Text(label)
        .fontSize(10)
        .fontColor(this.currentTab === index ? C_GREEN : '#6C8577')
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Normal)
        .margin({ top: 2 })
      Row()
        .width(18)
        .height(3)
        .borderRadius(2)
        .backgroundColor(this.currentTab === index ? C_GREEN : C_NAV)
        .margin({ top: 4 })
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.setTab(index);
    })
  }

  @Builder
  bottomNav() {
    Row() {
      this.navItem(0, '首页', $r('app.media.ic_home'))
      this.navItem(1, '保护', $r('app.media.ic_shield'))
      this.navItem(2, '统计', $r('app.media.ic_chart'))
      this.navItem(3, '应用', $r('app.media.ic_grid'))
      this.navItem(4, '设置', $r('app.media.ic_sliders'))
    }
    .width('100%')
    .height(66 + this.bottomInset)
    .padding({ left: 6, right: 6, bottom: this.bottomInset })
    .backgroundColor(C_NAV)
    .border({ width: { top: 1 }, color: C_BORDER })
  }

  @Builder
  mainRoot() {
    Column() {
      if (this.currentTab === 0) {
        this.homePage()
      } else if (this.currentTab === 1) {
        this.protectPage()
      } else if (this.currentTab === 2) {
        this.statsPage()
      } else if (this.currentTab === 3) {
        this.appsPage()
      } else {
        this.settingsPage()
      }
      this.bottomNav()
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topInset })
    .backgroundColor(C_BG)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.themeMode === 'light') {
        this.mainRoot()
      } else {
        this.mainRoot()
      }

      if (this.extModal) {
        this.extensionModal()
      }

      if (this.wizardModal) {
        this.wizardModalView()
      }

      if (this.helpModal) {
        this.helpModalView()
      }

      if (this.secPreview) {
        this.securityPreviewModal()
      }

      if (this.subModal) {
        this.subscriptionModal()
      }

      if (this.toast.length > 0) {
        Text(this.toast)
          .fontSize(12)
          .fontColor(this.toastIsError ? '#FFD9D9' : '#D9FBE7')
          .textAlign(TextAlign.Center)
          .lineHeight(17)
          .width('88%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor(this.toastIsError ? '#4A2023' : '#173D29')
          .borderRadius(12)
          .border({ width: 1, color: this.toastIsError ? '#7A3438' : '#2E6B4B' })
          .margin({ bottom: 82 + this.bottomInset })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}