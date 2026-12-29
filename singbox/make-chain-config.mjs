// 基于 sing-box 1.1.5 内置配置生成「sing-box → AdGod → sing-box 回环入站 → 节点」串联配置
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const basePath = join(here, 'singbox-1.1.5-base-config.json');
const outPath = join(here, 'singbox-adgod-chain-config.json');
const snippetPath = join(here, 'singbox-adgod-snippet.json');

const cfg = JSON.parse(readFileSync(basePath, 'utf8'));

// 1) 追加 AdGod HTTP 出站
const ADGOD_TAG = 'ADGOD';
cfg.outbounds = (cfg.outbounds || []).filter((o) => o && o.tag !== ADGOD_TAG);
cfg.outbounds.push({
  type: 'http',
  tag: ADGOD_TAG,
  server: '127.0.0.1',
  server_port: 8888
});

// 2) 在 tun-in 完成 sniff / DNS 劫持 / QUIC 拒绝之后，把其余 tun-in 流量整体交给 AdGod
const rules = cfg.route.rules;
let insertAt = -1;
for (let i = 0; i < rules.length; i++) {
  if (rules[i] && rules[i].action === 'route-options') {
    insertAt = i + 1;
    break;
  }
}
if (insertAt < 0) {
  // 回退：放在 sniff / hijack-dns 规则之后
  insertAt = 0;
  for (let i = 0; i < rules.length; i++) {
    if (rules[i] && (rules[i].action === 'sniff' || rules[i].action === 'hijack-dns')) {
      insertAt = i + 1;
    }
  }
}
const adgodRule = { inbound: ['tun-in'], outbound: ADGOD_TAG };
cfg.route.rules = rules.filter((r) => !(r && r.inbound && r.inbound.length === 1 && r.inbound[0] === 'tun-in' && r.outbound === ADGOD_TAG));
cfg.route.rules.splice(insertAt, 0, adgodRule);

// 3) 回环入站（AdGod 的上游）沿用内置 mixed-in 127.0.0.1:7890，不走 ADGOD 规则（inbound 不是 tun-in）
writeFileSync(outPath, JSON.stringify(cfg, null, 2) + '\n', 'utf8');

const snippet = {
  note: '把 outbound 追加到 outbounds，把 rule 插入到 route.rules 的 sniff/hijack-dns/route-options 之后、业务路由规则之前',
  outbound: { type: 'http', tag: ADGOD_TAG, server: '127.0.0.1', server_port: 8888 },
  routeRule: adgodRule,
  returnInbound: { type: 'mixed', tag: 'mixed-in', listen: '127.0.0.1', listen_port: 7890 },
  adgodUpstream: '127.0.0.1:7890'
};
writeFileSync(snippetPath, JSON.stringify(snippet, null, 2) + '\n', 'utf8');

console.log('insertAt=' + insertAt);
console.log('outbounds=' + cfg.outbounds.length + ' rules=' + cfg.route.rules.length);
console.log('wrote ' + outPath);