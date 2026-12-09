エージェント向けの正本は [quint-patterns.md](quint-patterns.md) です。

# Quint 段階的モデリングと coverage.yml 契約

## 1. 段階的構築（Progressive Modeling）の順序

1. **型と定数**: `type` / `const` でドメインの最小集合を定義 → `quint typecheck`
2. **状態変数と初期化**: `var` と `action init` を定義 → `quint typecheck`
3. **原子的操作**: ドメインのコマンドと 1 対 1 に対応する `action` と `action step` を定義 → `quint run --max-steps=20 --seed=42` で到達性を確認
4. **不変条件の検証**: 各 `formal-check` の Claim に対応する `val inv_<性質名>: bool`（例: `inv_no_double_payment`）を定義し、`coverage.yml` の `spec` で Claim ID と対応づける → `scripts/run_quint.sh --mode verify <spec.qnt> <inv_name>` で検査
5. **反空虚検証**: `scripts/check_mutant.py --file <spec.qnt> --old <text> --new <text> -- <runner...> {spec}` で、元モデルの成功・変異で中身が変わったこと・反例付き `FAIL` を確認し、`specs/<ctx>/evidence/` へログ保存（一時変異ファイルはスクリプトが消す）
6. **到達性の witness**: 到達できることを示す `wit_<シナリオ>` を定義し、反例が出ることを確認して `witnesses[]` に記録する（§5）

## 2. `specs/<ctx>/coverage.yml` テンプレート

```yaml
context: <context>
claims_file: docs/domain/<context>/claims.yml
# check_drift.sh --sync が保護パスごとの sha256 を記録する
synced_digests:
tool: quint <version>
protected_paths:
  - specs/<context>/model.qnt
  - src/<context>/decide.rs
  - src/<context>/evolve.rs
claims:
  - id: CLM-002
    spec: specs/<context>/model.qnt::inv_no_double_payment
    mode: verify                    # verify | run
    max_steps: 10                   # 記録した探索上限
    max_samples: 1000               # run のときだけ
    seed: 42                        # run のときだけ
    run_note: "max-steps 15 は 180 秒で INDETERMINATE"  # 試した上限の記録（任意）
    result: PASS                    # PASS | PASS_SIMULATION | FAIL | INDETERMINATE
    assumptions: 支払いは 1 回だけ記録され、再試行は同じ注文 ID を使う。
    scenarios: 支払い済みの注文へ再び支払う／別の注文へ支払う。
    conformance_scope: 実装の decide が支払い済みの注文への支払いを拒否し、記録が増えないことを照合する。
    mutant_evidence: specs/<context>/evidence/CLM-002-mutant.json
    mutant_note: removed already-paid guard
    conformance_test: tests/acceptance.rs::...
    decision_ref: dec-...           # PASS_SIMULATION のとき必須（人間の了承の参照）
witnesses:
  - claim: CLM-002
    spec: specs/<context>/model.qnt::wit_payment_reaches_paid
    mode: verify
    max_steps: 10
    scenario: 未払いの注文を支払い、支払い済み状態に到達できる。
    evidence: specs/<context>/evidence/wit_payment_reaches_paid.witness.json
```

リポジトリのルートで `<fddd-review>/scripts/check_drift.sh specs/<ctx>/coverage.yml` を実行する（`<fddd-review>` は fddd-review スキルのディレクトリ、`<ctx>` は対象コンテキスト名）。同期するときはスクリプト名の直後に `--sync` を付ける。照合元は `claims_file`。1 つの Claim に複数の不変条件や変異の証拠を対応づけられる。`CLEAN` は Claim ID の網羅、保護対象の内容一致、結果と証拠の完全性を示す。

## 3. 記録ルール

- `result` は `PASS` / `PASS_SIMULATION` / `FAIL` / `INDETERMINATE` のみ許可する。`FAIL` と `INDETERMINATE` は `check_drift.sh` が `INCOMPLETE`（終了コード 3）を返し、許可集合外の値（ランナーの `ERROR` を含む）は `ERROR`（終了コード 2）を返す。ランナーの `ERROR` は結果を記録する前に解消する。
- `PASS` / `PASS_SIMULATION` の各 Claim には、`assumptions`・`scenarios`・`conformance_scope`・`max_steps`・`mutant_evidence` を書く。`PASS_SIMULATION` には `decision_ref`（人間の了承の参照）を足す。
- `mutant_evidence` の JSON は `mutant_killed: true` を持つ。`witnesses[].evidence` の JSON は `status: FAIL` と `violation: true` を持つ。
- `run` のメモは `run_note` に分け、探索上限は `max_steps`（シミュレーションは `max_samples`・`seed`）へ書く。
- `protected_paths` の中身が `synced_digests` と異なる場合、`fddd-review`（`<fddd-review>/scripts/check_drift.sh`）が仕様ドリフトとして検出する。実装完了時に `fddd-implement-verify` で `conformance_test` を更新し、`check_drift.sh --sync` で `synced_digests` を再同期する。

