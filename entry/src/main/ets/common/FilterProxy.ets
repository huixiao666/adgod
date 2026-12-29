import { socket, connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { adRuleStore, BlockDecision } from './AdBlockStore';
import { statsStore } from './StatsStore';

const STORE_NAME: string = 'adgod_proxy_v1';
const KEY_PORT: string = 'listen_port';
const KEY_UP_ENABLED: string = 'upstream_enabled';
const KEY_UP_HOST: string = 'upstream_host';
const KEY_UP_PORT: string = 'upstream_port';
const KEY_OPT_STRIP: string = 'opt_strip_tracking';
const KEY_OPT_HIDE_SEARCH: string = 'opt_hide_search';
const KEY_OPT_DNT: string = 'opt_send_dnt';
const KEY_OPT_REFERER: string = 'opt_hide_referer';
const KEY_OPT_XCLIENT: string = 'opt_strip_xclient';
const KEY_OPT_UA: string = 'opt_spoof_ua';
const KEY_OPT_COOKIE: string = 'opt_block_third_cookie';
const KEY_OPT_EXTRA_TRACK: string = 'opt_extra_track';
const KEY_OPT_COOKIE_TTL: string = 'opt_cookie_ttl';
const TRACKING_PARAMS: string[] = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content',
  'fbclid', 'gclid', 'msclkid', 'yclid', 'mc_cid', 'mc_eid', 'spm', 'vd_source', 'share_source',
  '_hsenc', '_hsmi'];
const SPOOF_UA: string = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36';
const MAX_LOGS: number = 300;
const MAX_HEADER_BYTES: number = 65536;
const MAX_QUEUED_CHUNKS: number = 512;

/** 过滤日志条目 */
export class FilterLogEntry {
  seq: number = 0;
  time: string = '';
  host: string = '';
  port: number = 0;
  method: string = '';
  action: string = '';
  category: string = '';
  rule: string = '';
  detail: string = '';
}

/** 页面轮询使用的状态快照 */
export class ProxySnapshot {
  running: boolean = false;
  port: number = 8888;
  upstreamEnabled: boolean = true;
  upstreamHost: string = '127.0.0.1';
  upstreamPort: number = 7890;
  total: number = 0;
  blocked: number = 0;
  allowed: number = 0;
  errors: number = 0;
  active: number = 0;
  lastError: string = '';
  // 分类拦截统计
  blockedAds: number = 0;
  blockedPrivacy: number = 0;
  blockedSecurity: number = 0;
  blockedAnnoyances: number = 0;
  blockedCustom: number = 0;
  blockedOther: number = 0;
  // 最近 12 分钟总请求数趋势（最旧 → 最新）
  trend: number[] = [];
  // 跟踪保护（对明文 HTTP 生效）
  optStripTracking: boolean = true;
  optHideSearch: boolean = true;
  optSendDnt: boolean = true;
  optHideReferer: boolean = true;
  optStripXClient: boolean = true;
  optSpoofUa: boolean = false;
  optBlockThirdCookie: boolean = true;
  extraTrackParams: string[] = [];
  cookieTtlMin: number = 0;
}

class HostPort {
  host: string = '';
  port: number = 0;
}

function nowTimeText(): string {
  const d: Date = new Date();
  const h: string = d.getHours().toString().padStart(2, '0');
  const m: string = d.getMinutes().toString().padStart(2, '0');
  const s: string = d.getSeconds().toString().padStart(2, '0');
  return h + ':' + m + ':' + s;
}

function isIpLiteral(host: string): boolean {
  if (host.indexOf(':') >= 0) {
    return true;
  }
  const re: RegExp = /^[0-9]{1,3}(\.[0-9]{1,3}){3}$/;
  return re.test(host);
}

function asciiOfChunk(ab: ArrayBuffer): string {
  const u: Uint8Array = new Uint8Array(ab);
  let s: string = '';
  for (let i = 0; i < u.length; i++) {
    s += String.fromCharCode(u[i]);
  }
  return s;
}

function concatChunks(chunks: ArrayBuffer[]): Uint8Array {
  let total: number = 0;
  for (let i = 0; i < chunks.length; i++) {
    total += chunks[i].byteLength;
  }
  const out: Uint8Array = new Uint8Array(total);
  let off: number = 0;
  for (let i = 0; i < chunks.length; i++) {
    const v: Uint8Array = new Uint8Array(chunks[i]);
    out.set(v, off);
    off += v.length;
  }
  return out;
}

function bufferFromBytes(bytes: Uint8Array): ArrayBuffer {
  const ab: ArrayBuffer = new ArrayBuffer(bytes.length);
  new Uint8Array(ab).set(bytes);
  return ab;
}

function asciiBytesOf(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    out[i] = text.charCodeAt(i) & 0xFF;
  }
  return out;
}

function hostFromUrl(url: string): string {
  let s: string = url.trim();
  const scheme: number = s.indexOf('://');
  if (scheme >= 0) {
    s = s.substring(scheme + 3);
  }
  const slash: number = s.indexOf('/');
  if (slash >= 0) {
    s = s.substring(0, slash);
  }
  const q: number = s.indexOf('?');
  if (q >= 0) {
    s = s.substring(0, q);
  }
  const colon: number = s.indexOf(':');
  if (colon >= 0) {
    s = s.substring(0, colon);
  }
  return s.toLowerCase();
}

function isSearchReferer(host: string): boolean {
  return host.indexOf('google.') >= 0 || host.indexOf('baidu.') >= 0 || host.indexOf('bing.') >= 0 ||
    host.indexOf('sogou.') >= 0 || host.indexOf('so.com') >= 0 || host.indexOf('yandex.') >= 0 ||
    host.indexOf('duckduckgo.') >= 0;
}

function isTrackingParam(key: string, extras: string[]): boolean {
  const k: string = key.toLowerCase();
  if (k.startsWith('utm_')) {
    return true;
  }
  for (let i = 0; i < TRACKING_PARAMS.length; i++) {
    if (TRACKING_PARAMS[i] === k) {
      return true;
    }
  }
  for (let i = 0; i < extras.length; i++) {
    if (extras[i] === k) {
      return true;
    }
  }
  return false;
}

class SniffResult {
  /** 0=数据不足需继续等待 1=已识别 SNI 2=不是 TLS ClientHello 或没有 SNI */
  status: number = 0;
  host: string = '';
}

