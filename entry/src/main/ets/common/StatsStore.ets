import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';

const STATS_FILE: string = 'adgod_stats.json';
const HOUR_KEEP: number = 48;
const DAY_KEEP: number = 365;
const DOMAIN_DAY_KEEP: number = 365;
const SAVE_DELAY_MS: number = 1200;

/** 汇总统计 */
export class StatsTotals {
  total: number = 0;
  allowed: number = 0;
  blocked: number = 0;
  errors: number = 0;
  ads: number = 0;
  privacy: number = 0;
  security: number = 0;
  annoyances: number = 0;
  custom: number = 0;
  other: number = 0;
}

/** 趋势点 */
export class TrendPoint {
  label: string = '';
  total: number = 0;
  blocked: number = 0;
}

/** 域名排行项 */
export class DomainStatView {
  host: string = '';
  total: number = 0;
  blocked: number = 0;
  category: string = 'General';
}

/** 公司 / 组织聚合项 */
export class OrgStatView {
  org: string = '';
  category: string = 'General';
  total: number = 0;
  blocked: number = 0;
}

/** 统计页面一次查询的结果 */
export class StatsView {
  totals: StatsTotals = new StatsTotals();
  trend: TrendPoint[] = [];
  domains: DomainStatView[] = [];
  orgs: OrgStatView[] = [];
}

class HourlyStats {
  slot: number = 0;
  total: number = 0;
  allowed: number = 0;
  blocked: number = 0;
  errors: number = 0;
  ads: number = 0;
  privacy: number = 0;
  security: number = 0;
  annoyances: number = 0;
  custom: number = 0;
  other: number = 0;
}

class DailyStats {
  slot: number = 0;
  total: number = 0;
  allowed: number = 0;
  blocked: number = 0;
  errors: number = 0;
  ads: number = 0;
  privacy: number = 0;
  security: number = 0;
  annoyances: number = 0;
  custom: number = 0;
  other: number = 0;
}

class DomainStat {
  slot: number = 0;
  host: string = '';
  total: number = 0;
  blocked: number = 0;
  category: string = 'General';
}

class StatsFileData {
  hours: HourlyStats[] = [];
  days: DailyStats[] = [];
  hourDomains: DomainStat[] = [];
  dayDomains: DomainStat[] = [];
}

function dayOf(ms: number): number {
  const d: Date = new Date(ms);
  return Math.floor(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000);
}

function dayLabel(day: number): string {
  const d: Date = new Date(day * 86400000);
  const m: string = (d.getUTCMonth() + 1).toString().padStart(2, '0');
  const dd: string = d.getUTCDate().toString().padStart(2, '0');
  return m + '-' + dd;
}

function hourLabel(hour: number): string {
  const d: Date = new Date(hour * 3600000);
  const h: string = d.getHours().toString().padStart(2, '0');
  return h + ':00';
}

function registeredDomain(rawHost: string): string {
  let host: string = rawHost.trim().toLowerCase();
  if (host.endsWith('.')) {
    host = host.substring(0, host.length - 1);
  }
  if (host.length === 0) {
    return '';
  }
  const ipRe: RegExp = /^[0-9]{1,3}(\.[0-9]{1,3}){3}$/;
  if (host.indexOf(':') >= 0 || ipRe.test(host)) {
    return host;
  }
  const parts: string[] = host.split('.');
  if (parts.length <= 2) {
    return host;
  }
  const last2: string = parts[parts.length - 2] + '.' + parts[parts.length - 1];
  if (last2 === 'com.cn' || last2 === 'net.cn' || last2 === 'org.cn' || last2 === 'gov.cn' ||
    last2 === 'edu.cn' || last2 === 'co.uk' || last2 === 'com.hk' || last2 === 'com.tw' ||
    last2 === 'com.au' || last2 === 'co.jp') {
    if (parts.length >= 3) {
      return parts[parts.length - 3] + '.' + last2;
    }
  }
  return last2;
}

