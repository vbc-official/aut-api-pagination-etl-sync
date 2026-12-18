import fs from "node:fs";
import path from "node:path";

export interface SkillInputSpec {
  field: string;
  detail: string;
}

export interface WorkflowStepSpec {
  stepTitle: string;
  actions: string[];
}

export interface SkillSpecification {
  id: string;
  slug: string;
  title: string;
  description: string;
  category: string;
  language: string;
  inputsRequired: SkillInputSpec[];
  workflowSteps: WorkflowStepSpec[];
  rules: string[];
  pitfalls: string[];
  checklist: string[];
}

export interface ValidationSummary {
  slug: string;
  ready: boolean;
  readinessPercent: number;
  presentFields: string[];
  missingFields: string[];
}

export const SKILL_SPEC: SkillSpecification = {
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
};

export function createInputTemplate(): Record<string, string> {
  const template: Record<string, string> = {};
  for (const item of SKILL_SPEC.inputsRequired) {
    template[item.field] = "";
  }
  return template;
}

export function validateSkillInput(payload: Record<string, unknown>): ValidationSummary {
  const presentFields: string[] = [];
  const missingFields: string[] = [];
  for (const item of SKILL_SPEC.inputsRequired) {
    const raw = payload[item.field];
    const hasValue = raw !== undefined && raw !== null && String(raw).trim().length > 0;
    if (hasValue) presentFields.push(item.field);
    else missingFields.push(item.field);
  }
  const total = SKILL_SPEC.inputsRequired.length;
  const readinessPercent = total > 0 ? Math.round((presentFields.length / total) * 1000) / 10 : 100;
  return { slug: SKILL_SPEC.slug, ready: missingFields.length === 0, readinessPercent, presentFields, missingFields };
}

function runCli(): void {
  const args = process.argv.slice(2);
  if (args.includes("--checklist")) {
    console.log(SKILL_SPEC.checklist.map((item, idx) => `${idx + 1}. [ ] ${item}`).join("\n"));
    return;
  }
  const tplIdx = args.indexOf("--template");
  if (tplIdx !== -1 && args[tplIdx + 1]) {
    const outPath = path.resolve(args[tplIdx + 1]);
    fs.writeFileSync(outPath, JSON.stringify(createInputTemplate(), null, 2) + "\n", "utf8");
    console.log("Wrote template:", outPath);
    return;
  }
  const valIdx = args.indexOf("--validate");
  if (valIdx !== -1 && args[valIdx + 1]) {
    const parsed = JSON.parse(fs.readFileSync(path.resolve(args[valIdx + 1]), "utf8")) as Record<string, unknown>;
    const result = validateSkillInput(parsed);
    console.log(JSON.stringify(result, null, 2));
    if (!result.ready) process.exitCode = 2;
    return;
  }
  console.log(JSON.stringify({
    id: SKILL_SPEC.id,
    slug: SKILL_SPEC.slug,
    title: SKILL_SPEC.title,
    category: SKILL_SPEC.category,
    inputs: SKILL_SPEC.inputsRequired.map((x) => x.field),
  }, null, 2));
}

if (process.argv[1] && process.argv[1].endsWith("skill_runner.ts")) {
  runCli();
}