/**
 * 从连接首段字节中解析 TLS ClientHello 的 SNI（不中断 TLS，仅读取明文握手中的服务器名）。
 * sing-box 的 http 出站给 AdGod 的 CONNECT 目标是 IP，需要靠 SNI 还原域名才能做域名规则匹配。
 */
function parseClientHelloSni(bytes: Uint8Array): SniffResult {
  const r: SniffResult = new SniffResult();
  if (bytes.length < 5) {
    return r;
  }
  if (bytes[0] !== 0x16) {
    r.status = 2;
    return r;
  }
  const recLen: number = (bytes[3] << 8) | bytes[4];
  if (recLen < 4 || recLen > 16384) {
    r.status = 2;
    return r;
  }
  if (bytes.length < 5 + recLen) {
    return r;
  }
  const end: number = 5 + recLen;
  if (bytes[5] !== 0x01) {
    r.status = 2;
    return r;
  }
  let p: number = 9; // record(5) + handshake type(1) + handshake len(3)
  if (p + 34 > end) {
    r.status = 2;
    return r;
  }
  p += 2; // legacy_version
  p += 32; // random
  if (p + 1 > end) {
    r.status = 2;
    return r;
  }
  const sidLen: number = bytes[p];
  p += 1 + sidLen;
  if (p + 2 > end) {
    r.status = 2;
    return r;
  }
  const csLen: number = (bytes[p] << 8) | bytes[p + 1];
  p += 2 + csLen;
  if (p + 1 > end) {
    r.status = 2;
    return r;
  }
  const cmLen: number = bytes[p];
  p += 1 + cmLen;
  if (p + 2 > end) {
    r.status = 2;
    return r;
  }
  const extLen: number = (bytes[p] << 8) | bytes[p + 1];
  p += 2;
  const extEnd: number = Math.min(end, p + extLen);
  while (p + 4 <= extEnd) {
    const type: number = (bytes[p] << 8) | bytes[p + 1];
    const len: number = (bytes[p + 2] << 8) | bytes[p + 3];
    p += 4;
    if (p + len > extEnd) {
      break;
    }
    if (type === 0x0000) {
      let q: number = p;
      if (q + 2 > p + len) {
        break;
      }
      const listLen: number = (bytes[q] << 8) | bytes[q + 1];
      q += 2;
      const listEnd: number = Math.min(p + len, q + listLen);
      while (q + 3 <= listEnd) {
        const nt: number = bytes[q];
        const nl: number = (bytes[q + 1] << 8) | bytes[q + 2];
        q += 3;
        if (q + nl > listEnd) {
          break;
        }
        if (nt === 0 && nl > 0) {
          let s: string = '';
          for (let i = q; i < q + nl; i++) {
            s += String.fromCharCode(bytes[i]);
          }
          r.status = 1;
          r.host = s.toLowerCase();
          return r;
        }
        q += nl;
      }
    }
    p += len;
  }
  r.status = 2;
  return r;
}

function parseHostPort(text: string, defaultPort: number): HostPort {
  const hp: HostPort = new HostPort();
  const s: string = text.trim();
  if (s.length === 0) {
    return hp;
  }
  // IPv6 字面量：[::1]:443
  if (s.startsWith('[')) {
    const close: number = s.indexOf(']');
    if (close < 0) {
      return hp;
    }
    hp.host = s.substring(1, close).toLowerCase();
    hp.port = defaultPort;
    if (close + 1 < s.length && s.charAt(close + 1) === ':') {
      const p: number = parseInt(s.substring(close + 2), 10);
      if (!isNaN(p) && p > 0 && p <= 65535) {
        hp.port = p;
      }
    }
    return hp;
  }
  const colon: number = s.lastIndexOf(':');
  if (colon > 0 && s.indexOf(':') === colon) {
    hp.host = s.substring(0, colon).toLowerCase();
    const p: number = parseInt(s.substring(colon + 1), 10);
    hp.port = !isNaN(p) && p > 0 && p <= 65535 ? p : defaultPort;
  } else {
    hp.host = s.toLowerCase();
    hp.port = defaultPort;
  }
  return hp;
}

/** 解析请求头：返回目标主机与端口；解析失败返回 null */
function parseHeaderForTarget(headText: string): HostPort | null {
  const lineEnd: number = headText.indexOf('\r\n');
  const firstLine: string = lineEnd >= 0 ? headText.substring(0, lineEnd) : headText;
  const parts: string[] = firstLine.split(' ');
  if (parts.length < 2) {
    return null;
  }
  const method: string = parts[0].toUpperCase();
  const target: string = parts[1];
  if (method === 'CONNECT') {
    const hp: HostPort = parseHostPort(target, 443);
    if (hp.host.length === 0) {
      return null;
    }
    return hp;
  }
  let origin: string = '';
  let defaultPort: number = 80;
  const schemeIdx: number = target.indexOf('://');
  if (schemeIdx > 0) {
    const scheme: string = target.substring(0, schemeIdx).toLowerCase();
    if (scheme === 'https') {
      defaultPort = 443;
    }
    origin = target.substring(schemeIdx + 3);
    const slash: number = origin.indexOf('/');
    if (slash >= 0) {
      origin = origin.substring(0, slash);
    }
    const q: number = origin.indexOf('?');
    if (q >= 0) {
      origin = origin.substring(0, q);
    }
  } else if (!target.startsWith('/')) {
    origin = target;
  }
  if (origin.length > 0) {
    const hp: HostPort = parseHostPort(origin, defaultPort);
    if (hp.host.length > 0) {
      // 目标是 IP 时优先用 Host 头里的真实域名（端口保持目标端口）
      if (isIpLiteral(hp.host)) {
        const lines: string[] = headText.split('\r\n');
        for (let i = 1; i < lines.length; i++) {
          const line: string = lines[i];
          const c: number = line.indexOf(':');
          if (c > 0 && line.substring(0, c).trim().toLowerCase() === 'host') {
            const value: string = line.substring(c + 1).trim();
            if (value.length > 0) {
              const vh: HostPort = parseHostPort(value, defaultPort);
              if (vh.host.length > 0 && !isIpLiteral(vh.host)) {
                vh.port = hp.port;
                return vh;
              }
            }
          }
        }
      }
      return hp;
    }
  }
  // 回退到 Host 头
  const lines: string[] = headText.split('\r\n');
  for (let i = 1; i < lines.length; i++) {
    const line: string = lines[i];
    const c: number = line.indexOf(':');
    if (c > 0 && line.substring(0, c).trim().toLowerCase() === 'host') {
      const value: string = line.substring(c + 1).trim();
      if (value.length > 0) {
        return parseHostPort(value, defaultPort);
      }
    }
  }
  return null;
}

