import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import vm from 'node:vm';

const script = readFileSync(new URL('../../override.js', import.meta.url), 'utf8');
const sandbox = vm.createContext({});
vm.runInContext(script, sandbox);
const run = input => JSON.parse(JSON.stringify(sandbox.main(input)));

for (const proxies of [[], [{ name: '美国 x2', server: '1.1.1.1' }],
    [{ name: '日本 1x', server: 'node.example.com' }, { name: '香港', server: '2.2.2.2' }]]) {
    const result = run({ proxies, 'mixed-port': 9999, rules: ['MATCH,DIRECT'] });
    const names = new Set(['DIRECT', 'REJECT', ...proxies.map(p => p.name),
        ...result['proxy-groups'].map(g => g.name)]);
    assert.equal(result['mixed-port'], 7890);
    assert.equal(result['find-process-mode'], 'off');
    assert.ok(!result.rules.some(rule => rule.includes('PROCESS-')));
    for (const group of result['proxy-groups']) {
        assert.ok(group.proxies.length > 0, `Empty group: ${group.name}`);
        for (const target of group.proxies) assert.ok(names.has(target), `Unknown group target: ${target}`);
    }
    for (const rule of result.rules) {
        const parts = rule.split(',');
        const target = parts.at(-1) === 'no-resolve' ? parts.at(-2) : parts.at(-1);
        assert.ok(names.has(target), `Unknown rule target: ${target}`);
    }
    assert.equal(result.rules.includes('DOMAIN-SUFFIX,dmm.co.jp,节点组-🇯🇵日本'),
        proxies.some(p => p.name.includes('日本')));
}

const subscription = {
    proxies: [{ name: '日本', server: 'node.airport.example' }],
    dns: { 'nameserver-policy': {
        '+.airport.example': ['https://airport.example/dns-query'],
        '+.steamcontent.com': ['https://untrusted.example/dns-query'],
    } },
};
const first = run(structuredClone(subscription));
assert.deepEqual(first.dns['proxy-server-nameserver-policy'], {
    'node.airport.example': ['https://airport.example/dns-query'],
});
assert.deepEqual(Object.keys(first.dns['nameserver-policy']), ['geosite:gfw']);
// Repeated calls must not share or accumulate template data.
first.dns['nameserver-policy']['geosite:gfw'].push('bad');
assert.ok(!run(structuredClone(subscription)).dns['nameserver-policy']['geosite:gfw'].includes('bad'));
console.log('JS runtime checks passed (empty nodes, high multiplier, regions, subscription DNS, repeated calls).');

export function kernelConfig() {
    // A local test proxy lets mihomo parse the actual JS result without any subscription.
    return run({ proxies: [{ name: '日本测试', type: 'socks5', server: '127.0.0.1', port: 1080 }] });
}

const args = globalThis.process?.argv ?? [];
if (args[2] === '--config-output') {
    writeFileSync(args[3], JSON.stringify(kernelConfig(), null, 2));
}
