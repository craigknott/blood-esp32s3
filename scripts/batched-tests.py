import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


logs = Path("../../build/suite")
target, = sys.argv[1:]
group = Path(target).name


def run(label, *targets, env=None):
    log = logs / f"{group}-{label}.json"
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
    if group == "emit":
        env = dict(os.environ, TMPDIR=str(Path("/tmp").resolve()))
        aliases = [name for name in names if name.startswith("blood.emit.darwin shim: C and C++ aliases")]
        if len(aliases) != 1:
            sys.exit("Expected one Darwin compiler alias test")
        yield "default", [name for name in names if name not in aliases], env
        yield "aliases", aliases, {k: v for k, v in env.items() if k != "SDKROOT"}
        return

    for start in range(0, len(names), 256):
        selected = names[start:start + 256]
        verdicts = [name for name in selected if name.startswith("blood.drive.K2 verdicts:")]
        default = [name for name in selected if name not in verdicts]
        if default:
            yield str(start), default, None
        if verdicts:
            yield f"{start}-llvm", verdicts, dict(os.environ, BLOOD_DEV_BACKEND="llvm")


roster, ok = run("list", "--list", target)
names = sorted(row["name"] for row in roster["choices"])
if not ok or not names or len(set(names)) != len(names) or len(names) != roster["listed"] or len(names) != roster["picked"]:
    sys.exit(f"Incomplete or ambiguous {group} test list")
for row in roster["exclusions"]:
    print(f"skipped {row['name']}: {row['why']}")

passed = failed = executed = refused = 0
seen = []
for label, batch, env in batches(names):
    args = [target, "--exact"]
    for name in batch:
        args.extend(["-k", name])
    report, success = run(label, *args, env=env)
    actual = sorted(row["name"] for row in report["choices"])
    seen.extend(actual)
    if actual != batch or report["skipped"] or report["executed"] != len(batch):
        success = False
        print(f"Incomplete {group} batch {label}")
    ok = ok and success
    passed += report["passed"]
    failed += report["failed"]
    executed += report["executed"]
    refused += report["refused"]
    print(f"{group}-{label}.json  {report['passed']}/{len(batch)} passed", flush=True)

ok = ok and sorted(seen) == names and passed == len(names) and not failed and not refused
print(f"{'ok' if ok else 'error'} listed=0 picked={len(names)} executed={executed} "
      f"passed={passed} failed={failed} skipped={roster['skipped']} refused={refused}")
sys.exit(0 if ok else 1)
