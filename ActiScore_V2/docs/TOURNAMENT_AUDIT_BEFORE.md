# Tournament Management — Before-Change Audit

- **Audit date:** 2026-12-24
- **Repo base commit at audit:** `1925e7a` (`done`)
- **Scope:** CricHeroes-inspired tournament management module in `sports/` (Flutter) + `backend/` (Node/Express + Supabase/Postgres) + public web page, including adjacent registration, fixtures, notifications, teams/players and tests.
- **This file:** baseline state discovered **before** implementing collaborative tournament management (Phase 12 / migration `020`).

---

## 1. Method and evidence used

- Read Flutter tournament UI/data files:
  - `sports/lib/ui/tournaments_screen.dart`
  - `sports/lib/ui/tournament_form_screen.dart`
  - `sports/lib/ui/tournament_detail_screen.dart`
  - `sports/lib/ui/tournament_groups_screen.dart`
  - `sports/lib/ui/public_tournament_screen.dart`
  - `sports/lib/data/tournament_api.dart`
  - `sports/lib/data/tournament_stats.dart`
  - `sports/lib/data/v1_api.dart`
  - `sports/lib/data/discovery_api.dart`
  - `sports/lib/state/app_state.dart`
- Read backend tournament/team/fixture/notification code:
  - `backend/src/tournaments.js` (legacy `/api/tournaments`)
  - `backend/src/routes.js`, `src/index.js`, `src/auth.js`
  - `backend/src/v1/router.js`, `teamRoutes.js`, `fixtureRoutes.js`, `fixtures.js`, `store.js`, `projections.js`, `policy.js`, `outbox.js`, `sessions.js`
  - `backend/migrations/004_tournaments.sql`, `013_teams_tournaments.sql`, `014_fixtures_standings.sql`, `016_stats_officials_notifications.sql`
  - `backend/public/tournament.html`
- Read project trackers/docs:
  - `Crick-App/task.md` (last updated 2026-12-15)
  - `Crick-App/PROJECT_BRIEF.md`
  - `backend/README.md` (if present), `sports/README.md`
- Inspected existing tests:
  - Backend: `backend/test/v1/teams_tournaments.test.js`, `fixtures.test.js`, `tournament_notifications.test.js`, `admin_review.test.js`, `policy.test.js`, `router.test.js`, and helpers `memoryStore.js` / `testApp.js`.
  - Flutter: `sports/test/tournament_screens_test.dart`, `public_tournament_screen_test.dart`, `onboarding_test.dart`, `profile_sheet_test.dart`.
- Ran/verified baseline test counts:
  - Backend before changes: **95 tests passing** (documented in `task.md`; current suite after adding 3 collaboration tests reports 98).
  - Flutter before changes: **118 tests passing** (current suite after adding 5 collaboration tests reports 123).
  - `flutter analyze` baseline already contained pre-existing info-level lints across the app and one pre-existing warning in `test/v1_social_api_test.dart` (irrelevant to tournaments).
- Git state before changes: latest commit `1925e7a`; pre-existing working-tree modifications in `sports/android/gradle/wrapper/gradle-wrapper.properties`, `sports/android/settings.gradle.kts`, `sports/pubspec.lock`, plus untracked local zip/export files. These were not part of the tournament module.

---

## 2. Repository areas relevant to tournaments (baseline)

### 2.1 Flutter (`sports/`)

