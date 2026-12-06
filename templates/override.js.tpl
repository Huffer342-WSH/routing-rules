// Resolve only node server domains; never import airport policies for user traffic.
function airportDnsPolicy(sources, generic = 'https://dns.alidns.com/dns-query') {
    const list = value => [...new Set((Array.isArray(value) ? value : [value])
        .filter(x => typeof x === 'string' && x.length && !x.includes('#')))];
    const normalize = host => typeof host === 'string' ? host.toLowerCase().replace(/\.$/, '') : '';
    const domain = host => host.includes('.') && !host.includes(':') &&
        !/^\d+\.\d+\.\d+\.\d+$/.test(host) && /^[a-z0-9_.-]+$/.test(host);
    function match(pattern, host) {
        pattern = normalize(pattern);
        if (pattern === host) return 10000 + pattern.length;
        if (pattern.startsWith('+.')) {
            const base = pattern.slice(2);
            return host === base || host.endsWith('.' + base) ? base.length : -1;
        }
        if (pattern.startsWith('*.')) {
            const base = pattern.slice(2), prefix = host.slice(0, -(base.length + 1));
            return host.endsWith('.' + base) && prefix && !prefix.includes('.') ? base.length + 1 : -1;
        }
        return -1;
    }
    function selected(policy, host) {
        const hits = Object.entries(policy || {}).flatMap(([key, value]) =>
            key.split(',').map(pattern => ({score: match(pattern.trim(), host), value})))
            .filter(x => x.score >= 0).sort((a, b) => b.score - a.score);
        return hits.length ? list(hits[0].value) : [];
    }
    const result = {};
    for (const source of sources) {
        const dns = source.dns || {};
        for (const node of source.proxies || []) {
            const host = normalize(node.server);
            if (!domain(host)) continue;
            let servers = selected(dns['proxy-server-nameserver-policy'], host);
            if (!servers.length) servers = selected(dns['nameserver-policy'], host);
            if (!servers.length) servers = list(dns['proxy-server-nameserver']);
            if (!servers.length) servers = list(dns.nameserver);
            result[host] = [...new Set([...(result[host] || []), ...(servers.length ? servers : [generic])])];
        }
    }
    return result;
}

