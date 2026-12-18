#!/usr/bin/env python3
"""Python runner and input validator for aut-api-pagination-etl-sync."""

import argparse
import json
import sys
from pathlib import Path
from typing import Any, Dict, List

SKILL_SPEC: Dict[str, Any] = json.loads(r"""{
  "id": "250",
  "slug": "aut-api-pagination-etl-sync",
  "title": "Incremental API Extraction with Cursors, Checkpoints, and Rate Limits",
  "description": "Builds resilient incremental API ETL sync scripts supporting cursor/link/offset pagination, durable watermark checkpoints, rate-limit backoff, and idempotent upserts.",
  "category": "Workflow Automation & Scripting",
  "language": "en",
  "nd30Compliant": false,
  "inputsRequired": [
    {
      "field": "Source API & Pagination Style",
      "detail": "Base URL, auth method, endpoint, and pagination type (cursor token, `Link` header, keyset ID, or page/offset)."
    },
    {
      "field": "Incremental Watermark Field",
      "detail": "Server filter parameter (`updated_after`, `since`, `created_gte`) and whether API ordering is ascending or descending."
    },
    {
      "field": "Destination & Upsert Key",
      "detail": "Target store (SQLite/Postgres table, Parquet, JSONL) and unique primary key for idempotent writes."
    },
    {
      "field": "Rate Limit & Timeout Policy",
      "detail": "Requests/minute ceiling, request timeout, and max retry attempts per page."
    }
  ],
  "workflowSteps": [
    {
      "stepTitle": "Load Checkpoint and Compute Sync Window",
      "actions": [
        "Read the last committed watermark/cursor from SQLite or a checkpoint file; default to `--since` or full backfill on first run.",
        "Subtract a small safety overlap (e.g. 60-300 seconds) from timestamp watermarks to catch in-flight server transactions."
      ]
    },
    {
      "stepTitle": "Implement Rate-Limited HTTP Fetcher",
      "actions": [
        "Use a persistent HTTP session (`httpx.Client` / `requests.Session` / `fetch` wrapper) with explicit connect and read timeouts.",
        "Retry only idempotent GETs on `429`, `500`, `502`, `503`, `504` using `Retry-After` when present or exponential backoff + jitter."
      ]
    },
    {
      "stepTitle": "Iterate Pages with Loop Guards",
      "actions": [
        "Follow the exact pagination contract (`next_cursor`, RFC 8288 `Link` header, or `offset += len(items)`).",
        "Abort with an error if `next_cursor == prev_cursor` or `page_count > max_pages`."
      ]
    },
    {
      "stepTitle": "Upsert Records and Commit Checkpoint Atomically",
      "actions": [
        "Upsert each page's records into the destination (`INSERT ... ON CONFLICT(id) DO UPDATE`) inside a transaction.",
        "Update the saved watermark/cursor only after the page transaction succeeds, logging `page`, `records_upserted`, and `cursor`."
      ]
    },
    {
      "stepTitle": "Verify Resume and Idempotency",
      "actions": [
        "Simulate an error on page 3 and re-run to verify sync resumes from page 2/3 without duplicating records.",
        "Run a back-to-back sync and confirm `0` duplicate rows and minimal API calls."
      ]
    }
  ],
  "rules": [
    "Watermark advancement rule: if API returns newest-first (descending), record `max(updated_at)` across ALL pages and commit it ONLY when the final page completes.",
    "Duplicate-cursor guard: `if next_cursor in seen_cursors: raise RuntimeError('Pagination loop detected')`.",
    "Backoff formula: `sleep = min(60, base * (2 ** attempt)) + random.uniform(0, 0.5)` (or `int(Retry-After)` if larger).",
    "Offset warning: avoid `offset` pagination on live mutating tables when cursor/keyset pagination is available, as inserts shift pages and cause skipped/duplicate rows."
  ],
  "pitfalls": [
    "Advancing the timestamp watermark on page 1 when the API returns records in descending (`newest-first`) order, permanently skipping older pages if page 2 fails.",
    "Retrying HTTP requests without timeouts, hanging a scheduled ETL job indefinitely.",
    "Assuming `len(items) < page_size` is unnecessary or trusting `has_more` without checking for empty/duplicate cursors."
  ],
  "checklist": [
    "Incremental API extractor supporting `--dry-run`, `--since`, and resume from checkpoint.",
    "Rate-limit backoff respecting `Retry-After` and explicit HTTP timeouts.",
    "Duplicate-cursor / `max_pages` infinite-loop protection.",
    "Idempotent destination upserts verified across interrupted and back-to-back runs."
  ]
}""")


