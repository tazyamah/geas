/-
  式を Lean のモデルで評価する実行ファイル。geas の検査（計算が収まると示せるか）と、
  生成した Rust の値を突き合わせるのに使う（crates/geas-cli/tests/lean_gen.rs）。
  標準入力の 1 行が 1 件：
    「名前0の下限 上限 名前1の下限 上限 名前2の下限 上限 | 値0 値1 値2 | 逆ポーランドの式」
  式の字句：vN（名前 N）、#N（数。負は #-3）、add sub mul min max div mod cond（cond は「条件の左 条件の右 then else」の 4 つを取り、左 < 右 なら then）。
  標準出力：「ok 値」（検査が通る）か「ng 値」（通らない）。値は .geas の意味（桁の限りがない整数）。
-/
import Geas.Arith
open Geas

def parseB (s : String) : Option Int := if s == "_" then none else s.toInt?

def push (st : List Expr) (t : String) : List Expr :=
  match t, st with
  | "add", b :: a :: r => .add a b :: r
  | "sub", b :: a :: r => .sub a b :: r
  | "mul", b :: a :: r => .mul a b :: r
  | "min", b :: a :: r => .min a b :: r
  | "max", b :: a :: r => .max a b :: r
  | "div", b :: a :: r => .div a b :: r
  | "mod", b :: a :: r => .mod a b :: r
  | "cond", b :: a :: r' :: l :: r => .cond l r' a b :: r
  | _, _ =>
    if t.startsWith "v" then .var (t.drop 1).toNat! :: st
    else if t.startsWith "#" then .num (t.drop 1).toInt!  :: st
    else st

def runLine (line : String) : String :=
  match line.splitOn " | " with
  | [rs, vs, ex] =>
    let r := (rs.splitOn " ").map parseB
    let v := (vs.splitOn " ").map (fun x => x.toInt!)
    let decl : Nat → Iv := fun i => ⟨(r.getD (2 * i) none), (r.getD (2 * i + 1) none)⟩
    let env : Nat → Int := fun i => v.getD i 0
    match (ex.splitOn " ").foldl push [] with
    | [e] => s!"{if e.okB decl then "ok" else "ng"} {e.eval env}"
    | _ => "bad"
  | _ => "bad"

def main : IO Unit := do
  let stdin ← IO.getStdin
  let mut line ← stdin.getLine
  while line != "" do
    IO.println (runLine line.trimAscii.toString)
    line ← stdin.getLine
