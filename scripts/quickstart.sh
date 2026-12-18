#!/usr/bin/env bash
set -euo pipefail

SKILL_ID="250"
SKILL_SLUG="aut-api-pagination-etl-sync"
REPO_URL="https://github.com/vbc-official/aut-api-pagination-etl-sync.git"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

show_help() {
  cat <<EOF
Usage: bash scripts/quickstart.sh [--info | --inputs | --checklist | --template FILE | --validate FILE | --install DIR]
Skill: [${SKILL_ID}] ${SKILL_SLUG}
EOF
}

show_info() {
  printf 'Skill ID: %s\n' "${SKILL_ID}"
  printf 'Slug:     %s\n' "${SKILL_SLUG}"
  printf 'Repo:     %s\n' "${REPO_URL}"
}

show_inputs() {
  printf 'Required inputs for %s:\n' "${SKILL_SLUG}"
  printf '  - %s: %s\n' "Source API & Pagination Style" "Base URL, auth method, endpoint, and pagination type (cursor token, `Link` header, keyset ID, or page/offset)."
  printf '  - %s: %s\n' "Incremental Watermark Field" "Server filter parameter (`updated_after`, `since`, `created_gte`) and whether API ordering is ascending or descending."
  printf '  - %s: %s\n' "Destination & Upsert Key" "Target store (SQLite/Postgres table, Parquet, JSONL) and unique primary key for idempotent writes."
  printf '  - %s: %s\n' "Rate Limit & Timeout Policy" "Requests/minute ceiling, request timeout, and max retry attempts per page."
}

show_checklist() {
  printf 'Verification checklist for %s:\n' "${SKILL_SLUG}"
  printf '%s\n' "1. [ ] Incremental API extractor supporting `--dry-run`, `--since`, and resume from checkpoint."
  printf '%s\n' "2. [ ] Rate-limit backoff respecting `Retry-After` and explicit HTTP timeouts."
  printf '%s\n' "3. [ ] Duplicate-cursor / `max_pages` infinite-loop protection."
  printf '%s\n' "4. [ ] Idempotent destination upserts verified across interrupted and back-to-back runs."
}

MODE="${1:---info}"
case "${MODE}" in
  --help|-h) show_help ;;
  --info) show_info ;;
  --inputs) show_inputs ;;
  --checklist) show_checklist ;;
  --template)
    OUT_FILE="${2:-input-template.json}"
    if command -v python >/dev/null 2>&1; then python "${SCRIPT_DIR}/run_skill.py" --template "${OUT_FILE}"; else node "${SCRIPT_DIR}/validate_skill.js" --template "${OUT_FILE}"; fi
    ;;
  --validate)
    IN_FILE="${2:?Missing input JSON file path}"
    if command -v python >/dev/null 2>&1; then python "${SCRIPT_DIR}/run_skill.py" --validate "${IN_FILE}"; else node "${SCRIPT_DIR}/validate_skill.js" --validate "${IN_FILE}"; fi
    ;;
  --install)
    TARGET_DIR="${2:-.agents/skills/${SKILL_SLUG}}"
    git clone "${REPO_URL}" "${TARGET_DIR}"
    ;;
  *)
    show_help
    exit 1
    ;;
esac