def build_template() -> Dict[str, str]:
    """Create starter JSON keyed by every required field."""
    return {item["field"]: "" for item in SKILL_SPEC["inputsRequired"]}


def validate_payload(payload: Dict[str, Any]) -> Dict[str, Any]:
    """Validate input JSON against required fields."""
    missing: List[str] = []
    present: List[str] = []
    for item in SKILL_SPEC["inputsRequired"]:
        field = item["field"]
        val = payload.get(field)
        if val is None or (isinstance(val, str) and not val.strip()):
            missing.append(field)
        else:
            present.append(field)
    total = len(SKILL_SPEC["inputsRequired"])
    score = round((len(present) / total) * 100, 1) if total else 100.0
    return {
        "skill": SKILL_SPEC["slug"],
        "ready": len(missing) == 0,
        "readinessPercent": score,
        "presentFields": present,
        "missingFields": missing,
    }


def render_runbook(payload: Dict[str, Any]) -> str:
    """Render structured Markdown runbook from supplied inputs."""
    lines = [
        f"# Runbook: [{SKILL_SPEC['id']}] {SKILL_SPEC['title']}",
        f"- Category: {SKILL_SPEC['category']}",
        "",
        "## Provided Inputs",
    ]
    for item in SKILL_SPEC["inputsRequired"]:
        field = item["field"]
        lines.append(f"- **{field}**: {payload.get(field, '<missing>')}")
    lines.append("")
    lines.append("## Workflow Steps")
    for idx, step in enumerate(SKILL_SPEC["workflowSteps"], start=1):
        lines.append(f"{idx}. **{step['stepTitle']}**")
        for act in step["actions"]:
            lines.append(f"   - {act}")
    lines.append("")
    lines.append("## Checklist")
    for chk in SKILL_SPEC["checklist"]:
        lines.append(f"- [ ] {chk}")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=f"Runner for {SKILL_SPEC['slug']}")
    parser.add_argument("--info", action="store_true")
    parser.add_argument("--checklist", action="store_true")
    parser.add_argument("--template", metavar="FILE")
    parser.add_argument("--validate", metavar="FILE")
    parser.add_argument("--runbook", metavar="FILE")
    args = parser.parse_args()

    if args.template:
        out_path = Path(args.template)
        out_path.write_text(json.dumps(build_template(), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"Wrote starter input template to {out_path}")
        return 0
    if args.validate:
        data = json.loads(Path(args.validate).read_text(encoding="utf-8"))
        report = validate_payload(data)
        print(json.dumps(report, indent=2, ensure_ascii=False))
        return 0 if report["ready"] else 2
    if args.runbook:
        data = json.loads(Path(args.runbook).read_text(encoding="utf-8"))
        print(render_runbook(data))
        return 0
    if args.checklist:
        for idx, chk in enumerate(SKILL_SPEC["checklist"], start=1):
            print(f"{idx}. [ ] {chk}")
        return 0

    print(json.dumps({
        "id": SKILL_SPEC["id"],
        "slug": SKILL_SPEC["slug"],
        "title": SKILL_SPEC["title"],
        "category": SKILL_SPEC["category"],
        "requiredInputCount": len(SKILL_SPEC["inputsRequired"]),
        "workflowStepCount": len(SKILL_SPEC["workflowSteps"]),
    }, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