| File | Baseline responsibility / behaviour |
|---|---|
| `lib/ui/tournaments_screen.dart` | Requires a signed-in session token. Lists tournaments via `TournamentApi.list()`; opens `TournamentFormScreen` to create and `TournamentDetailScreen` to view. Card displays banner/logo/name/date/city/match count/category. No draft/published/registration status chip; no role distinction; list endpoint was the legacy `/api/tournaments` endpoint (returns all tournaments, not just mine). |
| `lib/ui/tournament_form_screen.dart` | Create/edit form: banner & logo **URL text prompts**, name, city, ground, organiser name/number/email, start/end dates, category, ball type, pitch type, multiple match types, team target, needs-officials. Calls legacy `TournamentApi.create/update`. No capacity, rules, state, registration-open, or squad-lock controls. |
| `lib/ui/tournament_detail_screen.dart` | Header banner/identity + 8 scrollable tabs: **Matches, Teams, Points Table, Leaderboard, Stats, Heroes, Sponsors, Profile**. All match/team/points/leaderboard/stats data is derived **locally** from `CricketRepository` matches whose `match.tournament == tournament.name`. MVP via `MvpApi`. Heroes/sponsors saved by patch on the legacy tournament object. No role-aware menu, no member management, no registrations review tab, no announcements. Contains mojibake separators (`Â·`) in a few strings. |
| `lib/ui/tournament_groups_screen.dart` | Rounds chooser from a hardcoded list (`_allRounds`); add groups (groups always saved with `teams: []`); updates tournament via legacy `TournamentApi.update` with `rounds`/`groups`. No team-to-group assignment. |
| `lib/ui/public_tournament_screen.dart` | Opened by `/t/<id>` deep link or directly. Uses `V1Api.fetchPublicTournament`, `fetchFixtures`, `fetchStandings`; tabs are only **Info / Fixtures / Standings**. Registration panel supports WhatsApp/V1 sign-in, existing team selection, create team, add players by name/role, submit registration; maps `ALREADY_REGISTERED` and `REGISTRATION_CLOSED`. No Teams tab, no Announcements tab, no rules display, no sign-in CTA navigation for guests beyond copy. |
| `lib/data/tournament_api.dart` | Legacy organizer client: `Tournament` model + `TournamentGroup`, calls `/api/tournaments` list/get/create/update/delete with Bearer token. No publish/registration/member/announcement methods; `delete` unused by UI. |
| `lib/data/tournament_stats.dart` | Pure local standings/NRR/points/leaderboards from repository matches and ball logs. |
| `lib/data/v1_api.dart` | Existing V1 client covers OTP auth/onboarding, public tournament read, my teams/create team/add player, registration submit, fixtures, standings, community/store/watch. **No** member/invitation/announcement/public-team/squad-lock methods at baseline. |
| `lib/ui/home_shell.dart` | Deep links: only `/t/<id>` opens `PublicTournamentScreen`. `/invite/<token>`, `/p/<handle>`, `/m/<id>` are consumed and dropped. |
| `lib/state/app_state.dart` | Session is either legacy scorer/OBS or V1 OTP account. `session.token` is the V1 access token for OTP users. `needsOnboarding`, guest mode, pending deep-link allowlist. |

### 2.2 Backend (`backend/`)