function orgNameOf(rawHost: string): string {
  const base: string = registeredDomain(rawHost);
  if (base === 'doubleclick.net' || base === 'google-analytics.com' || base === 'googlesyndication.com' ||
    base === 'google.com' || base === 'googleapis.com' || base === 'gstatic.com' ||
    base === 'youtube.com' || base === 'googleadservices.com' || base === 'googletagmanager.com') {
    return 'Google';
  }
  if (base === 'microsoft.com' || base === 'live.com' || base === 'office.com' || base === 'msn.com' ||
    base === 'bing.com' || base === 'msftncsi.com' || base === 'windowsupdate.com' ||
    base === 'bytedance.com' || base === 'byteimg.com' || base === 'douyin.com') {
    return base === 'bytedance.com' || base === 'byteimg.com' || base === 'douyin.com' ? 'ByteDance' : 'Microsoft';
  }
  if (base === 'bilibili.com' || base === 'bilivideo.com' || base === 'hdslb.com') {
    return 'Bilibili';
  }
  if (base === 'cloudflare.com' || base === 'cloudflare-dns.com' || base === 'cloudflareclient.com') {
    return 'Cloudflare';
  }
  if (base === 'alicdn.com' || base === 'aliyun.com' || base === 'alibaba.com' || base === 'taobao.com' ||
    base === 'tmall.com' || base === 'tbservice.com' || base === 'mmstat.com' || base === 'alidns.com') {
    return 'Alibaba';
  }
  if (base === 'baidu.com' || base === 'bdstatic.com' || base === 'bdimg.com') {
    return 'Baidu';
  }
  if (base === 'qq.com' || base === 'tencent.com' || base === 'gtimg.com' || base === 'weixin.qq.com') {
    return 'Tencent';
  }
  if (base === 'huawei.com' || base === 'dbankcloud.com' || base === 'dbankcloud.cn' ||
    base === 'hispace.huawei.com' || base === 'hicloud.com') {
    return 'Huawei';
  }
  if (base === 'apple.com' || base === 'icloud.com' || base === 'mzstatic.com') {
    return 'Apple';
  }
  if (base === 'sina.com.cn' || base === 'weibo.com' || base === 'weibocdn.com') {
    return 'Sina';
  }
  if (base === '163.com' || base === '126.com' || base === '126.net') {
    return 'NetEase';
  }
  if (base === 'adguard-dns.com' || base === 'adguard.com') {
    return 'AdGuard';
  }
  return base;
}

function categoryTag(category: string): string {
  if (category === '广告域名') {
    return 'Advertising';
  }
  if (category === '隐私与追踪') {
    return 'Analytics';
  }
  if (category === '安全防护') {
    return 'Security';
  }
  if (category === '自定义拦截') {
    return 'Custom';
  }
  return 'General';
}

/**
 * 完整统计仓库：按小时 / 按天聚合请求与拦截数据，并持久化到应用文件目录。
 * 支持 24h / 7d / 30d / 全部 四种时间范围、趋势、分类构成、公司聚合与域名排行。
 */
export class StatsStore {
  private loaded: boolean = false;
  private filePath: string = '';
  private data: StatsFileData = new StatsFileData();
  private saveTimer: number = -1;

  init(context: common.Context): void {
    if (this.loaded) {
      return;
    }
    try {
      this.filePath = context.filesDir + '/' + STATS_FILE;
      const text: string = fileIo.readTextSync(this.filePath);
      if (text.length > 0) {
        const parsed: StatsFileData = JSON.parse(text) as StatsFileData;
        if (parsed !== null && parsed !== undefined) {
          this.data.hours = parsed.hours !== undefined && parsed.hours !== null ? parsed.hours : [];
          this.data.days = parsed.days !== undefined && parsed.days !== null ? parsed.days : [];
          this.data.hourDomains = parsed.hourDomains !== undefined && parsed.hourDomains !== null ? parsed.hourDomains : [];
          this.data.dayDomains = parsed.dayDomains !== undefined && parsed.dayDomains !== null ? parsed.dayDomains : [];
        }
      }
    } catch (e) {
      this.data = new StatsFileData();
    }
    this.loaded = true;
  }

  isReady(): boolean {
    return this.loaded;
  }

  private schedulePersist(): void {
    if (this.saveTimer >= 0) {
      return;
    }
    this.saveTimer = setTimeout(() => {
      this.saveTimer = -1;
      this.persistNow();
    }, SAVE_DELAY_MS);
  }

