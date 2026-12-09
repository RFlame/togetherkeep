import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import impact


class ImpactTests(unittest.TestCase):
    def test_ios_smoke_preserves_workflow_paths(self):
        self.assertTrue(impact.ios_smoke_selected(["TogetherKeepiOS/README.md"]))
        self.assertTrue(impact.ios_smoke_selected([".github/workflows/ios-validation.yml"]))
        self.assertFalse(impact.ios_smoke_selected(["contracts/state/example.json"]))

    def test_directory_ownership(self):
        all_checks = {"android", "ios", "harmony", "backend", "generator"}
        consumers = all_checks - {"generator"}
        cases = [
            (["TogetherKeepAndroid/app/build.gradle.kts"], {"android"}),
            (["TogetherKeepiOS/Info.plist"], {"ios"}),
            (["TogetherKeepHarmony/build-profile.json5"], {"harmony"}),
            (["service/server.py"], consumers),
            (["contracts/state/example.json"], consumers),
            (["templates/harmony/hvigorfile.ts"], {"generator"}),
            (["bin/create-project"], {"generator"}),
            (["tests/test_collaboration.py"], {"backend", "generator"}),
            ([".github/workflows/backend-tests.yml"], all_checks),
            ([".github/ci/impact.py"], all_checks),
            ([".gitignore"], all_checks),
            (["future-package/config.json"], all_checks),
            (["README.md", "docs/DESIGN.md", "design/preview.html",
              "TogetherKeepiOS/README.md", "service/README.md"], set()),
            ([], set()),
        ]
        for paths, expected in cases:
            with self.subTest(paths=paths):
                self.assertEqual(impact.checks_for(paths), expected)

    def test_event_baselines_rename_delete_and_fallback(self):
        with tempfile.TemporaryDirectory() as directory:
            repo = Path(directory)

            def git(*args):
                return subprocess.check_output(["git", *args], cwd=repo).decode().strip()

            def write(path, content):
                file = repo / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(content, encoding="utf-8")

            def commit(message):
                git("add", "-A")
                git("commit", "-qm", message)
                return git("rev-parse", "HEAD")

            git("init", "-q")
            git("config", "user.name", "CI test")
            git("config", "user.email", "ci@example.invalid")
            write("TogetherKeepAndroid/old", "rename me")
            write("service/old", "delete me")
            initial = commit("Initial")
            git("checkout", "-qb", "feature")
            (repo / "TogetherKeepiOS").mkdir()
            # Windows forbids newlines in filenames.
            destination = "new name" if os.name == "nt" else "new\nname"
            git("mv", "TogetherKeepAndroid/old", "TogetherKeepiOS/" + destination)
            rename = commit("Move Android path to iOS")
            git("rm", "-q", "service/old")
            feature = commit("Delete service path")
            git("checkout", "-qb", "base", initial)
            write("templates/base-only", "base branch changed independently")
            base = commit("Advance base")
            git("merge", "--no-ff", "--no-edit", "feature")

            event_file = repo / "event.json"
            output = repo / "output"

            def selected(event_name, payload, warning=False, branch_base=""):
                event_file.write_text(json.dumps(payload), encoding="utf-8")
                output.write_text("", encoding="utf-8")
                run = subprocess.run(
                    [sys.executable, str(Path(impact.__file__).resolve())], cwd=repo,
                    env=dict(os.environ, GITHUB_EVENT_NAME=event_name,
                             GITHUB_EVENT_PATH=str(event_file), GITHUB_OUTPUT=str(output),
                             IMPACT_BRANCH_BASE=branch_base),
                    check=True, capture_output=True, text=True,
                )
                self.assertEqual("::warning::" in run.stdout, warning, run.stdout)
                return {line.split("=", 1)[0] for line in output.read_text().splitlines()
                        if line.endswith("=true") and not line.startswith("ios_smoke=")}

            expected = {"android", "ios", "harmony", "backend"}
            self.assertEqual(selected("pull_request", {
                "pull_request": {"head": {"sha": feature}},
            }), expected)
            self.assertEqual(selected("merge_group", {"merge_group": {"base_sha": base}}), expected)
            git("checkout", "-q", "--detach", rename)
            self.assertEqual(selected("push", {"before": initial}), {"android", "ios"})
            git("checkout", "-q", "--detach", feature)
            self.assertEqual(selected("push", {"before": rename}), expected)
            self.assertEqual(selected("push", {"before": initial}), expected)
            self.assertEqual(selected("push", {"before": feature}, branch_base=base), expected)
            self.assertEqual(selected("push", {"before": base}), impact.ALL)
            self.assertEqual(selected("push", {"before": "0" * 40}, warning=True), impact.ALL)


if __name__ == "__main__":
    unittest.main()