/** 单个客户端连接的协议状态机：解析首包 → 查规则 → 直连/上游转发 → 双向透传 */
class ClientSession {
  private svc: FilterProxyService;
  private client: socket.TCPSocketConnection;
  private upstream: socket.TCPSocket | null = null;

  // 0=解析请求头 1=建立连接中 2=透传中 3=等待上游代理 CONNECT 应答 4=已关闭
  private state: number = 0;
  private headChunks: ArrayBuffer[] = [];
  private headBytes: number = 0;
  private headText: string = '';
  private method: string = '';
  private host: string = '';
  private port: number = 80;
  private isConnect: boolean = false;
  private rawRequest: ArrayBuffer | null = null;
  private earlyData: ArrayBuffer | null = null;
  private queued: ArrayBuffer[] = [];
  private upHeadChunks: ArrayBuffer[] = [];
  private upHeadText: string = '';
  private upHeadBytes: number = 0;
  private viaUpstream: boolean = false;
  private clientChain: Promise<void> = Promise.resolve();
  private upChain: Promise<void> = Promise.resolve();
  // TLS SNI 嗅探（CONNECT 目标为 IP 时）
  private sniffMode: boolean = false;
  private sniffChunks: ArrayBuffer[] = [];
  private sniffBytes: number = 0;
  private sniffDecided: boolean = false;
  private sniffTimer: number = -1;

  constructor(svc: FilterProxyService, client: socket.TCPSocketConnection) {
    this.svc = svc;
    this.client = client;
  }

  begin(): void {
    this.client.on('message', (info: socket.SocketMessageInfo) => {
      this.onClientData(info.message);
    });
    this.client.on('close', () => {
      this.shutdown();
    });
    this.client.on('error', (err: BusinessError) => {
      this.fail('客户端连接错误: ' + err.message, false);
    });
  }

  // ---------- 客户端数据 ----------

  private onClientData(chunk: ArrayBuffer): void {
    if (this.state === 4) {
      return;
    }
    if (this.state === 0) {
      this.handleHeaderData(chunk);
      return;
    }
    if (this.state === 2) {
      this.sendUpstream(chunk);
      return;
    }
    if (this.state === 5) {
      this.sniffChunks.push(chunk);
      this.sniffBytes += chunk.byteLength;
      if (this.sniffBytes > MAX_HEADER_BYTES) {
        this.decideSniffed(new SniffResult());
        return;
      }
      this.feedSniff();
      return;
    }
    // 建立连接 / 上游握手期间：缓存，就绪后按序补发
    this.queued.push(chunk);
    if (this.queued.length > MAX_QUEUED_CHUNKS) {
      this.fail('客户端排队数据过多', true);
    }
  }

  private handleHeaderData(chunk: ArrayBuffer): void {
    this.headChunks.push(chunk);
    this.headBytes += chunk.byteLength;
    this.headText += asciiOfChunk(chunk);
    const end: number = this.headText.indexOf('\r\n\r\n');
    if (end < 0) {
      if (this.headBytes > MAX_HEADER_BYTES) {
        this.rejectClient('431 Request Header Fields Too Large');
      }
      return;
    }
    const headerPart: string = this.headText.substring(0, end + 4);
    const lineEnd: number = headerPart.indexOf('\r\n');
    const firstLine: string = headerPart.substring(0, lineEnd);
    const firstParts: string[] = firstLine.split(' ');
    this.method = firstParts.length > 0 ? firstParts[0].toUpperCase() : '';
    this.isConnect = this.method === 'CONNECT';
    const target: HostPort | null = parseHeaderForTarget(headerPart);
    if (target === null || target.host.length === 0) {
      this.host = '';
      this.rejectClient('400 Bad Request');
      return;
    }
    this.host = target.host;
    this.port = target.port;
    const allHeadBytes: Uint8Array = concatChunks(this.headChunks);
    this.rawRequest = bufferFromBytes(allHeadBytes);
    const headerByteLen: number = end + 4;
    if (allHeadBytes.length > headerByteLen) {
      // 与请求头同包到达的后续字节（例如 CONNECT 后紧跟的 TLS ClientHello）
      this.earlyData = bufferFromBytes(allHeadBytes.slice(headerByteLen));
    }

    this.viaUpstream = this.svc.isUpstreamOn();
    if (this.isConnect && this.viaUpstream && isIpLiteral(this.host)) {
      // CONNECT 目标是 IP（sing-box http 出站解析后传入）：等 TLS ClientHello 读取 SNI 再判定规则
      this.sniffMode = true;
      this.state = 1;
      this.connectUpstream();
      return;
    }
    // 规则判定（HTTPS 隧道看到 CONNECT 主机名，HTTP 可见完整 URL 或 Host 的主机名）
    const decision: BlockDecision = adRuleStore.check(this.host);
    if (decision.blocked) {
      this.svc.pushLog('blocked', this.host, this.port, this.method, decision.category, decision.rule,
        this.isConnect ? 'HTTPS 隧道已拦截' : 'HTTP 请求已拦截');
      let status: string = '204 No Content';
      if (decision.category === '安全防护' || this.isConnect) {
        status = '403 Forbidden';
      }
      this.rejectClient(status);
      return;
    }

    this.viaUpstream = this.svc.isUpstreamOn();
    const viaText: string = this.viaUpstream
      ? ('上游 ' + this.svc.getUpstreamHost() + ':' + this.svc.getUpstreamPort())
      : '直连';
    this.svc.pushLog('allowed', this.host, this.port, this.method,
      decision.category.length > 0 ? decision.category : '', decision.rule, '放行，' + viaText);
    if (!this.isConnect && this.svc.hasHttpRewrite()) {
      this.rewritePlainHttpRequest(headerPart);
    }
    this.state = 1;
    this.connectUpstream();
  }