function main(config) {
    const nodeDnsPolicy = airportDnsPolicy([{dns: config.dns, proxies: config.proxies}]);

    // 自动测速/选择节点组的测试间隔，单位：秒
    const autoSelectInterval = 600;
    const netTestUrl = 'https://www.gstatic.com/generate_204';

    const shared = /* SHARED_CONFIG */;
    Object.assign(config, shared);
    // Retain subscription DNS only for node server domains.
    config.dns["proxy-server-nameserver-policy"] = nodeDnsPolicy;

    // ===================================
    // 节点组配置
    // ===================================

    const ICON_BASE = 'https://raw.githubusercontent.com/Huffer342-WSH/routing-rules/refs/heads/main/icon';
    const INVALID_NODE_PATTERN = /剩余|套餐|网址|客服|过滤|时间|境外/;
    const AI_REGION_NAMES = ['美国', '日本', '新加坡', '台湾', '英国', '韩国', '法国', '德国'];
    const SERVICE_GROUP_META_LIST = [
        ['战网', 'Battle.png'],
        ['Telegram', 'Telegram.png'],
        ['微软服务 - CN', 'Microsoft.png'],
        ['微软服务', 'Microsoft.png'],
    ];

    /**
     * 从“节点名数组”中过滤高倍率节点，返回仍可用于自动测速的节点名数组。
     * @param {string[]} proxyNodeNames 节点名字数组
     * @returns {string[]} 节点名字数组
     */
    function filterHighMultiplierNodes(proxyNodeNames) {
        const regex = /(\d+\.?\d*)\s*[倍xX]|[倍xX]\s*(\d+\.?\d*)/;
        return proxyNodeNames.filter(name => {
            const match = name.match(regex);
            if (!match) return true;
            const num = parseFloat(match[1] || match[2]);
            return num <= 1;
        });
    }

    /**
     * 创建一个 select 类型的“节点组元素”。
     * @param {string} groupName 节点组名字
     * @param {string[]} proxyOptionNames 节点组候选项名字数组，可包含节点名、节点组名和 DIRECT
     * @param {string} [iconUrl] 图标地址
     * @returns {object} 节点组元素
     */
    function createSelectGroupItem(groupName, proxyOptionNames, iconUrl) {
        return {
            name: groupName,
            ...(iconUrl ? { icon: iconUrl } : {}),
            type: 'select',
            proxies: [...new Set(proxyOptionNames)],
        };
    }

    /**
     * 创建一个 url-test 类型的“节点组元素”。
     * @param {string} groupName 节点组名字
     * @param {string[]} proxyNodeNames 参与测速的节点名字数组
     * @param {object} [options] 覆盖默认测速参数
     * @returns {object|null} 节点组元素；无测速候选时返回 null
     */
    function createUrlTestGroupItem(groupName, proxyNodeNames, options = {}) {
        if (proxyNodeNames.length === 0) return null;
        return {
            name: groupName,
            type: 'url-test',
            proxies: proxyNodeNames,
            url: netTestUrl,
            interval: autoSelectInterval,
            ...options,
        };
    }

    /**
     * 创建一个 load-balance 类型的“节点组元素”。
     * @param {string} groupName 节点组名字
     * @param {string[]} proxyNodeNames 参与负载均衡的节点名字数组
     * @param {string} strategy 负载均衡策略
     * @returns {object|null} 节点组元素；无测速候选时返回 null
     */
    function createLoadBalanceGroupItem(groupName, proxyNodeNames, strategy) {
        if (proxyNodeNames.length === 0) return null;
        return {
            name: groupName,
            type: 'load-balance',
            proxies: proxyNodeNames,
            url: netTestUrl,
            interval: autoSelectInterval,
            strategy,
            lazy: true,
        };
    }

    /**
     * 根据地区规则创建一组地区节点组元素：手动选择组 + 自动测速组。
     * @param {string[]} usableProxyNodeNames 可用节点名字数组
     * @param {object} regionMatcher 地区匹配规则
     * @returns {object|null} 地区节点组结果，包含两个节点组元素
     */
    function createRegionGroupItems(usableProxyNodeNames, regionMatcher) {
        const matchedProxyNodeNames = usableProxyNodeNames.filter(proxyNodeName =>
            regionMatcher.match.some(pattern => pattern.test(proxyNodeName))
        );

        if (matchedProxyNodeNames.length === 0) return null;

        const regionSelectGroupName = `节点组-${regionMatcher.emoji}${regionMatcher.name}`;
        const regionAutoGroupName = `♻️${regionMatcher.emoji}${regionMatcher.name}-自动选择`;
        const autoGroupItem = createUrlTestGroupItem(
            regionAutoGroupName,
            filterHighMultiplierNodes(matchedProxyNodeNames),
            { interval: 300, tolerance: 50 }
        );
        const regionProxyOptionNames = [
            ...(autoGroupItem ? [regionAutoGroupName] : []),
            ...matchedProxyNodeNames,
        ];

        return {
            regionName: regionMatcher.name,
            autoGroupItem,
            selectGroupItem: createSelectGroupItem(
                regionSelectGroupName,
                regionProxyOptionNames
            ),
        };
    }

    // 地区识别规则。英文缩写按完整片段匹配，避免 US 误命中 AUS。
    const regionMatchers = [
        { name: '美国', emoji: '🇺🇸', match: [/美国/, /(^|[^A-Z])US(?=$|[^A-Z])/, /States/, /🇺🇸/] },
        { name: '香港', emoji: '🇭🇰', match: [/香港/, /(^|[^A-Z])HK(?=$|[^A-Z])/, /Hong/, /🇭🇰/] },
        { name: '台湾', emoji: '🇹🇼', match: [/台湾/, /(^|[^A-Z])TW(?=$|[^A-Z])/, /Tai/, /🇹🇼/] },
        { name: '日本', emoji: '🇯🇵', match: [/日本/, /(^|[^A-Z])JP(?=$|[^A-Z])/, /Japan/, /🇯🇵/] },
        { name: '新加坡', emoji: '🇸🇬', match: [/新加坡/, /(^|[^A-Z])SG(?=$|[^A-Z])/, /Singapore/, /🇸🇬/] },
        { name: '韩国', emoji: '🇰🇷', match: [/韩国/, /(^|[^A-Z])KR(?=$|[^A-Z])/, /Korea/, /🇰🇷/] },
        { name: '英国', emoji: '🇬🇧', match: [/英国/, /(^|[^A-Z])UK(?=$|[^A-Z])/, /Kingdom/, /🇬🇧/] },
        { name: '法国', emoji: '🇫🇷', match: [/法国/, /(^|[^A-Z])FR(?=$|[^A-Z])/, /France/, /🇫🇷/] },
        { name: '德国', emoji: '🇩🇪', match: [/德国/, /(^|[^A-Z])DE(?=$|[^A-Z])/, /Germany/, /🇩🇪/] },
        { name: '澳大利亚', emoji: '🇦🇺', match: [/澳大利亚/, /(^|[^A-Z])AU(?=$|[^A-Z])/, /Australia/, /🇦🇺/] },
        { name: '加拿大', emoji: '🇨🇦', match: [/加拿大/, /(^|[^A-Z])CA(?=$|[^A-Z])/, /Canada/, /🇨🇦/] },
        { name: '土耳其', emoji: '🇹🇷', match: [/土耳其/, /(^|[^A-Z])TR(?=$|[^A-Z])/, /Turkey/, /🇹🇷/] },
        { name: '阿根廷', emoji: '🇦🇷', match: [/阿根廷/, /(^|[^A-Z])AR(?=$|[^A-Z])/, /Argentina/, /🇦🇷/] },
        { name: '印度', emoji: '🇮🇳', match: [/印度/, /(^|[^A-Z])IN(?=$|[^A-Z])/, /India/, /🇮🇳/] },
        { name: '越南', emoji: '🇻🇳', match: [/越南/, /(^|[^A-Z])VN(?=$|[^A-Z])/, /Vietnam/, /🇻🇳/] },
        { name: '俄罗斯', emoji: '🇷🇺', match: [/俄罗斯/, /(^|[^A-Z])RU(?=$|[^A-Z])/, /Russia/, /🇷🇺/] },
    ];

    // ===================================
    // 节点组生成
    // ===================================

    // NodeNames: 真实节点的 name 字段数组。
    const rawProxyNodeNames = (config.proxies || []).map(proxy => proxy.name);
    const usableProxyNodeNames = rawProxyNodeNames.filter(name => !INVALID_NODE_PATTERN.test(name));
    const autoTestProxyNodeNames = filterHighMultiplierNodes(usableProxyNodeNames);

    // GroupItems: 完整节点组对象数组，会写入 config['proxy-groups']。
    const autoProxyGroupItems = [];
    const regionSelectGroupItems = [];
    const serviceProxyGroupItems = [];

    // GroupNames: 节点组名字数组；OptionNames: Clash proxies 候选项名字数组。
    const regionSelectGroupNames = [];
    const aiAutoProxyNodeNames = [];
    const aiProxyOptionNames = [];

    regionMatchers.forEach(regionMatcher => {
        const regionGroupItems = createRegionGroupItems(usableProxyNodeNames, regionMatcher);
        if (!regionGroupItems) return;

        if (regionGroupItems.autoGroupItem) {
            autoProxyGroupItems.push(regionGroupItems.autoGroupItem);
        }
        regionSelectGroupItems.push(regionGroupItems.selectGroupItem);
        regionSelectGroupNames.push(regionGroupItems.selectGroupItem.name);

        if (AI_REGION_NAMES.includes(regionGroupItems.regionName)) {
            aiProxyOptionNames.push(regionGroupItems.selectGroupItem.name);
            if (regionGroupItems.autoGroupItem) {
                aiAutoProxyNodeNames.push(...regionGroupItems.autoGroupItem.proxies);
            }
        }
    });

    // 高倍率节点仍可手选，但不创建空的自动测速/负载均衡组。
    const generalAutoGroupItems = [
        createUrlTestGroupItem('自动选择', autoTestProxyNodeNames),
        createLoadBalanceGroupItem('负载均衡-轮询', autoTestProxyNodeNames, 'round-robin'),
        createLoadBalanceGroupItem('负载均衡-一致性哈希', autoTestProxyNodeNames, 'consistent-hashing'),
    ].filter(Boolean);
    const generalAutoGroupNames = generalAutoGroupItems.map(group => group.name);
    const aiAutoGroupItem = createUrlTestGroupItem('自动选择-AI', [...new Set(aiAutoProxyNodeNames)]);

    const commonProxyOptionNames = [
        '默认代理',
        'DIRECT',
        ...generalAutoGroupNames,
        ...regionSelectGroupNames,
        ...usableProxyNodeNames,
    ];

    const defaultProxyOptionNames = [
        ...(generalAutoGroupItems.length ? ['自动选择'] : usableProxyNodeNames),
        'DIRECT',
        ...generalAutoGroupNames.filter(name => name !== '自动选择'),
        ...regionSelectGroupNames,
        ...rawProxyNodeNames,
    ];

    if (aiAutoGroupItem) aiProxyOptionNames.unshift(aiAutoGroupItem.name);
    aiProxyOptionNames.push(...aiAutoProxyNodeNames);
    // 无 AI 地区节点时使用默认代理，不隐式放开高倍率自动测速。
    if (aiProxyOptionNames.length === 0) aiProxyOptionNames.push('默认代理');

    const defaultProxyGroupItem = createSelectGroupItem(
        '默认代理',
        defaultProxyOptionNames,
        `${ICON_BASE}/Default.png`
    );
    const aiProxyGroupItem = createSelectGroupItem('AI', aiProxyOptionNames, `${ICON_BASE}/OpenAI.png`);
    const catchAllProxyGroupItem = createSelectGroupItem('漏网之鱼', commonProxyOptionNames);

    SERVICE_GROUP_META_LIST.forEach(([groupName, iconFileName]) => {
        serviceProxyGroupItems.push(
            createSelectGroupItem(groupName, commonProxyOptionNames, `${ICON_BASE}/${iconFileName}`)
        );
    });

    autoProxyGroupItems.unshift(
        ...generalAutoGroupItems,
        ...(aiAutoGroupItem ? [aiAutoGroupItem] : []),
    );

    config['proxy-groups'] = [
        defaultProxyGroupItem,
        aiProxyGroupItem,
        ...serviceProxyGroupItems,
        catchAllProxyGroupItem,
        ...regionSelectGroupItems,
        ...autoProxyGroupItems,
    ];

    // Region groups are dynamic in JS; skip rules targeting unavailable groups.
    const targets = new Set(['DIRECT', 'REJECT', ...config['proxy-groups'].map(group => group.name)]);
    config.rules = shared.rules.filter(rule => {
        const parts = rule.split(',');
        const target = parts[parts.length - 1] === 'no-resolve' ? parts[parts.length - 2] : parts[parts.length - 1];
        return targets.has(target);
    });
    return config;
}
