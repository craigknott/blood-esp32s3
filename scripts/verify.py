import os
from pathlib import Path
import re
import subprocess
import time

from elftools.elf.elffile import ELFFile

from bindings import check_models


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_compiler():
    work = Path("build/rejection")
    work.mkdir(exist_ok=True)
    (work / "package.blood").write_bytes(Path("kernel/package.blood").read_bytes())
    env = dict(os.environ, BLOOD_STD_STORE="0", BLOOD_CC=str(Path(".tools/esp-clang/bin/clang").resolve()))

    def reject(command, reason):
        result = subprocess.run(command, cwd=work, env=env, capture_output=True, text=True)
        require(result.returncode != 0 and reason in result.stderr,
                f"Expected {reason!r} from {command}, got {result.stdout}{result.stderr}")

    (work / "pixel.blood").write_bytes(Path("kernel/pixel.blood").read_bytes())
    build = ["build", "--target", "esp32s3", "--emit", "staticlib", "pixel", "-o", "../invalid-ir"]
    reject(["blood", *build, "--emit-ir"], "unrecognized target 'esp32s3'")
    reject(["blood-s3", *build], "requires --emit staticlib --emit-ir")
    reject(["blood-s3", "run", "--target", "esp32s3"], "supports only build")
    for declaration, reason in [
        ("pub fn rgb565(x: u64) -> u32 { 1 }", "require u32 arguments"),
        ("pub fn rgb565(x: u32) -> u64 { 1 }", "require a u32 result"),
        ("pub fn rgb565(a: u32, b: u32, c: u32, d: u32) -> u32 { d }", "at most three arguments"),
        ("pub fn rgb565(x: u32) -> u32 { x + 1 }", "requires a trap-free leaf"),
        ('@target(os: "wasm") pub fn rgb565(x: u32) -> u32 { x }', "does not support OS-specific code"),
    ]:
        (work / "pixel.blood").write_text(
            f'namespace pixel\n@export("pixel_rgb565")\n{declaration}\n'
        )
        reject(["blood-s3", *build, "--emit-ir"], reason)
    print("Stock target rejection and seven patched compiler refusals verified")


def check_code():
    shard, = Path("build/ir").glob("*-shard_*.ll")
    ir = shard.read_text()
    for expected in [
        'target triple = "xtensa-esp-unknown-elf"',
        'target datalayout = "e-m:e-p:32:32-v1:8:8-i64:64-i128:128-n32"',
        '"target-cpu"="esp32s3"',
        'define ccc i32 @pixel_rgb565(i32 %p0, i32 %p1, i32 %p2)',
    ]:
        require(expected in ir, f"{shard} lacks {expected}")
    for path in ["build/pixel.o", "build/idf/pixel.elf"]:
        with open(path, "rb") as stream:
            elf = ELFFile(stream)
            require(elf.elfclass == 32 and elf.little_endian and elf["e_machine"] == "EM_XTENSA",
                    f"{path} must be little-endian ELF32 Xtensa")
        asm = subprocess.check_output(["xtensa-esp-elf-objdump", "-d", path], text=True)
        body = asm.partition("<pixel_rgb565>:\n")[2].split("\n\n")[0]
        require(re.search(r"\bentry\s+a1,", body) and re.search(r"\bretw\b", body),
                f"{path} lacks a windowed pixel_rgb565 function")
        require(not re.search(r"\bcallx?\d+\b", body), f"Unexpected call in {body}")
    call = re.search(r"\bcall8\s+[0-9a-f]+ <pixel_rgb565>", asm)
    require(call, "Missing windowed call to the Blood export in the linked app")
    print(f"ELF32 Xtensa, {call[0]}, entry and retw, no external references in pixel.o")


def emulate():
    log = Path("build/uart.log")
    log.write_bytes(b"")
    command = [
        "qemu-system-xtensa", "-M", "esp32s3", "-m", "32M", "-display", "none",
        "-serial", f"file:{log}", "-monitor", "none", "-nic", "none", "-no-reboot",
        "-drive", "file=build/qemu.bin,if=mtd,format=raw",
        "-global", "driver=timer.esp32s3.timg,property=wdt_disable,value=true",
    ]
    with subprocess.Popen(command) as process:
        try:
            deadline = time.monotonic() + 30
            while process.poll() is None and time.monotonic() < deadline:
                text = log.read_text(errors="replace")
                if "Returned from app_main()" in text:
                    return [line for line in text.splitlines() if line.startswith("RGB ")]
                time.sleep(0.1)
            raise SystemExit(f"ESP32-S3 did not complete app_main, see {log}")
        finally:
            process.terminate()


def check_results():
    host = Path("build/host.txt").read_text().splitlines()
    target = emulate()
    for name, lines in [("host", host), ("ESP32-S3", target)]:
        require(len(lines) == 265 and lines[-1] == "RGB done", f"Incomplete {name} output")
        require(len(set(lines[:-1])) == 264, f"Duplicate {name} samples")
        for line in lines[:-1]:
            r, g, b, value = map(int, line.removeprefix("RGB ").split())
            expected = (r % 256 // 8) * 2048 + (g % 256 // 4) * 32 + b % 256 // 8
            require(value == expected, f"{name} {line}, expected {expected}")
    require(target == host, "Host and ESP32-S3 vectors differ")
    print("264/264 RGB565 results agree across host Blood, ESP32-S3 QEMU and reference")


if __name__ == "__main__":
    check_compiler()
    check_code()
    check_models()
    check_results()
