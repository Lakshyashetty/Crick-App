# Tournament Management — After-Change Audit

- **Audit date:** 2026-12-24
- **Base commit:** `1925e7a`
- **Companion file:** `TOURNAMENT_AUDIT_BEFORE.md` (baseline state before this work)
- **Scope implemented:** Collaborative tournament management (roles/RBAC, invitations, member management, squad lock/update, announcement approval/publish workflow, public teams/announcements/rules visibility, role-aware Flutter UI, notifications, tests)
- **Status:** Backend + Flutter + public web page + automated tests completed for the scope below. Remaining items explicitly listed in §8.

---

## 1. Change summary

| Layer | Result |
|---|---|
| Database | 1 additive migration: `020_tournament_collaboration.sql` |
| Backend | New RBAC/permission module + collaboration routes; existing tournament/registration/fixture routes wired to permissions; new store methods (Postgres + memory test store) |
| Notifications | Reuses existing outbox for invitation/member/announcement events |
| Public web | Existing `/t/:id` page now shows published announcements, approved teams + squads, points rules |
| Flutter | Organizer API moved to `/api/v1`; 3 new role-aware tabs; role-aware menu; member management screen; announcement composer/approval; registrations review; squad lock awareness; `/invite/<token>` acceptance screen; public Teams/Announcements tabs |
| Tests | +3 backend integration tests (98 total passing); +5 Flutter widget tests (123 total passing); existing tests all pass |

---

## 2. Files changed / added

### 2.1 New files

| Path | Purpose |
|---|---|
| `backend/migrations/020_tournament_collaboration.sql` | Tournament members, granular permissions, invitations, announcements, approvals, squad lock, owner-member backfill |
| `backend/src/v1/tournamentAccess.js` | Role/permission constants, resolver, granular-permission defaults, public projections for members/invitations/announcements/approved teams |
| `backend/src/v1/tournamentCollabRoutes.js` | Access, members, invitations/acceptance, announcements CRUD/approve/reject/publish, rate limits, audit + outbox notifications |
| `backend/test/v1/tournament_collab.test.js` | 3 end-to-end integration tests via memory test store |
| `sports/lib/ui/tournament_collab_screens.dart` | `TournamentMembersScreen`, invite/edit member sheets, announcement composer (`showAnnouncementComposer`), invitation accept screen (`TournamentInvitationAcceptScreen`), labels/helpers |
| `sports/test/tournament_collab_test.dart` | 5 Flutter widget tests for role-aware UI/flows |
| `Crick-App/ActiScore_V2/docs/TOURNAMENT_AUDIT_BEFORE.md` | Pre-change audit |
| `Crick-App/ActiScore_V2/docs/TOURNAMENT_AUDIT_AFTER.md` | This post-change audit |

### 2.2 Modified backend files

| Path | Changes |
|---|---|
| `backend/src/v1/router.js` | Imports/registers collab routes; passes `optionalAuth`; PATCH `/tournaments/:id` now permission-checked with expanded fields/state transitions; GET `/tournaments/:id` now allows owners/members to read drafts (public still 404); DELETE uses permission resolver. |
| `backend/src/v1/teamRoutes.js` | Creates owner membership on tournament creation; accepts `matchTypes/rounds/groups/sponsors/capacity`; publish requires `manage_tournament`; registration open/close/review/list use `manage_registrations`; withdraw allows manager with permission; `/me/tournaments` includes active memberships; new `/tournaments/:id/my-registrations`, `/tournaments/:id/teams`, `/tournaments/:id/registrations/:registrationId/squad`. |
| `backend/src/v1/fixtureRoutes.js` | `loadTournamentForManager` now uses `resolveTournamentAccess`; fixtures/stages use `manage_fixtures`; rules PATCH uses `manage_rules`. |
| `backend/src/v1/store.js` | Added Postgres methods for tournament members, permissions, invitations/accept (transaction), announcements, approval rows, roster replacement, approved/for-my-team registrations; added `matchTypes`/`squadLockAt` to tournament update map. |
| `backend/src/v1/projections.js` | `publicTournament` now includes `squadLockAt`. |
| `backend/src/v1/sessions.js` | Added `optionalAuth` middleware (verifies Bearer when present; anonymous/invalid treated as no user for public reads). |
| `backend/test/v1/helpers/memoryStore.js` | Mirror implementations for all new store methods + state arrays. |
| `backend/public/tournament.html` | Loads public announcements/teams/rules and renders them on the public tournament page. |