  persistNow(): void {
    if (this.filePath.length === 0) {
      return;
    }
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(this.filePath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, JSON.stringify(this.data));
      fileIo.closeSync(file);
      file = null;
    } catch (e) {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (e2) {
          // 忽略
        }
      }
    }
  }

  /** 清空全部历史统计 */
  clearAll(): void {
    this.data = new StatsFileData();
    this.persistNow();
  }

  /** 记录一次请求（blocked / allowed / error） */
  record(host: string, action: string, category: string): void {
    if (!this.loaded) {
      return;
    }
    const now: number = new Date().getTime();
    const hourSlot: number = Math.floor(now / 3600000);
    const daySlot: number = dayOf(now);
    const h: HourlyStats = this.ensureHour(hourSlot);
    const d: DailyStats = this.ensureDay(daySlot);
    if (action === 'blocked') {
      const tag: string = categoryTag(category);
      h.total += 1;
      h.blocked += 1;
      d.total += 1;
      d.blocked += 1;
      if (category === '广告域名') {
        h.ads += 1;
        d.ads += 1;
      } else if (category === '隐私与追踪') {
        h.privacy += 1;
        d.privacy += 1;
      } else if (category === '安全防护') {
        h.security += 1;
        d.security += 1;
      } else if (category === '骚扰拦截') {
        h.annoyances += 1;
        d.annoyances += 1;
      } else if (category === '自定义拦截') {
        h.custom += 1;
        d.custom += 1;
      } else {
        h.other += 1;
        d.other += 1;
      }
      this.bumpDomain(hourSlot, host, true, tag, true);
      this.bumpDomain(daySlot, host, true, tag, false);
    } else if (action === 'allowed') {
      h.total += 1;
      h.allowed += 1;
      d.total += 1;
      d.allowed += 1;
      this.bumpDomain(hourSlot, host, false, 'General', true);
      this.bumpDomain(daySlot, host, false, 'General', false);
    } else if (action === 'error') {
      h.errors += 1;
      d.errors += 1;
    }
    this.prune(hourSlot, daySlot);
    this.schedulePersist();
  }

  private ensureHour(slot: number): HourlyStats {
    for (let i = 0; i < this.data.hours.length; i++) {
      if (this.data.hours[i].slot === slot) {
        return this.data.hours[i];
      }
    }
    const h: HourlyStats = new HourlyStats();
    h.slot = slot;
    this.data.hours.push(h);
    return h;
  }

  private ensureDay(slot: number): DailyStats {
    for (let i = 0; i < this.data.days.length; i++) {
      if (this.data.days[i].slot === slot) {
        return this.data.days[i];
      }
    }
    const d: DailyStats = new DailyStats();
    d.slot = slot;
    this.data.days.push(d);
    return d;
  }

  private bumpDomain(slot: number, rawHost: string, blocked: boolean, tag: string, isHour: boolean): void {
    let host: string = rawHost.trim().toLowerCase();
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.length === 0) {
      return;
    }
    const list: DomainStat[] = isHour ? this.data.hourDomains : this.data.dayDomains;
    for (let i = 0; i < list.length; i++) {
      const item: DomainStat = list[i];
      if (item.slot === slot && item.host === host) {
        item.total += 1;
        if (blocked) {
          item.blocked += 1;
          item.category = tag;
        }
        return;
      }
    }
    const ds: DomainStat = new DomainStat();
    ds.slot = slot;
    ds.host = host;
    ds.total = 1;
    ds.blocked = blocked ? 1 : 0;
    ds.category = tag;
    list.push(ds);
  }

  private prune(nowHour: number, nowDay: number): void {
    const hours: HourlyStats[] = [];
    for (let i = 0; i < this.data.hours.length; i++) {
      if (this.data.hours[i].slot >= nowHour - HOUR_KEEP + 1) {
        hours.push(this.data.hours[i]);
      }
    }
    this.data.hours = hours;

    const days: DailyStats[] = [];
    for (let i = 0; i < this.data.days.length; i++) {
      if (this.data.days[i].slot >= nowDay - DAY_KEEP + 1) {
        days.push(this.data.days[i]);
      }
    }
    this.data.days = days;

    const hd: DomainStat[] = [];
    for (let i = 0; i < this.data.hourDomains.length; i++) {
      if (this.data.hourDomains[i].slot >= nowHour - HOUR_KEEP + 1) {
        hd.push(this.data.hourDomains[i]);
      }
    }
    this.data.hourDomains = hd;

    const dd: DomainStat[] = [];
    for (let i = 0; i < this.data.dayDomains.length; i++) {
      if (this.data.dayDomains[i].slot >= nowDay - DOMAIN_DAY_KEEP + 1) {
        dd.push(this.data.dayDomains[i]);
      }
    }
    this.data.dayDomains = dd;
  }

  private addTotalsHours(t: StatsTotals, h: HourlyStats): void {
    t.total += h.total;
    t.allowed += h.allowed;
    t.blocked += h.blocked;
    t.errors += h.errors;
    t.ads += h.ads;
    t.privacy += h.privacy;
    t.security += h.security;
    t.annoyances += h.annoyances;
    t.custom += h.custom;
    t.other += h.other;
  }

  private addTotalsDays(t: StatsTotals, d: DailyStats): void {
    t.total += d.total;
    t.allowed += d.allowed;
    t.blocked += d.blocked;
    t.errors += d.errors;
    t.ads += d.ads;
    t.privacy += d.privacy;
    t.security += d.security;
    t.annoyances += d.annoyances;
    t.custom += d.custom;
    t.other += d.other;
  }

  private fillTrendHour(view: StatsView, nowHour: number): void {
    for (let i = 23; i >= 0; i--) {
      const slot: number = nowHour - i;
      const p: TrendPoint = new TrendPoint();
      p.label = hourLabel(slot);
      for (let j = 0; j < this.data.hours.length; j++) {
        if (this.data.hours[j].slot === slot) {
          p.total = this.data.hours[j].total;
          p.blocked = this.data.hours[j].blocked;
          break;
        }
      }
      view.trend.push(p);
    }
  }

  private fillTrendDays(view: StatsView, startDay: number, endDay: number): void {
    for (let day = startDay; day <= endDay; day++) {
      const p: TrendPoint = new TrendPoint();
      p.label = dayLabel(day);
      for (let j = 0; j < this.data.days.length; j++) {
        if (this.data.days[j].slot === day) {
          p.total = this.data.days[j].total;
          p.blocked = this.data.days[j].blocked;
          break;
        }
      }
      view.trend.push(p);
    }
  }

  private fillDomains(view: StatsView, isHour: boolean, minSlot: number): void {
    const source: DomainStat[] = isHour ? this.data.hourDomains : this.data.dayDomains;
    const hostMap: Map<string, DomainStatView> = new Map<string, DomainStatView>();
    for (let i = 0; i < source.length; i++) {
      const item: DomainStat = source[i];
      if (item.slot < minSlot) {
        continue;
      }
      const existing: DomainStatView | undefined = hostMap.get(item.host);
      if (existing !== undefined) {
        existing.total += item.total;
        existing.blocked += item.blocked;
        if (item.blocked > 0 && item.category.length > 0 && item.category !== 'General') {
          existing.category = item.category;
        }
      } else {
        const dv: DomainStatView = new DomainStatView();
        dv.host = item.host;
        dv.total = item.total;
        dv.blocked = item.blocked;
        dv.category = item.category;
        hostMap.set(item.host, dv);
      }
    }
    const list: DomainStatView[] = [];
    hostMap.forEach((v: DomainStatView) => {
      list.push(v);
    });
    list.sort((a: DomainStatView, b: DomainStatView) => b.total - a.total);
    for (let i = 0; i < list.length && i < 100; i++) {
      view.domains.push(list[i]);
    }
  }

  private fillOrgs(view: StatsView): void {
    const orgMap: Map<string, OrgStatView> = new Map<string, OrgStatView>();
    const catScore: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < view.domains.length; i++) {
      const dm: DomainStatView = view.domains[i];
      const org: string = orgNameOf(dm.host);
      let ov: OrgStatView | undefined = orgMap.get(org);
      if (ov === undefined) {
        ov = new OrgStatView();
        ov.org = org;
        orgMap.set(org, ov);
      }
      ov.total += dm.total;
      ov.blocked += dm.blocked;
      // 用拦截占比最高的分类作为公司标签
      if (dm.blocked > 0) {
        const score: number = dm.blocked * 100;
        const prev: number | undefined = catScore.get(org + '|' + dm.category);
        const nextScore: number = prev !== undefined ? prev + score : score;
        catScore.set(org + '|' + dm.category, nextScore);
      }
    }
    const bestScore: Map<string, number> = new Map<string, number>();
    catScore.forEach((score: number, key: string) => {
      const parts: string[] = key.split('|');
      const orgKey: string = parts[0];
      const cat: string = parts.length > 1 ? parts[1] : 'general';
      const prevBest: number | undefined = bestScore.get(orgKey);
      if (prevBest === undefined || score > prevBest) {
        bestScore.set(orgKey, score);
        const target: OrgStatView | undefined = orgMap.get(orgKey);
        if (target !== undefined) {
          target.category = cat;
        }
      }
    });
    const list: OrgStatView[] = [];
    orgMap.forEach((v: OrgStatView) => {
      list.push(v);
    });
    list.sort((a: OrgStatView, b: OrgStatView) => b.total - a.total);
    for (let i = 0; i < list.length && i < 60; i++) {
      view.orgs.push(list[i]);
    }
  }

  /** 只取汇总数字，供首页 / 应用页高频刷新使用 */
  getTotals(range: string): StatsTotals {
    const t: StatsTotals = new StatsTotals();
    const now: number = new Date().getTime();
    const nowHour: number = Math.floor(now / 3600000);
    const today: number = dayOf(now);
    if (range === '24h') {
      const minHour: number = nowHour - 23;
      for (let i = 0; i < this.data.hours.length; i++) {
        if (this.data.hours[i].slot >= minHour) {
          this.addTotalsHours(t, this.data.hours[i]);
        }
      }
      return t;
    }
    let minDay: number = today;
    if (range === '7d') {
      minDay = today - 6;
    } else if (range === '30d') {
      minDay = today - 29;
    } else {
      for (let i = 0; i < this.data.days.length; i++) {
        if (this.data.days[i].slot < minDay) {
          minDay = this.data.days[i].slot;
        }
      }
    }
    for (let i = 0; i < this.data.days.length; i++) {
      if (this.data.days[i].slot >= minDay) {
        this.addTotalsDays(t, this.data.days[i]);
      }
    }
    return t;
  }

  /** range: 24h / 7d / 30d / all */
  query(range: string): StatsView {
    const view: StatsView = new StatsView();
    const now: number = new Date().getTime();
    const nowHour: number = Math.floor(now / 3600000);
    const today: number = dayOf(now);
    let minHour: number = nowHour - 23;
    let minDay: number = today;
    let isHourRange: boolean = false;

    if (range === '24h') {
      isHourRange = true;
      minHour = nowHour - 23;
      minDay = today - 1;
    } else if (range === '7d') {
      minDay = today - 6;
    } else if (range === '30d') {
      minDay = today - 29;
    } else {
      // 全部：取所有保留的日期
      minDay = today;
      for (let i = 0; i < this.data.days.length; i++) {
        if (this.data.days[i].slot < minDay) {
          minDay = this.data.days[i].slot;
        }
      }
    }

    if (isHourRange) {
      for (let i = 0; i < this.data.hours.length; i++) {
        if (this.data.hours[i].slot >= minHour) {
          this.addTotalsHours(view.totals, this.data.hours[i]);
        }
      }
      this.fillTrendHour(view, nowHour);
      this.fillDomains(view, true, minHour);
    } else {
      for (let i = 0; i < this.data.days.length; i++) {
        if (this.data.days[i].slot >= minDay) {
          this.addTotalsDays(view.totals, this.data.days[i]);
        }
      }
      let startDay: number = minDay;
      if (range === 'all') {
        // 全部范围趋势最多展示最近 90 天
        if (today - startDay > 89) {
          startDay = today - 89;
        }
      }
      this.fillTrendDays(view, startDay, today);
      this.fillDomains(view, false, minDay);
    }
    this.fillOrgs(view);
    return view;
  }
}

/** 全局单例 */
export const statsStore: StatsStore = new StatsStore();