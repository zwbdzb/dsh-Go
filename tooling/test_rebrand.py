import tempfile
import unittest
from pathlib import Path

import rebrand


class RebrandTest(unittest.TestCase):
    def test_replaces_only_display_brand(self):
        text = "DSH Go · 手机上的 DSH · DeepSeek Harness · dsh-go bridge"
        self.assertEqual(
            rebrand.rewritten(text),
            "ThinkBuddy · 手机上的 ThinkBuddy · DeepSeek Harness · dsh-go bridge",
        )

    def test_targets_parts_merged_arb_and_generated_dart(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            l10n = root / "app/lib/l10n"
            for relative in ("parts/a_zh.arb", "app_zh.arb", "gen/app_localizations_zh.dart", "other.txt"):
                path = l10n / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("DSH Go", encoding="utf-8")
            self.assertEqual(
                {path.relative_to(root).as_posix() for path in rebrand.targets(root)},
                {
                    "app/lib/l10n/parts/a_zh.arb",
                    "app/lib/l10n/app_zh.arb",
                    "app/lib/l10n/gen/app_localizations_zh.dart",
                },
            )


if __name__ == "__main__":
    unittest.main()