### 2.3 Modified Flutter files

| Path | Changes |
|---|---|
| `sports/lib/data/tournament_api.dart` | Moved organizer calls to `/api/v1`; `Tournament` model gained `state`, `registrationState`, `registrationOpen`, `capacity`, `approvedCount`, `slotsLeft`, `rulesVersion`, `squadLockAt`, `membershipRole` + helpers; error envelope parsing now includes code; added publish/open/close, access, members, invitations, invite/accept/revoke, update/remove member, registrations/my-registrations/review/squad, announcements CRUD/approve/reject/publish. |
| `sports/lib/data/v1_api.dart` | Added public announcements, public teams, rules, access fetch methods. |
| `sports/lib/ui/tournament_detail_screen.dart` | Injectable `TournamentApi? api`; dynamic role-aware tabs (base 8 + Announcements + Members + Registrations depending on access); role-aware Manage popup menu in app bar; collaboration loading/refresh; announcements tab/cards/actions; members tab summary + manage entry; registrations tab with publish/open/close + review actions; My Registration sheet; captain actions; fixed tab delegate rebuild when tab count changes; mojibake `Â·` fixed in detail strings. |
| `sports/lib/ui/public_tournament_screen.dart` | Added public Teams and Announcements tabs (scrollable chip strip to avoid overflow); loads public teams/announcements; renders pinned/category/message/image cards and team rosters. |
| `sports/lib/ui/tournaments_screen.dart` | Added draft/published/registration-open/completed/cancelled status pills on tournament cards. |
| `sports/lib/ui/home_shell.dart` | `/invite/<token>` now opens tournament invitation acceptance screen (previously dropped). |
| `sports/test/public_tournament_screen_test.dart` | Fake V1Api extended; guest test now verifies public Teams + Announcements tabs. |

### 2.4 Pre-existing/user-owned working-tree items left untouched

- `sports/android/gradle/wrapper/gradle-wrapper.properties`
- `sports/android/settings.gradle.kts`
- `sports/pubspec.lock` (only Flutter tool resolution side effect, no dependency added)
- Untracked export/archive zips (`Crick-App.zip`, `backend/backend.zip`, `sports/*.zip`) and `sports/android/build/`

---

## 3. Database migration `020_tournament_collaboration.sql`

Additive only; no destructive changes.

### 3.1 Schema additions

| Object | Key columns / constraints |
|---|---|
| `tournaments.squad_lock_at BIGINT` | UTC epoch ms; roster edits blocked when `squad_lock_at <= now()` |
| `tournament_members` | `id`, `tournament_id`, `user_id`, `role` ∈ `owner, co_organizer, scorer, captain, manager, player, viewer`, `status` ∈ `invited, active, suspended, removed`, `team_id`, `invited_by`, timestamps; unique active `(tournament_id, user_id)`; indexes |
| `tournament_permissions` | `id`, `tournament_member_id`, `permission_key`, `granted`, `updated_at`; unique `(member_id, permission_key)` |
| `tournament_invitations` | `id`, `tournament_id`, `invited_user_id`, `phone_e164`, `role` (invitable roles), `team_id`, `permissions JSONB`, `token_hash UNIQUE`, `invited_by`, `expires_at`, `accepted_by`, `accepted_at`, `revoked_at`, `created_at` |
| `tournament_announcements` | `id`, `tournament_id`, `title`, `message`, `category` (7 categories), `status` (6 states), `pinned`, `image_url`, `attachment_url`, `scheduled_at`, `created_by`, `approved_by`, `published_at`, `rejection_reason`, timestamps; list/creator indexes |
| `announcement_approvals` | `id`, `announcement_id`, `reviewer_id`, `decision` ∈ `approve, reject`, `rejection_reason`, `reviewed_at` |
| Backfill | Inserts active `owner` membership for existing tournaments with `owner_user_id` or `created_by` (idempotent via `ON CONFLICT DO NOTHING`) |