| File | Baseline responsibility / behaviour |
|---|---|
| `src/tournaments.js` | Legacy `/api/tournaments` CRUD using legacy `requireAuth` (any JWT signed with `JWT_SECRET`, no `typ=access` enforcement). `GET /tournaments` returns all rows for any authenticated user; `PATCH/DELETE` check only `existing.created_by === req.user.sub` (or allow if `created_by` null). Does not understand `state`, `registration_state`, capacity, rules, owner memberships. Also exposes legacy MVP aggregation. Flutter organizer UI used this legacy API before the change. |
| `src/v1/router.js` | V1 `/api/v1`: OTP auth/sessions, `/me`, `/me/teams`, players, teams CRUD, **tournament GET list/get, PATCH, DELETE** (owner/created_by/admin via `canManageTournamentRow`), `POST /tournaments` was in `teamRoutes.js`, public draft hiding. Mounts team/tournament, fixture, scoring, officials, broadcast, community route modules. No collab routes. |
| `src/v1/teamRoutes.js` | Team memberships + team invitations (`/teams/:id/members|invitations`, `/invitations/:token/accept`). Tournament creation (`POST /tournaments`) sets owner_user_id, state draft, registration_state closed. `POST /tournaments/:id/publish`, `/registration/open`, `/registration/close`. Registration submit (`POST /tournaments/:id/registrations`) validates team staff, roster 2–30 players belonging to the team, duplicate active registration. Registration review (`GET/PATCH /tournaments/:id/registrations`) owner-only, transactional capacity check on approve, `feeStatus`, `note`, withdraw endpoint. Registration review notifications via outbox (`tournament.registration_*`). `GET /me/tournaments` owner-only. |
| `src/v1/fixtureRoutes.js` + `fixtures.js` | Tournament rules GET/PATCH; stages; fixtures preview/publish/patch; fixture→match linking; fixture result; standings computation/snapshot. Manager check = admin OR `owner_user_id === user.sub` OR `created_by === user.sub` (no co-organizer or scorer roles). |
| `src/v1/store.js` | PostgreSQL access for tournaments, team memberships/invitations, tournament registrations + roster, rules, stages, fixtures, stats/notifications/outbox. No tournament member/permission/invitation/announcement methods or tables. |
| `src/v1/projections.js` | Allowlisted `publicTournament`, `managerTournament` (contact fields), `publicTeam`, `publicMatch`, etc. No member/invitation/announcement/approved-team projections. |
| `src/v1/sessions.js` | `requireAuth` (strict V1 access JWT) only; no optional-auth helper for public routes with enriched manager views. |
| `src/v1/outbox.js` | Transactional outbox: dedupe key, `SKIP LOCKED` claim, lease recovery, retries, preference-aware in-app notification creation, optional WhatsApp dispatch. |
| `src/v1/policy.js` | `isAdmin` and team/tournament policy helpers based on owner/created_by. |
| `public/tournament.html` | Public responsive web page for `/t/:id`: loads tournament, renders header/facts + OTP login/onboarding + team registration. Did not display announcements, approved teams/squads, or points rules. |

### 2.3 Existing database migrations (baseline)

| Migration | Relevant content |
|---|---|
| `004_tournaments.sql` | `tournaments` table: id, name, city, ground, organiser fields, dates, category, ball_type, pitch_type, match_types jsonb, banner/logo URLs, team_target, needs_officials, rounds/groups/heroes/sponsors jsonb, created_by, created_at. Matches linked to tournaments by name string. |
| `013_teams_tournaments.sql` | `team_memberships`, `team_invitations` (hashed token, expiry, revoked), `player_claims` (table created, unused); tournament additions: `owner_user_id`, `state` (draft/published/in_progress/completed/cancelled), `registration_state` (closed/open/paused), `capacity`, `rules_version`; owner backfill; `matches.tournament_id`/`fixture_id`; `tournament_registrations` (submitted/approved/rejected/waitlisted/withdrawn, fee_status, note, unique active team reg); `registration_roster`. |
| `014_fixtures_standings.sql` | `tournament_stages`, `fixtures` (match link, teams, schedule, winner, placeholder), `tournament_rules` (points + tie-break order, version), `standings_snapshots`. |
| `016_stats_officials_notifications.sql` | `match_officials` lifecycle columns, `user_notification_preferences`, outbox `dedupe_key`/`lease_until`, unique dedupe index, `match_stats_snapshots`. |

### 2.4 Existing tests (baseline)

**Backend**
- `test/v1/teams_tournaments.test.js`:
  - team invitations/membership roles/removal/expiry
  - tournament lifecycle: draft hidden, publish, open registration, roster validation, capacity, approve/reject/waitlist/withdraw, close registration
  - concurrent approvals never exceed capacity, audited reject
- `test/v1/fixtures.test.js`: round robin/knockout generation, schedule conflict, standings/NRR, HTTP preview/publish/link/standings, draft hiding.
- `test/v1/tournament_notifications.test.js`: registration submitted/reviewed notifications, fixture publish notifications, fixture reminders.
- `test/v1/admin_review.test.js`: admin tournaments review/list/registrations/approve/waitlist/reject.
- `test/v1/policy.test.js`, `router.test.js`, `projections` tests: tournament public/manager projection safety, organiser policy.

