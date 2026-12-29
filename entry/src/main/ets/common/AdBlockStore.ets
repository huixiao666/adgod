import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { preferences } from '@kit.ArkData';
import { http } from '@kit.NetworkKit';

/** rawfile/adgod_rules.json 的结构 */
export interface RawRuleFile {
  version: number;
  generatedFrom: string;
  ads: string[];
  privacy: string[];
  security: string[];
  annoyances: string[];
}

/** 单次域名判定结果 */
export class BlockDecision {
  blocked: boolean = false;
  category: string = '';
  rule: string = '';
}

/** 规则分类展示信息 */
export class CategoryInfo {
  id: string = '';
  label: string = '';
  count: number = 0;
  enabled: boolean = true;

  constructor(id: string, label: string, count: number, enabled: boolean) {
    this.id = id;
    this.label = label;
    this.count = count;
    this.enabled = enabled;
  }
}

/** 用户自定义规则订阅 */
export class UserSubscription {
  id: string = '';
  name: string = '';
  url: string = '';
  enabled: boolean = true;
  domains: string[] = [];
}

const STORE_NAME: string = 'adgod_settings_v1';
const KEY_CATS: string = 'category_enabled';
const KEY_CUSTOM_BLOCK: string = 'custom_block';
const KEY_CUSTOM_ALLOW: string = 'custom_allow';
const KEY_EXTRA_SECURITY: string = 'extra_security';
const KEY_USER_SUBS: string = 'user_subs';
const KEY_PINNED_ALLOW: string = 'pinned_allow';
const KEY_AUTO_UPDATE_HOURS: string = 'auto_update_hours';
const KEY_LAST_UPDATE_MS: string = 'last_rule_update_ms';
const KEY_AUTO_START: string = 'auto_start_protect';
const KEY_THEME: string = 'ui_theme';
const KEY_BG_KEEPALIVE: string = 'bg_keepalive';
const KEY_SAFE_EXCLUDE: string = 'safe_exclude';
const SAFE_DOMAINS: string[] = [
  'icbc.com.cn', 'ccb.com', 'abchina.com', 'boc.cn', 'bankcomm.com', 'cmbchina.com',
  'alipay.com', 'wechat.com', 'tenpay.com', 'apple.com', 'icloud.com', 'microsoft.com',
  'windowsupdate.com', 'google.com', 'steampowered.com', 'discord.com', 'github.com'
];
const THREAT_URL: string = 'https://openphish.com/feed.txt';
const MAX_EXTRA_THREATS: number = 5000;

const CATEGORY_ORDER: string[] = ['security', 'privacy', 'ads', 'annoyances'];
const CATEGORY_LABELS: string[] = ['安全防护', '隐私与追踪', '广告域名', '骚扰拦截'];
// 判定顺序：安全 > 广告 > 隐私 > 骚扰；广告域名优先于其父域的追踪规则，保证统计中的“广告/追踪器”分类符合桌面版口径
const CHECK_ORDER: string[] = ['security', 'ads', 'privacy', 'annoyances'];

function labelOfCategory(id: string): string {
  for (let i = 0; i < CATEGORY_ORDER.length; i++) {
    if (CATEGORY_ORDER[i] === id) {
      return CATEGORY_LABELS[i];
    }
  }
  return id;
}

/** 把用户输入或 AdGuard 规则行归一化为纯域名；非法返回空串 */
export function normalizeDomain(raw: string): string {
  let d: string = raw.trim().toLowerCase();
  if (d.startsWith('||')) {
    d = d.substring(2);
  }
  if (d.endsWith('^')) {
    d = d.substring(0, d.length - 1);
  }
  const slash: number = d.indexOf('/');
  if (slash >= 0) {
    d = d.substring(0, slash);
  }
  if (d.endsWith('.')) {
    d = d.substring(0, d.length - 1);
  }
  if (d.length === 0 || d.length > 253) {
    return '';
  }
  const re: RegExp = /^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$/;
  if (!re.test(d)) {
    return '';
  }
  if (d.indexOf('.') <= 0) {
    return '';
  }
  return d;
}