---

## 4. Authorization model implemented

### 4.1 Roles

`owner`, `co_organizer`, `scorer`, `captain`, `manager`, `player`, `viewer`.

- **Owner** = `owner_user_id` or `created_by` or admin; has every permission.
- **Co-organizer** = receives only explicitly granted permissions. `manage_tournament` cannot be granted to co-organizers.
- **Scorer** = default `score_matches` + optional explicit permissions.
- **Captain / Manager** = default `submit_announcements`; team staff checks still govern team/registration/squad actions.
- **Player / Viewer** = no write permissions; public read only.
- Anonymous users = viewer projection on non-draft tournaments only.

### 4.2 Permission keys

`manage_tournament`, `manage_members`, `manage_registrations`, `manage_teams`, `manage_fixtures`, `manage_rules`, `manage_announcements`, `approve_announcements`, `submit_announcements`, `score_matches`.

### 4.3 Enforcement points

| Operation | Server check |
|---|---|
| PATCH/DELETE tournament, publish, state | `manage_tournament` (owner/admin) |
| Registration open/close/list/review/withdraw (manager) | `manage_registrations` |
| Registration submit / own squad update | Team staff (`owner/captain/manager` membership or team owner) or tournament manager |
| Squad update after lock | 409 `SQUAD_LOCKED`; only submitted/approved/waitlisted editable |
| Members list, invite, revoke invitation, edit/remove member | `manage_members` |
| Invitation accept | Authenticated; hashed token; single-use; expiry 410; revoked/used 409; account/phone match check |
| Announcement create/manage/publish/delete/archive | `manage_announcements`; creators with `submit_announcements` (captain/manager) can only create/edit/delete their own draft/pending/rejected submissions |
| Announcement approve/reject | `approve_announcements` |
| Fixtures/stages/link/result | `manage_fixtures` |
| Rules | `manage_rules` |
| Draft tournament visibility | Owner/member only; public 404 |
| Public reads (details, fixtures, standings, teams, announcements, rules) | No auth required |

---

## 5. Backend API surface added / changed

All under `/api/v1`. Errors use `{ error: { code, message, requestId, details } }`.

### 5.1 New routes

| Method | Path | Auth | Permission / notes |
|---|---|---|---|
| GET | `/tournaments/:id/access` | optional | Access projection; draft 404 for non-members |
| GET | `/tournaments/:id/members` | Bearer | `manage_members`; returns members + permissions + `permissionKeys` |
| POST | `/tournaments/:id/invitations` | Bearer + rate limit | `manage_members`; invite by `userId`/`username`/`email`/`phone`, role, optional `teamId`, `permissions`, `expiresInDays` 1–30; raw token + `/invite/<token>` URL returned once |
| GET | `/tournaments/:id/invitations` | Bearer | `manage_members`; statuses pending/accepted/expired/revoked; never token/hash |
| DELETE | `/tournaments/:id/invitations/:invitationId` | Bearer | `manage_members`; revoke pending; 409 if already accepted/revoked |
| POST | `/tournament-invitations/:token/accept` | Bearer | Accept invitation; idempotent membership reuse returns `alreadyMember` |
| PATCH | `/tournaments/:id/members/:memberId` | Bearer | `manage_members`; change role/status/team/permissions; owner immutable 409 |
| DELETE | `/tournaments/:id/members/:memberId` | Bearer | `manage_members`; soft-remove; owner immutable 409 |
| GET | `/tournaments/:id/announcements` | optional | Published items public (respecting `published_at <= now`); managers see all; creators see their own non-published |
| POST | `/tournaments/:id/announcements` | Bearer + rate limit | Manager can create draft/published/scheduled; authorized contributor creates `pending_approval`; published intent by non-manager 403 |
| PATCH | `/tournaments/:id/announcements/:announcementId` | Bearer + rate limit | Manager edit/status transitions; creator edits own draft/pending/rejected (re-submits pending) |
| POST | `/tournaments/:id/announcements/:id/approve` | Bearer | `approve_announcements`; pending only; records approval |
| POST | `/tournaments/:id/announcements/:id/reject` | Bearer | `approve_announcements`; reason stored + approval row |
| POST | `/tournaments/:id/announcements/:id/publish` | Bearer | Manager/approver; approved/draft only; supports future scheduled publish |
| DELETE | `/tournaments/:id/announcements/:id` | Bearer | Manager or creator of own draft/pending/rejected |
| GET | `/tournaments/:id/teams` | public | Approved teams + scheduled rosters |
| GET | `/tournaments/:id/my-registrations` | Bearer | Registrations for teams the user belongs to/owns |
| POST | `/tournaments/:id/registrations/:registrationId/squad` | Bearer | Team staff or manager; roster validation; squad-lock + editable-status checks |

