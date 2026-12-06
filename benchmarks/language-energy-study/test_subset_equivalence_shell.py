import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "check-subset-equivalence.sh"


class SubsetShellHarnessTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.tmp = Path(self.temp.name)
        self.fake_zig = self.tmp / "fake-zig"
        self.fake_zig.write_text(
            """#!/usr/bin/env bash
set -euo pipefail
module=""
output=""
for arg in "$@"; do
  case "$arg" in
    -Mtranslator=*) module="${arg#-Mtranslator=}" ;;
    -femit-bin=*) output="${arg#-femit-bin=}" ;;
  esac
done
case "$module" in
  translator.zig) mode="full" ;;
  translator_subset_build.zig) mode="subset" ;;
  *) echo "unexpected translator module: $module" >&2; exit 2 ;;
esac
cat > "$output" <<'RUNNER'
#!/usr/bin/env bash
set -euo pipefail
mode="MODE_PLACEHOLDER"
first=1
last="${!#}"
for path in "$@"; do
  if [[ "${FAKE_DROP_LAST:-0}" == "1" && "$path" == "$last" ]]; then
    continue
  fi
  if [[ "$mode" == "subset" && "$first" == "1" ]]; then
    value="ERROR:MissingDomainWord"
  else
    value="0000000000000000000000000000000000000000000000000000000000000000"
  fi
  printf '%s\t%s\n' "$value" "$path"
  if [[ "$first" == "1" && "${FAKE_DUPLICATE_FIRST:-0}" == "1" ]]; then
    printf '%s\t%s\n' "$value" "$path"
  fi
  first=0
done
if [[ "$mode" == "full" ]]; then
  exit "${FAKE_FULL_EXIT:-0}"
fi
exit "${FAKE_SUBSET_EXIT:-0}"
RUNNER
sed -i "s/MODE_PLACEHOLDER/$mode/" "$output"
chmod +x "$output"
""".replace('MODE_PLACEHOLDER', 'MODE_PLACEHOLDER'),
            encoding="utf-8",
        )
        self.fake_zig.chmod(0o755)

    def tearDown(self):
        self.temp.cleanup()

    def run_checker(self, **extra_env):
        env = os.environ.copy()
        env["ZIG"] = str(self.fake_zig)
        env.update({key: str(value) for key, value in extra_env.items()})
        return subprocess.run(
            ["bash", str(SCRIPT)],
            cwd=ROOT,
            env=env,
            text=True,
            capture_output=True,
            check=False,
        )

    def assert_no_generated_modules(self):
        self.assertFalse((ROOT / "translator_subset.zig").exists())
        self.assertFalse((ROOT / "translator_subset_build.zig").exists())

    def test_success_requires_a_real_negative_control(self):
        result = self.run_checker()
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertIn("mismatch=0", result.stdout)
        self.assertIn("only_full=1", result.stdout)
        self.assertIn("only_subset=0", result.stdout)
        self.assert_no_generated_modules()

    def test_full_runner_nonzero_exit_is_harness_error(self):
        result = self.run_checker(FAKE_FULL_EXIT=7)
        self.assertEqual(2, result.returncode, result.stderr)
        self.assertIn("full_exit=7", result.stderr)
        self.assert_no_generated_modules()

    def test_subset_runner_nonzero_exit_is_harness_error(self):
        result = self.run_checker(FAKE_SUBSET_EXIT=9)
        self.assertEqual(2, result.returncode, result.stderr)
        self.assertIn("subset_exit=9", result.stderr)
        self.assert_no_generated_modules()

    def test_truncated_subset_output_is_rejected(self):
        result = self.run_checker(FAKE_DROP_LAST=1)
        self.assertEqual(2, result.returncode, result.stderr)
        self.assertIn("missing", result.stderr)
        self.assert_no_generated_modules()

    def test_duplicate_subset_record_is_rejected(self):
        result = self.run_checker(FAKE_DUPLICATE_FIRST=1)
        self.assertEqual(2, result.returncode, result.stderr)
        self.assertIn("duplicate", result.stderr)
        self.assert_no_generated_modules()


if __name__ == "__main__":
    unittest.main()
