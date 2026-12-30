import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


logs = Path("../../build/suite")


def run(label, *targets, llvm=False):
    log = logs / f"drive-{label}.json"
    env = os.environ.copy()
    if llvm:
        env["BLOOD_DEV_BACKEND"] = "llvm"
    with TemporaryDirectory(dir="../tmp") as db:
        command = ["../blood", "--db", db, "--json", "test", "--all-reaching", *targets]
        with log.open("wb") as stream:
            status = subprocess.run(command, stdout=stream, env=env).returncode
    report = json.loads(log.read_text())
    valid = not status and report["ok"] and not report["omitted"] and not report["refused"]
    if not valid:
        print(f"Check {log} for errors", flush=True)
    return report, valid


def batches(names):
    for start in range(0, len(names), 256):
        selected = names[start:start + 256]
        verdicts = [name for name in selected if name.startswith("blood.drive.K2 verdicts:")]
        default = [name for name in selected if name not in verdicts]
        if default:
            yield str(start), default, False
        if verdicts:
            yield f"{start}-llvm", verdicts, True


roster, ok = run("list", "--list", "compiler/drive/")
names = sorted(row["name"] for row in roster["choices"])
if not ok or not names or len(set(names)) != len(names) or len(names) != roster["listed"] or len(names) != roster["picked"]:
    sys.exit("Incomplete or ambiguous driver test list")
for row in roster["exclusions"]:
    print(f"skipped {row['name']}: {row['why']}")

passed = failed = executed = refused = 0
for label, batch, llvm in batches(names):
    report, success = run(label, *batch, llvm=llvm)
    actual = sorted(row["name"] for row in report["choices"])
    if actual != batch or report["skipped"] or report["executed"] != len(batch):
        success = False
        print(f"Incomplete driver batch {label}")
    ok = ok and success
    passed += report["passed"]
    failed += report["failed"]
    executed += report["executed"]
    refused += report["refused"]
    print(f"drive-{label}.json  {report['passed']}/{len(batch)} passed", flush=True)

ok = ok and passed == len(names) and not failed and not refused
print(f"{'ok' if ok else 'error'} listed=0 picked={len(names)} executed={executed} "
      f"passed={passed} failed={failed} skipped={roster['skipped']} refused={refused}")
sys.exit(0 if ok else 1)
