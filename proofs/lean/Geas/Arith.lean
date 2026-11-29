/-
  geas の式と数の範囲（区間）の証明：核 1 の試作。

  対応する Rust の実装：
  - 区間の計算：crates/geas-core/src/check/num.rs の iv_add／iv_neg／iv_mul
  - 式ごとの区間：crates/geas-core/src/check/procs2.rs の interval（+ - * min max abs）
  - 生成：crates/geas-core/src/rustgen.rs の「+ - *」（checked_*／wrapping_*）と abs

  示すこと：
  1. 区間は正しい。値が宣言の区間に入っていれば、式の値は計算した区間に入る。
  2. 検査が通れば（どの途中の計算も i128 に収まると示せれば）、生成した Rust の
     checked_* の計算は失敗せず、桁の限りがない整数の値（.geas の意味）と同じ値を返す。
  3. 同じ検査で、wrapping_*（trust prove／assume の式）の計算も、同じ値を返す。

  ここでは、Rust の有理数（BigRational）の代わりに整数を使い、式は + - * 符号反転 min max abs
  に限る。割り算・if 式・割合・文字列は、次の段階で足す。
-/

namespace Geas

/-! ## 値の範囲（i128） -/

def i128Min : Int := -(2 ^ 127)
def i128Max : Int := 2 ^ 127 - 1

def inRange (x : Int) : Prop := i128Min ≤ x ∧ x ≤ i128Max

instance (x : Int) : Decidable (inRange x) := by unfold inRange; infer_instance

/-- checked_* の結果：収まれば some、あふれれば none -/
def chk (x : Int) : Option Int := if inRange x then some x else none

/-- wrapping_* の結果：2 の補数で 128 ビットに丸める -/
def wrap (x : Int) : Int := (x - i128Min) % (2 ^ 128) + i128Min

theorem wrap_of_inRange {x : Int} (h : inRange x) : wrap x = x := by
  unfold inRange i128Min i128Max at h
  unfold wrap i128Min
  have h2 : (0:Int) ≤ x - -(2 ^ 127) := by omega
  have h3 : x - -(2 ^ 127) < 2 ^ 128 := by
    have : (2:Int) ^ 128 = 2 ^ 127 + 2 ^ 127 := by decide
    omega
  rw [Int.emod_eq_of_lt h2 h3]
  omega

/-! ## 区間（None は限りなし。num.rs の Iv） -/

structure Iv where
  lo : Option Int
  hi : Option Int

def Iv.mem (x : Int) (v : Iv) : Prop :=
  (∀ l, v.lo = some l → l ≤ x) ∧ (∀ h, v.hi = some h → x ≤ h)

/-- 区間の両端が分かっていて、i128 に収まる（検査が「収まる」と示せたこと） -/
def Iv.fits (v : Iv) : Prop :=
  ∃ l h, v.lo = some l ∧ v.hi = some h ∧ inRange l ∧ inRange h

theorem Iv.fits_inRange {v : Iv} {x : Int} (hf : v.fits) (hm : v.mem x) : inRange x := by
  obtain ⟨l, h, hl, hh, ⟨hl1, hl2⟩, ⟨hh1, hh2⟩⟩ := hf
  have a := hm.1 l hl
  have b := hm.2 h hh
  unfold inRange
  omega

def Iv.add (a b : Iv) : Iv :=
  ⟨match a.lo, b.lo with | some x, some y => some (x + y) | _, _ => none,
   match a.hi, b.hi with | some x, some y => some (x + y) | _, _ => none⟩

def Iv.neg (a : Iv) : Iv := ⟨a.hi.map (fun x => -x), a.lo.map (fun x => -x)⟩

def min4 (a b c d : Int) : Int := min (min a b) (min c d)
def max4 (a b c d : Int) : Int := max (max a b) (max c d)

/-- num.rs の iv_mul をそのまま写したもの -/
def Iv.mul (a b : Iv) : Iv :=
  match a.lo, b.lo with
  | some a0, some b0 =>
    if 0 ≤ a0 ∧ 0 ≤ b0 then
      ⟨some (a0 * b0), match a.hi, b.hi with | some x, some y => some (x * y) | _, _ => none⟩
    else
      match a.hi, b.hi with
      | some a1, some b1 =>
        ⟨some (min4 (a0 * b0) (a0 * b1) (a1 * b0) (a1 * b1)),
         some (max4 (a0 * b0) (a0 * b1) (a1 * b0) (a1 * b1))⟩
      | _, _ => ⟨none, none⟩
  | _, _ => ⟨none, none⟩

def Iv.min (a b : Iv) : Iv :=
  ⟨match a.lo, b.lo with | some x, some y => some (Min.min x y) | _, _ => none,
   match a.hi, b.hi with
   | some x, some y => some (Min.min x y)
   | some x, none => some x
   | none, some y => some y
   | none, none => none⟩

def Iv.max (a b : Iv) : Iv :=
  ⟨match a.lo, b.lo with
   | some x, some y => some (Max.max x y)
   | some x, none => some x
   | none, some y => some y
   | none, none => none,
   match a.hi, b.hi with | some x, some y => some (Max.max x y) | _, _ => none⟩

