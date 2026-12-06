# Mihomo 分流配置与规则集

自用的 **Mihomo（Clash Meta）** 配置和规则集。规则组包含： AI、Telegram、微软、战网、Steam、Epic、Matlab等。

## 覆写脚本（单订阅）

适合直接处理单个机场的订阅。

远程地址（`configs` 分支）：

<https://raw.githubusercontent.com/Huffer342-WSH/routing-rules/refs/heads/configs/override.js>

## YAML 模板（多订阅）

适合多个机场，**不要再叠加 `override.js`**。

模板地址（`configs` 分支）：

<https://raw.githubusercontent.com/Huffer342-WSH/routing-rules/refs/heads/configs/mihomo-provider-template.yaml>

### 手动填写

修改开头的 `proxy-providers`（语法见 [Mihomo 文档](https://wiki.metacubex.one/config/proxy-providers/)）：

- 把示例 `url` 换成自己的订阅链接。
- 按计费方式改 `override.additional-prefix`：`"[按月・机场名] "` 或 `"[定量・机场名] "`（保留末尾空格，分池靠这个前缀识别；机场名需唯一且不要带 `]`）。
- 加更多机场直接复制第二个块，保留 `proxy-name: *flag-renames` 复用国旗规则；如果要删第一个机场，先把里面的 `&flag-renames` 定义挪到其他引用前面。

### 从 Sparkle 自动生成

Windows 便携版 Sparkle 用户可以直接用脚本导出。装好 `uv`，开着 Sparkle，在仓库根目录跑：

```powershell
# 自动定位 Sparkle 订阅并输出完整 YAML 到终端
uv run --no-project scripts/generate_provider_config.py

# 或者直接写到文件
uv run --no-project scripts/generate_provider_config.py -o ./config.yaml
```

更多参数、策略组结构、国旗规则和机场专用 DNS 见 [多订阅 YAML 模板说明](./docs/多订阅YAML模板说明.md)。

## 规则集

发布在 [`rules` 分支](https://github.com/Huffer342-WSH/routing-rules/tree/rules)，基于 [@MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat/tree/meta) 补充了些自用规则并编译为 `.mrs`，可直接放进 `rule-providers`：

```yaml
rule-providers:
  domain-proxy:
    type: http
    format: mrs
    behavior: domain
    url: https://raw.githubusercontent.com/Huffer342-WSH/routing-rules/refs/heads/rules/domain/proxy.mrs
    interval: 64800
  domain-direct:
    type: http
    format: mrs
    behavior: domain
    url: https://raw.githubusercontent.com/Huffer342-WSH/routing-rules/refs/heads/rules/domain/direct.mrs
    interval: 64800
  domain-ai:
    type: http
    format: mrs
    behavior: domain
    url: https://raw.githubusercontent.com/Huffer342-WSH/routing-rules/refs/heads/rules/domain/category-ai-chat-!cn.mrs
    interval: 64800
```

## 文档

- [多订阅 YAML 模板说明](./docs/多订阅YAML模板说明.md) — 多机场配置、策略组、国旗重命名与脚本参数
- [配置生成与发布](./docs/配置生成与发布.md) — 模板结构、本地构建、Git Hook 与 GitHub Actions 发布