**Flutter**
- `test/tournament_screens_test.dart` (4 tests): form renders fields; name required; detail renders 8 tabs; detail tabs work at 320px/1.3× text without overflow.
- `test/public_tournament_screen_test.dart` (3 tests): guest sees details/fixtures/standings; signed-in captain adds players and submits registration; registration errors shown.
- No tests for member roles, co-organizer permissions, invitations, announcements, squad lock, organizer role-aware menu, public teams/announcements.

---

## 3. Baseline feature status matrix

| Capability | Baseline status | Notes / gaps |
|---|---|---|
| Create/edit/delete tournament (organizer) | 🟡 Partial | Flutter used legacy `/api/tournaments`; V1 creation existed but organizer UI did not use V1 status/publish/registration controls. Delete existed in API, not wired in Flutter. |
| Draft/publish/registration open/close | 🟡 Backend only | V1 endpoints existed (`/publish`, `/registration/open|close`), but Flutter had no controls calling them; legacy list returned all tournaments to any authenticated user. |
| Tournament roles (owner / co-organizer / captain / manager / scorer / player / viewer) | ❌ Missing | Only owner/created_by/admin checks. No member table, role model, permission table. |
| Granular permissions for co-organizers | ❌ Missing | No co-organizer concept or per-permission grants. |
| Invite members/officials with secure tokens | ❌ Missing | Only team invitations existed; tournament invitations did not. |
| Member list/change role/remove | ❌ Missing | No endpoints/UI. |
| Team registration submit (captain) | ✅ Working | V1 `POST /tournaments/:id/registrations` validates team staff, roster 2–30, player-team membership, duplicate. Public Flutter screen supported it. |
| Registration review (approve/reject/waitlist, fee/note) | 🟡 Backend + web only | V1 backend + admin web review existed; organizer Flutter detail had no Registrations tab. Owner-only (no co-organizer delegation). |
| Capacity enforcement | ✅ Working | Transactional lock; fallback `capacity` → `team_target`. |
| Registration withdrawal | ✅ Backend | Team staff or owner. |
| Squad selection on submit | ✅ Working | Roster from explicit `playerIds` or team roster. |
| Squad changes before lock / squad lock | ❌ Missing | No update-squad endpoint, no `squad_lock_at`, no lock enforcement. |
| Add players / team capture | 🟡 Partial | Existing team staff endpoint `POST /teams/:id/players` (name + role). No player-profile claim/invite linking (`player_claims` table unused). |
| Tournament units: stages/fixtures/rules/standings | 🟡 Backend + public view | Fixture/rules/standings APIs existed and public Flutter/web page displayed fixtures/standings; organizer Flutter detail computed local points table from name-matched matches; no organizer fixture UI. |
| Groups/rounds setup | 🟡 Draft-only local-ish | Flutter `TournamentGroupsScreen` saved hardcoded rounds + groups with empty team lists; no team assignment. |
| Announcements (create/publish/schedule/approve/reject/pin/categories) | ❌ Missing | No table, API, UI, or notifications. |
| Announcement approval workflow for captains/contributors | ❌ Missing | — |
| Notifications for tournament events | 🟡 Partial | Registration submitted/reviewed + fixture publish/reminders existed via outbox; no invitation/member/announcement notifications. |
| Role-aware tournament detail menu/actions | ❌ Missing | Only generic setup icon; no role awareness. |
| Public tournament page (app + web) | 🟡 Partial | App: Info/Fixtures/Standings + registration. Web: same + auth flow. No public Teams list, published announcements, or rules display. |
| Public viewer read access | ✅ Working | Public tournament GET hides drafts and organizer contact; fixtures/standings public. |
| Announcement/team public projections | ❌ Missing | — |
| Organizer contacts privacy | ✅ Working | `publicTournament` excludes organiser contact/public email; `managerTournament` includes it for organiser. |
| Audit logging for tournament actions | 🟡 Partial | Existing audit on create/publish/registration/fixture etc.; no member/invitation/announcement audits. |
| Rate limits for invitations/announcements | ❌ Missing | Only auth/OTP/admin limits existed. |
| Tests for collaboration flows | ❌ Missing | No role/permission/invitation/announcement/squad-lock tests. |

