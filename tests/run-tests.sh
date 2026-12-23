#!/usr/bin/env bash
# repo の script の検査。製品の検査（vitest）は `pnpm test` で流す（CI は node-checks と self-test）。
# 使い方: bash tests/run-tests.sh。bash 3.2（macOS の /bin/bash）でも動く。失敗する例を意図的に踏むため set -e は使わない。
set -u

ROOT="$(cd "$(dirname "$0")/.." && env pwd -P)"
# git の hook などから呼ばれたとき、呼び出し元の repo を指す環境変数が効かないようにする
unset $(git rev-parse --local-env-vars 2>/dev/null)
export PYTHONDONTWRITEBYTECODE=1
PASS=0
FAIL=0

report() { # report <want-rc> <got-rc> <desc>
  if [ "$1" -eq "$2" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s (exit=%s expected=%s)\n' "$3" "$2" "$1"
  fi
}

expect() { # expect <0|1> <desc> <cmd...>
  local want="$1" desc="$2" rc=0
  shift 2
  "$@" >/dev/null 2>&1 || rc=1
  report "$want" "$rc" "$desc"
}

expect_code() { # expect_code <exit-code> <desc> <cmd...>
  local want="$1" desc="$2" rc=0
  shift 2
  "$@" >/dev/null 2>&1 || rc=$?
  report "$want" "$rc" "$desc"
}

expect_out() { # expect_out <desc> <expected-output> <cmd...>
  local desc="$1" wantout="$2" out
  shift 2
  out="$("$@" 2>/dev/null)"
  if [ "$out" = "$wantout" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s (got=[%s] want=[%s])\n' "$desc" "$out" "$wantout"
  fi
}

subject() { bash "$ROOT/scripts/check-commit-msg.sh" --subject "$1"; }

# ---- check-commit-msg.sh ----------------------------------------------

expect 0 "subject: feat 正常" subject "feat: ログイン画面を追加"
expect 0 "subject: scope 付き" subject "fix(api): タイムアウトを修正"
expect 0 "subject: revert type" subject "revert: 変更を取り消す"
expect 1 "subject: 日本語なしを拒否" subject "feat: add login screen"
expect 1 "subject: type なし" subject "ログイン画面を追加"
expect 1 "subject: 不正 type" subject "feature: ログイン画面を追加"
expect 1 "subject: 説明なし" subject "feat:"
expect_out "--types が revert を含む" "feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert" \
  bash "$ROOT/scripts/check-commit-msg.sh" --types

msg_ok="$(mktemp)" || { echo "FATAL: commit message fixture を作成できません" >&2; exit 1; }
msg_ng="$(mktemp)" || { echo "FATAL: commit message fixture を作成できません" >&2; exit 1; }
printf '# comment\n\nfeat: テストを追加\n\nbody\n' > "$msg_ok" || exit 1
printf 'bad message\n' > "$msg_ng" || exit 1
expect 0 "file: コメント行スキップで正常" bash "$ROOT/scripts/check-commit-msg.sh" "$msg_ok"
expect 1 "file: 不正な件名" bash "$ROOT/scripts/check-commit-msg.sh" "$msg_ng"
printf 'Merge branch '\''main'\'' into fix/92-gate-source-of-truth\n' > "$msg_ok"
expect 0 "file: Git が生成した Merge 件名を免除" \
  bash "$ROOT/scripts/check-commit-msg.sh" "$msg_ok"
expect 1 "subject: PR title 経路の Merge 件名は拒否" \
  subject "Merge branch 'main' into fix/92-gate-source-of-truth"

# ---- main の CI の失敗の報告（#483。gh は fake）-------------------------
# 保護を 1 つずつ外すと落ちること（退行注入）も確かめる。exit 1（assertion の失敗）だけを red と数える。
expect 0 "issue #483: main の CI の failure の報告と workflow の制限" python3 "$ROOT/tests/report-main-ci-failure.py"
for mutation in branch event conclusion dedupe dryrun wfevent wfrepo wfperm; do
  expect_code 1 "issue #483: main の CI の報告の ${mutation} の保護を外すと検査が崩れる（red）" \
    python3 "$ROOT/tests/report-main-ci-failure.py" --case "$mutation" --mutation "$mutation"
done

# ---- setup-github-repo.sh（fake gh）------------------------------------

FAKE_BIN="$ROOT/tests/fake-gh"
EXISTING_LABELS="bug
enhancement
kind:bug"

run_setup() { # run_setup <log> <stdout-file> <args...>
  local log="$1" out="$2"
  shift 2
  : > "$log"
  FAKE_GH_LOG="$log" FAKE_GH_LABELS="$EXISTING_LABELS" PATH="$FAKE_BIN:$PATH" \
    bash "$ROOT/scripts/setup-github-repo.sh" "$@" > "$out" 2>&1
}

log="$(mktemp)" || { echo "FATAL: setup log fixture を作成できません" >&2; exit 1; }
out="$(mktemp)" || { echo "FATAL: setup output fixture を作成できません" >&2; exit 1; }

expect 0 "既定: 実行成功" run_setup "$log" "$out"
rc=0; [ "$(grep -c '^label create' "$log")" -eq 11 ] || rc=1
report 0 "$rc" "既定: labels.yml の 11 件を upsert"
check_setup_values() { # check_setup_values <fake-gh-log>
  local setup_log="$1" name color description
  while IFS='|' read -r name color description; do
    grep -Fxq "label create $name --color $color --description $description --force" "$setup_log" || return 1
  done <<'EOF'
kind:feature|a2eeef|新機能・改善
kind:bug|d73a4a|既存挙動が壊れている
kind:docs|0075ca|ドキュメント
kind:tech-debt|7057ff|リファクタ・保守性・内部品質
kind:ux|bfdadc|使い勝手・文言・導線・視認性
priority:p1|d93f0b|優先度 高
priority:p2|fbca04|優先度 中
priority:p3|0e8a16|優先度 低・後回し可
authority:code|ededed|コードとテストだけで閉じる
authority:spec|f9d0c4|仕様 / 契約の更新が必要
authority:adr|e99695|repo-wide な architecture / process / security 判断を含む
EOF
  grep -Fxq 'repo edit --enable-squash-merge --enable-merge-commit=false --enable-rebase-merge=false --delete-branch-on-merge' "$setup_log" || return 1
  grep -Fxq 'api --silent --method PATCH repos/{owner}/{repo} -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY' "$setup_log"
}
expect 0 "既定: label mapping と squash-only / PR title / PR body の具体値を適用" \
  check_setup_values "$log"
setup_bad_log="$(mktemp)" || { echo "FATAL: setup fixture を作成できません" >&2; exit 1; }
sed 's/--color a2eeef/--color 000000/' "$log" > "$setup_bad_log" || exit 1
expect 1 "setup fixture: label color の誤値だけを拒否（red）" check_setup_values "$setup_bad_log"
sed 's/--enable-merge-commit=false/--enable-merge-commit=true/' "$log" > "$setup_bad_log" || exit 1
expect 1 "setup fixture: merge commit 有効化だけを拒否（red）" check_setup_values "$setup_bad_log"
sed 's/squash_merge_commit_title=PR_TITLE/squash_merge_commit_title=COMMIT_OR_PR_TITLE/' "$log" > "$setup_bad_log" || exit 1
expect 1 "setup fixture: squash title の誤値だけを拒否（red）" check_setup_values "$setup_bad_log"
sed 's/squash_merge_commit_message=PR_BODY/squash_merge_commit_message=BLANK/' "$log" > "$setup_bad_log" || exit 1
expect 1 "setup fixture: squash body の誤値だけを拒否（red）" check_setup_values "$setup_bad_log"
rm -f "$setup_bad_log"
rc=0; grep -q '^label delete' "$log" && rc=1
report 0 "$rc" "既定: 削除を実行しない"
rc=0; grep -q "定義外ラベル 'bug'" "$out" || rc=1
report 0 "$rc" "既定: 定義外ラベルを info 表示"
rc=0; grep -qF 'api --method PUT repos/{owner}/{repo}/actions/permissions -F enabled=false' "$log" || rc=1
report 0 "$rc" "既定: Actions を無効化する"
rc=0; grep -q 'branches/main/protection' "$log" && rc=1
report 0 "$rc" "既定（private）: branch protection を設定しない"

expect 0 "--prune: 実行成功" run_setup "$log" "$out" --prune
rc=0; grep -q '^label delete bug ' "$log" && grep -q '^label delete enhancement ' "$log" || rc=1
report 0 "$rc" "--prune: 定義外ラベルを削除"
rc=0; grep -q '^label delete kind:bug' "$log" && rc=1
report 0 "$rc" "--prune: 定義済みラベルは削除しない"
last_create="$(grep -n '^label create' "$log" | tail -n1 | cut -d: -f1)"
first_delete="$(grep -n '^label delete' "$log" | head -n1 | cut -d: -f1)"
rc=1
if [ -n "$last_create" ] && [ -n "$first_delete" ] && [ "$last_create" -lt "$first_delete" ]; then rc=0; fi
report 0 "$rc" "--prune: upsert 完了後に削除する順序"

expect 0 "--dry-run: 実行成功" run_setup "$log" "$out" --dry-run --prune
rc=0; grep -vqE '^(label list( .*)?|api repos/\{owner\}/\{repo\} --jq \.visibility)$' "$log" && rc=1
grep -q '^label list' "$log" || rc=1
report 0 "$rc" "--dry-run: 読み取り以外の gh を呼ばない"
rc=0; grep -q '^dry-run: gh label create' "$out" || rc=1
report 0 "$rc" "--dry-run: 実行予定コマンドを表示"
rc=0; grep -qF 'dry-run: gh api --method PUT' "$out" || rc=1
report 0 "$rc" "--dry-run: Actions 無効化コマンドを表示"

expect 0 "--enable-actions: 実行成功" run_setup "$log" "$out" --enable-actions
rc=0; grep -q 'actions/permissions' "$log" && rc=1
report 0 "$rc" "--enable-actions: 無効化を呼ばない"

FAKE_GH_VISIBILITY=public run_setup "$log" "$out"; rc=$?
report 0 "$rc" "public repo: 実行成功"
rc=0; grep -q 'actions/permissions' "$log" && rc=1
report 0 "$rc" "public repo: Actions を無効化しない"
rc=0; grep -q 'public repo なので' "$out" || rc=1
report 0 "$rc" "public repo: 維持することを表示"
PROTECTION='api --silent --method PUT repos/{owner}/{repo}/branches/main/protection -F required_status_checks[strict]=false -f required_status_checks[contexts][]=node -f required_status_checks[contexts][]=node-windows -f required_status_checks[contexts][]=pr-check -f required_status_checks[contexts][]=test (ubuntu-latest) -f required_status_checks[contexts][]=test (macos-latest) -F enforce_admins=true -F required_pull_request_reviews=null -F restrictions=null'
rc=0; grep -Fxq "$PROTECTION" "$log" || rc=1
report 0 "$rc" "public repo: main の merge に CI の全ジョブの成功を要する"
protection_bad_log="$(mktemp)" || { echo "FATAL: protection fixture を作成できません" >&2; exit 1; }
sed 's/-f required_status_checks\[contexts\]\[\]=pr-check //' "$log" > "$protection_bad_log" || exit 1
rc=0; grep -Fxq "$PROTECTION" "$protection_bad_log" && rc=1
report 0 "$rc" "protection fixture: 必須のジョブが 1 つ欠けた設定を拒否（red）"
rm -f "$protection_bad_log"
# 必須のチェックの名前が .github/workflows/ のジョブ名（matrix の展開を含む）と一致する（ずれると全 PR が止まる）。
required_checks_match_workflows() {
  python3 - "$ROOT" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
script = (root / "scripts/setup-github-repo.sh").read_text()
required = set(re.findall(r"required_status_checks\[contexts\]\[\]=([^']+)'", script))
names = set()
for wf in (root / ".github/workflows").glob("*.yml"):
    text = wf.read_text()
    jobs = text.split("\njobs:\n", 1)[1]
    for m in re.finditer(r"^  ([A-Za-z0-9_-]+):\n((?:    .*\n|\n)*)", jobs, re.M):
        job, body = m.group(1), m.group(2)
        os_list = re.search(r"os: \[([^\]]*)\]", body)
        if os_list:
            names.update(f"{job} ({o.strip()})" for o in os_list.group(1).split(","))
        else:
            names.add(job)
sys.exit(0 if required and required <= names else 1)
PY
}
expect 0 "必須のチェックの名前が workflow のジョブ名と一致する" required_checks_match_workflows
FAKE_GH_VISIBILITY=public run_setup "$log" "$out" --repo o/r; rc=$?
grep -q '^api --silent --method PUT repos/o/r/branches/main/protection ' "$log" || rc=1
report 0 "$rc" "public repo（--repo）: 指定した repo の main に branch protection を設定する"
FAKE_GH_VISIBILITY=public run_setup "$log" "$out" --dry-run; rc=$?
grep -q 'branches/main/protection' "$log" && rc=1
grep -q '^dry-run: gh api --silent --method PUT repos/{owner}/{repo}/branches/main/protection' "$out" || rc=1
report 0 "$rc" "public repo（--dry-run）: branch protection を設定せずに表示する"

FAKE_GH_VISIBILITY=public run_setup "$log" "$out" --repo o/r; rc=$?
report 0 "$rc" "public repo（--repo）: 実行成功"
rc=0; grep -qx 'api repos/o/r --jq .visibility' "$log" || rc=1
grep -q 'actions/permissions' "$log" && rc=1
report 0 "$rc" "public repo（--repo）: 指定した repo の公開状態を読み、無効化しない"

FAKE_GH_VISIBILITY=public FAKE_GH_VISIBILITY_FAIL=1 run_setup "$log" "$out"; rc=$?
report 0 "$rc" "公開状態を読めない: 実行成功"
rc=0; grep -qF 'api --method PUT repos/{owner}/{repo}/actions/permissions -F enabled=false' "$log" || rc=1
grep -q 'WARN: repo の公開状態を読めないため private として扱う' "$out" || rc=1
report 0 "$rc" "公開状態を読めない: 警告を出して private として無効化する"

# 不正な labels.yml の拒否（重複 name / 不正 color）
tmp_root="$(mktemp -d)"
mkdir -p "$tmp_root/.github" "$tmp_root/scripts"
cp "$ROOT/scripts/setup-github-repo.sh" "$tmp_root/scripts/"
cat > "$tmp_root/.github/labels.yml" <<'EOF'
- name: "dup"
  color: "ffffff"
  description: "a"
- name: "dup"
  color: "ffffff"
  description: "b"
EOF
expect 1 "labels.yml: name 重複を拒否" env FAKE_GH_LOG="$log" FAKE_GH_LABELS="" \
  PATH="$FAKE_BIN:$PATH" bash "$tmp_root/scripts/setup-github-repo.sh"
cat > "$tmp_root/.github/labels.yml" <<'EOF'
- name: "x"
  color: "red"
  description: "a"
EOF
expect 1 "labels.yml: 不正 color を拒否" env FAKE_GH_LOG="$log" FAKE_GH_LABELS="" \
  PATH="$FAKE_BIN:$PATH" bash "$tmp_root/scripts/setup-github-repo.sh"
: > "$tmp_root/.github/labels.yml"
expect 1 "labels.yml: 空定義を拒否" env FAKE_GH_LOG="$log" FAKE_GH_LABELS="" \
  PATH="$FAKE_BIN:$PATH" bash "$tmp_root/scripts/setup-github-repo.sh"

rm -rf "$tmp_root"
rm -f "$log" "$out"

# ---- summary -------------------------------------------------------------

if [ "$FAIL" -eq 0 ]; then
  printf 'PASS: %s checks\n' "$PASS"
else
  printf 'passed: %s / failed: %s\n' "$PASS" "$FAIL"
  exit 1
fi
