# AGENTS.md

この repo で作業する AI と人のための目次。使い方は [README](./README.md)、外からの貢献の手順は [CONTRIBUTING](./CONTRIBUTING.md)、実装の契約は [`docs/design/contract-appendix.md`](./docs/design/contract-appendix.md) に置く。`CLAUDE.md` はこの file への symlink。

## これは何か

学術論文の和訳に最適化した決定的専門エージェント。論文の LaTeX ソース（PDF も可）から、日本語 PDF と左右に原文と和訳を並べた対訳 PDF を作る。CLI（`jpaper`）と Web アプリがある。public の repo。

守り・session の始まりの報告・開発用の skill は利用者レベル（`~/.claude`）のハーネスが受け持ち、この repo には置かない。正本は `project-template` の repo の `harness/`。

## コマンド

- 初回: `pnpm install`（パッケージ管理は pnpm。[pnpm ADR](./docs/adr/20261007-adopt-pnpm-for-package-management.md)）、`lefthook install`
- test: `pnpm test`（vitest。決定的な検査で、LLM を含めない）。`pnpm typecheck`・`pnpm build`
- repo の script の検査: `bash tests/run-tests.sh`（`scripts/`・`tests/`・`.github/workflows/` を変えたら流す。bash 3.2 でも動く）
- 動かす: `pnpm dev`（`src/cli.ts` を tsx で実行。`pnpm link --global` の後は `jpaper` で同じ CLI）、`pnpm dev:web`（Web アプリ。`jpaper web` も同じ。仕様の正本は契約付録 §9）
- skill の frontmatter の検査: `pnpm exec tsx scripts/check-skill-frontmatter.ts [<skills-dir>]`
- branch を作る: `scripts/new-branch.sh <type> <issue番号> <slug>`、PR の自己検査: `scripts/check-pr.sh <PR番号>`
- GitHub の repo の設定（ラベル・squash merge・public の main の branch protection）: `scripts/setup-github-repo.sh`（先に `--dry-run`）

## 構成

- `src/runtime/` — 薄い自作のランタイム（LLM を呼ぶ `runAgent()`、並列の上限、中断、実行の記録など。Flue の Agent/Workflow の設計に沿う）
- `src/agents/` — エージェント定義（`translator.ts` / `evaluator.ts` / `glossary-builder.ts`）
- `src/workflows/` — ワークフロー（素の TS の関数。`Promise.all` / `for` / `if` でつなぐ）
- `src/tools/` — エージェントが使うツール（TS の関数）
- `src/cli.ts` — jpaper CLI（`pnpm dev` の実体）。`src/index.ts` は `translatePaper`・`runCli` などを export する
- `apps/web/` — Web アプリ（論文の検索・翻訳ジョブ・用語集の編集）。`server/` は core と CLI を呼ぶ Hono の API、`src/` は Vite と React の画面。pnpm workspace のパッケージ
- `bin/` — `jpaper` の起動と self-update
- `input/` — 用語集・スタイルガイドなどの知識の正本（commit する）
- `output/` — 実行の記録（`runs/`）と作業領域（`workspace/`）。実行時に作られ、gitignore している
- `docs/design/` — 契約付録・landmines・翻訳パイプライン。`docs/adr/` — 決定の記録（[案内](./docs/adr/README.md)）。`docs/process/` — 軽い決定（`decisions.md`）と失敗の記録（`failure-patterns.md`）
- `scripts/` — 製品の道具（trace の分析・訳の比較）、skill の検査、件名・branch 名・PR の検査、main の CI の失敗の報告、repo の設定
- `tests/` — repo の script の検査（`run-tests.sh` がまとめて流す）。製品の検査は各 dir の `*.test.ts`
- `.github/` — PR と issue のテンプレート、ラベル（`labels.yml`）、CI（`node-checks`・`pr-checks`・`self-test`・`node-flake-scan`・`main-ci-failure`）
- `.claude/skills/` — 製品の skill。`jpaper` は利用者が `/jpaper`・`$jpaper` で呼ぶセットアップと和訳の入口、`translation-pitfalls` は evaluator 向けの誤訳の一覧。`.agents` は `.claude` への symlink で、Codex は `.agents/skills/` から `jpaper` を読む（`scripts/jpaper-skill.test.ts` が検査する）

## 進め方

- 1 タスク = 1 branch = 1 PR。branch は `<type>/<issue番号>-<slug>`（`chore/<slug>` は番号なしでよい）。commit と PR の件名は日本語の Conventional Commits。commit-msg と pre-push の hook が検査する。
- main の必須の check は `node`・`node-windows`・`pr-check`・`test (ubuntu-latest)`・`test (macos-latest)`（[ADR 20261015](./docs/adr/20261015-require-ci-checks-on-public-repo.md)）。job の名前を変えるときは `scripts/setup-github-repo.sh` の一覧も直す。
- merge は check が緑になってから `gh pr merge --squash --match-head-commit <SHA>` で行う。
- 変更には test を付ける。bug の修正と守りの追加では、守りを外すと落ちること（退行注入）も確かめる。
- 長く効く決定は ADR、軽い決定と却下した案は `decisions.md` に 1 行、想定外の失敗は `failure-patterns.md` に 1 行（どちらも追記だけ）。過去の ADR は `Status` だけを変える。着手の前に関係する行を見る。
- 検証のログは commit せず、PR か issue のコメントに残す。

## 人に聞くこと

- 人の目で決まる成果物（組版した PDF・Web の画面・文言）。実物のレンダやスクリーンショットを見せてから決める
- 外に出る操作（公開・送信・課金）と、消したら戻せない操作
- 方針の変更（過去の決定を変えること）

数値は集計の正本（JSON など）を読んでから書き、「完了した」は実物を確かめてから書く。

## この repo だけの注意

- **ソースは事実だけ**。理由は正本（ADR・契約付録・設計メモ）に置き、コード内のコメントは正本への参照（`// 契約付録 §N`）と地雷の目印（`// ⚠ landmines.md`）だけにする（[ADR](./docs/adr/20260710-source-comments-facts-only-rationale-to-docs.md)）。
- コードが不自然に見えても、直す前に [`docs/design/landmines.md`](./docs/design/landmines.md) を見る。載っていれば意図的な書き方なので、そのまま残す。
- 探すときは `rg --files`・`rg` を使い、有力な dir に範囲を絞る。大きい file を丸ごと出さない。
- `.claude/settings.json` に hook を足さない。repo が SessionStart を持つと、利用者レベルの SessionStart が黙る。
- shell で変数のすぐ後に日本語を書くときは `${名前}` と囲む（macOS の bash が変数名の続きと読む）。
