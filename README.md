# Incremental API Extraction with Cursors, Checkpoints, and Rate Limits (Đồng bộ dữ liệu API tăng dần với phân trang Cursor, Checkpoint và Rate Limit)

> **Category / Danh mục:** Workflow Automation & Scripting | **Repository:** `vbc-official/aut-api-pagination-etl-sync` | **License:** MIT

- **EN:** Builds resilient incremental API ETL sync scripts supporting cursor/link/offset pagination, durable watermark checkpoints, rate-limit backoff, and idempotent upserts.
- **VI:** **Đồng bộ dữ liệu API tăng dần với phân trang Cursor, Checkpoint và Rate Limit** - Xây dựng script ETL đồng bộ API tăng dần hỗ trợ phân trang cursor/link/offset, lưu mốc checkpoint bền vững, tự lùi khi chạm rate-limit và ghi dữ liệu upsert bất biến.

---

## 1. Overview & Core Capabilities / Tổng quan & Chức năng

This bilingual SEO skill equips AI agents and practitioners with a complete, repeatable execution workflow for **Incremental API Extraction with Cursors, Checkpoints, and Rate Limits** (**Đồng bộ dữ liệu API tăng dần với phân trang Cursor, Checkpoint và Rate Limit**):
1. **Input Schema Enforcement / Kiểm tra đầu vào:** Validates 4 required input fields before execution begins.
2. **Structured 5-Step Workflow / Quy trình 5 bước chuẩn:** Guides execution from discovery and standards checks through final deliverable generation.
3. **Guardrails & Quality Gate / Kiểm soát chất lượng:** Enforces domain rules, highlights common failure modes, and provides a 4-item verification checklist.

## 2. When to Use & Sample Prompts / Khi nào sử dụng & Câu lệnh mẫu

- Syncing SaaS records (Stripe, HubSpot, GitHub, Shopify, Linear) into a local database, data warehouse, or JSONL lake.
- Replacing full-table daily re-fetches with fast incremental syncs using `updated_since` watermarks or cursor tokens.
- Preventing data gaps or infinite loops across cursor, `Link: rel="next"`, and keyset pagination APIs.
- Recovering cleanly mid-sync after network drops or `429` rate-limit throttling without losing progress.

**Sample Prompts (EN / VI):**
- *"Use `aut-api-pagination-etl-sync` to execute Incremental API Extraction with Cursors, Checkpoints, and Rate Limits for my current project."*
- *"Áp dụng skill `aut-api-pagination-etl-sync` (Đồng bộ dữ liệu API tăng dần với phân trang Cursor, Checkpoint và Rate Limit) cho dự án hiện tại và xuất checklist nghiệm thu."*
- *"Generate the required input template and verification checklist for Incremental API Extraction with Cursors, Checkpoints, and Rate Limits."*

## 3. Core Principles & Standards / Nguyên tắc & Tiêu chuẩn

- Advance the durable checkpoint ONLY after the current page of records has been validated and committed to the destination.
- Use overlap lookback windows (e.g., `last_sync - 5 minutes`) plus idempotent upserts (`ON CONFLICT DO UPDATE`) to handle clock skew and late-arriving updates.
- Enforce a hard `max_pages` / duplicate-cursor guard on every pagination loop so a buggy API cannot trigger an infinite loop.
- Honor `429` `Retry-After` headers and proactive rate-limit headers (`X-RateLimit-Remaining`) with exponential backoff + jitter.

## 4. Required Inputs / Dữ liệu đầu vào

| Input Field | Requirement & Format |
| :--- | :--- |
| **Source API & Pagination Style** | Base URL, auth method, endpoint, and pagination type (cursor token, `Link` header, keyset ID, or page/offset). |
| **Incremental Watermark Field** | Server filter parameter (`updated_after`, `since`, `created_gte`) and whether API ordering is ascending or descending. |
| **Destination & Upsert Key** | Target store (SQLite/Postgres table, Parquet, JSONL) and unique primary key for idempotent writes. |
| **Rate Limit & Timeout Policy** | Requests/minute ceiling, request timeout, and max retry attempts per page. |