## 4. 証拠の生成スクリプト

モデルの sha256・探索上限・変異内容・検証器の版を 1 つの JSON に残す。スクリプトはリポジトリのルートから実行し、`specs/<ctx>/evidence/` に書く。次の例は注文コンテキストの汎用例である。

```python
import hashlib
import json
import subprocess
import sys

SPEC = "specs/order/model.qnt"
EVIDENCE = "specs/order/evidence/CLM-002-mutant.json"
SKILL_DIR = "<path to the fddd-formal-verify skill>"
RUNNER = SKILL_DIR + "/scripts/run_quint.sh"
MUTANT = SKILL_DIR + "/scripts/check_mutant.py"
OLD = "    if (alreadyPaid) error(\"duplicate payment\"),\n"
NEW = "    if (false) error(\"duplicate payment\"),\n"

def version(command):
    return subprocess.run(command, capture_output=True, text=True).stdout.strip()

def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()

result = json.loads(subprocess.run(
    [sys.executable, MUTANT, "--file", SPEC, "--old", OLD, "--new", NEW,
     "--", RUNNER, "--mode", "verify", "--max-steps", "10", "{spec}", "inv_no_double_payment"],
    capture_output=True, text=True, check=False,
).stdout)
evidence = {
    **result,
    "spec": SPEC,
    "spec_sha256": sha256(SPEC),
    "tool_version": version(["quint", "--version"]),
    "expected": "KILLED (FAIL + violation)",
    "mutation": "already-paid guard removed",
}
with open(EVIDENCE, "w", encoding="utf-8") as f:
    json.dump(evidence, f, ensure_ascii=False, indent=1)
    f.write("\n")
```

- 実行ごとに `spec_sha256` を取り直し、モデルを変えた後に古い証拠が残らないようにする。
- 同名の evidence を上書きするときも、先に結果が期待どおり（`mutant_killed: true`）かを確認する。
- 到達性の witness も同じ形で `expected: "FAIL (reachable)"` を付け、`status: FAIL` と `violation: true` を確認してから書く。

## 5. 到達性の witness

到達性は「その業務シナリオに到達できる」ことを主張する。合格の期待値は反例が出ること（`FAIL` + `violation: true`）で、`PASS` は反例が見つからない＝未到達を意味する。

```quint
// 到達できれば反例になるように、目標条件の否定を不変条件にする。
val wit_payment_reaches_paid: bool = not (exists o in orders.keys() {
  status(o) == Paid
})
```

- `scripts/run_quint.sh --mode verify --max-steps <N> <spec.qnt> wit_<シナリオ>` を実行し、`FAIL` + `violation: true` を確認する。
- evidence は `specs/<ctx>/evidence/wit_<シナリオ>.witness.json` に置き、`spec`（リポジトリルートからの相対パス）・`spec_sha256`・`status: FAIL`・`violation: true`・`max_steps` を残す。`check_drift.sh` が古い証拠を検出するのは `spec` と `spec_sha256` の両方がある場合に限られる。
- `coverage.yml` の `witnesses[]` に `claim`（到達性を支える `formal-check` Claim）・`scenario`・`max_steps`・`evidence` を記録する。`check_drift.sh` は evidence の `status` と `violation` を検査し、欠落・`PASS`・`INDETERMINATE` を `INCOMPLETE` にする。
- witness は安全性の `PASS` を置き換えない。同じ Claim の `claims[]` エントリには、不変条件の `PASS` とミュータント殺害証拠を別に残す。

## 6. 探索上限と打ち切り

- 試した上限は `max_steps`（シミュレーションは `max_samples`・`seed`）に書き、届かなかった上限やタイムアウトは `run_note` に残す。
- `PASS` は記録した上限の範囲内で違反なしを意味する。上限を超えた範囲の安全性は主張しない。
- 上限に届く前の打ち切り・タイムアウト・ツール未導入は `INDETERMINATE` とし、合格にしない。
