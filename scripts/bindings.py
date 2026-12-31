from pathlib import Path
import re
import subprocess

from elftools.elf.elffile import ELFFile


def blood_expression(source):
    match = re.fullmatch(
        r'namespace pixel\s+@export\("pixel_rgb565"\)\s+'
        r'pub fn rgb565\(red: u32, green: u32, blue: u32\) -> u32 \{\s*([^{}]+?)\s*\}\s*',
        source,
    )
    if not match:
        raise ValueError("Review the Blood function signature and Lean model")
    tokens = {"red": "r", "green": "g", "blue": "b", "<<": "<<<", ">>": ">>>", "|": "|||", "&": "&&&"}
    return re.sub(r"\b(?:red|green|blue)\b|<<|>>|[&|]", lambda m: tokens[m[0]], match[1])


def xtensa_expression(elf_path):
    asm = subprocess.check_output(
        ["xtensa-esp-elf-objdump", "-d", "--disassemble=pixel_rgb565", elf_path], text=True
    )
    lines = asm.split("<pixel_rgb565>:\n", 1)[1].strip().splitlines()
    operations = [line.split(None, 2)[2].split() for line in lines]
    if operations[0] != ["entry", "a1,", "32"] or operations[-1] != ["retw.n"]:
        raise ValueError("Unexpected register window or return instruction")
    with open(elf_path, "rb") as stream:
        text = ELFFile(stream).get_section_by_name(".flash.text")
        base, data = text["sh_addr"], text.data()

    symbols = {"slli": "<<<", "srli": ">>>", "and": "&&&", "or": "|||"}
    statements = []
    for op, dst, *args in operations[1:-1]:
        dst = dst.removesuffix(",")
        if op == "l32r":
            offset = int(args[0], 16) - base
            if not 0 <= offset <= len(data) - 4:
                raise ValueError("Literal outside the linked text section")
            value = int.from_bytes(data[offset:offset + 4], "little")
            statements.append(f"let {dst} : Word := {value:#x}")
        elif op in ("movi", "movi.n"):
            value, = args
            statements.append(f"let {dst} : Word := {value}")
        else:
            left, right = args
            statements.append(f"let {dst} := {left.removesuffix(',')} {symbols[op]} {right}")
    if not statements[-1].startswith("let a2 := "):
        raise ValueError("Result must be in a2")
    statements[-1] = statements[-1].removeprefix("let a2 := ")
    return "\n  ".join(statements)


def check_models():
    model = Path("formal/lean/Model.lean").read_text()
    blood = blood_expression(Path("kernel/pixel.blood").read_text())
    xtensa = xtensa_expression("build/idf/pixel.elf")
    definitions = (
        f"def blood (r g b : Word) : Word :=\n  {blood}\n\n"
        f"def xtensa (a2 a3 a4 : Word) : Word :=\n  {xtensa}\n\n"
    )
    if definitions not in model:
        raise SystemExit(f"Review the Lean models. The current implementations translate to\n{definitions}")
    print("Blood source and linked Xtensa arithmetic match the Lean definitions")