  private stripTrackingFromTarget(target: string): string {
    const q: number = target.indexOf('?');
    if (q < 0) {
      return target;
    }
    const base: string = target.substring(0, q);
    const query: string = target.substring(q + 1);
    if (query.length === 0) {
      return target;
    }
    const parts: string[] = query.split('&');
    const kept: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const part: string = parts[i];
      if (part.length === 0) {
        continue;
      }
      const eq: number = part.indexOf('=');
      const key: string = eq >= 0 ? part.substring(0, eq) : part;
      if (this.svc.isTrackParam(key)) {
        continue;
      }
      kept.push(part);
    }
    if (kept.length === 0) {
      return base;
    }
    return base + '?' + kept.join('&');
  }

  /** 对明文 HTTP 请求执行 URL 参数剥离、Referer/X-Client-Data/Cookie 清理、DNT/Sec-GPC 与 UA 伪装 */
  private rewritePlainHttpRequest(headerPart: string): void {
    const lines: string[] = headerPart.split('\r\n');
    if (lines.length === 0) {
      return;
    }
    const first: string = lines[0];
    const sp1: number = first.indexOf(' ');
    const sp2: number = sp1 >= 0 ? first.indexOf(' ', sp1 + 1) : -1;
    if (sp1 > 0 && sp2 > sp1) {
      const method: string = first.substring(0, sp1);
      let target: string = first.substring(sp1 + 1, sp2);
      const version: string = first.substring(sp2 + 1);
      if (this.svc.isPrivacyOptOn('strip')) {
        target = this.stripTrackingFromTarget(target);
      }
      lines[0] = method + ' ' + target + ' ' + version;
    }
    let refHost: string = '';
    let originHost: string = '';
    for (let i = 1; i < lines.length; i++) {
      const line: string = lines[i];
      const colon: number = line.indexOf(':');
      if (colon <= 0) {
        continue;
      }
      const key: string = line.substring(0, colon).trim().toLowerCase();
      const val: string = line.substring(colon + 1).trim();
      if (key === 'referer') {
        refHost = hostFromUrl(val);
      } else if (key === 'origin') {
        originHost = hostFromUrl(val);
      }
    }
    const out: string[] = [lines[0]];
    let hasDnt: boolean = false;
    let hasGpc: boolean = false;
    let hasUa: boolean = false;
    for (let i = 1; i < lines.length; i++) {
      const line: string = lines[i];
      if (line.length === 0) {
        continue;
      }
      const colon: number = line.indexOf(':');
      if (colon <= 0) {
        out.push(line);
        continue;
      }
      const key: string = line.substring(0, colon).trim().toLowerCase();
      const val: string = line.substring(colon + 1).trim();
      if (key === 'dnt') {
        hasDnt = true;
      } else if (key === 'sec-gpc') {
        hasGpc = true;
      }
      if (key === 'user-agent') {
        hasUa = true;
        if (this.svc.isPrivacyOptOn('ua')) {
          out.push('User-Agent: ' + SPOOF_UA);
        } else {
          out.push(line);
        }
        continue;
      }
      if (key === 'x-client-data' && this.svc.isPrivacyOptOn('xclient')) {
        continue;
      }
      if (key === 'referer') {
        const rh: string = hostFromUrl(val);
        if (this.svc.isPrivacyOptOn('hideSearch') && isSearchReferer(rh)) {
          let cleaned: string = val;
          const rq: number = cleaned.indexOf('?');
          if (rq >= 0) {
            cleaned = cleaned.substring(0, rq);
          }
          out.push('Referer: ' + cleaned);
          continue;
        }
        if (this.svc.isPrivacyOptOn('referer') && rh !== this.host) {
          continue;
        }
        out.push(line);
        continue;
      }
      if (key === 'cookie' && this.svc.isPrivacyOptOn('cookie') && this.svc.getCookieTtl() <= 0) {
        const sourceHost: string = originHost.length > 0 ? originHost : refHost;
        if (sourceHost.length > 0 && sourceHost !== this.host &&
          !this.host.endsWith('.' + sourceHost) && !sourceHost.endsWith('.' + this.host)) {
          continue;
        }
      }
      if (key === 'dnt' || key === 'sec-gpc') {
        continue;
      }
      out.push(line);
    }
    if (this.svc.isPrivacyOptOn('dnt')) {
      if (!hasDnt) {
        out.push('DNT: 1');
      }
      if (!hasGpc) {
        out.push('Sec-GPC: 1');
      }
    } else {
      if (hasDnt) {
        out.push('DNT: 1');
      }
      if (hasGpc) {
        out.push('Sec-GPC: 1');
      }
    }
    if (this.svc.isPrivacyOptOn('ua') && !hasUa) {
      out.push('User-Agent: ' + SPOOF_UA);
    }
    const newHead: string = out.join('\r\n') + '\r\n\r\n';
    const hb: Uint8Array = asciiBytesOf(newHead);
    const earlyLen: number = this.earlyData !== null ? this.earlyData.byteLength : 0;
    const merged: Uint8Array = new Uint8Array(hb.length + earlyLen);
    merged.set(hb, 0);
    if (this.earlyData !== null) {
      merged.set(new Uint8Array(this.earlyData), hb.length);
    }
    this.rawRequest = bufferFromBytes(merged);
  }

  private async connectUpstream(): Promise<void> {
    try {
      const useUp: boolean = this.viaUpstream;
      let destHost: string = useUp ? this.svc.getUpstreamHost() : this.host;
      const destPort: number = useUp ? this.svc.getUpstreamPort() : this.port;
      let family: number = destHost.indexOf(':') >= 0 ? 2 : 1;
      if (!isIpLiteral(destHost)) {
        const addrs: connection.NetAddress[] = await connection.getAddressesByName(destHost);
        if (addrs === undefined || addrs === null || addrs.length === 0) {
          throw new Error('DNS 解析失败: ' + destHost);
        }
        destHost = addrs[0].address;
        const f: number | undefined = addrs[0].family;
        if (f !== undefined) {
          family = f;
        }
      }
      if (this.state === 4) {
        return;
      }
      const sock: socket.TCPSocket = socket.constructTCPSocketInstance();
      this.upstream = sock;
      sock.on('message', (info: socket.SocketMessageInfo) => {
        this.onUpstreamData(new Uint8Array(info.message));
      });
      sock.on('close', () => {
        this.shutdown();
      });
      sock.on('error', (err: BusinessError) => {
        this.fail('上游连接错误: ' + err.message, true);
      });
      await sock.connect({
        address: { address: destHost, port: destPort, family: family },
        timeout: 10000
      });
      if (this.state === 4) {
        return;
      }
      if (useUp) {
        if (this.isConnect && this.sniffMode) {
          // 已连上本机上游代理，但不立即发 CONNECT：先回 200 让客户端发 TLS ClientHello，嗅探 SNI 后判定
          this.state = 5;
          this.sendClientText('HTTP/1.1 200 Connection Established\r\nProxy-Agent: AdGod-Harmony\r\n\r\n');
          if (this.earlyData !== null) {
            this.sniffChunks.push(this.earlyData);
            this.sniffBytes += this.earlyData.byteLength;
          }
          for (let i = 0; i < this.queued.length; i++) {
            this.sniffChunks.push(this.queued[i]);
            this.sniffBytes += this.queued[i].byteLength;
          }
          this.queued = [];
          this.sniffTimer = setTimeout(() => {
            this.sniffTimer = -1;
            this.decideSniffed(new SniffResult());
          }, 1500);
          this.feedSniff();
        } else if (this.isConnect) {
          this.state = 3;
          this.sendUpstreamText('CONNECT ' + this.host + ':' + this.port + ' HTTP/1.1\r\nHost: ' +
            this.host + ':' + this.port + '\r\nProxy-Connection: keep-alive\r\n\r\n');
        } else {
          this.state = 2;
          this.flushInitialRequest();
          this.flushQueued();
        }
      } else {
        if (this.isConnect) {
          this.state = 2;
          this.sendClientText('HTTP/1.1 200 Connection Established\r\nProxy-Agent: AdGod-Harmony\r\n\r\n');
          if (this.earlyData !== null) {
            this.sendUpstream(this.earlyData);
          }
          this.flushQueued();
        } else {
          this.state = 2;
          this.flushInitialRequest();
          this.flushQueued();
        }
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.fail('建立连接失败: ' + err.message, true);
    }
  }

  private flushInitialRequest(): void {
    const raw: ArrayBuffer | null = this.rawRequest;
    if (raw !== null) {
      this.sendUpstream(raw);
    }
  }

  // ---------- TLS SNI 嗅探 ----------

  private feedSniff(): void {
    if (this.state !== 5 || this.sniffDecided || this.sniffChunks.length === 0) {
      return;
    }
    const all: Uint8Array = concatChunks(this.sniffChunks);
    const res: SniffResult = parseClientHelloSni(all);
    if (res.status === 0) {
      return;
    }
    this.decideSniffed(res);
  }

  private decideSniffed(res: SniffResult): void {
    if (this.state !== 5 || this.sniffDecided) {
      return;
    }
    this.sniffDecided = true;
    if (this.sniffTimer >= 0) {
      clearTimeout(this.sniffTimer);
      this.sniffTimer = -1;
    }
    const effective: string = res.status === 1 && res.host.length > 0 ? res.host : this.host;
    const decision: BlockDecision = adRuleStore.check(effective);
    if (decision.blocked) {
      this.host = effective;
      this.svc.pushLog('blocked', effective, this.port, 'CONNECT', decision.category, decision.rule,
        'HTTPS 隧道已拦截（按 SNI 域名）');
      this.shutdown();
      return;
    }
    this.host = effective;
    const viaText: string = '上游 ' + this.svc.getUpstreamHost() + ':' + this.svc.getUpstreamPort();
    this.svc.pushLog('allowed', effective, this.port, 'CONNECT',
      decision.category.length > 0 ? decision.category : '', decision.rule, '放行，' + viaText);
    this.state = 3;
    this.sendUpstreamText('CONNECT ' + effective + ':' + this.port + ' HTTP/1.1\r\nHost: ' +
      effective + ':' + this.port + '\r\nProxy-Connection: keep-alive\r\n\r\n');
  }

  private flushQueued(): void {
    const q: ArrayBuffer[] = [];
    for (let i = 0; i < this.queued.length; i++) {
      q.push(this.queued[i]);
    }
    this.queued = [];
    for (let i = 0; i < q.length; i++) {
      this.sendUpstream(q[i]);
    }
  }

  // ---------- 上游数据 ----------

  private onUpstreamData(data: Uint8Array): void {
    if (this.state === 4) {
      return;
    }
    if (this.state === 3) {
      // 等待上游 HTTP 代理对 CONNECT 的应答头
      const ab: ArrayBuffer = bufferFromBytes(data);
      this.upHeadChunks.push(ab);
      this.upHeadBytes += data.length;
      this.upHeadText += asciiOfChunk(ab);
      const end: number = this.upHeadText.indexOf('\r\n\r\n');
      if (end < 0) {
        if (this.upHeadBytes > MAX_HEADER_BYTES) {
          this.fail('上游代理应答头超长', true);
        }
        return;
      }
      const head: string = this.upHeadText.substring(0, end + 4);
      const statusLine: string = head.split('\r\n')[0];
      const statusParts: string[] = statusLine.split(' ');
      const code: string = statusParts.length >= 2 ? statusParts[1] : '';
      const all: Uint8Array = concatChunks(this.upHeadChunks);
      const rest: Uint8Array = all.slice(end + 4);
      if (code === '200') {
        this.state = 2;
        if (!this.sniffMode) {
          this.sendClientText('HTTP/1.1 200 Connection Established\r\nProxy-Agent: AdGod-Harmony\r\n\r\n');
        }
        if (rest.length > 0) {
          this.sendClient(bufferFromBytes(rest));
        }
        if (this.earlyData !== null) {
          this.sendUpstream(this.earlyData);
        }
        if (this.sniffMode) {
          for (let i = 0; i < this.sniffChunks.length; i++) {
            this.sendUpstream(this.sniffChunks[i]);
          }
          this.sniffChunks = [];
        }
        this.flushQueued();
      } else {
        this.fail('上游代理拒绝 CONNECT，状态=' + code, true);
      }
      return;
    }
    if (this.state === 2) {
      this.sendClient(bufferFromBytes(data));
    }
  }

  // ---------- 有序发送 ----------

  private async runClientSend(data: ArrayBuffer | string): Promise<void> {
    if (this.state === 4) {
      return;
    }
    try {
      await this.client.send({ data: data });
    } catch (e) {
      // 客户端已断开：无需再处理
    }
  }

  private async runUpSend(sock: socket.TCPSocket, data: ArrayBuffer): Promise<void> {
    if (this.state === 4) {
      return;
    }
    try {
      await sock.send({ data: data });
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.fail('上游发送失败: ' + err.message, true);
    }
  }

  private async runUpSendText(sock: socket.TCPSocket, text: string): Promise<void> {
    if (this.state === 4) {
      return;
    }
    try {
      await sock.send({ data: text });
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.fail('上游发送失败: ' + err.message, true);
    }
  }

  private sendClient(data: ArrayBuffer): void {
    this.clientChain = this.clientChain.then(() => this.runClientSend(data));
  }

  private sendClientText(text: string): void {
    this.clientChain = this.clientChain.then(() => this.runClientSend(text));
  }

  private sendUpstream(data: ArrayBuffer): void {
    const sock: socket.TCPSocket | null = this.upstream;
    if (sock === null) {
      return;
    }
    this.upChain = this.upChain.then(() => this.runUpSend(sock, data));
  }

  private sendUpstreamText(text: string): void {
    const sock: socket.TCPSocket | null = this.upstream;
    if (sock === null) {
      return;
    }
    this.upChain = this.upChain.then(() => this.runUpSendText(sock, text));
  }

  // ---------- 拒绝 / 失败 / 关闭 ----------

  private rejectClient(status: string): void {
    if (this.state === 4) {
      return;
    }
    this.state = 1; // 不再解析后续数据，等待发送响应后关闭
    if (status === '400 Bad Request' || status.startsWith('431')) {
      this.svc.pushLog('error', this.host, this.port, this.method, '', '', '请求解析失败: ' + status);
    }
    const resp: string = 'HTTP/1.1 ' + status + '\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 0\r\nConnection: close\r\n\r\n';
    this.clientChain = this.clientChain.then(() => this.doReject(resp));
  }

  private async doReject(resp: string): Promise<void> {
    try {
      await this.client.send({ data: resp });
    } catch (e) {
      // 忽略
    }
    this.shutdown();
  }

  private clearSniffTimer(): void {
    if (this.sniffTimer >= 0) {
      clearTimeout(this.sniffTimer);
      this.sniffTimer = -1;
    }
  }

  private fail(reason: string, notifyClient: boolean): void {
    if (this.state === 4) {
      return;
    }
    this.clearSniffTimer();
    this.svc.pushLog('error', this.host, this.port, this.method, '', '', reason);
    const shouldNotify: boolean = notifyClient && this.state !== 2;
    this.state = 4;
    const up: socket.TCPSocket | null = this.upstream;
    this.upstream = null;
    if (up !== null) {
      up.close().catch((err: BusinessError) => {
        void err;
      });
    }
    this.svc.onSessionClosed(this);
    if (shouldNotify) {
      this.closeAfter502();
    } else {
      this.client.close().catch((err: BusinessError) => {
        void err;
      });
    }
  }

  private async closeAfter502(): Promise<void> {
    try {
      await this.client.send({ data: 'HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' });
    } catch (e) {
      // 忽略
    }
    this.client.close().catch((err: BusinessError) => {
      void err;
    });
  }

  /** 主动关闭本会话（停止服务时也会调用） */
  shutdown(): void {
    if (this.state === 4) {
      return;
    }
    this.clearSniffTimer();
    this.state = 4;
    const up: socket.TCPSocket | null = this.upstream;
    this.upstream = null;
    if (up !== null) {
      up.close().catch((err: BusinessError) => {
        void err;
      });
    }
    this.client.close().catch((err: BusinessError) => {
      void err;
    });
    this.svc.onSessionClosed(this);
  }
}

