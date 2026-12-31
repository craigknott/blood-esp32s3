set -eu
cd "$(dirname "$0")/.."
if [ "$(uname -sm)" = 'Darwin arm64' ]; then
    if [ ! -f .tools/lean/.ready ] || [ ! -x .tools/lean/bin/lake ]; then
        mkdir -p .tools/lean
        archive=.tools/lean.tar.zst
        curl --retry 3 -fsSL https://github.com/leanprover/lean4/releases/download/v4.36.0/lean-4.36.0-darwin_aarch64.tar.zst -o "$archive"
        echo "49acada8749ad1343eff1224a3d2510ac61ed53363d37b5e738e8c587e7deabd  $archive" | shasum -a 256 -c -
        zstd -dc "$archive" | tar -xf - -C .tools/lean --strip-components 1
        rm "$archive"
        .tools/lean/bin/lake --version
        touch .tools/lean/.ready
    fi
    export PATH="$PWD/.tools/lean/bin:$PATH"
fi

read -r tool project expected <formal/checks
test "$tool" = lean && test "$expected" = pass || exit 1
test "$(wc -l <formal/checks)" -eq 1
mkdir -p build
log="$PWD/build/lean.log"
cd "$project"
lean --version | grep -F "version 4.36.0,"
lake build --wfail >"$log" 2>&1 || { cat "$log"; exit 1; }
cat "$log"
test -f .lake/build/lib/lean/Model.olean
python3 - "$log" <<'PY'
from pathlib import Path
import re
import subprocess
import sys

source = Path("Model.lean").read_text()
if re.search(r"\b(axiom|sorry|admit|native_decide|implemented_by|extern)\b|decide\s*\+native", source):
    sys.exit("Untrusted proof shortcut")
expected = {"fields_value", "pack_fields", "correct", "fits", "low_bytes"}
reports = re.findall(r"'(\w+)' depends on axioms: \[([^\]]*)\]", Path(sys.argv[1]).read_text())
if {name for name, _ in reports} != expected or set(re.findall(r"\b(?:theorem|lemma)\s+(\w+)", source)) != expected:
    sys.exit("Missing or unexpected Lean theorem or axiom report")
for name, axioms in reports:
    extra = set(axioms.split(", ")) - {"propext", "Quot.sound", "Classical.choice"}
    if extra:
        sys.exit(f"{name} uses unapproved axioms {extra}")

for original, change, assertion in (
    ("0xfc) <<< 3", "0xfc) <<< 2", "(blood 0 4 0).toNat = reference 0 4 0"),
    ("0xf800", "0x1f800", "(xtensa 256 0 0).toNat < 65536"),
    ("Word := 31", "Word := 63", "xtensa 0 0 256 = xtensa 0 0 0"),
):
    if source.count(original) != 1:
        sys.exit(f"Review the negative check for {original}")
    trial = source.replace(original, change) + f"\nexample : {assertion} := by decide\n"
    check = subprocess.run(["lean", "--stdin"], input=trial, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    failure = rf":{len(trial.splitlines())}:\d+: error: Tactic `decide` proved that the proposition"
    if check.returncode != 1 or "unsolved goals" not in check.stdout or not re.search(failure, check.stdout):
        sys.exit(f"Expected the proof and example to reject {change}\n{check.stdout}")
    print(f"Lean rejected {change} with counterexample to {assertion}")
PY
