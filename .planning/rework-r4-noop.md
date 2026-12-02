# R4 — Trim child processes: NO-OP (recorded)

## Decision

R4 is a no-op by user decision (2026-12-02, "Proceed, R4 = no-op").
Assumption A2 in the R0 recon was **false**: both configured MCP servers —
context7 and parallel-search — were already `type: remote` HTTP in the
generated `opencode.json` (see `install_mcp` in setup-opencode.sh). There
are no local `npx` stdio MCPs to trim.

## Process baseline (spec asks for idle `ps | wc -l` numbers)

- R0 baseline (2026-12-02, measured from inside the proot session):
  `ps -eo pid,ppid,comm | tail -n +2 | wc -l` = **26**
- After R4 (= nothing changed): same — no MCP processes were removed
  because none were local.
- Caveat: this measurement is **not idle** — the build session itself, the
  opencode backend, ollama and sshd were running when it was taken, so it
  over-reports child processes. On-device idle numbers belong to Inigo's
  manual checklist.

No code changed for this task.

— recorded 2026-12-02 during REWORK execution (R4 no-op outcome)