/-- procs2.rs の abs：下限が 0 以上なら同じ、上限が 0 以下なら反転、どちらでもなければ 0..max(-lo, hi) -/
def Iv.abs (a : Iv) : Iv :=
  match a.lo, a.hi with
  | some l, _ => if 0 ≤ l then a else
      match a.hi with
      | some h => if h ≤ 0 then ⟨some (-h), some (-l)⟩ else ⟨some 0, some (Max.max (-l) h)⟩
      | none => ⟨some 0, none⟩
  | none, some h => if h ≤ 0 then ⟨some (-h), none⟩ else ⟨some 0, none⟩
  | none, none => ⟨some 0, none⟩

/-- 割る数の範囲の下限が 1 以上のときの割り算の範囲（num.rs・procs2.rs の div_interval）。
    割る数が 1 以上と示せない式は検査で止まるので、その枝は none..none にしておく -/
def fdivB (n : Int) : Option Int → Int
  | none => if n < 0 then -1 else 0
  | some d => n / d

def Iv.div (a b : Iv) : Iv :=
  match b.lo with
  | some dl =>
    if 1 ≤ dl then ⟨a.lo.map (fun n => Min.min (n / dl) (fdivB n b.hi)), a.hi.map (fun n => Max.max (n / dl) (fdivB n b.hi))⟩
    else ⟨none, none⟩
  | none => ⟨none, none⟩

def Iv.mod (a b : Iv) : Iv :=
  match b.lo with
  | some dl =>
    if 1 ≤ dl then
      let hi0 := b.hi.map (fun h => h - 1)
      ⟨some 0,
       match a.lo, a.hi with
       | some l, some h =>
         if 0 ≤ l then (match hi0 with | none => some h | some m => some (Min.min m h)) else hi0
       | _, _ => hi0⟩
    else ⟨none, none⟩
  | none => ⟨none, none⟩

/-- 2 つのどちらにもなりうる値の範囲（if 式の枝の合流。num.rs の iv_join_one） -/
def Iv.join (a b : Iv) : Iv :=
  ⟨match a.lo, b.lo with | some x, some y => some (Min.min x y) | _, _ => none,
   match a.hi, b.hi with | some x, some y => some (Max.max x y) | _, _ => none⟩

/-! ## 式 -/

inductive Expr where
  | num (v : Int)
  | var (i : Nat)
  | neg (e : Expr)
  | abs (e : Expr)
  | add (a b : Expr)
  | sub (a b : Expr)
  | mul (a b : Expr)
  | min (a b : Expr)
  | max (a b : Expr)
  | div (a b : Expr)
  | mod (a b : Expr)
  /-- `if l < r then a else b` -/
  | cond (l r a b : Expr)

/-- .geas の意味：桁の限りがない整数 -/
def Expr.eval (env : Nat → Int) : Expr → Int
  | .num v => v
  | .var i => env i
  | .neg e => - e.eval env
  | .abs e => Int.ofNat (e.eval env).natAbs
  | .add a b => a.eval env + b.eval env
  | .sub a b => a.eval env - b.eval env
  | .mul a b => a.eval env * b.eval env
  | .min a b => Min.min (a.eval env) (b.eval env)
  | .max a b => Max.max (a.eval env) (b.eval env)
  | .div a b => a.eval env / b.eval env
  | .mod a b => a.eval env % b.eval env
  | .cond l r a b => if l.eval env < r.eval env then a.eval env else b.eval env

/-- 生成した Rust（checked_*）の意味：あふれたら none（Fault::Overflow） -/
def Expr.evalC (env : Nat → Int) : Expr → Option Int
  | .num v => some v
  | .var i => some (env i)
  | .neg e => (e.evalC env).bind fun x => chk (-x)
  | .abs e => (e.evalC env).bind fun x => chk (Int.ofNat x.natAbs)
  | .add a b => (a.evalC env).bind fun x => (b.evalC env).bind fun y => chk (x + y)
  | .sub a b => (a.evalC env).bind fun x => (b.evalC env).bind fun y => chk (x - y)
  | .mul a b => (a.evalC env).bind fun x => (b.evalC env).bind fun y => chk (x * y)
  | .min a b => (a.evalC env).bind fun x => (b.evalC env).map fun y => Min.min x y
  | .max a b => (a.evalC env).bind fun x => (b.evalC env).map fun y => Max.max x y
  | .div a b => (a.evalC env).bind fun x => (b.evalC env).bind fun y => if y = 0 then none else chk (x / y)
  | .mod a b => (a.evalC env).bind fun x => (b.evalC env).bind fun y => if y = 0 then none else chk (x % y)
  | .cond l r a b => (l.evalC env).bind fun x => (r.evalC env).bind fun y => if x < y then a.evalC env else b.evalC env

/-- 生成した Rust（wrapping_*：trust prove／assume の式）の意味 -/
def Expr.evalW (env : Nat → Int) : Expr → Int
  | .num v => v
  | .var i => env i
  | .neg e => wrap (- e.evalW env)
  | .abs e => wrap (Int.ofNat (e.evalW env).natAbs)
  | .add a b => wrap (a.evalW env + b.evalW env)
  | .sub a b => wrap (a.evalW env - b.evalW env)
  | .mul a b => wrap (a.evalW env * b.evalW env)
  | .min a b => Min.min (a.evalW env) (b.evalW env)
  | .max a b => Max.max (a.evalW env) (b.evalW env)
  | .div a b => wrap (a.evalW env / b.evalW env)
  | .mod a b => wrap (a.evalW env % b.evalW env)
  | .cond l r a b => if l.evalW env < r.evalW env then a.evalW env else b.evalW env

