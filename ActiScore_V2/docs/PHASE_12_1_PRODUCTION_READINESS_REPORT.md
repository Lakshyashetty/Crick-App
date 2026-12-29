# Tournament Phase 12.1 — Production Readiness Report

- **Date:** 2026-12-24
- **Scope completed:** Priority 0 (migration 020 staging verification + PostgreSQL smoke + invitation deep-link conflict fix)
- **Companion docs:** `TOURNAMENT_AUDIT_BEFORE.md`, `TOURNAMENT_AUDIT_AFTER.md`

---

## 1. Completed items

### P0.1–P0.4 Migration 020 staging PostgreSQL verification
- **Staging target:** Local PostgreSQL 18 staging replica (`actiscore_pgtest` / `actiscore_staging` on `127.0.0.1:55432`). No remote staging `DATABASE_URL` was present in the workspace/environment, so the verification was executed on a real local PostgreSQL 18 cluster prepared at migrations `001–019` with seeded legacy tournaments. The same script is ready for remote staging.
- **Pre-migration backup:** `pg_dump --format=custom` taken before applying 020; file verified non-empty and restore-tested into a separate database (`actiscore_restore_check`), showing pre-020 state (`ledger=19`, `last=019_match_finalisation.sql`, `tournaments=2`, `tournament_members` absent).
- **Migration applied via real runner:** `runMigrations()` applied `020_tournament_collaboration.sql` once; ledger row written with matching SHA-256 checksum.
- **Idempotency:** second `runMigrations()` was a no-op (ledger row count and `applied_at` unchanged).
- **Advisory lock:** verified `pg_advisory_xact_lock(74319021)` blocks a concurrent holder (lock timeout error `55P03` in probe) — same key used by `runMigrations()`.
- **Checksum guard:** tampered checksum for already-applied `020` was rejected by `runMigrations()` with checksum-mismatch error; original checksum restored and verified.
- **Owner backfill:** verified every tournament with `owner_user_id`/`created_by` has an active `owner` row in `tournament_members` (2/2 seeded legacy tournaments; missing=0).
- **Schema verification:** confirmed tables `tournament_members`, `tournament_permissions`, `tournament_invitations`, `tournament_announcements`, `announcement_approvals` and column `tournaments.squad_lock_at`.

### P0.4 PostgreSQL-backed smoke tests
Added and passed `backend/test/v1/postgres_collab_smoke.test.js` against real PostgreSQL store/schema, covering:
- tournament creation + owner auto-membership/access
- publish + open registration
- member invitation + accept + co-organizer permissions (`manage_registrations`, `manage_announcements`)
- captain invite/membership
- viewer denied team player add
- team registration + duplicate block
- co-organizer registration approval
- squad update (3 players), non-staff denial, squad lock `409 SQUAD_LOCKED`
- captain announcement submission → owner approval → owner publish
- public tournament/announcements/teams/fixtures/standings without login, no private email leak
- viewer announcement denial + co-organizer tournament settings denial
- persisted checks: ledger row for 020 + owner membership row in PostgreSQL

### P0.5–P0.6 Invitation deep-link conflict fixed
- **Distinct deep-link paths:**
  - Team invitations: `…/invite/team/<token>`
  - Tournament invitations: `…/invite/tournament/<token>`
- **Backend:**
  - `teamRoutes.js` now returns `/invite/team/<token>` invite URL; existing `POST /api/v1/invitations/:token/accept` preserved.
  - `tournamentCollabRoutes.js` now returns `/invite/tournament/<token>`; `POST /api/v1/tournament-invitations/:token/accept` preserved.
  - New legacy fallback `POST /api/v1/invitation-links/:token/accept` resolves token hash against team invitations first, then tournament invitations, and returns `inviteType: 'team' | 'tournament'`.
  - `src/index.js` serves the public `share.html` for `/invite/team/:token`, `/invite/tournament/:token`, `/invite/:id`.
  - `public/share.html` shows different copy for team invite vs tournament invite.