---

## 4. Baseline UI/UX observations (tournament module)

1. **Two APIs in use:** Flutter organizer screens used legacy `/api/tournaments`, while public page used `/api/v1`; fields like `state`, `registrationState`, `capacity`, `rulesVersion` were absent from legacy projections, so Flutter organizer could not display/operate publish/registration workflow.
2. **Match/team linkage by tournament name:** organizer detail filtered repository matches where `m.tournament.trim().toLowerCase() == tournament.name.trim().toLowerCase()`. If name changes or API fixtures aren't linked, tabs appear empty. Fixtures from V1 API were only shown in public screen.
3. **Header actions:** Detail header had share (QR icon), invite/share icon, and setup gear; no role-aware menu or registration review entry.
4. **Tabs:** 8 tabs; no Announcements/Members/Registrations.
5. **Local-only points table:** `TournamentStats.build(repo, mine)`; not reading V1 standings endpoint.
6. **Draft visibility bug for owner in Flutter:** `TournamentApi.get` (legacy) returned draft to any authenticated user, while V1 public GET hid drafts from everyone including owner (fixed later in Phase 12).
7. **Characters:** mojibake `Â·` in detail identity/match metadata and summary rows.
8. **Pro/role gates:** none for tournament management; any authenticated account could edit a legacy tournament created by itself. No tournament-level membership.
9. **Tournaments list screen:** copy "Your tournaments" even though legacy list returned all tournaments; no status badge.
10. **Public screen:** fixed 3 tabs in a `Row` of ChoiceChips; adding more tabs would overflow unless made scrollable (changed later).
11. **Deep links:** `/invite/<token>` accepted by allowlist but dropped by `HomeShell` — team invitations couldn't be accepted in app and no tournament invitation existed.
12. **Flutter test seams:** `TournamentDetailScreen` had no injectable API; `PublicTournamentScreen` accepted `V1Api? v1Api` (already testable).

---

## 5. Baseline backend observations / risks

1. **Owner checks duplicated** across `router.js`, `teamRoutes.js`, `fixtureRoutes.js`, `projections.js`; all used `owner_user_id || created_by` or admin. No shared access resolver.
2. **Legacy tournament API bypass surface:** legacy `/api/tournaments` accepted legacy tokens with weaker checks and no draft hiding; Flutter was using it. V1 endpoints existed but not adopted by organizer UI.
3. **`/me/tournaments`** returned owner/created_by tournaments only and used `listTournaments(50,false)` (cap 50), excluding co-organizer memberships.
4. **V1 `POST /tournaments`** validated name + optional fields but did not accept `matchTypes`, rounds/groups/sponsors/heroes; initial creation fields were limited.
5. **V1 `GET /tournaments/:id`** hid draft unconditionally (404 even for owner).
6. **V1 `PATCH /tournaments/:id`** did not allow `state`, `registrationState`, `capacity`, `matchTypes`, `squadLockAt`; state transitions only via `/publish` and `/registration/open|close`.
7. **Registration review** owner-only; no delegate permission. `PATCH` validates statuses but allows changing fee/note without status. No update roster endpoint.
8. **No `optionalAuth`** in sessions service, so public read routes couldn't enrich response for members.
9. **No rate limiting** for tournament invitations/announcements (none existed).
10. **No announcement storage or projection.**
11. **`player_claims` table unused.**
12. **No approved teams public endpoint**; public registration count only from tournament `approvedCount`.
13. **No `squad_lock_at`** or rule for roster changes after lock.
14. **Notification outbox** infrastructure was ready and used by existing registration/fixture flows; new flows should reuse it.
15. **Lightweight run:** no live PostgreSQL smoke run in this audit; memory-store tests exercised V1 HTTP stack.

---

## 6. What was intentionally preserved (must not break)

