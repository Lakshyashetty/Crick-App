# Phase 12.1 — Changes Audit (P0 Production Readiness)

- **Date:** 2026-12-24
- **Scope of this audit:** Changes made in Phase 12.1 P0 only (migration 020 PostgreSQL verification + PostgreSQL smoke test + team/tournament invitation deep-link conflict fix). Phase 12.1 P1/P2 are listed as remaining and were not implemented in this pass.
- **Related docs:**
  - `TOURNAMENT_AUDIT_BEFORE.md` (pre-Phase-12 baseline)
  - `TOURNAMENT_AUDIT_AFTER.md` (Phase 12 changes)
  - `PHASE_12_1_PRODUCTION_READINESS_REPORT.md` (detailed Phase 12.1 report)

---

## 1. Summary of changes in this pass

| Area | Change |
|---|---|
| Migration 020 verification | Prepared / verified `020_tournament_collaboration.sql` on real PostgreSQL 18 staging replica: pre-migration backup + restore check, apply via runner, ledger checksum, owner backfill, idempotent rerun, advisory lock, checksum guard |
| PostgreSQL smoke test | Added real-PostgreSQL end-to-end test for tournament collaboration (creation, invitations, co-organizer perms, registration/approval, squad update/lock, announcement approve/publish, public visibility) |
| Deep-link conflict | Team invites now `/invite/team/<token>`; tournament invites now `/invite/tournament/<token>`; legacy `/invite/<token>` handled by new unified resolver `POST /api/v1/invitation-links/:token/accept` |
| Flutter invite handling | Typed + legacy invite routes allowed; HomeShell routes with invite type; acceptance screen calls correct endpoint per type; public share page copy split |
| Tests | Backend deep-link integration test + PG smoke test; Flutter team-invite acceptance test + allowlist tests; full suites re-run |
| Docs | Progress log + audit/report files updated |

---

## 2. Files added in this pass

| File | Purpose |
|---|---|
| `backend/scripts/verify-staging-020.mjs` | Reusable staging verification: preflight checks, `pg_dump` backup, apply via `runMigrations()`, ledger checksum, schema/backfill checks, idempotency, `--deep-verify` advisory-lock + tampered-checksum checks |
| `backend/test/v1/postgres_collab_smoke.test.js` | PostgreSQL-backed smoke test (skips unless `TEST_DATABASE_URL` set), exercises real `createPgStore` + V1 HTTP router |
| `ActiScore_V2/docs/PHASE_12_1_PRODUCTION_READINESS_REPORT.md` | Full 10-section readiness report |
| `ActiScore_V2/docs/PHASE_12_1_CHANGES_AUDIT.md` | This audit file |

## 3. Files modified in this pass

### Backend
| File | Change |
|---|---|
| `backend/src/v1/teamRoutes.js` | Team invitation response `inviteUrl` changed to `${publicBase}/invite/team/${token}`; existing team accept endpoint `/invitations/:token/accept` unchanged |
| `backend/src/v1/tournamentCollabRoutes.js` | Tournament invite URL changed to `${publicBase}/invite/tournament/${token}`; extracted shared `acceptTournamentInvitationFor` / `acceptTeamInvitationFor`; added `POST /invitation-links/:token/accept` fallback resolving team token first then tournament token, returns `inviteType` |
| `backend/src/index.js` | Static share page route expanded to `/invite/team/:token`, `/invite/tournament/:token`, `/invite/:id`, `/p/:handle` |
| `backend/public/share.html` | Separate share copy for tournament invite vs team invite |
| `backend/test/v1/teams_tournaments.test.js` | Expected team invite URL updated to `/invite/team/<token>` |
| `backend/test/v1/tournament_collab.test.js` | Expected tournament invite URL updated; added `invitation deep links: typed paths are distinct and legacy resolver accepts both types` test (typed acceptance, legacy resolver for both types, unknown token 404, duplicate member 409) |