- **Flutter:**
  - `AppState.isAllowedPendingRoute` allows `/invite/<token>`, `/invite/team/<token>`, `/invite/tournament/<token>` and rejects unknown `/invite/other/...`.
  - `HomeShell` parses typed invite paths and passes `inviteType` to `TournamentInvitationAcceptScreen`; legacy `/invite/<token>` passes `inviteType: 'legacy'`.
  - `TournamentApi` adds `acceptTeamInvitation` (`/invitations/:token/accept`), `acceptInvitationLink` (`/invitation-links/:token/accept`); existing `acceptInvitation` remains tournament-specific.
  - `TournamentInvitationAcceptScreen` handles team, tournament and legacy types independently with team/tournament-specific success copy.
- **Tests:** backend test `invitation deep links…` verifies typed URLs, typed acceptance, legacy fallback for both token types, unknown token 404, duplicate member 409; Flutter tests verify team invite acceptance independently and allowlist parsing. Existing team invitation acceptance test still passes.

### Additional fixes
- `TournamentInvitationAcceptScreen` Dart null-precedence compile error fixed with parentheses.
- Flutter test baseline updated for deep-link behavior.

---

## 2. Remaining items

### Priority 1 — Authorization and match management (not yet implemented in this pass)
1. Connect `manage_teams` permission to tournament-scoped team/player management endpoints/UI.
2. Connect tournament scorer assignments (`scorer` role / `score_matches`) to actual fixture/match scoring lease authorization.
3. Verify scorer cannot manage registrations/settings without permission (role defaults already deny; dedicated tests still to add).
4. Complete organizer fixtures and groups UI using existing V1 APIs (`stages`, `fixtures/preview|publish`, teams/groups assignment).
5. Migrate organizer Matches and Points Table tabs from local name-based repository matching to V1 fixtures and standings APIs.
6. Add backend tests for all permissions across scorer/captain/manager roles end-to-end.

### Priority 2 — Product completion
1. Player profile claim/link workflow using existing `player_claims` table (API + UI + tests).
2. Fixture postponed / schedule changed / fixture started / result finalized notification hooks.
3. Real image/attachment upload using approved storage bucket (current = validated URL fields only).
4. Explicit `paused` tournament state if product requires (current: registration can pause; tournament state machine is draft/published/in_progress/completed/cancelled).
5. Shared Redis/PostgreSQL-backed rate limiter for scaled multi-instance deployment (current invitation/announcement limiter is in-process `express-rate-limit`).
6. Admin panel visibility/moderation for tournament announcements/members if required.

### Operational actions for real remote staging/production
- Run `verify-staging-020.mjs` against actual remote staging `DATABASE_URL` (with `PGSSL=1` / required sslmode) after a real staging backup; confirm output `RESULT: PASS`.
- Run `TEST_DATABASE_URL=<remote staging or dedicated test DB> npm test` (or make the optional PG test part of deployment CI) before release.
- Ensure migration ledger checksum recorded for 020 matches `backend/migrations/020_tournament_collaboration.sql` (`b6d4c64ddc42…` prefix).
- Apply to production only after remote staging verification + smoke pass.

---

## 3. Files changed

### Added
- `backend/scripts/verify-staging-020.mjs` — reusable staging verification: backup, apply migrations, ledger/checksum, backfill, idempotency, deep advisory-lock/checksum probe.
- `backend/test/v1/postgres_collab_smoke.test.js` — PostgreSQL-backed smoke test (skips unless `TEST_DATABASE_URL` set).
- `ActiScore_V2/docs/PHASE_12_1_PRODUCTION_READINESS_REPORT.md` — this report.

