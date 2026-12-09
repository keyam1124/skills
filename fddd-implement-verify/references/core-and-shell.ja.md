エージェント向けの正本は [core-and-shell.md](core-and-shell.md) です。

# Functional Core / Imperative Shell・I/O サンドイッチ・依存排除

## 1. 依存は注入せず排除する

- コアに `trait Repository` / `trait Clock` / `trait IdGenerator` を定義して注入しない。
- シェルが読んだデータ・採番した ID・現在時刻を引数でコアへ渡し、コアは「起きたイベント」や「送るべき通知」を値で返す。
- トレイトを導入してよいのは、実装が実際に 2 つ以上あり差し替えが仕様上必要な場合のみ（シェル側に置き、ドメイン関数のシグネチャへ出さない）。

## 2. I/O サンドイッチの形

```rust
pub fn execute(store: &OrderStore, id: &OrderId, cmd: OrderCommand, actor: Actor) -> Result<EventEnvelope, ExecuteError> {
    let _lock = store.lock(id)?;                     // I/O
    let events = store.load_events(id)?;             // I/O
    let ctx = Context { actor, now: Utc::now() };    // 作用（時刻）

    let proj = fold(id.clone(), &events);            // 純粋
    let event = decide(&proj, cmd, &ctx)?;           // 純粋

    store.append(id, ctx, event)                     // I/O
}
```

## 3. 関数・モジュール・コメントの規律

- 公開関数で `&mut` 引数を取らない（関数内に閉じた局所 `mut` は可）。
- 早期リターンは `let ... else` を使い、`if let` の深いネストを避ける。
- `Service` / `Manager` / `Helper` / `Util` / `Processor` / `Data` / `Info` を型名・モジュール名に使わない。
- 自明な言い換えコメント（`/// Order ID.` 等）を書かず、不変条件・契約・設計理由だけを `///` に書く。
- 1 関数や 1 ファイルに複数の概念が混ざったら、概念単位での責務分離を検討する（同じ理由で変わるか・無関係な概念が同居していないかで判断する。数行の単純な `match` 腕まで機械的に別関数へ切り出して薄い中継ディスパッチを増やさない）。