/**
 * AdGod 规则仓库：内置分类规则（编译自桌面版内置规则）、分类开关、自定义拦截/放行域名。
 * 全部数据常驻内存，规则匹配为后缀哈希查找（O(标签数)）。
 */
export class AdRuleStore {
  private ready: boolean = false;
  private prefs: preferences.Preferences | null = null;
  private ruleSets: Map<string, Set<string>> = new Map<string, Set<string>>();
  private enabledMap: Map<string, boolean> = new Map<string, boolean>();
  private customBlock: Set<string> = new Set<string>();
  private customAllow: Set<string> = new Set<string>();
  private extraSecurity: Set<string> = new Set<string>();
  private userSubs: UserSubscription[] = [];
  private pinnedAllow: Set<string> = new Set<string>();
  private autoUpdateHours: number = 0;
  private lastUpdateMs: number = 0;
  private autoStart: boolean = false;
  private themeMode: string = 'dark';
  private bgKeepAlive: boolean = true;
  private safeExclude: boolean = true;
  // 15 分钟临时放行：host -> 过期时间戳(ms)
  private tempAllow: Map<string, number> = new Map<string, number>();
  private sourceDesc: string = '';

  isReady(): boolean {
    return this.ready;
  }

  init(context: common.Context): void {
    if (this.ready) {
      return;
    }
    for (let i = 0; i < CATEGORY_ORDER.length; i++) {
      this.ruleSets.set(CATEGORY_ORDER[i], new Set<string>());
      this.enabledMap.set(CATEGORY_ORDER[i], true);
    }
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch (e) {
      this.prefs = null;
    }
    this.loadRawRules(context);
    this.loadPrefs();
    this.ready = true;
  }

  private loadRawRules(context: common.Context): void {
    try {
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync('adgod_rules.json');
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      const parsed: RawRuleFile = JSON.parse(text) as RawRuleFile;
      this.sourceDesc = parsed.generatedFrom;
      this.fillSet('ads', parsed.ads);
      this.fillSet('privacy', parsed.privacy);
      this.fillSet('security', parsed.security);
      this.fillSet('annoyances', parsed.annoyances);
    } catch (e) {
      this.sourceDesc = '内置规则加载失败';
    }
  }

  private fillSet(cat: string, arr: string[]): void {
    const set: Set<string> | undefined = this.ruleSets.get(cat);
    if (set === undefined || arr === undefined || arr === null) {
      return;
    }
    for (let i = 0; i < arr.length; i++) {
      set.add(arr[i]);
    }
  }