### Modified
- `backend/src/v1/teamRoutes.js` — team invite URL `/invite/team/<token>`.
- `backend/src/v1/tournamentCollabRoutes.js` — tournament invite URL `/invite/tournament/<token>`, shared accept helpers, new `/invitation-links/:token/accept` resolver.
- `backend/src/index.js` — public share page routes for typed invite paths.
- `backend/public/share.html` — typed team/tournament invite copy.
- `backend/test/v1/teams_tournaments.test.js` — updated expected team invite URL.
- `backend/test/v1/tournament_collab.test.js` — updated expected tournament invite URL + new deep-link test.
- `sports/lib/state/app_state.dart` — allow typed invite routes.
- `sports/lib/ui/home_shell.dart` — route typed + legacy invites with invite type.
- `sports/lib/data/tournament_api.dart` — `acceptTeamInvitation`, `acceptInvitationLink`.
- `sports/lib/ui/tournament_collab_screens.dart` — invitation acceptance handles team/tournament/legacy.
- `sports/test/tournament_collab_test.dart` — team invite acceptance test; expired fake overrides both paths.
- `sports/test/onboarding_test.dart` — allowlist assertions for typed invites/unknown type.
- `ActiScore_V2/docs/TOURNAMENT_AUDIT_AFTER.md` — corrected remaining item status for deep links / migration verification.

### Prior Phase 12 files remain part of this module (unchanged in 12.1)
- `backend/migrations/020_tournament_collaboration.sql`
- `backend/src/v1/tournamentAccess.js`
- `backend/src/v1/tournamentCollabRoutes.js`
- `backend/src/v1/router.js`, `store.js`, `projections.js`, `sessions.js`, `fixtureRoutes.js`
- `backend/test/v1/helpers/memoryStore.js`, `backend/test/v1/tournament_collab.test.js`
- `sports/lib/data/tournament_api.dart`, `v1_api.dart`
- `sports/lib/ui/tournament_detail_screen.dart`, `tournament_collab_screens.dart`, `public_tournament_screen.dart`, `tournaments_screen.dart`, `home_shell.dart`
- `backend/public/tournament.html`

---

## 4. Migration status

| Item | Status |
|---|---|
| Migration file | `backend/migrations/020_tournament_collaboration.sql` exists |
| Local PostgreSQL staging (`actiscore_staging`, prepared at 019) | ✅ Applied and verified (staging verification script PASS) |
| Local PostgreSQL smoke DB (`actiscore_pgtest`, fresh 001–020) | ✅ Applied; PG smoke test PASS |
| Pre-020 backup | ✅ Created (`actiscore-staging-pre-020-2026-12-24T10-06-31-207Z.dump`, 183,643 bytes) and restore-verified into a separate DB |
| Migration ledger 020 checksum | ✅ Matches file (`b6d4c64ddc42…`) |
| Re-run/idempotency | ✅ No-op verified |
| Advisory lock + checksum guard | ✅ Verified via `--deep-verify` |
| Remote staging PostgreSQL | ❌ Not available in workspace/env (no `DATABASE_URL`/staging creds); run same script there before production |
| Production PostgreSQL | ❌ Not touched |

Verification command used locally:
```powershell
$env:DATABASE_URL='postgresql://postgres@127.0.0.1:55432/actiscore_staging'
$env:PGSSL='0'
$env:PG_BIN='C:\Program Files\PostgreSQL\18\bin'
$env:BACKUP_DIR='C:\Users\Laksh\AppData\Local\Temp\actiscore_backups'
node scripts/verify-staging-020.mjs --deep-verify
```
Result: `[verify-020] RESULT: PASS`.

---

## 5. PostgreSQL test results

```text
node --test test/v1/postgres_collab_smoke.test.js
✔ PostgreSQL smoke: tournament collaboration end-to-end on real schema (1816ms)
ℹ tests 1, pass 1, fail 0, skipped 0
```

Full backend suite with `TEST_DATABASE_URL` set:
```text
npm test
ℹ tests 100
ℹ pass 100
ℹ fail 0
```
(Includes the 99 memory/integration tests + 1 PostgreSQL smoke test.)