/-- 検査器の区間（宣言した名前ごとの区間 decl から） -/
def Expr.iv (decl : Nat → Iv) : Expr → Iv
  | .num v => ⟨some v, some v⟩
  | .var i => decl i
  | .neg e => (e.iv decl).neg
  | .abs e => (e.iv decl).abs
  | .add a b => (a.iv decl).add (b.iv decl)
  | .sub a b => (a.iv decl).add (b.iv decl).neg
  | .mul a b => (a.iv decl).mul (b.iv decl)
  | .min a b => (a.iv decl).min (b.iv decl)
  | .max a b => (a.iv decl).max (b.iv decl)
  | .div a b => (a.iv decl).div (b.iv decl)
  | .mod a b => (a.iv decl).mod (b.iv decl)
  | .cond _ _ a b => (a.iv decl).join (b.iv decl)

/-- 検査：演算の結果の区間が、どれも i128 に収まると示せる -/
def Expr.ok (decl : Nat → Iv) : Expr → Prop
  | .num v => inRange v
  | .var i => (decl i).fits
  | .neg e => e.ok decl ∧ (e.iv decl).neg.fits
  | .abs e => e.ok decl ∧ (e.iv decl).abs.fits
  | .add a b => a.ok decl ∧ b.ok decl ∧ ((a.iv decl).add (b.iv decl)).fits
  | .sub a b => a.ok decl ∧ b.ok decl ∧ ((a.iv decl).add (b.iv decl).neg).fits
  | .mul a b => a.ok decl ∧ b.ok decl ∧ ((a.iv decl).mul (b.iv decl)).fits
  | .min a b => a.ok decl ∧ b.ok decl
  | .max a b => a.ok decl ∧ b.ok decl
  | .div a b => a.ok decl ∧ b.ok decl ∧ ∃ dl, (b.iv decl).lo = some dl ∧ 1 ≤ dl
  | .mod a b => a.ok decl ∧ b.ok decl ∧ ∃ dl, (b.iv decl).lo = some dl ∧ 1 ≤ dl
  | .cond l r a b => l.ok decl ∧ r.ok decl ∧ a.ok decl ∧ b.ok decl


/-! ## 1. 区間は正しい -/

theorem mem_add {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y) : (a.add b).mem (x + y) := by
  constructor
  · intro l hl
    unfold Iv.add at hl
    cases ha : a.lo <;> cases hb : b.lo <;> rw [ha, hb] at hl <;> simp at hl
    have := hx.1 _ ha; have := hy.1 _ hb; omega
  · intro h hh
    unfold Iv.add at hh
    cases ha : a.hi <;> cases hb : b.hi <;> rw [ha, hb] at hh <;> simp at hh
    have := hx.2 _ ha; have := hy.2 _ hb; omega

theorem mem_neg {a : Iv} {x : Int} (hx : a.mem x) : a.neg.mem (-x) := by
  constructor
  · intro l hl
    unfold Iv.neg at hl
    cases h : a.hi <;> rw [h] at hl <;> simp at hl
    have := hx.2 _ h; omega
  · intro h hh
    unfold Iv.neg at hh
    cases hl : a.lo <;> rw [hl] at hh <;> simp at hh
    have := hx.1 _ hl; omega


theorem bil {p q t : Int} (hp : p ≤ t) (hq : t ≤ q) (c : Int) :
    Min.min (p * c) (q * c) ≤ t * c ∧ t * c ≤ Max.max (p * c) (q * c) := by
  rcases Int.le_total 0 c with hc | hc
  · have h1 := Int.mul_le_mul_of_nonneg_right hp hc
    have h2 := Int.mul_le_mul_of_nonneg_right hq hc
    omega
  · have h1 := Int.mul_le_mul_of_nonpos_right hp hc
    have h2 := Int.mul_le_mul_of_nonpos_right hq hc
    omega

theorem corners {a0 a1 b0 b1 x y : Int} (h1 : a0 ≤ x) (h2 : x ≤ a1) (h3 : b0 ≤ y) (h4 : y ≤ b1) :
    min4 (a0 * b0) (a0 * b1) (a1 * b0) (a1 * b1) ≤ x * y ∧
    x * y ≤ max4 (a0 * b0) (a0 * b1) (a1 * b0) (a1 * b1) := by
  have e1 := bil h1 h2 y
  have e2 := bil h3 h4 a0
  have e3 := bil h3 h4 a1
  rw [Int.mul_comm y a0, Int.mul_comm y a1] at *
  rw [Int.mul_comm b0 a0, Int.mul_comm b1 a0, Int.mul_comm b0 a1, Int.mul_comm b1 a1] at *
  unfold min4 max4
  omega

