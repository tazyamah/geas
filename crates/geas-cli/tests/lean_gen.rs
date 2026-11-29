// SPDX-License-Identifier: GPL-3.0-or-later
//! 式の「途中の計算が収まると示せるか」の判定（check_calc）と、生成した Rust の値を、
//! Lean で証明したモデル（proofs/lean/Geas/Arith.lean）と突き合わせる。
//! 乱数の式（固定の種）を作り、次の 2 つを確かめる。
//!  1. geas の検査が「示せない」と言う式と、Lean の検査（Expr.ok）が通らない式が、同じ。
//!  2. 検査が通る式は、生成した Rust で動かした値が、Lean の評価（桁の限りがない整数）と同じ。
//! Lean（`lean` の実行ファイル）が無ければ飛ばす。場所は環境変数 GEAS_LEAN（無ければ PATH の lean）。
mod common;
use common::*;
use std::io::Write;
use std::process::{Command, Stdio};

fn next(s: &mut u64) -> u64 {
    *s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
    *s >> 33
}

/// 入力の型の範囲（小さいものから、掛け算 2 つで i128 に収まらないものまで）
const RANGES: [(i128, i128); 8] = [(1, 9), (1, 1 << 40), (0, 9), (-5, 5), (0, 1 << 40), (-(1 << 62), 1 << 62), (0, 9_000_000_000_000_000_000), (-9_000_000_000_000_000_000, 9_000_000_000_000_000_000)];

struct Gen {
    text: String,
    rpn: Vec<String>,
}

fn gen(s: &mut u64, depth: u32) -> Gen {
    let leaf = depth == 0 || next(s) % 4 == 0;
    if leaf {
        if next(s) % 5 == 0 {
            let n = next(s) % 20 + 1;
            return Gen { text: n.to_string(), rpn: vec![format!("#{}", n)] };
        }
        let i = (next(s) % 3) as usize;
        return Gen { text: ["a", "b", "c"][i].to_string(), rpn: vec![format!("v{}", i)] };
    }
    let (l, mut r) = (gen(s, depth - 1), gen(s, depth - 1));
    let op = ["add", "sub", "mul", "mul", "min", "max", "div", "mod", "cond"][(next(s) % 9) as usize];
    if op == "cond" {
        // if 式：条件の右が定数だと、検査器は名前の範囲を絞る（Lean のモデルは絞らない）ので、定数のままにしない
        if r.rpn.len() == 1 && r.rpn[0].starts_with('#') {
            r = Gen { text: format!("({} + 0)", r.text), rpn: vec![r.rpn[0].clone(), "#0".into(), "add".into()] };
        }
        let (a, b) = (gen(s, depth - 1), gen(s, depth - 1));
        let text = format!("(if {} < {} then {} else {})", l.text, r.text, a.text, b.text);
        let mut rpn = l.rpn;
        rpn.extend(r.rpn);
        rpn.extend(a.rpn);
        rpn.extend(b.rpn);
        rpn.push("cond".to_string());
        return Gen { text, rpn };
    }
    let text = match op {
        "div" => format!("({} / {})", l.text, r.text),
        "mod" => format!("({} % {})", l.text, r.text),
        "add" => format!("({} + {})", l.text, r.text),
        "sub" => format!("({} - {})", l.text, r.text),
        "mul" => format!("({} * {})", l.text, r.text),
        o => format!("{}({}, {})", o, l.text, r.text),
    };
    let mut rpn = l.rpn;
    rpn.extend(r.rpn);
    rpn.push(op.to_string());
    Gen { text, rpn }
}

fn ltypes() -> String {
    let mut s = String::from("ltype Out = int -170141183460469231731687303715884105728..170141183460469231731687303715884105727\n");
    for (i, (lo, hi)) in RANGES.iter().enumerate() {
        s.push_str(&format!("ltype T{} = int {}..{}\n", i, lo, hi));
    }
    s
}

fn deed(name: &str, ty: &[usize; 3], expr: &str) -> String {
    format!(
        "deed {} {{\n  input a: T{} required\n  input b: T{} required\n  input c: T{} required\n  result PutResult\n  effects none\n\n  let x = {}\n  return Done(x)\n}}\n",
        name, ty[0], ty[1], ty[2], expr
    )
}

const RESULT: &str = "result PutResult {\n  Done(v: Out)\n}\n";

