<#
.SYNOPSIS
PowerShell runner for standalone skill repository aut-api-pagination-etl-sync.
#>
[CmdletBinding()]
param(
    [ValidateSet('Info', 'Checklist', 'Template', 'Validate', 'InstallLocal', 'Playbook')]
    [string]$Mode = 'Info',
    [string]$Path = '',
    [string]$TargetDir = '.agents/skills/aut-api-pagination-etl-sync'
)

$ErrorActionPreference = 'Stop'
$SkillId = '250'
$SkillSlug = 'aut-api-pagination-etl-sync'
$RepoUrl = 'https://github.com/vbc-official/aut-api-pagination-etl-sync.git'

$RequiredInputs = @(
    @{ Field = 'Source API & Pagination Style'; Detail = 'Base URL, auth method, endpoint, and pagination type (cursor token, `Link` header, keyset ID, or page/offset).' },
    @{ Field = 'Incremental Watermark Field'; Detail = 'Server filter parameter (`updated_after`, `since`, `created_gte`) and whether API ordering is ascending or descending.' },
    @{ Field = 'Destination & Upsert Key'; Detail = 'Target store (SQLite/Postgres table, Parquet, JSONL) and unique primary key for idempotent writes.' },
    @{ Field = 'Rate Limit & Timeout Policy'; Detail = 'Requests/minute ceiling, request timeout, and max retry attempts per page.' }
)
$Checklist = @(
    'Incremental API extractor supporting `--dry-run`, `--since`, and resume from checkpoint.',
    'Rate-limit backoff respecting `Retry-After` and explicit HTTP timeouts.',
    'Duplicate-cursor / `max_pages` infinite-loop protection.',
    'Idempotent destination upserts verified across interrupted and back-to-back runs.'
)

$WorkflowSteps = @(
    @{ Step = 'Load Checkpoint and Compute Sync Window'; Actions = @('Read the last committed watermark/cursor from SQLite or a checkpoint file; default to `--since` or full backfill on first run.', 'Subtract a small safety overlap (e.g. 60-300 seconds) from timestamp watermarks to catch in-flight server transactions.') },
    @{ Step = 'Implement Rate-Limited HTTP Fetcher'; Actions = @('Use a persistent HTTP session (`httpx.Client` / `requests.Session` / `fetch` wrapper) with explicit connect and read timeouts.', 'Retry only idempotent GETs on `429`, `500`, `502`, `503`, `504` using `Retry-After` when present or exponential backoff + jitter.') },
    @{ Step = 'Iterate Pages with Loop Guards'; Actions = @('Follow the exact pagination contract (`next_cursor`, RFC 8288 `Link` header, or `offset += len(items)`).', 'Abort with an error if `next_cursor == prev_cursor` or `page_count > max_pages`.') },
    @{ Step = 'Upsert Records and Commit Checkpoint Atomically'; Actions = @('Upsert each page''s records into the destination (`INSERT ... ON CONFLICT(id) DO UPDATE`) inside a transaction.', 'Update the saved watermark/cursor only after the page transaction succeeds, logging `page`, `records_upserted`, and `cursor`.') },
    @{ Step = 'Verify Resume and Idempotency'; Actions = @('Simulate an error on page 3 and re-run to verify sync resumes from page 2/3 without duplicating records.', 'Run a back-to-back sync and confirm `0` duplicate rows and minimal API calls.') }
)
$Rules = @(
    'Watermark advancement rule: if API returns newest-first (descending), record `max(updated_at)` across ALL pages and commit it ONLY when the final page completes.',
    'Duplicate-cursor guard: `if next_cursor in seen_cursors: raise RuntimeError(''Pagination loop detected'')`.',
    'Backoff formula: `sleep = min(60, base * (2 ** attempt)) + random.uniform(0, 0.5)` (or `int(Retry-After)` if larger).',
    'Offset warning: avoid `offset` pagination on live mutating tables when cursor/keyset pagination is available, as inserts shift pages and cause skipped/duplicate rows.'
)

switch ($Mode) {
    'Info' {
        [PSCustomObject]@{
            Id = $SkillId
            Slug = $SkillSlug
            Title = 'Incremental API Extraction with Cursors, Checkpoints, and Rate Limits'
            Category = 'Workflow Automation & Scripting'
            RequiredInputs = $RequiredInputs.Count
            ChecklistItems = $Checklist.Count
            CloneCommand = "git clone $RepoUrl $TargetDir"
        } | Format-List
    }
    'Checklist' {
        for ($i = 0; $i -lt $Checklist.Count; $i++) {
            Write-Output ("{0}. [ ] {1}" -f ($i + 1), $Checklist[$i])
        }
    }
    'Playbook' {
        Write-Output "Playbook for $SkillSlug ($SkillId)"
        for ($i = 0; $i -lt $WorkflowSteps.Count; $i++) {
            Write-Output ("{0}. {1}" -f ($i + 1), $WorkflowSteps[$i].Step)
            foreach ($act in $WorkflowSteps[$i].Actions) { Write-Output "   - $act" }
        }
        Write-Output "Rules:"
        foreach ($r in $Rules) { Write-Output "  * $r" }
    }
    'Template' {
        $outPath = if ($Path) { $Path } else { "$SkillSlug-input.json" }
        $tpl = [ordered]@{}
        foreach ($item in $RequiredInputs) { $tpl[$item.Field] = '' }
        $tpl | ConvertTo-Json -Depth 4 | Set-Content -Path $outPath -Encoding UTF8
        Write-Output "Created template at $outPath"
    }
    'Validate' {
        if (-not $Path -or -not (Test-Path $Path)) { throw "Provide an existing JSON file via -Path." }
        $payload = Get-Content -Path $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        $missing = @()
        $present = @()
        foreach ($item in $RequiredInputs) {
            $f = $item.Field
            $val = $payload.$f
            if ($null -eq $val -or [string]::IsNullOrWhiteSpace([string]$val)) { $missing += $f } else { $present += $f }
        }
        [PSCustomObject]@{ Skill = $SkillSlug; Ready = ($missing.Count -eq 0); Present = $present; Missing = $missing } | ConvertTo-Json -Depth 4
        if ($missing.Count -gt 0) { exit 2 }
    }
    'InstallLocal' {
        git clone $RepoUrl $TargetDir
    }
}