- Existing working ball-by-ball scoring, match centre, scorecard, teams/players, fixtures/stages/standings generation, public tournament link `/t/<id>`, registration submission/review/capacity/withdrawal, admin tournament review, outbox notifications, team invitations/memberships, live/OBS observer features.
- Existing UI design system: dark theme (`AppColors`, `AppTheme`), typography, `Pill`, `SectionHeader`, `EmptyState`, `TeamBadge`, responsive scrollable tabs.
- Existing API conventions: `/api/v1`, `{ items: [...] }`, `{ error: { code, message, requestId, details } }`, snapshots/audit, outbox.
- Existing migration ledger: migrations are additive and applied in order (`001`…`019` before this work).

---

## 7. Audit findings register (before)

| ID | Severity | Finding |
|---|---|---|
| T-B01 | High | No tournament role/permission model; only owner/created_by/admin could act; no co-organizers, scorers, captains as tournament members, or granular permissions. |
| T-B02 | High | No tournament invitation/member management; only team invitations existed. |
| T-B03 | High | No announcement module/approval workflow; tournament-wide updates could only be made by editing tournament data/heroes/sponsors or via match ticker. |
| T-B04 | High | Flutter organizer screens used legacy `/api/tournaments` (weaker auth, no draft/state/capacity), while V1 publish/registration APIs were available but unused by the organizer UI. |
| T-B05 | Medium | Registration review was owner-only; no way to delegate to co-organizer with `manage_registrations`. |
| T-B06 | Medium | No squad update endpoint or `squad_lock_at`; captains could not update roster after submit, and there was no lock enforcement. |
| T-B07 | Medium | V1 public tournament could not show approved teams/squads, announcements, or rules; Flutter public screen had only Info/Fixtures/Standings. |
| T-B08 | Medium | V1 `GET /tournaments/:id` hid drafts from the owner too; organizer draft detail could not reload from V1. |
| T-B09 | Medium | V1 `PATCH /tournaments/:id` lacked state/registrationState/capacity/matchTypes/squadLockAt controls; no unified lifecycle transitions. |
| T-B10 | Medium | No `optionalAuth`; public routes with private enrichment were not possible without duplicating endpoints. |
| T-B11 | Low | Detail screen mojibake `Â·`; old tabs count fixed at 8; adding role tabs required tab-controller refactor. |
| T-B12 | Low | `/me/tournaments` capped at 50 rows and excluded memberships. |
| T-B13 | Low | Legacy tournament endpoint remains reachable; requires deliberate deprecation/dual-run decision later. |
| T-B14 | Low | `player_claims` unused — player profile claim/link flow not implemented. |
| T-B15 | Low | No tests for any of the above collaboration features. |

---

## 8. Baseline test/runtime snapshot

```
Backend tests before: 95 passing (node --test, per task.md; dependencies needed fresh npm install in this workspace)
Flutter tests before: 118 passing (current 123 minus 5 newly added collaboration tests)
flutter analyze before: pre-existing info lints only + existing warning in test/v1_social_api_test.dart
Migration head before: 019_match_finalisation.sql (schema migrations 001–019)
Next migration number: 020
```

---

## 9. Decisions taken for the Phase 12 implementation

1. Keep additive migration numbering: add `020_tournament_collaboration.sql`, do not rewrite 013/014/016.
2. Centralize authorization in one server-side module (`tournamentAccess.js`) rather than scattered `canManage...` checks; all protected routes enforce permissions.
3. Keep existing registration endpoints and extend them with permission checks + squad endpoint; avoid duplicate registration APIs.
4. Add tournament members/invitations/permissions in dedicated tables; owner auto-member backfill; co-organizers least-privilege (no default permissions).
5. Announcement lifecycle server-enforced (`draft → pending_approval → approved/rejected → published/archived`), with validation and outbox notifications; public reads filter out unpublished/scheduled items.
6. Reuse existing outbox for all new notification events.
7. Move Flutter `TournamentApi` to `/api/v1`, add collaboration methods, and keep `V1Api` for public reads; extend existing screens instead of creating duplicate tournament screens (new dedicated members/collab widget file only for new capabilities).
8. Preserve existing public tournament screen tabs and tests; add new tabs in a horizontally scrollable strip.