theorem mem_mul {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y) : (a.mul b).mem (x * y) := by
  unfold Iv.mul
  cases ha : a.lo with
  | none => simp [Iv.mem]
  | some a0 =>
  cases hb : b.lo with
  | none => simp [Iv.mem]
  | some b0 =>
  have hxa := hx.1 _ ha
  have hyb := hy.1 _ hb
  simp only []
  split
  · rename_i hnn
    constructor
    · intro l hl
      simp at hl
      subst hl
      exact Int.mul_le_mul hxa hyb hnn.2 (Int.le_trans hnn.1 hxa)
    · intro h hh
      cases ha1 : a.hi <;> cases hb1 : b.hi <;> rw [ha1, hb1] at hh <;> simp at hh
      subst hh
      have := hx.2 _ ha1; have := hy.2 _ hb1
      exact Int.mul_le_mul (hx.2 _ ha1) (hy.2 _ hb1) (Int.le_trans hnn.2 hyb) (Int.le_trans hnn.1 (Int.le_trans hxa (hx.2 _ ha1)))
  · cases ha1 : a.hi <;> cases hb1 : b.hi <;> simp
    · exact ⟨by intro l hl; simp at hl, by intro h hh; simp at hh⟩
    · exact ⟨by intro l hl; simp at hl, by intro h hh; simp at hh⟩
    · exact ⟨by intro l hl; simp at hl, by intro h hh; simp at hh⟩
    · rename_i a1 b1
      have c := corners hxa (hx.2 _ ha1) hyb (hy.2 _ hb1)
      exact ⟨by intro l hl; simp at hl; omega, by intro h hh; simp at hh; omega⟩


theorem mem_min {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y) : (a.min b).mem (Min.min x y) := by
  constructor
  · intro l hl
    unfold Iv.min at hl
    cases ha : a.lo <;> cases hb : b.lo <;> rw [ha, hb] at hl <;> simp at hl
    have := hx.1 _ ha; have := hy.1 _ hb; omega
  · intro h hh
    unfold Iv.min at hh
    cases ha : a.hi <;> cases hb : b.hi <;> rw [ha, hb] at hh <;> simp at hh
    · have := hy.2 _ hb; omega
    · have := hx.2 _ ha; omega
    · have := hx.2 _ ha; have := hy.2 _ hb; omega

theorem mem_max {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y) : (a.max b).mem (Max.max x y) := by
  constructor
  · intro l hl
    unfold Iv.max at hl
    cases ha : a.lo <;> cases hb : b.lo <;> rw [ha, hb] at hl <;> simp at hl
    · have := hy.1 _ hb; omega
    · have := hx.1 _ ha; omega
    · have := hx.1 _ ha; have := hy.1 _ hb; omega
  · intro h hh
    unfold Iv.max at hh
    cases ha : a.hi <;> cases hb : b.hi <;> rw [ha, hb] at hh <;> simp at hh
    have := hx.2 _ ha; have := hy.2 _ hb; omega

theorem mem_abs {a : Iv} {x : Int} (hx : a.mem x) : a.abs.mem (Int.ofNat x.natAbs) := by
  unfold Iv.abs
  cases hl : a.lo with
  | none =>
    cases hh : a.hi with
    | none => simp; constructor <;> intros <;> simp_all <;> omega
    | some h =>
      have := hx.2 _ hh
      by_cases c : h ≤ 0
      · simp [c]; constructor <;> intro k hk <;> simp_all <;> omega
      · simp [c]; constructor <;> intro k hk <;> simp_all <;> omega
  | some l =>
    have := hx.1 _ hl
    by_cases c : 0 ≤ l
    · simp [c]; exact ⟨fun k hk => by have := hx.1 _ hk; omega, fun k hk => by have := hx.2 _ hk; omega⟩
    · cases hh : a.hi with
      | none => simp [c]; constructor <;> intro k hk <;> simp_all <;> omega
      | some h =>
        have := hx.2 _ hh
        by_cases c2 : h ≤ 0
        · simp [c, c2]; constructor <;> intro k hk <;> simp_all <;> omega
        · simp [c, c2]; constructor <;> intro k hk <;> simp_all <;> omega

theorem div_anti {n d1 d2 : Int} (hn : 0 ≤ n) (h1 : 0 < d1) (h2 : d1 ≤ d2) : n / d2 ≤ n / d1 := by
  rw [Int.le_ediv_iff_mul_le (by omega)]
  have q0 : 0 ≤ n / d2 := Int.ediv_nonneg hn (by omega)
  exact Int.le_trans (Int.mul_le_mul_of_nonneg_left h2 q0) (Int.ediv_mul_le n (by omega))

theorem div_mono_neg {n d1 d2 : Int} (hn : n < 0) (h1 : 0 < d1) (h2 : d1 ≤ d2) : n / d1 ≤ n / d2 := by
  rw [Int.le_ediv_iff_mul_le (by omega)]
  have q : n / d1 < 0 := Int.ediv_neg_of_neg_of_pos hn h1
  exact Int.le_trans (Int.mul_le_mul_of_nonpos_left (by omega) h2) (Int.ediv_mul_le n (by omega))

theorem mod_le_self {x d : Int} (hx : 0 ≤ x) (hd : 0 < d) : x % d ≤ x := by
  have := Int.emod_add_mul_ediv x d
  have q : 0 ≤ x / d := Int.ediv_nonneg hx (by omega)
  have := Int.mul_nonneg (Int.le_of_lt hd) q
  omega

theorem div_lo_bound {n x y dl : Int} {dh : Option Int} (h1 : 1 ≤ dl) (hn : n ≤ x) (hyl : dl ≤ y)
    (hyh : ∀ h, dh = some h → y ≤ h) : Min.min (n / dl) (fdivB n dh) ≤ x / y := by
  have m1 : n / y ≤ x / y := Int.ediv_le_ediv (by omega) hn
  cases hh : dh with
  | none =>
    by_cases c : n < 0
    · have := div_mono_neg c (by omega : 0 < dl) hyl
      simp [fdivB, c]; omega
    · have : 0 ≤ n / y := Int.ediv_nonneg (by omega) (by omega)
      simp [fdivB, c]; omega
  | some d =>
    have hyd := hyh d hh
    by_cases c : n < 0
    · have := div_mono_neg c (by omega : 0 < dl) hyl
      simp [fdivB]; omega
    · have := div_anti (by omega : 0 ≤ n) (by omega : 0 < y) hyd
      simp [fdivB]; omega