/**
 * 本地过滤代理服务（单例）。
 * 监听 127.0.0.1:<port>，作为 HTTP 代理供 sing-box 的出站连接；
 * 放行的流量可再转发到上游 HTTP 代理（默认指向 sing-box 的本机入站 127.0.0.1:7890），
 * 由上游把流量交回 sing-box 的节点出站，避免 AdGod 自己的外联流量再次进入 VPN 形成回环。
 */
export class FilterProxyService {
  private server: socket.TCPSocketServer | null = null;
  private running: boolean = false;
  private port: number = 8888;
  private upstreamEnabled: boolean = true;
  private upstreamHost: string = '127.0.0.1';
  private upstreamPort: number = 7890;
  private optStripTracking: boolean = true;
  private optHideSearch: boolean = true;
  private optSendDnt: boolean = true;
  private optHideReferer: boolean = true;
  private optStripXClient: boolean = true;
  private optSpoofUa: boolean = false;
  private optBlockThirdCookie: boolean = true;
  private extraTrackParams: string[] = [];
  private cookieTtlMin: number = 0;
  private total: number = 0;
  private blocked: number = 0;
  private allowed: number = 0;
  private errors: number = 0;
  private blockedAds: number = 0;
  private blockedPrivacy: number = 0;
  private blockedSecurity: number = 0;
  private blockedAnnoyances: number = 0;
  private blockedCustom: number = 0;
  private blockedOther: number = 0;
  private trendBuckets: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  private trendKey: number = 0;
  private lastError: string = '';
  private logs: FilterLogEntry[] = [];
  private logSeq: number = 0;
  private sessions: Set<ClientSession> = new Set<ClientSession>();
  private prefs: preferences.Preferences | null = null;
  private settingsLoaded: boolean = false;

