# RGB565 verification

Confirmed on 2026-12-30 for revision `88da75b65cdb65cdd7c3b1d7094f39e79af84a70`.

For every one of the 2⁹⁶ triples of unsigned 32-bit input words, check these safety properties for the Blood expression and the arithmetic in the linked ESP32-S3 function.

1. Both always return the independent RGB565 reference value. The top 5, 6 and 5 bits of the low bytes of red, green and blue occupy output bits 15–11, 10–5 and 4–0.
2. Neither result ever sets bits above 15.
3. Changing any input bits above bit 7 never changes either result.

Assume the three input registers carry the correct arguments, ordinary 32-bit instructions execute as specified and the literal load succeeds. There is no shared state, clock, retry or liveness condition. The models cover the arithmetic. Compiler correctness in general, the calling convention, startup, memory faults and physical hardware are outside the proof.

## Run the proof

Run `make formal` from the project root. It checks [Model.lean](lean/Model.lean) with Lean 4.36.0 and Lake. There are no third-party Lean packages. On Apple Silicon macOS the command downloads the [pinned Lean archive](https://github.com/leanprover/lean4/releases/tag/v4.36.0), checks its SHA-256 digest and extracts it under `.tools/` using `zstd`. On other systems provide the pinned Lean and Lake on PATH. Only Apple Silicon macOS was tested.

The proof uses the kernel's ordinary reduction and standard Lean tactics. It splits on the 32 output bit positions while leaving all 96 input bits symbolic. Lake treats warnings as failures. The runner checks each named theorem's axiom report against `propext`, `Quot.sound` and `Classical.choice`. All five reports passed.

## What the theorems cover

| Model or theorem | Implementation and meaning |
| --- | --- |
| `blood` | The masks and shifts in [pixel.blood](../kernel/pixel.blood#L4-L5), with unsigned 32-bit arithmetic. |
| `xtensa` | Data instructions of `pixel_rgb565` in the linked ESP-IDF ELF, after `entry` and before `retw.n`. Inputs are a2, a3, a4 and the result is a2. |
| `reference`, `fields_value` | Concatenating the three fields below 16 zero bits gives the division and multiplication result from [the host oracle](../scripts/verify.py#L102). |
| `pack_fields`, `correct` | Every output bit of both implementations matches that concatenation. Both numeric results equal the reference. |
| `fits` | Both results are strictly less than 65,536. |
| `low_bytes` | Any two triples whose channels agree modulo 256 give equal results in each implementation. |

`make verify` also runs [the binding check](../scripts/bindings.py). It compares the current Blood expression and a translation of the linked instructions with the two definitions checked by Lean. The translator reads the actual 32-bit literal from the ELF. A changed signature, instruction sequence or mask requires review. This check trusts the parser, disassembler and translation of the supported instructions. It does not verify instruction decoding or the ABI. The separate QEMU run exercises the windowed C call.

## Witnesses and negative checks

Lean evaluated `(8, 4, 8)` to 2,081 and white to 65,535 in both models. It also checked that `(0xffffffff, 256, 0x80000080)` matches `(255, 0, 128)`. After checking the unmodified proof, `make formal` sends three temporary copies to Lean over standard input. Each must fail the general proof and the corresponding concrete assertion. The source on disk stays unchanged.

| Property | Temporary change | Counterexample |
| --- | --- | --- |
| Correct packing | Shift green left by 2 in Blood | `(0, 4, 0)` returned 16 instead of 32 |
| Width | Use `0x1f800` for the Xtensa red mask | `(256, 0, 0)` returned 65,536 |
| High-byte independence | Use 63 for the Xtensa blue mask | `(0, 0, 256)` returned 32 while black returned 0 |