theorem div_hi_bound {m x y dl : Int} {dh : Option Int} (h1 : 1 ≤ dl) (hm : x ≤ m) (hyl : dl ≤ y)
    (hyh : ∀ h, dh = some h → y ≤ h) : x / y ≤ Max.max (m / dl) (fdivB m dh) := by
  have m1 : x / y ≤ m / y := Int.ediv_le_ediv (by omega) hm
  by_cases c : m < 0
  · cases hh : dh with
    | none =>
      have : m / y < 0 := Int.ediv_neg_of_neg_of_pos c (by omega)
      simp [fdivB, c]; omega
    | some d =>
      have := div_mono_neg c (by omega : 0 < y) (hyh d hh)
      simp [fdivB]; omega
  · have := div_anti (by omega : 0 ≤ m) (by omega : 0 < dl) hyl
    simp only [Max.max] at *
    omega

theorem mem_div_ok {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y)
    (hd : ∃ dl, b.lo = some dl ∧ 1 ≤ dl) : (a.div b).mem (x / y) := by
  obtain ⟨dl, hl, h1⟩ := hd
  have hyl := hy.1 dl hl
  unfold Iv.div
  rw [hl]
  simp only [h1, if_true]
  constructor
  · intro l hl'
    cases ha : a.lo with
    | none => simp [ha] at hl'
    | some n =>
      simp [ha] at hl'
      subst hl'
      exact div_lo_bound h1 (hx.1 n ha) hyl hy.2
  · intro h hh
    cases ha : a.hi with
    | none => simp [ha] at hh
    | some m =>
      simp [ha] at hh
      subst hh
      exact div_hi_bound h1 (hx.2 m ha) hyl hy.2

theorem mem_mod_ok {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y)
    (hd : ∃ dl, b.lo = some dl ∧ 1 ≤ dl) : (a.mod b).mem (x % y) := by
  obtain ⟨dl, hl, h1⟩ := hd
  have hyl := hy.1 dl hl
  have hlt : x % y < y := Int.emod_lt_of_pos x (by omega)
  have hge : 0 ≤ x % y := Int.emod_nonneg x (by omega)
  unfold Iv.mod
  rw [hl]
  simp only [h1, if_true]
  constructor
  · intro l hl'
    simp at hl'
    omega
  · intro h hh
    have hi0 : ∀ k, b.hi.map (fun h => h - 1) = some k → x % y ≤ k := by
      intro k hk
      cases hb : b.hi with
      | none => simp [hb] at hk
      | some d => simp [hb] at hk; have := hy.2 d hb; omega
    cases ha : a.lo with
    | none => simp only [ha] at hh; exact hi0 h hh
    | some l =>
      cases hb : a.hi with
      | none => simp only [ha, hb] at hh; exact hi0 h hh
      | some ah =>
        have hxl := hx.1 l ha
        have hxh := hx.2 ah hb
        simp only [ha, hb] at hh
        by_cases c : 0 ≤ l
        · simp only [c, if_true] at hh
          have hs := mod_le_self (by omega : 0 ≤ x) (by omega : 0 < y)
          cases hm : b.hi.map (fun h => h - 1) with
          | none => simp [hm] at hh; omega
          | some m =>
            simp [hm] at hh
            have := hi0 m hm
            omega
        · simp only [c, if_false] at hh
          exact hi0 h hh

theorem mem_div {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y) : (a.div b).mem (x / y) := by
  by_cases hd : ∃ dl, b.lo = some dl ∧ 1 ≤ dl
  · exact mem_div_ok hx hy hd
  · have : a.div b = ⟨none, none⟩ := by
      unfold Iv.div
      cases hl : b.lo with
      | none => simp
      | some dl => simp; intro h1; exact absurd ⟨dl, hl, h1⟩ hd
    rw [this]; simp [Iv.mem]

theorem mem_mod {a b : Iv} {x y : Int} (hx : a.mem x) (hy : b.mem y) : (a.mod b).mem (x % y) := by
  by_cases hd : ∃ dl, b.lo = some dl ∧ 1 ≤ dl
  · exact mem_mod_ok hx hy hd
  · have : a.mod b = ⟨none, none⟩ := by
      unfold Iv.mod
      cases hl : b.lo with
      | none => simp
      | some dl => simp; exact Int.not_le.mp (fun h1 => hd ⟨dl, hl, h1⟩)
    rw [this]; simp [Iv.mem]

theorem mem_join_left {a b : Iv} {x : Int} (hx : a.mem x) : (a.join b).mem x := by
  constructor
  · intro l hl
    unfold Iv.join at hl
    cases ha : a.lo <;> cases hb : b.lo <;> rw [ha, hb] at hl <;> simp at hl
    have := hx.1 _ ha; omega
  · intro h hh
    unfold Iv.join at hh
    cases ha : a.hi <;> cases hb : b.hi <;> rw [ha, hb] at hh <;> simp at hh
    have := hx.2 _ ha; omega