### Flutter
| File | Change |
|---|---|
| `sports/lib/state/app_state.dart` | `isAllowedPendingRoute` regex now accepts `/invite/<token>`, `/invite/team/<token>`, `/invite/tournament/<token>`; rejects unknown invite types |
| `sports/lib/ui/home_shell.dart` | Deep-link handler parses typed/legacy invite routes and passes `inviteType` + token to `TournamentInvitationAcceptScreen` |
| `sports/lib/data/tournament_api.dart` | Added `acceptTeamInvitation` (`/invitations/:token/accept`) and `acceptInvitationLink` (`/invitation-links/:token/accept`) |
| `sports/lib/ui/tournament_collab_screens.dart` | `TournamentInvitationAcceptScreen` accepts `inviteType` (`team` / `tournament` / `legacy`), chooses API method, renders team or tournament success copy; fixed Dart null/ternary compile issue |
| `sports/test/tournament_collab_test.dart` | `_ExpiredInviteApi` now overrides legacy + tournament accept; added team invite deep-link success test |
| `sports/test/onboarding_test.dart` | Allowlist assertions for typed tournament/team invite paths and rejection of `/invite/other/...` |

### Docs / trackers
| File | Change |
|---|---|
| `ActiScore_V2/PROGRESS.md` | Added pass 32 (Phase 12 collaboration) and pass 33 (Phase 12.1 P0 readiness) |
| `ActiScore_V2/docs/TOURNAMENT_AUDIT_AFTER.md` | Updated migration/deep-link remaining items to reflect Phase 12.1 verification |

---

## 4. Migration `020` verification evidence (local PostgreSQL 18 staging replica)

> Note: No remote staging `DATABASE_URL` or credentials were present in the workspace/environment. Verification used a real local PostgreSQL 18 temp cluster on `127.0.0.1:55432` with:
> - `actiscore_staging`: prepared at migrations `001–019`, seeded with 2 legacy tournaments (one `owner_user_id`+`created_by`, one `created_by` only)
> - `actiscore_pgtest`: fresh DB migrated through `001–020` for smoke tests

### 4.1 Pre-migration backup
- `pg_dump --format=custom --no-owner` → `actiscore-staging-pre-020-2026-12-24T10-06-31-207Z.dump` (183,643 bytes)
- Restored into `actiscore_restore_check` successfully:
  - `ledger=19`, `last=019_match_finalisation.sql`
  - `tournaments=2`
  - `tournament_members` table absent (correct pre-020 state)
  - `pg_restore --list` reported 479 entries

### 4.2 Verification script output
```text
[verify-020] target database verified (ssl=off)
[verify-020] preflight: ledger rows=19, 020 applied=false
[verify-020] preflight: tournaments=2, with owner/created_by=2
[verify-020] backup: running pg_dump
[verify-020] backup: verified ...\actiscore-staging-pre-020-2026-12-24T10-06-31-207Z.dump (183643 bytes)
[verify-020] migration: runMigrations completed
[verify-020] ledger: 020_tournament_collaboration.sql present with matching checksum b6d4c64ddc42…
[verify-020] schema: 5 collaboration tables + tournaments.squad_lock_at present
[verify-020] backfill: every owned tournament has an active owner member (owner members=2)
[verify-020] idempotency: second runMigrations was a no-op
[verify-020] advisory lock: key 74319021 serialized a concurrent transaction holder
[verify-020] checksum guard: tampered 020 checksum was rejected by runMigrations
[verify-020] RESULT: PASS
```

Verified specifically:
- Migration ledger updated with `020_tournament_collaboration.sql`
- Stored checksum equals SHA-256 of current migration file
- Advisory lock behavior (same key `74319021` as `runMigrations`)
- Tampered ledger checksum rejected, original restored
- Owner membership backfill: 0 missing, 2 active owner rows
- Rerun of `runMigrations()` did not change ledger row count or `applied_at`
- Tables present: `tournament_members`, `tournament_permissions`, `tournament_invitations`, `tournament_announcements`, `announcement_approvals`
- Column present: `tournaments.squad_lock_at`

### 4.3 Local staging DBs cleanup
- Temp PostgreSQL cluster stopped; databases remain local temp only unless recreated.

---

## 5. Invitation deep-link routing matrix (after fix)

