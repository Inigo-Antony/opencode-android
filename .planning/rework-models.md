# R5 — Models: verified against the live endpoint (2026-12-02)

Source of truth: `curl -s https://opencode.ai/inference/go/v1/models`
(35 model ids listed on 2026-12-02). Rule per R5: never write an id the
endpoint does not list.

## Defaults (all verified listed, already what setup writes)

| Role | Id (as `opencode-go/<id>`) | Endpoint data (2026-12-02) |
|---|---|---|
| `GO_PLAN_MODEL` / plan agent | `glm-5.3` | 1M ctx, reasoning, $1.40 in / $4.40 out, monthly usage 200 |
| `GO_BUILD_MODEL` / build agent | `glm-5.3-flash` | 1M ctx, reasoning, $0.15 in / $0.50 out, monthly usage 60 |
| `GO_MODEL` | `glm-5.3-flash` | as above |
| `GO_SMALL_MODEL` | `glm-5.3-flash` | as above |

No-key fallback unchanged: `opencode/big-pickle` (free), as today.

## REWORK's guessed ids that the endpoint does NOT list (rejected)

- `glm-5.2` (planned Plan fallback) — **not listed**; also note the endpoint
  gives glm-5.3 monthly usage 200, so the "glm-5.3 allowance is tiny"
  premise in REWORK's math is stale for this endpoint snapshot.
- `kimi-k2.7-code` (planned hard-task Build model) — **not listed**.

## Fallbacks (v1 has no fallback chain — switch with /models when a cap bites)

| Role | Id | Why (endpoint data) |
|---|---|---|
| Plan fallback | `opencode-go/deepseek-v4.1-flash` | 1M ctx, reasoning, $0.15/$0.60, monthly usage 100 (best cheap allowance after flash) |
| Build, hard tasks | `opencode-go/kimi-k3.1-pro` | 1M ctx, reasoning, mid price $2.00/$10, monthly usage 60 (closest listed substitute for the rejected kimi-k2.7-code role) |
| Build, cheap alternative | `opencode-go/minimax-m3` | 1M ctx, reasoning, $0.30/$1.20, monthly usage 60 |

These ids are recorded here and in the setup script's model-selection
comments; nothing forces them into opencode.json (defaults stay the four
verified ids above).

— recorded 2026-12-02 during REWORK execution (R5)