theorem mem_join_right {a b : Iv} {x : Int} (hx : b.mem x) : (a.join b).mem x := by
  constructor
  · intro l hl
    unfold Iv.join at hl
    cases ha : a.lo <;> cases hb : b.lo <;> rw [ha, hb] at hl <;> simp at hl
    have := hx.1 _ hb; omega
  · intro h hh
    unfold Iv.join at hh
    cases ha : a.hi <;> cases hb : b.hi <;> rw [ha, hb] at hh <;> simp at hh
    have := hx.2 _ hb; omega

/-! ## 主な定理 -/

theorem sound (decl : Nat → Iv) (env : Nat → Int) (henv : ∀ i, (decl i).mem (env i)) :
    ∀ e : Expr, (e.iv decl).mem (e.eval env)
  | .num v => by simp [Expr.iv, Expr.eval, Iv.mem]
  | .var i => henv i
  | .neg e => mem_neg (sound decl env henv e)
  | .abs e => mem_abs (sound decl env henv e)
  | .add a b => mem_add (sound decl env henv a) (sound decl env henv b)
  | .sub a b => by
      have := mem_add (sound decl env henv a) (mem_neg (sound decl env henv b))
      simpa [Expr.iv, Expr.eval, Int.sub_eq_add_neg] using this
  | .mul a b => mem_mul (sound decl env henv a) (sound decl env henv b)
  | .min a b => mem_min (sound decl env henv a) (sound decl env henv b)
  | .max a b => mem_max (sound decl env henv a) (sound decl env henv b)
  | .div a b => mem_div (sound decl env henv a) (sound decl env henv b)
  | .mod a b => mem_mod (sound decl env henv a) (sound decl env henv b)
  | .cond l r a b => by
      unfold Expr.iv Expr.eval
      split
      · exact mem_join_left (sound decl env henv a)
      · exact mem_join_right (sound decl env henv b)


theorem div_inRange {x y : Int} (hx : inRange x) (hy : 1 ≤ y) : inRange (x / y) := by
  unfold inRange i128Min i128Max at *
  by_cases c : 0 ≤ x
  · have h1 := Int.ediv_le_self y c
    have h2 : 0 ≤ x / y := Int.ediv_nonneg c (by omega)
    omega
  · have h1 : x / y < 0 := Int.ediv_neg_of_neg_of_pos (by omega) (by omega)
    have h2 : x ≤ x / y := by
      rw [Int.le_ediv_iff_mul_le (by omega)]
      exact Int.le_trans (Int.mul_le_mul_of_nonpos_left (by omega) hy) (by omega)
    omega

theorem mod_inRange {x y : Int} (hy : inRange y) (hy1 : 1 ≤ y) : inRange (x % y) := by
  unfold inRange i128Min i128Max at *
  have h1 : x % y < y := Int.emod_lt_of_pos x (by omega)
  have h2 : 0 ≤ x % y := Int.emod_nonneg x (by omega)
  omega

/-- 検査が通れば、式の値は i128 に収まる -/
theorem eval_inRange (decl : Nat → Iv) (env : Nat → Int) (henv : ∀ i, (decl i).mem (env i)) :
    ∀ e : Expr, e.ok decl → inRange (e.eval env)
  | .num v, h => by simpa [Expr.ok, Expr.eval] using h
  | .var i, h => by simpa [Expr.eval] using Iv.fits_inRange h (henv i)
  | .neg e, ⟨_, h2⟩ => Iv.fits_inRange h2 (sound decl env henv (.neg e))
  | .abs e, ⟨_, h2⟩ => Iv.fits_inRange h2 (sound decl env henv (.abs e))
  | .add a b, ⟨_, _, h3⟩ => Iv.fits_inRange h3 (sound decl env henv (.add a b))
  | .sub a b, ⟨_, _, h3⟩ => Iv.fits_inRange h3 (sound decl env henv (.sub a b))
  | .mul a b, ⟨_, _, h3⟩ => Iv.fits_inRange h3 (sound decl env henv (.mul a b))
  | .min a b, ⟨h1, h2⟩ => by
      have := eval_inRange decl env henv a h1
      have := eval_inRange decl env henv b h2
      unfold inRange i128Min i128Max at *
      simp only [Expr.eval]
      omega
  | .max a b, ⟨h1, h2⟩ => by
      have := eval_inRange decl env henv a h1
      have := eval_inRange decl env henv b h2
      unfold inRange i128Min i128Max at *
      simp only [Expr.eval]
      omega
  | .div a b, ⟨h1, _, dl, hl, hd⟩ => by
      have hy := (sound decl env henv b).1 dl hl
      exact div_inRange (eval_inRange decl env henv a h1) (by omega)
  | .mod a b, ⟨_, h2, dl, hl, hd⟩ => by
      have hy := (sound decl env henv b).1 dl hl
      exact mod_inRange (x := a.eval env) (eval_inRange decl env henv b h2) (by omega)
  | .cond l r a b, ⟨_, _, h3, h4⟩ => by
      unfold Expr.eval
      split
      · exact eval_inRange decl env henv a h3
      · exact eval_inRange decl env henv b h4