Without `TEST_DATABASE_URL`, PG smoke test is skipped cleanly (99 pass, 1 skipped).

---

## 6. Backend test results
- **100 passed, 0 failed** (with PostgreSQL smoke enabled).
- New deep-link test passed; existing team invitation acceptance test passed.

## 7. Flutter test results
- **124 passed, 0 failed** (`flutter test`), including new team-invite deep-link test and onboarding allowlist checks.
- `flutter analyze`: no new errors/warnings from this work; only pre-existing warning `test/v1_social_api_test.dart:14 unused json` and pre-existing info lints.

---

## 8. Security findings

1. **Invitation token storage:** only SHA-256 hashes stored; raw token returned once; single-use/expiry/revocation enforced; typed endpoints + fallback resolver both enforce account/phone ownership checks for tournament invites and revocation/expiry for team invites.
2. **Prefix collision risk removed:** typed paths eliminate ambiguity between team and tournament invites; legacy fallback resolves by unique token hash (both tables store unique 64-char SHA-256).
3. **Invite URL exposure:** invite URL only returned at creation/list is token-free; tests assert raw token is not listed again.
4. **No new secrets committed:** verification script uses env `DATABASE_URL` only; local staging used trust-auth temp PostgreSQL cluster on localhost (not production).
5. **Residual risks (open):**
   - Invitation/announcement rate limiting remains in-process per instance for scaled deployment (P2).
   - `manage_teams`, `score_matches` permissions not yet wired to specific routes/lease policies (P1).
   - Admin moderation not exposed for new content types yet (P2).
   - Remote staging/production DB credentials must be handled via secure env (Render/Supabase), not files.
   - Announcement image/attachment are URL-only; enforce allowed image hosts/content policy in future upload work.

---

## 9. Staging deployment verification

- Local PostgreSQL 18 staging replica verification: **PASS** (backup, migration, ledger/checksum, backfill, idempotency, advisory lock, smoke).
- Pre-migration backup restore verification: **PASS** (restored DB showed migrations 001–019 and seeded legacy tournaments; confirms backup usable).
- Remote staging deployment: **NOT EXECUTED** — workspace had no staging `.env`/`DATABASE_URL`. Script and smoke test are ready; run commands:
  ```powershell
  cd backend
  $env:DATABASE_URL='<remote staging url>'
  $env:PGSSL='1'
  $env:PG_BIN='<pg bin dir>'
  node scripts/verify-staging-020.mjs --deep-verify

  $env:TEST_DATABASE_URL='<remote staging url>'
  $env:PGSSL='1'
  node --test test/v1/postgres_collab_smoke.test.js
  ```
  (Do not point smoke test at production; use staging or a dedicated test database.)
- Deep link routing (typed + legacy resolver) verified with backend tests and Flutter widget tests.
- Public spectator experience verified in PG smoke (unauthenticated tournament/announcements/teams/fixtures/standings) and Flutter tests (viewer restrictions).
- Roles verified: owner, co-organizer (granular permissions), captain, viewer; scorer restrictions default-deny for admin actions; full scorer lease wiring remains P1.
- Regression checks: full backend + full Flutter suites green; existing registration/fixtures/teams/notifications tests pass.

---

## 10. Production release recommendation

**Conditional GO for staging; NOT yet production-ready.**

Reasons:
- P0 migration 020 and PostgreSQL smoke were verified on a real local PostgreSQL 18 staging replica, not on the actual remote staging database (no remote staging credentials available in this environment).
- Priority 1 authorization/match-scoring integration items and Priority 2 product items remain open per §2.

Recommended path:
1. Run `verify-staging-020.mjs --deep-verify` and PG smoke test against actual remote staging; confirm backup + PASS.
2. Complete Priority 1 items (especially scorer/fixture authorization + organizer fixtures/standings V1 migration).
3. Run full regression suites and staging E2E (deep links team/tournament, spectator, all roles).
4. Only then proceed to production migration/release with pre-migration backup and rollback plan.
