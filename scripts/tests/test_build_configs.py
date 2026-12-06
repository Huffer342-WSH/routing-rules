# /// script
# requires-python = ">=3.10"
# dependencies = ["ruamel.yaml==0.18.16"]
# ///
"""Check routing behavior, shared output, and provider-template compatibility."""

import copy
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_configs as build


class GeneratedConfigsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.outputs = build.render()
        cls.provider = build.yaml_parser().load(cls.outputs["mihomo-provider-template.yaml"])
        script = cls.outputs["override.js"]
        embedded = script.split("const shared = ", 1)[1].split(";\n    Object.assign", 1)[0]
        cls.shared = json.loads(embedded)

    def test_shared_options_match_across_formats(self):
        for key, value in self.shared.items():
            actual = copy.deepcopy(self.provider[key])
            if key == "dns":
                actual.pop("proxy-server-nameserver-policy")
            self.assertEqual(value, actual, key)

    def test_no_process_rules_or_queries(self):
        self.assertEqual("off", self.shared["find-process-mode"])
        self.assertFalse(any("PROCESS-" in rule for rule in self.shared["rules"]))

    def test_steam_uses_only_upstream_providers_with_cn_first(self):
        rules = self.shared["rules"]
        self.assertLess(rules.index("RULE-SET,steam-cn,DIRECT"), rules.index("RULE-SET,steam,默认代理"))
        self.assertLess(rules.index("RULE-SET,steam,默认代理"), rules.index("RULE-SET,domain-proxy,默认代理"))
        steam_rules = [rule for rule in rules if "steam" in rule.lower()]
        self.assertEqual(["RULE-SET,steam-cn,DIRECT", "RULE-SET,steam,默认代理"], steam_rules)
        for name, filename in (("steam-cn", "steam@cn.mrs"), ("steam", "steam.mrs")):
            provider = self.shared["rule-providers"][name]
            self.assertEqual("http", provider["type"])
            self.assertEqual("domain", provider["behavior"])
            self.assertEqual("mrs", provider["format"])
            self.assertEqual("https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/" + filename, provider["url"])
        self.assertEqual(["geosite:gfw"], list(self.shared["dns"]["nameserver-policy"]))
        self.assertEqual({"config"}, set(build.read_yaml(build.TEMPLATES / "common.yaml")))

    def test_provider_group_references_and_anchors(self):
        names = {group["name"] for group in self.provider["proxy-groups"]}
        names.update(("DIRECT", "REJECT"))
        self.assertEqual(len(names) - 2, len(self.provider["proxy-groups"]))
        for group in self.provider["proxy-groups"]:
            for name in group.get("proxies", []):
                self.assertIn(name, names)
        for rule in self.provider["rules"]:
            parts = rule.split(",")
            self.assertIn(parts[-2] if parts[-1] == "no-resolve" else parts[-1], names)
        providers = list(self.provider["proxy-providers"].values())
        self.assertIs(providers[0]["override"]["proxy-name"], providers[1]["override"]["proxy-name"])

    def test_generation_is_deterministic_and_check_detects_edits(self):
        self.assertEqual(self.outputs, build.render())
        with tempfile.TemporaryDirectory() as directory:
            args = ["--output-dir", directory]
            build.main(args)
            build.main(args + ["--check"])
            Path(directory, "override.js").write_text("stale", encoding="utf-8")
            with self.assertRaises(SystemExit) as raised:
                build.main(args + ["--check"])
            self.assertEqual(1, raised.exception.code)

    def test_existing_subscription_filler_accepts_generated_template(self):
        spec = importlib.util.spec_from_file_location("provider_filler", build.ROOT / "scripts/generate_provider_config.py")
        filler = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(filler)
        result = filler.fill_template(self.provider, [({"name": "测试机场", "url": "https://example.com/sub"}, "monthly")])
        self.assertEqual(["按月・测试机场"], list(result["proxy-providers"]))
        self.assertEqual(self.provider["rules"], result["rules"])
        # Dump/reload exercises the migrated YAML anchors as the real filler does.
        reloaded = build.yaml_parser().load(build.dump_yaml(result))
        self.assertEqual(result, reloaded)

    def test_subscription_cli_builds_from_sources_even_with_stale_intermediate(self):
        import generate_provider_config as filler
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            templates = root / "templates"
            templates.mkdir()
            for name in ("common.yaml", "provider.yaml"):
                (templates / name).write_bytes((build.TEMPLATES / name).read_bytes())
            common = build.read_yaml(templates / "common.yaml")
            common["config"]["mixed-port"] = 8123
            (templates / "common.yaml").write_text(build.dump_yaml(common), encoding="utf-8")
            stale = root / "mihomo-provider-template.yaml"
            stale.write_text("not: a valid provider template", encoding="utf-8")
            profile = root / "profile.yaml"
            profile.write_text("items:\n- type: remote\n  name: Test\n  url: https://example.com/sub\n", encoding="utf-8")
            output = root / "result.yaml"
            with mock.patch.object(build, "TEMPLATES", templates), \
                    mock.patch.object(filler, "TEMPLATES", templates), \
                    mock.patch.object(filler, "DEFAULT_TEMPLATE", stale), \
                    contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(0, filler.main(["--profile", str(profile), "-o", str(output)]))
                self.assertEqual(8123, build.read_yaml(output)["mixed-port"])
                # Explicit --template remains supported and is actually used.
                self.assertEqual(2, filler.main(["--profile", str(profile), "--template", str(stale), "-o", str(root / "custom.yaml")]))


if __name__ == "__main__":
    unittest.main()