### 5.2 Changed routes

| Method | Path | Change |
|---|---|---|
| GET | `/tournaments/:id` | Now `optionalAuth`; owner/member can read draft; public still 404; exposes `squadLockAt` |
| PATCH | `/tournaments/:id` | Permission resolver `manage_tournament`; added validators: `state` (validated transitions), `registrationState`, `squadLockAt`, `capacity`, `matchTypes`; owner-only for settings |
| GET | `/me/tournaments` | Now includes co-organizer/active member tournaments, capped 200 rows, includes `membershipRole` |
| POST | `/tournaments` | Owner membership auto-created; accepts `matchTypes`, `rounds`, `groups`, `sponsors`, `capacity` |
| POST | `/tournaments/:id/publish` | `manage_tournament` |
| POST | `/tournaments/:id/registration/open|close` | `manage_registrations` |
| GET | `/tournaments/:id/registrations` | `manage_registrations` |
| PATCH | `/tournaments/:id/registrations/:id` | `manage_registrations` |
| POST | `/registrations/:id/withdraw` | Team staff **or** manager with `manage_registrations` |
| Fixtures/Rules mutating routes | — | `manage_fixtures` / `manage_rules` |

### 5.3 Validation & security added

- Invitation tokens: 24 random bytes base64url; only SHA-256 hash stored; shown once at creation; expiry enforced; single-use; revoked/expired handled with stable codes (`INVITE_EXPIRED` 410, `INVITE_ALREADY_USED` 409, `INVITE_INVALID` 409, wrong account 403).
- `manage_tournament` rejected in invitation/member permission payloads (422).
- Duplicate active memberships rejected (`ALREADY_MEMBER`).
- Owner member cannot be demoted or removed (`OWNER_IMMUTABLE` 409).
- Announcement categories/status validated; title 3–120, message 1–4000; image/attachment URLs only `http(s)`; schedule must be future; pinned restricted to managers; rejection reason max 500.
- Tournament lifecycle transitions validated; completed/cancelled tournaments restrict non-owner announcement writes/publish.
- Rate limits (30/min per IP in-memory per instance) on invitation creation and announcement create/edit.
- Audit actions added: `tournament.invitation_created`, `invitation_revoked`, `invitation_accepted`, `member_updated`, `member_removed`, `announcement_created`, `announcement_updated`, `announcement_approved`, `announcement_rejected`, `announcement_published`, `announcement_deleted`, `registration_squad_updated`.
- Public announcements never include rejection reason/private fields; public teams never include phone/contact.

### 5.4 Notification events (existing outbox)

- `tournament.invitation_sent`, `tournament.invitation_accepted`, `tournament.invitation_revoked`
- `tournament.member_removed`
- `tournament.announcement_submitted`, `tournament.announcement_approved`, `tournament.announcement_rejected`, `tournament.announcement_published`
- Existing registration events (`tournament.registration_submitted/approved/rejected/waitlisted`) preserved.
- All deduped per event/recipient; delivered through preference-aware outbox drain.

---

## 6. Flutter implementation details

### 6.1 `TournamentApi` (`/api/v1`)

