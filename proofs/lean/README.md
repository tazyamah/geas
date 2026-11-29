# geas の生成を Lean で証明する（試作）

目的：テストも生成器も AI が書いているために起きる「AI どうしの共倒れ」を、機械が確かめる証明で断つ。いまは小さな核 1 だけの試作です。

## いま証明してあるもの（`Geas/Arith.lean`）

式（数・名前・符号反転・絶対値・足す・引く・掛ける・割る・余り・min・max・if 式）について、次の 3 つを Lean 4 で証明しています（`sorry` なし。使う公理は Lean 標準の propext・Classical.choice・Quot.sound のみ）。

1. `sound`：値が宣言の範囲に入っていれば、式の値は検査器が計算した区間に入る。
2. `checked`：検査が通れば（途中の計算がどれも i128 に収まると示せれば）、生成した Rust の `checked_*` はあふれず、`.geas` の意味（桁の限りがない整数）と同じ値を返す。
3. `wrapping`：同じ検査で、`wrapping_*`（`trust prove`／`assume` の式）も同じ値を返す。

## 実装との対応

| Lean | Rust |
|---|---|
| `Iv.add`／`Iv.neg`／`Iv.mul` | `crates/geas-core/src/check/num.rs` の `iv_add`／`iv_neg`／`iv_mul` |
| `Iv.min`／`Iv.max`／`Iv.abs`／`Iv.div`／`Iv.mod`／`Iv.join` | `check/num.rs` の `iv_min`・`iv_max`・`iv_abs`・`iv_divmod`・`iv_join_one`（`procs2.rs` の `interval` から呼ぶ） |
| `Expr.ok`（演算の区間が i128 に収まる） | `check/procs3.rs` の `check_calc`（収まれば `prove`） |
| `Expr.evalC` | `rustgen.rs` の `checked_add`／`checked_sub`／`checked_mul`／`checked_abs` |
| `Expr.evalW` | `rustgen.rs` の `wrapping_*`（`prove`・`assume`） |

## 範囲の外（これから）

区間は Rust では有理数（BigRational）、ここでは整数。次は未対応です。
- 割合（Ratio）・文字列・集合の合計・`verify`（検証ビルドだけ確かめる）・時刻の差。
- `or` で 0 のときの値を書く割り算（`x / y or 0`）。
- if 式の条件が「名前 比べる 定数」のとき、検査器は枝の中で名前の範囲を絞りますが、Lean のモデルは絞りません。絞った分だけ Rust のほうが多くの式を通すので、そのような式は証明の対象外です（試験の式は、条件の右を定数にしていません）。
- `a < b` 以外の条件（`==`・`かつ` など）。

## Rust との突き合わせ

`crates/geas-core/tests/lean_diff.rs` が、区間の計算（`iv_add`・`iv_neg`・`iv_mul`・`iv_min`・`iv_max`・`iv_abs`・`iv_divmod`・`iv_join_one`）に乱数の入力 12,000 件（固定の種。限りなし・0・大きな値を含む）を渡し、Rust の答えと、Lean のモデル（`Geas/Diff.lean` 経由）の答えが同じであることを確かめます。`lean` が PATH に無ければ飛ばします（`GEAS_LEAN` で場所を指定）。`iv_min`・`iv_max`・`iv_abs` は、突き合わせるために `interval` の中から `num.rs` に出した関数です（動きは変えていません）。

`crates/geas-cli/tests/lean_gen.rs` は、乱数の式（足す・引く・掛ける・割る・余り・min・max・if。入力の型の範囲は 8 通り）600 件で、次の 2 つを確かめます。
1. geas の検査が「途中の計算が収まると示せません」「割る数が 0 になる道があります」と言う式と、Lean の検査（`Expr.okB`。`Expr.ok` と同じと証明済み）が通らない式が、全件で同じ。
2. 検査が通る式のうち 100 件を、1 つの `.geas` に入れて Rust を生成し、実際に動かした値が、Lean の評価（桁の限りがない整数）と同じ。

わざと生成を壊す（掛け算を足し算にする、割り算と余りを入れ替える）と、2 で落ちることを確かめてあります。`abs` は、検査器が `check_calc` で見ず、生成も常に `checked_abs` なので、この試験の式には入れていません。

## 動かし方

```sh
lean Geas/Arith.lean    # Lean 4（4.33 で確認）。エラーなしで終わり、公理の一覧が出れば証明が通っている
```