/-- 検査が通れば、生成した Rust の checked_* は失敗せず、.geas の意味と同じ値を返す -/
theorem checked (decl : Nat → Iv) (env : Nat → Int) (henv : ∀ i, (decl i).mem (env i)) :
    ∀ e : Expr, e.ok decl → e.evalC env = some (e.eval env)
  | .num v, _ => by simp [Expr.evalC, Expr.eval]
  | .var i, _ => by simp [Expr.evalC, Expr.eval]
  | .neg e, ⟨h1, h2⟩ => by
      have ih := checked decl env henv e h1
      have hr : inRange (-(e.eval env)) := Iv.fits_inRange h2 (mem_neg (sound decl env henv e))
      simp [Expr.evalC, ih, chk, hr, Expr.eval]
  | .abs e, ⟨h1, h2⟩ => by
      have ih := checked decl env henv e h1
      have hr : inRange (Int.ofNat (e.eval env).natAbs) := Iv.fits_inRange h2 (mem_abs (sound decl env henv e))
      simp [Expr.evalC, ih, chk, Expr.eval]
      exact hr
  | .add a b, ⟨h1, h2, h3⟩ => by
      have ia := checked decl env henv a h1
      have ib := checked decl env henv b h2
      have hr : inRange (a.eval env + b.eval env) :=
        Iv.fits_inRange h3 (mem_add (sound decl env henv a) (sound decl env henv b))
      simp [Expr.evalC, ia, ib, chk, hr, Expr.eval]
  | .sub a b, ⟨h1, h2, h3⟩ => by
      have ia := checked decl env henv a h1
      have ib := checked decl env henv b h2
      have hr : inRange (a.eval env - b.eval env) := by
        have := Iv.fits_inRange h3 (mem_add (sound decl env henv a) (mem_neg (sound decl env henv b)))
        simpa [Int.sub_eq_add_neg] using this
      simp [Expr.evalC, ia, ib, chk, hr, Expr.eval]
  | .mul a b, ⟨h1, h2, h3⟩ => by
      have ia := checked decl env henv a h1
      have ib := checked decl env henv b h2
      have hr : inRange (a.eval env * b.eval env) :=
        Iv.fits_inRange h3 (mem_mul (sound decl env henv a) (sound decl env henv b))
      simp [Expr.evalC, ia, ib, chk, hr, Expr.eval]
  | .min a b, ⟨h1, h2⟩ => by
      simp [Expr.evalC, checked decl env henv a h1, checked decl env henv b h2, Expr.eval]
  | .max a b, ⟨h1, h2⟩ => by
      simp [Expr.evalC, checked decl env henv a h1, checked decl env henv b h2, Expr.eval]
  | .div a b, ⟨h1, h2, dl, hl, hd⟩ => by
      have ia := checked decl env henv a h1
      have ib := checked decl env henv b h2
      have hy : 1 ≤ b.eval env := by have := (sound decl env henv b).1 dl hl; omega
      have hr := div_inRange (eval_inRange decl env henv a h1) hy
      have hne : b.eval env ≠ 0 := by omega
      simp [Expr.evalC, ia, ib, chk, hr, hne, Expr.eval]
  | .mod a b, ⟨h1, h2, dl, hl, hd⟩ => by
      have ia := checked decl env henv a h1
      have ib := checked decl env henv b h2
      have hy : 1 ≤ b.eval env := by have := (sound decl env henv b).1 dl hl; omega
      have hr := mod_inRange (x := a.eval env) (eval_inRange decl env henv b h2) hy
      have hne : b.eval env ≠ 0 := by omega
      simp [Expr.evalC, ia, ib, chk, hr, hne, Expr.eval]
  | .cond l r a b, ⟨h1, h2, h3, h4⟩ => by
      have il := checked decl env henv l h1
      have ir := checked decl env henv r h2
      by_cases c : l.eval env < r.eval env
      · simp [Expr.evalC, il, ir, c, checked decl env henv a h3, Expr.eval]
      · simp [Expr.evalC, il, ir, c, checked decl env henv b h4, Expr.eval]