| Link | Path | Backend acceptance | Flutter behavior |
|---|---|---|---|
| Team invite | `/invite/team/<token>` | `POST /api/v1/invitations/<token>/accept` | `inviteType: 'team'` → `acceptTeamInvitation` |
| Tournament invite | `/invite/tournament/<token>` | `POST /api/v1/tournament-invitations/<token>/accept` | `inviteType: 'tournament'` → `acceptInvitation` |
| Legacy invite | `/invite/<token>` | `POST /api/v1/invitation-links/<token>/accept` (checks team hash then tournament hash) | `inviteType: 'legacy'` → `acceptInvitationLink` |

Additional behavior:
- Legacy resolver returns `inviteType: 'team' | 'tournament'` in response.
- Unknown/too-short token → 404.
- Revoked/expired/reused invite errors preserved (`INVITE_INVALID`, `INVITE_EXPIRED`, `INVITE_ALREADY_USED`).
- Public share page differentiates copy for `/invite/team/` vs `/invite/tournament/` vs legacy `/invite/`.
- Android App Links already covers `pathPrefix="/invite"` so `/invite/team/...` and `/invite/tournament/...` match.

---

## 6. Test results after this pass

### PostgreSQL
```text
node --test test/v1/postgres_collab_smoke.test.js  (with TEST_DATABASE_URL)
tests 1, pass 1, fail 0
```

### Backend (full suite with TEST_DATABASE_URL)
```text
npm test
tests 100
pass 100
fail 0
```
Includes the new PostgreSQL smoke test + new deep-link integration test + all prior tests.

### Flutter
```text
flutter test
+124: All tests passed!
```
Includes team invite deep-link success test, expired invite test, role-aware menu/announcement/registration tests, onboarding allowlist tests.

### Flutter analyze
- No new errors/warnings from this pass.
- Remaining analyzer output is pre-existing:
  - warning: `test/v1_social_api_test.dart:14:28 unused json`
  - pre-existing info lints across app (`deprecated_member_use` for `package:flutter/material.dart`, etc.)

---

## 7. Remaining items (not changed in this pass)

### P1 — Authorization / Match Management
- Wire `manage_teams` to tournament-scoped team/player management.
- Wire tournament scorer assignments to fixture/match scoring lease authorization.
- Add scorer/captain/manager backend permission matrix tests.
- Organizer Flutter fixtures/groups UI from existing V1 APIs.
- Migrate organizer Matches/Points Table tabs from local name matching to V1 fixtures/standings.

### P2 — Product Completion
- Player profile claim/link workflow using `player_claims`.
- Fixture postponed/schedule changed/fixture started/result finalized notifications.
- Real image/attachment upload storage.
- Explicit tournament `paused` state (if required).
- Shared Redis/PostgreSQL rate limiter for multi-instance deployment.
- Admin panel moderation visibility for announcements/members.

### Operations
- Run `verify-staging-020.mjs --deep-verify` + PG smoke test against the **actual remote staging DB** once credentials are available.
- Production migration not executed.

---

## 8. Current git working-tree notes

- Unrelated pre-existing local modifications left untouched:
  - `sports/android/gradle/wrapper/gradle-wrapper.properties`
  - `sports/android/settings.gradle.kts`
  - `sports/pubspec.lock`
  - untracked local zip files (`Crick-App.zip`, `backend/backend.zip`, `sports/*.zip`) and `sports/android/build/`
- `backend/node_modules` was installed locally to run backend tests (not committed).
- No push/commit performed in this pass.

---

## 9. Quick reference commands for next phase / remote staging

```powershell
# Remote staging migration verification (requires real staging DATABASE_URL)
cd backend
$env:DATABASE_URL='<remote staging url>'
$env:PGSSL='1'
$env:PG_BIN='<path to Postgres bin folder>'
node scripts/verify-staging-020.mjs --deep-verify

# PostgreSQL smoke (use staging or dedicated test DB, never production)
$env:TEST_DATABASE_URL='<remote staging/test url>'
$env:PGSSL='1'
node --test test/v1/postgres_collab_smoke.test.js

# Full backend suite
npm test

# Flutter tests + analyze
cd ../sports
flutter test
flutter analyze
```

---

## 10. Status

- **P0 migration verification (local staging replica):** ✅ Verified
- **P0 deep-link conflict:** ✅ Fixed and tested
- **Remote staging PostgreSQL run:** ⏳ Pending credentials
- **P1/P2:** ⏳ Remaining
- **Production release:** ⏳ Conditional — not production-ready until remote staging verification + P1 items complete