fn lean_run(lean: &str, input: &str) -> Vec<String> {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../proofs/lean");
    let st = Command::new(lean).current_dir(&root).args(["-o", "Geas/Arith.olean", "Geas/Arith.lean"]).stdout(Stdio::null()).status().unwrap();
    assert!(st.success(), "Arith.lean が通らない");
    let mut child = Command::new(lean).current_dir(&root).env("LEAN_PATH", &root).args(["--run", "Geas/ExprDiff.lean"]).stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    child.stdin.take().unwrap().write_all(input.as_bytes()).unwrap();
    let out = child.wait_with_output().unwrap();
    assert!(out.status.success(), "ExprDiff.lean が動かない");
    String::from_utf8(out.stdout).unwrap().lines().map(|l| l.to_string()).collect()
}

#[test]
fn lean_gen() {
    let lean = std::env::var("GEAS_LEAN").unwrap_or_else(|_| "lean".to_string());
    if Command::new(&lean).arg("--version").output().is_err() {
        eprintln!("lean が無いので飛ばす");
        return;
    }
    let mut seed = 20261129u64;
    struct Case {
        ty: [usize; 3],
        g: Gen,
        vals: [i128; 3],
        rust_ok: bool,
    }
    let mut cases = vec![];
    for _ in 0..600 {
        let ty = [(next(&mut seed) % 8) as usize, (next(&mut seed) % 8) as usize, (next(&mut seed) % 8) as usize];
        let g = gen(&mut seed, 3);
        let mut vals = [0i128; 3];
        for i in 0..3 {
            let (lo, hi) = RANGES[ty[i]];
            vals[i] = match next(&mut seed) % 4 {
                0 => lo,
                1 => hi,
                2 => 0i128.clamp(lo, hi),
                _ => lo + (next(&mut seed) as i128 * 1_000_003 + next(&mut seed) as i128) % (hi - lo + 1),
            };
        }
        // geas の検査：途中の計算が収まると示せないか
        let src = format!("{}{}{}", ltypes(), RESULT, deed("put", &ty, &g.text));
        let rust_ok = with_check(&src, false, |ck| !ck.diags.iter().any(|d| d.level == geas_core::check::ERROR && (d.msg.contains("途中の計算が収まると示せません") || d.msg.contains("が 0 になる道があります"))));
        cases.push(Case { ty, g, vals, rust_ok });
    }
    // Lean の検査と評価
    let mut input = String::new();
    for c in &cases {
        let r: Vec<String> = c.ty.iter().flat_map(|&t| [RANGES[t].0.to_string(), RANGES[t].1.to_string()]).collect();
        input.push_str(&format!("{} | {} {} {} | {}\n", r.join(" "), c.vals[0], c.vals[1], c.vals[2], c.g.rpn.join(" ")));
    }
    let got = lean_run(&lean, &input);
    assert_eq!(got.len(), cases.len());
    let (mut n_ok, mut n_ng) = (0, 0);
    for (i, c) in cases.iter().enumerate() {
        let lean_ok = got[i].starts_with("ok");
        assert_eq!(c.rust_ok, lean_ok, "geas の検査と Lean の検査が違う: {} （型 {:?}）geas={} lean={}", c.g.text, c.ty, c.rust_ok, got[i]);
        if lean_ok {
            n_ok += 1
        } else {
            n_ng += 1
        }
    }
    eprintln!("検査が通る式 {} 件、通らない式 {} 件", n_ok, n_ng);
    assert!(n_ok > 30 && n_ng > 30, "通る式・通らない式の両方が要る: {} {}", n_ok, n_ng);
    // 検査が通る式は、生成した Rust で動かした値が、Lean の評価と同じ
    let picked: Vec<usize> = (0..cases.len()).filter(|&i| got[i].starts_with("ok")).take(100).collect();
    let mut src = format!("{}{}", ltypes(), RESULT);
    let mut reqs = vec![];
    for (k, &i) in picked.iter().enumerate() {
        let c = &cases[i];
        src.push_str(&deed(&format!("put_{}", k), &c.ty, &c.g.text));
        reqs.push(format!("{{\"name\":\"put_{}\",\"ctx\":{{}},\"input\":{{\"a\":{},\"b\":{},\"c\":{}}},\"store\":{{}}}}", k, c.vals[0], c.vals[1], c.vals[2]));
    }
    let outs = host_calls(&src, &reqs);
    assert_eq!(outs.len(), picked.len());
    eprintln!("生成した Rust で動かして比べた式: {} 件", picked.len());
    for (k, &i) in picked.iter().enumerate() {
        let flat = outs[k].replace('\\', "");
        let at = flat.find("\"v\":").unwrap_or_else(|| panic!("値が無い: {}", flat)) + 4;
        let v: String = flat[at..].chars().take_while(|ch| ch.is_ascii_digit() || *ch == '-').collect();
        let want = got[i].trim_start_matches("ok ").to_string();
        assert_eq!(v, want, "生成した Rust の値と Lean の評価が違う: {} 入力 {:?}", cases[i].g.text, cases[i].vals);
    }
}