/-- 同じ検査で、wrapping_*（trust prove／assume の式）も、.geas の意味と同じ値を返す -/
theorem wrapping (decl : Nat → Iv) (env : Nat → Int) (henv : ∀ i, (decl i).mem (env i)) :
    ∀ e : Expr, e.ok decl → e.evalW env = e.eval env
  | .num v, _ => by simp [Expr.evalW, Expr.eval]
  | .var i, _ => by simp [Expr.evalW, Expr.eval]
  | .neg e, ⟨h1, h2⟩ => by
      have ih := wrapping decl env henv e h1
      have hr : inRange (-(e.eval env)) := Iv.fits_inRange h2 (mem_neg (sound decl env henv e))
      simp [Expr.evalW, ih, Expr.eval, wrap_of_inRange hr]
  | .abs e, ⟨h1, h2⟩ => by
      have ih := wrapping decl env henv e h1
      have hr : inRange (Int.ofNat (e.eval env).natAbs) := Iv.fits_inRange h2 (mem_abs (sound decl env henv e))
      simp [Expr.evalW, ih, Expr.eval]
      exact wrap_of_inRange hr
  | .add a b, ⟨h1, h2, h3⟩ => by
      have ia := wrapping decl env henv a h1
      have ib := wrapping decl env henv b h2
      have hr : inRange (a.eval env + b.eval env) :=
        Iv.fits_inRange h3 (mem_add (sound decl env henv a) (sound decl env henv b))
      simp [Expr.evalW, ia, ib, Expr.eval, wrap_of_inRange hr]
  | .sub a b, ⟨h1, h2, h3⟩ => by
      have ia := wrapping decl env henv a h1
      have ib := wrapping decl env henv b h2
      have hr : inRange (a.eval env - b.eval env) := by
        have := Iv.fits_inRange h3 (mem_add (sound decl env henv a) (mem_neg (sound decl env henv b)))
        simpa [Int.sub_eq_add_neg] using this
      simp [Expr.evalW, ia, ib, Expr.eval, wrap_of_inRange hr]
  | .mul a b, ⟨h1, h2, h3⟩ => by
      have ia := wrapping decl env henv a h1
      have ib := wrapping decl env henv b h2
      have hr : inRange (a.eval env * b.eval env) :=
        Iv.fits_inRange h3 (mem_mul (sound decl env henv a) (sound decl env henv b))
      simp [Expr.evalW, ia, ib, Expr.eval, wrap_of_inRange hr]
  | .min a b, ⟨h1, h2⟩ => by
      simp [Expr.evalW, wrapping decl env henv a h1, wrapping decl env henv b h2, Expr.eval]
  | .max a b, ⟨h1, h2⟩ => by
      simp [Expr.evalW, wrapping decl env henv a h1, wrapping decl env henv b h2, Expr.eval]
  | .div a b, ⟨h1, h2, dl, hl, hd⟩ => by
      have hy : 1 ≤ b.eval env := by have := (sound decl env henv b).1 dl hl; omega
      have hr := div_inRange (eval_inRange decl env henv a h1) hy
      simp [Expr.evalW, wrapping decl env henv a h1, wrapping decl env henv b h2, Expr.eval, wrap_of_inRange hr]
  | .mod a b, ⟨h1, h2, dl, hl, hd⟩ => by
      have hy : 1 ≤ b.eval env := by have := (sound decl env henv b).1 dl hl; omega
      have hr := mod_inRange (x := a.eval env) (eval_inRange decl env henv b h2) hy
      simp [Expr.evalW, wrapping decl env henv a h1, wrapping decl env henv b h2, Expr.eval, wrap_of_inRange hr]
  | .cond l r a b, ⟨h1, h2, h3, h4⟩ => by
      have il := wrapping decl env henv l h1
      have ir := wrapping decl env henv r h2
      by_cases c : l.eval env < r.eval env
      · simp [Expr.evalW, il, ir, c, wrapping decl env henv a h3, Expr.eval]
      · simp [Expr.evalW, il, ir, c, wrapping decl env henv b h4, Expr.eval]

/-! ## 検査を計算で決められる形（突き合わせの実行用） -/

def Iv.fitsB (v : Iv) : Bool :=
  match v.lo, v.hi with
  | some l, some h => decide (inRange l) && decide (inRange h)
  | _, _ => false

theorem Iv.fitsB_iff (v : Iv) : v.fitsB = true ↔ v.fits := by
  unfold Iv.fitsB Iv.fits
  cases hl : v.lo <;> cases hh : v.hi <;> simp

def Iv.divOk (v : Iv) : Bool :=
  match v.lo with
  | some dl => decide (1 ≤ dl)
  | none => false

theorem Iv.divOk_iff (v : Iv) : v.divOk = true ↔ ∃ dl, v.lo = some dl ∧ 1 ≤ dl := by
  unfold Iv.divOk
  cases hl : v.lo <;> simp

def Expr.okB (decl : Nat → Iv) : Expr → Bool
  | .num v => decide (inRange v)
  | .var i => (decl i).fitsB
  | .neg e => e.okB decl && (e.iv decl).neg.fitsB
  | .abs e => e.okB decl && (e.iv decl).abs.fitsB
  | .add a b => a.okB decl && b.okB decl && ((a.iv decl).add (b.iv decl)).fitsB
  | .sub a b => a.okB decl && b.okB decl && ((a.iv decl).add (b.iv decl).neg).fitsB
  | .mul a b => a.okB decl && b.okB decl && ((a.iv decl).mul (b.iv decl)).fitsB
  | .min a b => a.okB decl && b.okB decl
  | .max a b => a.okB decl && b.okB decl
  | .div a b => a.okB decl && b.okB decl && (b.iv decl).divOk
  | .mod a b => a.okB decl && b.okB decl && (b.iv decl).divOk
  | .cond l r a b => l.okB decl && r.okB decl && a.okB decl && b.okB decl

theorem Expr.okB_iff (decl : Nat → Iv) : ∀ e : Expr, e.okB decl = true ↔ e.ok decl
  | .num v => by simp [Expr.okB, Expr.ok]
  | .var i => (decl i).fitsB_iff
  | .neg e => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl e, Iv.fitsB_iff]
  | .abs e => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl e, Iv.fitsB_iff]
  | .add a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b, Iv.fitsB_iff, and_assoc]
  | .sub a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b, Iv.fitsB_iff, and_assoc]
  | .mul a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b, Iv.fitsB_iff, and_assoc]
  | .min a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b]
  | .max a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b]
  | .div a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b, Iv.divOk_iff, and_assoc]
  | .mod a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl a, Expr.okB_iff decl b, Iv.divOk_iff, and_assoc]
  | .cond l r a b => by simp [Expr.okB, Expr.ok, Expr.okB_iff decl l, Expr.okB_iff decl r, Expr.okB_iff decl a, Expr.okB_iff decl b, and_assoc]

#print axioms sound
#print axioms checked
#print axioms wrapping

end Geas