- `list` now `GET /me/tournaments` (owner + member tournaments, includes `membershipRole`).
- `create/get/update/delete` use `/api/v1/tournaments`.
- Added `publish`, `openRegistration`, `closeRegistration`.
- Added `access`, `members`, `invitations`, `invite`, `revokeInvitation`, `acceptInvitation`, `updateMember`, `removeMember`.
- Added `registrations`, `myRegistrations`, `reviewRegistration`, `updateSquad`.
- Added `announcements`, `createAnnouncement`, `updateAnnouncement`, `approveAnnouncement`, `rejectAnnouncement`, `publishAnnouncement`, `deleteAnnouncement`.
- Client parses V1 error envelope into `TournamentApiException(message, statusCode, code)`.

### 6.2 Tournament detail screen

- **Role-aware menu (admin-panel icon, tooltip "Manage tournament"):**
  - Owner: Manage Tournament, Manage Members, Registration Requests, Announcements, Invite Officials, Tournament Settings, Share Tournament, plus conditionally Publish Tournament / Open Registration / Close Registration.
  - Co-organizer/scorer: actions only for granted permissions: Manage Members, Invite Officials, Registration Requests, Announcements, Submit Announcement (when `submit_announcements` only), Register Team, Share Tournament.
  - Captain/Manager: Register Team, Manage My Team, Add Players, My Registration, Submit Announcement, Share Tournament.
  - Viewer: Share Tournament only.
- **Header share action** preserved.
- **Tabs:** base 8 preserved + `Announcements` always + `Members` when `canManageMembers` + `Registrations` when `canManageRegistrations`; horizontally scrollable tab strip; tab controller recreated safely when tab count changes.
- **Announcements tab:** list with pinned marker, category label, status/category pills for managers/own items, image preview, attachment copy link, rejection reason, created-by; actions Approve/Reject, Publish, Edit, Archive, Delete per role/status; create/submit composer bottom sheet with title, message, category, image/attachment URL, schedule date/time picker, pin/publish switches for managers; contributors see "Submit for approval".
- **Members tab:** summary list + "Manage members" button opening dedicated `TournamentMembersScreen`; pending invitation status summary.
- **Registrations tab:** tournament state/registration status card, Publish tournament / Open / Close registration controls, registration cards with team, status, fee, roster, note; Approve/Waitlist/Reject (with note dialog)/Mark fee paid; error snackbars from V1 codes.
- **My Registration sheet** for captain/manager.
- **Deep-link acceptance:** `TournamentInvitationAcceptScreen` handles `/invite/<token>`; clear expired/used/invalid messages; navigates to tournament on accept.
- **Bug fixes encountered while integrating:** `_TabStrip.shouldRebuild` now compares `tabBar` so adding tabs after async access load actually repaints; tab controller uses `TickerProviderStateMixin` because access changes tab count; new buttons in rows/wraps override theme `minimumSize: Size.fromHeight(52)` with compact `Size(0, 38/40)` to avoid infinite-width constraint errors in tests/small layouts; all new dropdowns `isExpanded: true`.

### 6.3 Public tournament page (app)

- Tabs now: Info, Teams, Fixtures, Standings, Announcements in a horizontally scrollable strip.
- Registration flow unchanged (tests preserved).
- Teams tab shows approved team names + roster chips/player counts.
- Announcements tab shows pinned items, category label, published date, message, optional image.
- Loads these in parallel with existing fixtures/standings; failures independently ignored so base page still works.

### 6.4 Public tournament page (web `backend/public/tournament.html`)

- Fetches tournament, announcements, approved teams, rules in parallel.
- Renders Announcements, Teams & squads, Points rules sections below header, with escaping (`esc`) and category formatting.
- Existing OTP onboarding/registration UI untouched.

---

## 7. Tests and verification

### 7.1 Automated tests added

