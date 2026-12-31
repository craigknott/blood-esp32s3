import Std

abbrev Word := BitVec 32

def blood (r g b : Word) : Word :=
  ((r &&& 0xf8) <<< 8) ||| ((g &&& 0xfc) <<< 3) ||| ((b &&& 0xf8) >>> 3)

def xtensa (a2 a3 a4 : Word) : Word :=
  let a8 := a2 <<< 8
  let a9 : Word := 0xf800
  let a8 := a8 &&& a9
  let a9 := a3 <<< 3
  let a10 : Word := 0x7e0
  let a9 := a9 &&& a10
  let a8 := a9 ||| a8
  let a9 := a4 >>> 3
  let a10 : Word := 31
  let a9 := a9 &&& a10
  a8 ||| a9

def reference (r g b : Word) : Nat :=
  (r.toNat % 256 / 8) * 2048 + (g.toNat % 256 / 4) * 32 + b.toNat % 256 / 8

def fields (r g b : Word) : Word :=
  0#16 ++ r.extractLsb' 3 5 ++ g.extractLsb' 2 6 ++ b.extractLsb' 3 5

theorem fields_value (r g b : Word) : (fields r g b).toNat = reference r g b := by
  simp only [fields, reference, BitVec.toNat_append_eq_mul_add, BitVec.extractLsb'_toNat,
    Nat.shiftRight_eq_div_pow, BitVec.toNat_zero, Nat.zero_mul, Nat.zero_add]
  omega

#print axioms fields_value

set_option maxHeartbeats 2000000 in
theorem pack_fields (r g b : Word) :
    blood r g b = fields r g b ∧ xtensa r g b = fields r g b := by
  constructor <;> apply BitVec.eq_of_getLsbD_eq <;> intro i hi
  all_goals
    simp only [fields, BitVec.getLsbD_append, BitVec.getLsbD_extractLsb', BitVec.getLsbD_zero]
    iterate 32
      cases i
      · simp +decide [blood, xtensa]
      rename_i i
    omega

#print axioms pack_fields

theorem correct (r g b : Word) :
    (blood r g b).toNat = reference r g b ∧ (xtensa r g b).toNat = reference r g b := by
  rw [(pack_fields r g b).1, (pack_fields r g b).2, fields_value]
  exact ⟨rfl, rfl⟩

#print axioms correct

theorem fits (r g b : Word) :
    (blood r g b).toNat < 65536 ∧ (xtensa r g b).toNat < 65536 := by
  rw [(correct r g b).1, (correct r g b).2]
  unfold reference
  omega

#print axioms fits

theorem low_bytes (r g b r' g' b' : Word)
    (hr : r.toNat % 256 = r'.toNat % 256)
    (hg : g.toNat % 256 = g'.toNat % 256)
    (hb : b.toNat % 256 = b'.toNat % 256) :
    blood r g b = blood r' g' b' ∧ xtensa r g b = xtensa r' g' b' := by
  constructor <;> apply BitVec.eq_of_toNat_eq
  · rw [(correct r g b).1, (correct r' g' b').1]
    simp only [reference, hr, hg, hb]
  · rw [(correct r g b).2, (correct r' g' b').2]
    simp only [reference, hr, hg, hb]

#print axioms low_bytes

example : blood 8 4 8 = 2081 ∧ xtensa 8 4 8 = 2081 := by decide

example : blood 255 255 255 = 65535 ∧ xtensa 255 255 255 = 65535 := by decide

example : blood 0xffffffff 256 0x80000080 = blood 255 0 128 ∧
    xtensa 0xffffffff 256 0x80000080 = xtensa 255 0 128 :=
  low_bytes _ _ _ _ _ _ (by decide) (by decide) (by decide)