  /** 读取持久化设置；context 仅在首次调用时需要 */
  loadSettings(context: common.Context): void {
    if (this.settingsLoaded) {
      return;
    }
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: STORE_NAME });
      statsStore.init(context);
      const p: number = this.prefs.getSync(KEY_PORT, 8888) as number;
      const ue: boolean = this.prefs.getSync(KEY_UP_ENABLED, true) as boolean;
      const uh: string = this.prefs.getSync(KEY_UP_HOST, '127.0.0.1') as string;
      const up: number = this.prefs.getSync(KEY_UP_PORT, 7890) as number;
      if (!isNaN(p) && p >= 1024 && p <= 65535) {
        this.port = p;
      }
      this.upstreamEnabled = ue;
      if (uh.length > 0) {
        this.upstreamHost = uh;
      }
      if (!isNaN(up) && up >= 1 && up <= 65535) {
        this.upstreamPort = up;
      }
      this.optStripTracking = this.prefs.getSync(KEY_OPT_STRIP, true) as boolean;
      this.optHideSearch = this.prefs.getSync(KEY_OPT_HIDE_SEARCH, true) as boolean;
      this.optSendDnt = this.prefs.getSync(KEY_OPT_DNT, true) as boolean;
      this.optHideReferer = this.prefs.getSync(KEY_OPT_REFERER, true) as boolean;
      this.optStripXClient = this.prefs.getSync(KEY_OPT_XCLIENT, true) as boolean;
      this.optSpoofUa = this.prefs.getSync(KEY_OPT_UA, false) as boolean;
      this.optBlockThirdCookie = this.prefs.getSync(KEY_OPT_COOKIE, true) as boolean;
      const extra: string = this.prefs.getSync(KEY_OPT_EXTRA_TRACK, '[]') as string;
      this.cookieTtlMin = this.prefs.getSync(KEY_OPT_COOKIE_TTL, 0) as number;
      try {
        const arr: string[] = JSON.parse(extra) as string[];
        this.extraTrackParams = arr !== undefined && arr !== null ? arr : [];
      } catch (e2) {
        this.extraTrackParams = [];
      }
    } catch (e) {
      // 使用默认值
    }
    this.settingsLoaded = true;
  }

  private saveSettings(): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(KEY_PORT, this.port);
      this.prefs.putSync(KEY_UP_ENABLED, this.upstreamEnabled);
      this.prefs.putSync(KEY_UP_HOST, this.upstreamHost);
      this.prefs.putSync(KEY_UP_PORT, this.upstreamPort);
      this.prefs.putSync(KEY_OPT_STRIP, this.optStripTracking);
      this.prefs.putSync(KEY_OPT_HIDE_SEARCH, this.optHideSearch);
      this.prefs.putSync(KEY_OPT_DNT, this.optSendDnt);
      this.prefs.putSync(KEY_OPT_REFERER, this.optHideReferer);
      this.prefs.putSync(KEY_OPT_XCLIENT, this.optStripXClient);
      this.prefs.putSync(KEY_OPT_UA, this.optSpoofUa);
      this.prefs.putSync(KEY_OPT_COOKIE, this.optBlockThirdCookie);
      this.prefs.putSync(KEY_OPT_EXTRA_TRACK, JSON.stringify(this.extraTrackParams));
      this.prefs.putSync(KEY_OPT_COOKIE_TTL, this.cookieTtlMin);
      this.prefs.flush();
    } catch (e) {
      // 忽略持久化失败
    }
  }

  /** 未运行时只保存设置，不启动监听 */
  saveSettingsOnly(port: number, upEnabled: boolean, upHost: string, upPort: number): void {
    this.port = port;
    this.upstreamEnabled = upEnabled;
    this.upstreamHost = upHost.length > 0 ? upHost : '127.0.0.1';
    this.upstreamPort = upPort;
    this.saveSettings();
  }

  isRunning(): boolean {
    return this.running;
  }

  isUpstreamOn(): boolean {
    return this.upstreamEnabled;
  }

  getUpstreamHost(): string {
    return this.upstreamHost;
  }

  getUpstreamPort(): number {
    return this.upstreamPort;
  }

  getPort(): number {
    return this.port;
  }

  /** 跟踪保护开关（只对明文 HTTP 请求生效） */
  isPrivacyOptOn(key: string): boolean {
    if (key === 'strip') {
      return this.optStripTracking;
    }
    if (key === 'hideSearch') {
      return this.optHideSearch;
    }
    if (key === 'dnt') {
      return this.optSendDnt;
    }
    if (key === 'referer') {
      return this.optHideReferer;
    }
    if (key === 'xclient') {
      return this.optStripXClient;
    }
    if (key === 'ua') {
      return this.optSpoofUa;
    }
    if (key === 'cookie') {
      return this.optBlockThirdCookie;
    }
    return false;
  }

  setPrivacyOpt(key: string, on: boolean): void {
    if (key === 'strip') {
      this.optStripTracking = on;
    } else if (key === 'hideSearch') {
      this.optHideSearch = on;
    } else if (key === 'dnt') {
      this.optSendDnt = on;
    } else if (key === 'referer') {
      this.optHideReferer = on;
    } else if (key === 'xclient') {
      this.optStripXClient = on;
    } else if (key === 'ua') {
      this.optSpoofUa = on;
    } else if (key === 'cookie') {
      this.optBlockThirdCookie = on;
    }
    this.saveSettings();
  }

  hasHttpRewrite(): boolean {
    return this.optStripTracking || this.optHideReferer || this.optStripXClient ||
      this.optSpoofUa || this.optSendDnt || this.optHideSearch || this.optBlockThirdCookie;
  }

  isTrackParam(key: string): boolean {
    return isTrackingParam(key, this.extraTrackParams);
  }

  getExtraTrackingParams(): string[] {
    return this.extraTrackParams.slice();
  }

  addTrackingParam(raw: string): string {
    const p: string = raw.trim().toLowerCase().replace(/^[?&]+/, '');
    if (p.length === 0 || p.length > 40 || !/^[a-z0-9_.-]+$/.test(p)) {
      return '参数名格式无效（仅支持字母、数字、下划线）';
    }
    if (p.startsWith('utm_') || TRACKING_PARAMS.indexOf(p) >= 0 || this.extraTrackParams.indexOf(p) >= 0) {
      return '该跟踪参数已在列表中';
    }
    this.extraTrackParams.push(p);
    this.saveSettings();
    return '';
  }

  removeTrackingParam(raw: string): void {
    const p: string = raw.trim().toLowerCase();
    const out: string[] = [];
    for (let i = 0; i < this.extraTrackParams.length; i++) {
      if (this.extraTrackParams[i] !== p) {
        out.push(this.extraTrackParams[i]);
      }
    }
    this.extraTrackParams = out;
    this.saveSettings();
  }

  getCookieTtl(): number {
    return this.cookieTtlMin;
  }

  setCookieTtl(min: number): void {
    if (isNaN(min) || min < 0) {
      return;
    }
    this.cookieTtlMin = Math.floor(min);
    this.saveSettings();
  }

  /** 启动监听；成功返回空串，失败返回错误描述 */
  async start(port: number, upEnabled: boolean, upHost: string, upPort: number): Promise<string> {
    if (this.running) {
      await this.stop();
    }
    this.port = port;
    this.upstreamEnabled = upEnabled;
    this.upstreamHost = upHost.length > 0 ? upHost : '127.0.0.1';
    this.upstreamPort = upPort;
    this.saveSettings();
    if (!adRuleStore.isReady()) {
      return '规则仓库尚未初始化';
    }
    let server: socket.TCPSocketServer | null = null;
    try {
      server = socket.constructTCPSocketServerInstance();
      server.on('connect', (conn: socket.TCPSocketConnection) => {
        this.onClient(conn);
      });
      server.on('error', (err: BusinessError) => {
        this.lastError = '服务端错误: ' + err.code + ' ' + err.message;
        this.pushLog('error', '', 0, '', '', '', this.lastError);
      });
      await server.listen({ address: '127.0.0.1', port: port, family: 1 });
      this.server = server;
      this.running = true;
      this.lastError = '';
      this.pushLog('info', '', 0, '', '', '', '保护已启动，监听 127.0.0.1:' + port +
        (this.upstreamEnabled ? ('，上游 ' + this.upstreamHost + ':' + this.upstreamPort) : '，直连模式'));
      return '';
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      const msg: string = '监听 127.0.0.1:' + port + ' 失败: ' + err.code + ' ' + err.message;
      this.lastError = msg;
      this.running = false;
      this.server = null;
      this.pushLog('error', '', 0, '', '', '', msg);
      return msg;
    }
  }

  async stop(): Promise<void> {
    const wasRunning: boolean = this.running;
    this.running = false;
    const list: ClientSession[] = [];
    this.sessions.forEach((s: ClientSession) => {
      list.push(s);
    });
    for (let i = 0; i < list.length; i++) {
      list[i].shutdown();
    }
    this.sessions.clear();
    const srv: socket.TCPSocketServer | null = this.server;
    this.server = null;
    if (srv !== null) {
      try {
        await srv.close();
      } catch (e) {
        // 忽略关闭异常
      }
    }
    if (wasRunning) {
      this.pushLog('info', '', 0, '', '', '', '保护已停止，端口已释放');
    }
    statsStore.persistNow();
  }

  private onClient(conn: socket.TCPSocketConnection): void {
    if (!this.running) {
      conn.close().catch((err: BusinessError) => {
        void err;
      });
      return;
    }
    const session: ClientSession = new ClientSession(this, conn);
    this.sessions.add(session);
    session.begin();
  }

  onSessionClosed(session: ClientSession): void {
    this.sessions.delete(session);
  }

  pushLog(action: string, host: string, port: number, method: string, category: string, rule: string,
    detail: string): void {
    this.logSeq += 1;
    const entry: FilterLogEntry = new FilterLogEntry();
    entry.seq = this.logSeq;
    entry.time = nowTimeText();
    entry.host = host;
    entry.port = port;
    entry.method = method;
    entry.action = action;
    entry.category = category;
    entry.rule = rule;
    entry.detail = detail;
    if (action === 'blocked') {
      this.blocked += 1;
      this.total += 1;
      if (category === '广告域名') {
        this.blockedAds += 1;
      } else if (category === '隐私与追踪') {
        this.blockedPrivacy += 1;
      } else if (category === '安全防护') {
        this.blockedSecurity += 1;
      } else if (category === '骚扰拦截') {
        this.blockedAnnoyances += 1;
      } else if (category === '自定义拦截') {
        this.blockedCustom += 1;
      } else {
        this.blockedOther += 1;
      }
      this.bumpTrend();
    } else if (action === 'allowed') {
      this.allowed += 1;
      this.total += 1;
      this.bumpTrend();
    } else if (action === 'error') {
      this.errors += 1;
    }
    if (action === 'blocked' || action === 'allowed' || action === 'error') {
      statsStore.record(host, action, category);
    }
    this.logs.unshift(entry);
    if (this.logs.length > MAX_LOGS) {
      this.logs.pop();
    }
  }

  private touchTrend(): void {
    const key: number = Math.floor(new Date().getTime() / 60000);
    if (this.trendKey === 0) {
      this.trendKey = key;
      return;
    }
    const diff: number = key - this.trendKey;
    if (diff <= 0) {
      return;
    }
    if (diff >= this.trendBuckets.length) {
      for (let i = 0; i < this.trendBuckets.length; i++) {
        this.trendBuckets[i] = 0;
      }
    } else {
      const next: number[] = [];
      for (let i = diff; i < this.trendBuckets.length; i++) {
        next.push(this.trendBuckets[i]);
      }
      while (next.length < this.trendBuckets.length) {
        next.push(0);
      }
      this.trendBuckets = next;
    }
    this.trendKey = key;
  }

  private bumpTrend(): void {
    this.touchTrend();
    if (this.trendBuckets.length > 0) {
      this.trendBuckets[this.trendBuckets.length - 1] += 1;
    }
  }

  getLogs(): FilterLogEntry[] {
    const out: FilterLogEntry[] = [];
    for (let i = 0; i < this.logs.length; i++) {
      out.push(this.logs[i]);
    }
    return out;
  }

  clearLogs(): void {
    this.logs = [];
  }

  getSnapshot(): ProxySnapshot {
    const s: ProxySnapshot = new ProxySnapshot();
    s.running = this.running;
    s.port = this.port;
    s.upstreamEnabled = this.upstreamEnabled;
    s.upstreamHost = this.upstreamHost;
    s.upstreamPort = this.upstreamPort;
    s.total = this.total;
    s.blocked = this.blocked;
    s.allowed = this.allowed;
    s.errors = this.errors;
    s.active = this.sessions.size;
    s.lastError = this.lastError;
    s.blockedAds = this.blockedAds;
    s.blockedPrivacy = this.blockedPrivacy;
    s.blockedSecurity = this.blockedSecurity;
    s.blockedAnnoyances = this.blockedAnnoyances;
    s.blockedCustom = this.blockedCustom;
    s.blockedOther = this.blockedOther;
    this.touchTrend();
    const tr: number[] = [];
    for (let i = 0; i < this.trendBuckets.length; i++) {
      tr.push(this.trendBuckets[i]);
    }
    s.trend = tr;
    s.optStripTracking = this.optStripTracking;
    s.optHideSearch = this.optHideSearch;
    s.optSendDnt = this.optSendDnt;
    s.optHideReferer = this.optHideReferer;
    s.optStripXClient = this.optStripXClient;
    s.optSpoofUa = this.optSpoofUa;
    s.optBlockThirdCookie = this.optBlockThirdCookie;
    s.extraTrackParams = this.extraTrackParams.slice();
    s.cookieTtlMin = this.cookieTtlMin;
    return s;
  }
}

/** 全局单例 */
export const filterProxyService: FilterProxyService = new FilterProxyService();