**Backend `backend/test/v1/tournament_collab.test.js`**
1. `owner bootstrap, co-organizer permissions and member invitations`
   - owner auto-member + full access, viewer restricted, captain denied management
   - invite by phone, token returned once/not listed again, co-organizer accepts with only `manage_registrations`
   - single-use reuse 409, co-organizer can list registrations, denied members/invite/announcements/fixtures
   - owner-only permission rejection (422), expired invite 410, revoked invite 409, wrong-account invite 403
   - grant `manage_announcements` via member PATCH, owner membership immutable, invitation notification
2. `registration workflow, squad management, squad lock, public visibility and RBAC`
   - draft hidden, non-owner publish 403, public reads for tournament/teams/fixtures/standings/announcements/access
   - viewer cannot add team players; non-owner cannot register team; captain submits explicit roster + owner notification
   - duplicate registration 409, captain my-registrations, squad update before lock, viewer 403, foreign player 422
   - co-organizer approves registration, public approved teams expose roster without phones
   - reject + notification, squad lock PATCH then captain squad update 409 `SQUAD_LOCKED`
3. `announcement submission, approval, rejection, scheduling, publishing and notifications`
   - viewer/co-organizer without permission cannot create; captain publish attempt 403; submission pending
   - public/viewer do not see pending; owner sees + notification
   - co-organizer without approve cannot approve/publish; publish before approval 409
   - owner approve -> publish; public/viewer see; member notification fan-out
   - captain cannot edit published; rejection reason + notification; creator edit resets pending; approve; creator delete own pending
   - invalid category/URL 422; scheduled publication hidden then visible after clock advance; owner archive removes from public

**Flutter `sports/test/tournament_collab_test.dart`**
1. Owner role-aware menu, dynamic Members/Registrations tabs, announcement approve → publish, registration approve.
2. Viewer only share menu, no manager tabs/actions, published announcement read-only.
3. Captain menu actions, submit announcement composer sends no publish/pin fields, "Submit for approval".
4. Owner member screen invite co-organizer by phone with only `manage_registrations`, link dialog copy/done, revoke pending invitation.
5. Expired invitation acceptance shows clear error.

**Updated existing Flutter test:** `public_tournament_screen_test.dart` guest test now also verifies public Teams and Announcements tabs.

### 7.2 Verification commands & results

```text
cd backend && npm test
ℹ tests 98
ℹ pass 98
ℹ fail 0
```

Includes all pre-existing 95 tests + 3 new collaboration tests (team invitations, fixture/standings, scoring, notifications, admin etc all green).

```text
cd sports && flutter test
00:41 +123: All tests passed!
```

Includes all pre-existing tests (118) + 5 new collaboration tests.

```text
cd sports && flutter analyze
```

No new errors or warnings from this work. Remaining analyzer findings are pre-existing:
- many `deprecated_member_use` info notes for `package:flutter/material.dart` across the app
- assorted pre-existing `curly_braces_in_flow_control_structures` / `use_null_aware_elements` info notes
- one pre-existing warning in `test/v1_social_api_test.dart` (`json` unused; unrelated)
- INFO notes from new code are style-only (`use_null_aware_elements`, `deprecated_member_use` for material import).

> Environment note: `backend/node_modules` was installed locally to run `node --test` (not committed; run `npm install` on a fresh checkout).

---

## 8. Remaining changes / follow-ups (explicit)

### 8.1 Required deployment/verification actions

1. **Phase 12.1 update (2026-12-24):** migration `020` was verified on a local PostgreSQL 18 staging replica (prepared at 001–019 with legacy tournaments): backup created + restore-verified, applied via `runMigrations`, ledger checksum matched, owner backfill complete, rerun no-op, advisory lock + checksum guard verified (`backend/scripts/verify-staging-020.mjs --deep-verify` → PASS). PostgreSQL smoke test `test/v1/postgres_collab_smoke.test.js` passed. **Still required:** run the same script + smoke against the actual remote staging `DATABASE_URL` (no remote staging credentials were available in this environment), then production migration with backup.
2. **Backup before migration** per existing backup/restore runbook; rollback is additive-table/column removal only if required, no data rewrite was performed.

### 8.2 Feature gaps intentionally left from the original spec