  private loadPrefs(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      const cats: string = this.prefs.getSync(KEY_CATS, '') as string;
      if (cats.length > 0) {
        const arr: string[] = JSON.parse(cats) as string[];
        for (let i = 0; i < arr.length; i++) {
          const parts: string[] = arr[i].split('=');
          if (parts.length === 2 && this.enabledMap.has(parts[0])) {
            this.enabledMap.set(parts[0], parts[1] === '1');
          }
        }
      }
      const blockArr: string[] = JSON.parse(this.prefs.getSync(KEY_CUSTOM_BLOCK, '[]') as string) as string[];
      for (let i = 0; i < blockArr.length; i++) {
        const d: string = normalizeDomain(blockArr[i]);
        if (d.length > 0) {
          this.customBlock.add(d);
        }
      }
      const allowArr: string[] = JSON.parse(this.prefs.getSync(KEY_CUSTOM_ALLOW, '[]') as string) as string[];
      for (let i = 0; i < allowArr.length; i++) {
        const d: string = normalizeDomain(allowArr[i]);
        if (d.length > 0) {
          this.customAllow.add(d);
        }
      }
      const extraArr: string[] = JSON.parse(this.prefs.getSync(KEY_EXTRA_SECURITY, '[]') as string) as string[];
      const secSet: Set<string> | undefined = this.ruleSets.get('security');
      for (let i = 0; i < extraArr.length; i++) {
        const d: string = normalizeDomain(extraArr[i]);
        if (d.length > 0 && secSet !== undefined) {
          this.extraSecurity.add(d);
          secSet.add(d);
        }
      }
      this.autoUpdateHours = this.prefs.getSync(KEY_AUTO_UPDATE_HOURS, 0) as number;
      this.lastUpdateMs = this.prefs.getSync(KEY_LAST_UPDATE_MS, 0) as number;
      this.autoStart = this.prefs.getSync(KEY_AUTO_START, false) as boolean;
      this.themeMode = this.prefs.getSync(KEY_THEME, 'dark') as string;
      this.bgKeepAlive = this.prefs.getSync(KEY_BG_KEEPALIVE, true) as boolean;
      this.safeExclude = this.prefs.getSync(KEY_SAFE_EXCLUDE, true) as boolean;
      const pinnedArr: string[] = JSON.parse(this.prefs.getSync(KEY_PINNED_ALLOW, '[]') as string) as string[];
      for (let i = 0; i < pinnedArr.length; i++) {
        const d: string = normalizeDomain(pinnedArr[i]);
        if (d.length > 0) {
          this.pinnedAllow.add(d);
        }
      }
      const subsRaw: string = this.prefs.getSync(KEY_USER_SUBS, '[]') as string;
      const subs: UserSubscription[] = JSON.parse(subsRaw) as UserSubscription[];
      if (subs !== undefined && subs !== null) {
        this.userSubs = subs;
        for (let i = 0; i < this.userSubs.length; i++) {
          if (this.userSubs[i].domains === undefined || this.userSubs[i].domains === null) {
            this.userSubs[i].domains = [];
          }
        }
      }
    } catch (e) {
      // 偏好读取失败时保留默认值
    }
  }

  private saveCats(): void {
    if (this.prefs === null) {
      return;
    }
    const parts: string[] = [];
    for (let i = 0; i < CATEGORY_ORDER.length; i++) {
      const id: string = CATEGORY_ORDER[i];
      const on: boolean = this.enabledMap.get(id) === true;
      parts.push(id + '=' + (on ? '1' : '0'));
    }
    try {
      this.prefs.putSync(KEY_CATS, JSON.stringify(parts));
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  private saveCustom(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(KEY_CUSTOM_BLOCK, JSON.stringify(this.setToArray(this.customBlock)));
      this.prefs.putSync(KEY_CUSTOM_ALLOW, JSON.stringify(this.setToArray(this.customAllow)));
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  private saveExtraSecurity(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(KEY_EXTRA_SECURITY, JSON.stringify(this.setToArray(this.extraSecurity)));
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  private savePinnedAllow(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(KEY_PINNED_ALLOW, JSON.stringify(this.setToArray(this.pinnedAllow)));
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  getPinnedAllowHosts(): string[] {
    return this.setToArray(this.pinnedAllow);
  }

  addPinnedAllow(raw: string): string {
    const d: string = normalizeDomain(raw);
    if (d.length === 0) {
      return '域名格式无效（示例：example.com）';
    }
    this.pinnedAllow.add(d);
    this.savePinnedAllow();
    return '';
  }

  removePinnedAllow(d: string): void {
    this.pinnedAllow.delete(d);
    this.savePinnedAllow();
  }

  clearPinnedAllow(): void {
    this.pinnedAllow.clear();
    this.savePinnedAllow();
  }

  private saveAppPrefs(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(KEY_AUTO_UPDATE_HOURS, this.autoUpdateHours);
      this.prefs.putSync(KEY_LAST_UPDATE_MS, this.lastUpdateMs);
      this.prefs.putSync(KEY_AUTO_START, this.autoStart);
      this.prefs.putSync(KEY_THEME, this.themeMode);
      this.prefs.putSync(KEY_BG_KEEPALIVE, this.bgKeepAlive);
      this.prefs.putSync(KEY_SAFE_EXCLUDE, this.safeExclude);
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  getAutoUpdateHours(): number {
    return this.autoUpdateHours;
  }

  setAutoUpdateHours(h: number): void {
    this.autoUpdateHours = h;
    this.saveAppPrefs();
  }

  getLastUpdateMs(): number {
    return this.lastUpdateMs;
  }

  getAutoStartProtect(): boolean {
    return this.autoStart;
  }

  setAutoStartProtect(on: boolean): void {
    this.autoStart = on;
    this.saveAppPrefs();
  }

  getThemeMode(): string {
    return this.themeMode;
  }

  setThemeMode(mode: string): void {
    this.themeMode = mode;
    this.saveAppPrefs();
  }

  getSafeExclude(): boolean {
    return this.safeExclude;
  }

  setSafeExclude(on: boolean): void {
    this.safeExclude = on;
    this.saveAppPrefs();
  }

  getBgKeepAlive(): boolean {
    return this.bgKeepAlive;
  }

  setBgKeepAlive(on: boolean): void {
    this.bgKeepAlive = on;
    this.saveAppPrefs();
  }

  /** 周期到点后执行一次后台更新（开启保护/订阅/威胁库），返回提示信息，未到点返回空串 */
  async runScheduledUpdate(): Promise<string> {
    if (this.autoUpdateHours <= 0) {
      return '';
    }
    const now: number = new Date().getTime();
    if (this.lastUpdateMs > 0 && now - this.lastUpdateMs < this.autoUpdateHours * 3600000) {
      return '';
    }
    this.lastUpdateMs = now;
    this.saveAppPrefs();
    const subMsg: string = await this.refreshAllSubscriptions();
    const secMsg: string = await this.updateThreatLibrary();
    return '后台自动更新完成：' + subMsg + '；' + secMsg;
  }

  private saveUserSubs(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(KEY_USER_SUBS, JSON.stringify(this.userSubs));
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  getSubscriptions(): UserSubscription[] {
    this.userSubs.sort((a: UserSubscription, b: UserSubscription) => a.id.localeCompare(b.id));
    return this.userSubs;
  }

  private parseSubDomains(body: string): string[] {
    const lines: string[] = body.split('\n');
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < lines.length && out.length < 3000; i++) {
      let line: string = lines[i].trim();
      if (line.length === 0 || line.startsWith('!') || line.startsWith('#') || line.startsWith('[') ||
        line.startsWith('@@') || line.indexOf('$') >= 0) {
        continue;
      }
      let rawHost: string = '';
      if (line.startsWith('||')) {
        rawHost = line.substring(2);
        const caret: number = rawHost.indexOf('^');
        if (caret >= 0) {
          rawHost = rawHost.substring(0, caret);
        }
      } else if (line.indexOf('://') > 0) {
        let rest: string = line.substring(line.indexOf('://') + 3);
        const slash: number = rest.indexOf('/');
        if (slash >= 0) {
          rest = rest.substring(0, slash);
        }
        rawHost = rest;
      } else {
        const parts: string[] = line.split(/\s+/);
        rawHost = parts.length >= 2 ? parts[1] : parts[0];
      }
      const d: string = normalizeDomain(rawHost);
      if (d.length > 0 && !seen.has(d)) {
        seen.add(d);
        out.push(d);
      }
    }
    return out;
  }

  private async fetchSubDomains(url: string): Promise<string[]> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 30000
      });
      if (resp.responseCode !== 200) {
        throw new Error('HTTP ' + resp.responseCode.toString());
      }
      const body: string = typeof resp.result === 'string' ? resp.result : '';
      return this.parseSubDomains(body);
    } finally {
      req.destroy();
    }
  }

  async addSubscription(rawUrl: string, rawName: string): Promise<string> {
    let url: string = rawUrl.trim();
    if (url.length === 0) {
      return '订阅地址不能为空';
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://' + url;
    }
    let name: string = rawName.trim();
    if (name.length === 0) {
      let temp: string = url.substring(url.indexOf('://') + 3);
      const slash: number = temp.indexOf('/');
      if (slash >= 0) {
        temp = temp.substring(0, slash);
      }
      name = temp;
    }
    try {
      const domains: string[] = await this.fetchSubDomains(url);
      if (domains.length === 0) {
        return '订阅内容中未解析到有效域名规则';
      }
      const sub: UserSubscription = new UserSubscription();
      sub.id = new Date().getTime().toString();
      sub.name = name;
      sub.url = url;
      sub.enabled = true;
      sub.domains = domains;
      this.userSubs.push(sub);
      this.saveUserSubs();
      return '已添加订阅“' + name + '”：' + domains.length.toString() + ' 条域名';
    } catch (e) {
      const err: Error = e as Error;
      return '订阅下载失败：' + err.message;
    }
  }

  async refreshSubscription(id: string): Promise<string> {
    for (let i = 0; i < this.userSubs.length; i++) {
      if (this.userSubs[i].id === id) {
        try {
          const domains: string[] = await this.fetchSubDomains(this.userSubs[i].url);
          if (domains.length === 0) {
            return '刷新失败：未解析到有效域名规则';
          }
          this.userSubs[i].domains = domains;
          this.saveUserSubs();
          return '已刷新“' + this.userSubs[i].name + '”：' + domains.length.toString() + ' 条';
        } catch (e) {
          const err: Error = e as Error;
          return '刷新失败：' + err.message;
        }
      }
    }
    return '订阅不存在';
  }

  async refreshAllSubscriptions(): Promise<string> {
    let total: number = 0;
    let updated: number = 0;
    for (let i = 0; i < this.userSubs.length; i++) {
      if (!this.userSubs[i].enabled) {
        continue;
      }
      try {
        const domains: string[] = await this.fetchSubDomains(this.userSubs[i].url);
        if (domains.length > 0) {
          this.userSubs[i].domains = domains;
          total += domains.length;
          updated += 1;
        }
      } catch (e) {
        // 单个订阅失败不影响其他订阅
      }
    }
    this.saveUserSubs();
    return updated === 0 ? '没有可更新的已启用订阅' : '已更新 ' + updated.toString() + ' 个订阅，共 ' + total.toString() + ' 条域名';
  }

  setSubscriptionEnabled(id: string, on: boolean): void {
    for (let i = 0; i < this.userSubs.length; i++) {
      if (this.userSubs[i].id === id) {
        this.userSubs[i].enabled = on;
        break;
      }
    }
    this.saveUserSubs();
  }

  removeSubscription(id: string): void {
    const out: UserSubscription[] = [];
    for (let i = 0; i < this.userSubs.length; i++) {
      if (this.userSubs[i].id !== id) {
        out.push(this.userSubs[i]);
      }
    }
    this.userSubs = out;
    this.saveUserSubs();
  }

  /** 从 OpenPhish 钓鱼情报源更新安全威胁域名库（真实网络请求，失败返回错误信息） */
  async updateThreatLibrary(): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(THREAT_URL, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 30000
      });
      if (resp.responseCode !== 200) {
        return '更新失败：HTTP ' + resp.responseCode.toString();
      }
      const body: string = typeof resp.result === 'string' ? resp.result : '';
      if (body.length === 0) {
        return '更新失败：威胁库内容为空';
      }
      const lines: string[] = body.split('\n');
      const secSet: Set<string> | undefined = this.ruleSets.get('security');
      if (secSet === undefined) {
        return '更新失败：安全分类未初始化';
      }
      let added: number = 0;
      for (let i = 0; i < lines.length; i++) {
        let line: string = lines[i].trim();
        if (line.length === 0 || line.startsWith('#')) {
          continue;
        }
        let rawHost: string = '';
        const schemeAt: number = line.indexOf('://');
        if (schemeAt > 0) {
          let rest: string = line.substring(schemeAt + 3);
          const slash: number = rest.indexOf('/');
          if (slash >= 0) {
            rest = rest.substring(0, slash);
          }
          const at: number = rest.indexOf('@');
          if (at >= 0) {
            rest = rest.substring(at + 1);
          }
          if (rest.length > 0 && rest.charAt(0) !== '[') {
            const colon: number = rest.indexOf(':');
            if (colon >= 0) {
              rest = rest.substring(0, colon);
            }
          }
          rawHost = rest;
        } else {
          const hash: number = line.indexOf('#');
          if (hash >= 0) {
            line = line.substring(0, hash).trim();
          }
          const parts: string[] = line.split(/\s+/);
          if (parts.length >= 2) {
            rawHost = parts[1];
          }
        }
        const d: string = normalizeDomain(rawHost);
        if (d.length === 0 || this.extraSecurity.has(d)) {
          continue;
        }
        if (this.extraSecurity.size >= MAX_EXTRA_THREATS) {
          break;
        }
        this.extraSecurity.add(d);
        secSet.add(d);
        added += 1;
      }
      this.saveExtraSecurity();
      return '威胁库已更新：新增 ' + added.toString() + ' 条，当前安全规则 ' + secSet.size.toString() + ' 条';
    } catch (e) {
      const err: Error = e as Error;
      return '更新失败：' + err.message;
    } finally {
      req.destroy();
    }
  }

  private setToArray(set: Set<string>): string[] {
    const out: string[] = [];
    set.forEach((v: string) => {
      out.push(v);
    });
    return out;
  }

  getCategories(): CategoryInfo[] {
    const list: CategoryInfo[] = [];
    for (let i = 0; i < CATEGORY_ORDER.length; i++) {
      const id: string = CATEGORY_ORDER[i];
      const set: Set<string> | undefined = this.ruleSets.get(id);
      const count: number = set === undefined ? 0 : set.size;
      const on: boolean = this.enabledMap.get(id) === true;
      list.push(new CategoryInfo(id, labelOfCategory(id), count, on));
    }
    return list;
  }

  setCategoryEnabled(id: string, enabled: boolean): void {
    if (this.enabledMap.has(id)) {
      this.enabledMap.set(id, enabled);
      this.saveCats();
    }
  }

  getTotalRuleCount(): number {
    let total: number = 0;
    this.ruleSets.forEach((set: Set<string>) => {
      total += set.size;
    });
    return total;
  }

  getSourceDesc(): string {
    return this.sourceDesc;
  }

  getRulesPreview(id: string, limit: number): string[] {
    const out: string[] = [];
    const set: Set<string> | undefined = this.ruleSets.get(id);
    if (set === undefined) {
      return out;
    }
    set.forEach((v: string) => {
      if (out.length < limit) {
        out.push(v);
      }
    });
    return out;
  }

  getCustomBlock(): string[] {
    return this.setToArray(this.customBlock);
  }

  /** 添加 15 分钟临时放行域名 */
  allowTemporarily(rawHost: string, minutes: number): boolean {
    const d: string = normalizeDomain(rawHost);
    if (d.length === 0) {
      return false;
    }
    this.tempAllow.set(d, new Date().getTime() + minutes * 60000);
    return true;
  }

  removeTempAllow(host: string): void {
    this.tempAllow.delete(host);
  }

  private getTempAllowHit(host: string): string {
    const now: number = new Date().getTime();
    let candidate: string = host;
    while (candidate.length > 0) {
      const exp: number | undefined = this.tempAllow.get(candidate);
      if (exp !== undefined) {
        if (exp > now) {
          return candidate;
        }
        this.tempAllow.delete(candidate);
      }
      const dot: number = candidate.indexOf('.');
      if (dot < 0) {
        break;
      }
      candidate = candidate.substring(dot + 1);
    }
    return '';
  }

  getTempAllowHosts(): string[] {
    const out: string[] = [];
    const now: number = new Date().getTime();
    this.tempAllow.forEach((exp: number, host: string) => {
      if (exp > now) {
        out.push(host);
      }
    });
    return out;
  }

  getCustomAllow(): string[] {
    return this.setToArray(this.customAllow);
  }

  /** 返回空串表示添加成功，否则返回错误提示 */
  addCustomBlock(raw: string): string {
    const d: string = normalizeDomain(raw);
    if (d.length === 0) {
      return '域名格式无效（示例：ads.example.com）';
    }
    this.customAllow.delete(d);
    this.customBlock.add(d);
    this.saveCustom();
    return '';
  }

  removeCustomBlock(d: string): void {
    this.customBlock.delete(d);
    this.saveCustom();
  }

  addCustomAllow(raw: string): string {
    const d: string = normalizeDomain(raw);
    if (d.length === 0) {
      return '域名格式无效（示例：example.com）';
    }
    this.customBlock.delete(d);
    this.customAllow.add(d);
    this.saveCustom();
    return '';
  }

  removeCustomAllow(d: string): void {
    this.customAllow.delete(d);
    this.saveCustom();
  }

  private findInSet(host: string, set: Set<string>): string {
    let candidate: string = host;
    while (candidate.length > 0) {
      if (set.has(candidate)) {
        return candidate;
      }
      const dot: number = candidate.indexOf('.');
      if (dot < 0) {
        break;
      }
      candidate = candidate.substring(dot + 1);
    }
    return '';
  }

  /** 核心判定：自定义放行 > 自定义拦截 > 分类规则（安全 > 广告 > 隐私 > 骚扰） */
  check(rawHost: string): BlockDecision {
    const decision: BlockDecision = new BlockDecision();
    let host: string = rawHost.trim().toLowerCase();
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.length === 0) {
      return decision;
    }
    const tempHit: string = this.getTempAllowHit(host);
    if (tempHit.length > 0) {
      decision.blocked = false;
      decision.category = '临时放行';
      decision.rule = tempHit;
      return decision;
    }
    const pinnedHit: string = this.findInSet(host, this.pinnedAllow);
    if (pinnedHit.length > 0) {
      decision.blocked = false;
      decision.category = '强制透传';
      decision.rule = pinnedHit;
      return decision;
    }
    if (this.safeExclude) {
      for (let i = 0; i < SAFE_DOMAINS.length; i++) {
        const sd: string = SAFE_DOMAINS[i];
        if (host === sd || host.endsWith('.' + sd)) {
          decision.blocked = false;
          decision.category = '高敏域名放行';
          decision.rule = sd;
          return decision;
        }
      }
    }
    const allowHit: string = this.findInSet(host, this.customAllow);
    if (allowHit.length > 0) {
      decision.blocked = false;
      decision.category = '自定义放行';
      decision.rule = allowHit;
      return decision;
    }
    const customHit: string = this.findInSet(host, this.customBlock);
    if (customHit.length > 0) {
      decision.blocked = true;
      decision.category = '自定义拦截';
      decision.rule = customHit;
      return decision;
    }
    if (this.enabledMap.get('ads') === true) {
      for (let i = 0; i < this.userSubs.length; i++) {
        if (!this.userSubs[i].enabled) {
          continue;
        }
        const domainSet: Set<string> = new Set<string>(this.userSubs[i].domains);
        const subHit: string = this.findInSet(host, domainSet);
        if (subHit.length > 0) {
          decision.blocked = true;
          decision.category = '广告域名';
          decision.rule = subHit;
          return decision;
        }
      }
    }
    for (let i = 0; i < CHECK_ORDER.length; i++) {
      const cat: string = CHECK_ORDER[i];
      if (this.enabledMap.get(cat) !== true) {
        continue;
      }
      const set: Set<string> | undefined = this.ruleSets.get(cat);
      if (set === undefined) {
        continue;
      }
      const hit: string = this.findInSet(host, set);
      if (hit.length > 0) {
        decision.blocked = true;
        decision.category = labelOfCategory(cat);
        decision.rule = hit;
        return decision;
      }
    }
    return decision;
  }
}

/** 全局单例：页面与代理服务共用同一份规则 */
export const adRuleStore: AdRuleStore = new AdRuleStore();