**Sample JSON Payload (`input.json`):**
```json
{
  "Source API & Pagination Style": "<Base URL, auth method, endpoint, and pagination >",
  "Incremental Watermark Field": "<Server filter parameter (`updated_after`, `since>",
  "Destination & Upsert Key": "<Target store (SQLite/Postgres table, Parquet, JS>",
  "Rate Limit & Timeout Policy": "<Requests/minute ceiling, request timeout, and ma>"
}
```

## 5. Step-by-Step Workflow / Quy trình thực hiện từng bước

### Step 1: Load Checkpoint and Compute Sync Window
  - Read the last committed watermark/cursor from SQLite or a checkpoint file; default to `--since` or full backfill on first run.
  - Subtract a small safety overlap (e.g. 60-300 seconds) from timestamp watermarks to catch in-flight server transactions.

### Step 2: Implement Rate-Limited HTTP Fetcher
  - Use a persistent HTTP session (`httpx.Client` / `requests.Session` / `fetch` wrapper) with explicit connect and read timeouts.
  - Retry only idempotent GETs on `429`, `500`, `502`, `503`, `504` using `Retry-After` when present or exponential backoff + jitter.

### Step 3: Iterate Pages with Loop Guards
  - Follow the exact pagination contract (`next_cursor`, RFC 8288 `Link` header, or `offset += len(items)`).
  - Abort with an error if `next_cursor == prev_cursor` or `page_count > max_pages`.

### Step 4: Upsert Records and Commit Checkpoint Atomically
  - Upsert each page's records into the destination (`INSERT ... ON CONFLICT(id) DO UPDATE`) inside a transaction.
  - Update the saved watermark/cursor only after the page transaction succeeds, logging `page`, `records_upserted`, and `cursor`.

### Step 5: Verify Resume and Idempotency
  - Simulate an error on page 3 and re-run to verify sync resumes from page 2/3 without duplicating records.
  - Run a back-to-back sync and confirm `0` duplicate rows and minimal API calls.

## 6. Rules, Formulas & Guardrails / Quy tắc & Định mức kiểm soát

- Watermark advancement rule: if API returns newest-first (descending), record `max(updated_at)` across ALL pages and commit it ONLY when the final page completes.
- Duplicate-cursor guard: `if next_cursor in seen_cursors: raise RuntimeError('Pagination loop detected')`.
- Backoff formula: `sleep = min(60, base * (2 ** attempt)) + random.uniform(0, 0.5)` (or `int(Retry-After)` if larger).
- Offset warning: avoid `offset` pagination on live mutating tables when cursor/keyset pagination is available, as inserts shift pages and cause skipped/duplicate rows.

## 7. Common Pitfalls & Verification Checklist / Lỗi thường gặp & Checklist nghiệm thu

### Common Pitfalls to Avoid
- [!] Advancing the timestamp watermark on page 1 when the API returns records in descending (`newest-first`) order, permanently skipping older pages if page 2 fails.
- [!] Retrying HTTP requests without timeouts, hanging a scheduled ETL job indefinitely.
- [!] Assuming `len(items) < page_size` is unnecessary or trusting `has_more` without checking for empty/duplicate cursors.

### Verification Checklist
- [ ] Incremental API extractor supporting `--dry-run`, `--since`, and resume from checkpoint.
- [ ] Rate-limit backoff respecting `Retry-After` and explicit HTTP timeouts.
- [ ] Duplicate-cursor / `max_pages` infinite-loop protection.
- [ ] Idempotent destination upserts verified across interrupted and back-to-back runs.

## 8. Installation & Repository Layout / Hướng dẫn Cài đặt & Cấu trúc Kho

### Quick Install / Cài đặt nhanh
```bash
git clone https://github.com/vbc-official/aut-api-pagination-etl-sync.git
```

- **Antigravity Plugin:** Copy this repository into `%USERPROFILE%\.gemini\config\plugins\aut-api-pagination-etl-sync` (Windows) or `~/.gemini/config/plugins/aut-api-pagination-etl-sync` (macOS/Linux).
- **Standalone Skill (Antigravity / Claude Code / Codex / Cursor / Gemini CLI):** Copy `skills/aut-api-pagination-etl-sync/` into `.agents/skills/aut-api-pagination-etl-sync` or `.claude/skills/aut-api-pagination-etl-sync`.

### Repository Layout / Cấu trúc tệp
```text
aut-api-pagination-etl-sync/
├── SKILL.md                              # Bilingual EN/VI agent instruction specification
├── skills/aut-api-pagination-etl-sync/SKILL.md         # Plugin-compatible skill path
├── plugin.json                           # Antigravity plugin manifest
├── README.md                             # Bilingual EN/VI user & SEO guide
└── assets/icon.svg
```

## License / Giấy phép

MIT License - Copyright (c) 2026 Vietnam Enterprise Community Development Co., Ltd. (VBC).