| Area | Remaining item | Notes / recommendation |
|---|---|---|
| Player management (§7) | Invite a player to claim or link an existing player profile | `player_claims` table exists from migration 013 but is unused. Existing team staff can add players by name+role; no claim/review API/UI yet. |
| Notifications (§9) | Fixture schedule change/postponed, fixture start, result finalized notification hooks | Existing fixture publish/reminder + registration + new invitation/announcement events are wired. Add outbox events at fixture PATCH/result and match completion if required. |
| Announcement attachments | File upload / storage (image/attachment) | Current implementation accepts validated `http(s)` image/attachment URLs only; no multipart upload or storage bucket integration. |
| Tournament pause | Explicit `paused` tournament state | Current state machine is `draft → published → in_progress → completed/cancelled`; registration can be `paused`. If pause is required, add state transition + migration check constraint update and UI toggle. |
| `manage_teams` permission | Wiring to tournament-scoped team/player management routes | Key is defined/grantable and shown in invite/edit UI, but no dedicated tournament team-management endpoints beyond existing team staff endpoints and registration approval. |
| `score_matches` permission | Enforcing designated scorer per tournament/fixture in scoring commands | Key defined and projected; existing V1 scoring lease model remains global match-level. Wire tournament-member scorer assignment to fixture/match lease policy in a follow-up. |
| Groups + playoffs / auto fixture generation UI | Organizer Flutter fixture/group editor | Backend fixtures/stages/rules exist (pre-existing) and public page shows them; Flutter organizer detail still derives matches/points locally, groups screen remains rounds/group shell without assigning teams. `manage_fixtures`/`manage_rules` server permissions are ready. |
| Admin panel | Announcement/member moderation visibility | Existing admin tournaments review tab unchanged; announcements/members are tournament-owner managed and not exposed in admin UI yet. |
| Invitation deep links | Team invitation vs tournament invitation routing | ✅ Fixed in Phase 12.1: typed paths `/invite/team/<token>` and `/invite/tournament/<token>`, backend legacy resolver `POST /api/v1/invitation-links/:token/accept`, Flutter typed/legacy acceptance; see `PHASE_12_1_PRODUCTION_READINESS_REPORT.md`. |
| Rate limiting | Shared/distributed limiter for multi-instance deployments | Current invitation/announcement rate limits use `express-rate-limit` in-memory store (per process). For multi-instance Render/scaled deployment use a shared store (Redis/Postgres) or gateway limit. |
| Flutter organizer flow | Use V1 fixture/stage/standings endpoints in organizer detail | Public page already reads V1 fixtures/standings; organizer detail still uses local repository name-matching for its Matches/Points Table tabs. Migrate remaining tabs to V1 data to finish the full loop. |
| Legacy API | Retire or restrict `/api/tournaments` | Kept for backwards compatibility; Flutter now uses `/api/v1`. Plan deprecation once legacy clients/admin paths migrate. Legacy route lacks V1 permission model. |
| Tests | Live PostgreSQL smoke/auth integration, Flutter integration with real V1 HTTP server | Current automated coverage: backend memory-store integration + Flutter fake widget tests. Add a staging smoke test and consider Postgres-backed tourn collab test in CI. |
| Publish/schedule race | Scheduled announcements require read-time filter only (no background publisher) | `published_at` future is filtered from public GET until due time; no worker flips status. Works functionally; if admin analytics needs "scheduled" status separately, add derived state or worker. |

### 8.3 Known behavior notes / assumptions

- `GET /tournaments/:id/teams` exposes approved team roster names/roles publicly (no phone/private fields). This is intentional per public tournament requirements; confirm product privacy policy.
- Creator announcement deletion is allowed only for own `draft / pending_approval / rejected` statuses; published items require `manage_announcements` archive/delete.
- Owners can view draft tournament details via V1 `GET /tournaments/:id` when authenticated; anonymous/public still gets 404.
- Flutter `TournamentsScreen` list now comes from `/me/tournaments`; a captain who is team staff but not a tournament member will not see the tournament in "Your tournaments" until invited/member — they use the public `/t/<id>` link to register (existing flow).
- Announcement public visibility requires `status = published` AND `published_at <= now`.
- `TournamentApi` requires V1 access token; legacy scorer-only session tokens will fail V1 calls (existing onboarding/V1 session is the supported path for tournament management).

---

## 9. Requirement-to-implementation checklist

| Requirement | Status | Evidence |
|---|---|---|
| Roles: owner, co-organizer, team captain/manager, scorer, player, viewer | ✅ | `tournamentAccess.js`, `020` schema, server checks |
| Owner full controls incl. publish/settings/manage members/announcements | ✅ | `router.js`, `teamRoutes.js`, `tournamentCollabRoutes.js`, Flutter menu |
| Co-organizer granular permissions least privilege | ✅ | `tournament_permissions`, `resolveTournamentAccess`, tests |
| Team captain/manager register team, manage own squad/players, submit announcements | ✅ | Existing registration + new squad endpoint + announcement pending flow + Flutter captain menu/tests |
| Scorer view assigned fixtures/score via existing scoring only, no admin approvals | ✅ role defined/no tournament admin perms; see remaining scorer lease follow-up |
| Player/viewer public view only; no write | ✅ | access/viewer tests; server 403s |
| Extend detail screen with Announcements / Members / Registrations (role-aware) | ✅ | `tournament_detail_screen.dart` |
| Manage button/menu role-specific items | ✅ | `_manageMenuItems` + tests |
| Member management screen: search/invite by phone/account, role, permissions, revoke, remove, statuses | 🟡 | Invite by phone/username/email/userId, roles, permissions, revoke/remove, statuses implemented; no fuzzy user search list UI (identifier lookup only). |
| Invitation statuses pending/accepted/expired/revoked; hashed tokens | ✅ | schema + routes + tests |
| Registration workflow (publish→open→share→captain sign in/team/squad→submit→notify→review→approve/reject/waitlist→official teams) | ✅ | Pre-existing + new public teams, Flutter registrations tab, notifications; Flutter public screen unchanged flow tested |
| Registration statuses submitted/approved/rejected/waitlisted/withdrawn | ✅ | existing + tests |
| Prevent duplicates, validate team/player, capacity, squad limits, roster changes per lock | ✅ | existing + squad endpoint + squad lock test |
| Announcement categories, fields, creator/status/attachment/image/schedule | ✅ (URL-based attachment) | schema + composer + previews |
| Announcement workflow owner create/publish/schedule/edit/delete/pin; captain submit/edit pending; owner approve/reject/publish; viewer read + notify | ✅ | routes + tests + UI; read-time schedule visibility (no worker) |
| Notifications via existing outbox/preferences, no duplicates | ✅ for implemented events | outbox dedupe keys + tests |
| Public app page + web page: details, teams/squads, fixtures, standings, results, announcements, rules; registration requires auth | ✅ app/web (results via fixtures/standings existing, rules on web; app rules not yet rendered separately) | `public_tournament_screen.dart`, `public/tournament.html` |
| Security: verify membership, team membership, input validation, IDOR prevention, token hashes, rate limits, audit, completion lock, URL validation, privacy | ✅ | server checks in routes, tests; in-memory rate limits noted |
| Tests: 20 minimum scenarios | ✅ backend covers all 20 categories (owner create/publish/open, captain register/create/add, submit, approve/reject, duplicate, viewer public/write denial, captain submit, owner approve, published public, unauthorized members, co-organizer permissions, expired invite, squad lock, regressions) + Flutter widget tests | `tournament_collab.test.js`, `tournament_collab_test.dart`, existing suites |

---

## 10. Final verification snapshot

| Check | Result |
|---|---|
| Backend tests (`npm test`) | **98 passed, 0 failed** |
| Flutter tests (`flutter test`) | **123 passed, 0 failed** |
| Flutter analyze | No new errors/warnings from this change (pre-existing lints remain) |
| Migrations | `020_tournament_collaboration.sql` verified on local PostgreSQL 18 staging replica (backup + restore verified); remote staging/prod run still required |
| Live WhatsApp/Meta/Postgres/manual OBS checks | Not performed (no credentials/infra access used) |
