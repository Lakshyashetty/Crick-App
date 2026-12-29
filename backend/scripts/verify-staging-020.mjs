#!/usr/bin/env node
/**
 * Staging verification for migration 020_tournament_collaboration.sql.
 *
 * Usage (from backend/):
 *   DATABASE_URL=... PGSSL=0 node scripts/verify-staging-020.mjs [--deep-verify]
 *
 * Env:
 *   DATABASE_URL  staging PostgreSQL connection string (required)
 *   PGSSL         0 to disable SSL (local staging); defaults to same rule as db.js
 *   PG_BIN        folder containing pg_dump (optional; defaults to PATH)
 *   BACKUP_DIR    where the pre-migration pg_dump is written (default: backend/backups)
 *
 * What it does:
 *   1. Preflight: checks schema_migrations/tournaments exist and whether 020 is applied.
 *   2. Takes a custom-format pg_dump (only when 020 is not yet applied) and verifies it exists.
 *   3. Applies pending migrations through the real runner (ledger + advisory lock).
 *   4. Verifies ledger checksum, tables/column, owner membership backfill, idempotent rerun.
 *   5. --deep-verify: verifies the advisory lock blocks a concurrent holder and that a
 *      tampered checksum is rejected by the runner (restores the real checksum afterwards).
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, statSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const __dirname = dirname(fileURLToPath(import.meta.url));
const backendDir = join(__dirname, '..');
const migrationsDir = join(backendDir, 'migrations');
const MIGRATION_FILE = '020_tournament_collaboration.sql';
const MIGRATION_LOCK_KEY = 74319021;

const databaseUrl = process.env.DATABASE_URL;
if (!databaseUrl) {
  console.error('[verify-020] DATABASE_URL is required');
  process.exit(2);
}
const useSsl = String(process.env.PGSSL ?? '1') !== '0';
const ssl = useSsl ? { rejectUnauthorized: false } : false;
const deepVerify = process.argv.includes('--deep-verify');

function fail(message) {
  console.error(`[verify-020] FAIL: ${message}`);
  process.exitCode = 1;
  throw new Error(message);
}

function log(message) {
  console.log(`[verify-020] ${message}`);
}

function sha256(text) {
  return createHash('sha256').update(text).digest('hex');
}

const pool = new pg.Pool({ connectionString: databaseUrl, ssl });
const quietLog = { log() {}, warn() {}, error() {} };
let dbModule = null;

async function runMigrationsViaRunner() {
  if (!dbModule) dbModule = await import('../src/db.js');
  await dbModule.runMigrations({ log: quietLog });
}

async function relationExists(name) {
  const { rows } = await pool.query('SELECT to_regclass($1) AS reg', [`public.${name}`]);
  return Boolean(rows[0]?.reg);
}

async function columnExists(table, column) {
  const { rows } = await pool.query(
    `SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = $1 AND column_name = $2`,
    [table, column],
  );
  return rows.length > 0;
}

async function main() {
  const sql = readFileSync(join(migrationsDir, MIGRATION_FILE), 'utf8');
  const expectedChecksum = sha256(sql);

  log(`target database verified (ssl=${useSsl ? 'on' : 'off'})`);

  for (const required of ['schema_migrations', 'tournaments']) {
    if (!(await relationExists(required))) {
      fail(`preflight: required relation public.${required} is missing — is this a migrated stage DB?`);
    }
  }

  const before = await pool.query(
    'SELECT filename, checksum FROM schema_migrations ORDER BY filename',
  );
  const alreadyApplied = before.rows.some((r) => r.filename === MIGRATION_FILE);
  const preMigrationCount = before.rows.length;
  log(`preflight: ledger rows=${preMigrationCount}, 020 applied=${alreadyApplied}`);

  const legacyCounts = await pool.query(
    `SELECT COUNT(*)::int AS tournaments,
            COUNT(*) FILTER (WHERE COALESCE(owner_user_id, created_by) IS NOT NULL)::int AS with_owner
       FROM tournaments`,
  );
  log(`preflight: tournaments=${legacyCounts.rows[0].tournaments}, with owner/created_by=${legacyCounts.rows[0].with_owner}`);

  if (!alreadyApplied) {
    const backupDir = process.env.BACKUP_DIR || join(backendDir, 'backups');
    mkdirSync(backupDir, { recursive: true });
    const stamp = new Date().toISOString().replace(/[:.]/g, '-');
    const backupPath = join(backupDir, `actiscore-staging-pre-020-${stamp}.dump`);
    const pgDump = process.env.PG_BIN ? join(process.env.PG_BIN, 'pg_dump') : 'pg_dump';
    const dumpArgs = [
      '--format=custom',
      '--no-owner',
      '--file',
      backupPath,
      databaseUrl,
    ];
    log('backup: running pg_dump');
    const dumped = spawnSync(pgDump, dumpArgs, {
      encoding: 'utf8',
      env: { ...process.env, PGSSL: process.env.PGSSL ?? '0' },
    });
    if (dumped.error) fail(`pg_dump could not start: ${dumped.error.message}`);
    if (dumped.status !== 0) fail(`pg_dump failed: ${(dumped.stderr || '').trim().slice(0, 500)}`);
    if (!existsSync(backupPath) || statSync(backupPath).size <= 0) {
      fail('backup file is missing or empty');
    }
    log(`backup: verified ${backupPath} (${statSync(backupPath).size} bytes)`);

    const db = await import('../src/db.js');
    dbModule = db;
    await runMigrationsViaRunner();
    log('migration: runMigrations completed');
  } else {
    log('migration: 020 already present; skipping pg_dump/apply (verification only)');
  }

  // Ledger verification.
  const ledger = await pool.query(
    'SELECT filename, checksum, applied_at FROM schema_migrations WHERE filename = $1',
    [MIGRATION_FILE],
  );
  if (ledger.rowCount !== 1) fail('ledger row for 020 is missing');
  if (ledger.rows[0].checksum !== expectedChecksum) {
    fail('ledger checksum does not match current 020 file');
  }
  log(`ledger: ${MIGRATION_FILE} present with matching checksum ${expectedChecksum.slice(0, 12)}…`);

  // Schema verification.
  for (const table of [
    'tournament_members',
    'tournament_permissions',
    'tournament_invitations',
    'tournament_announcements',
    'announcement_approvals',
  ]) {
    if (!(await relationExists(table))) fail(`missing table ${table}`);
  }
  if (!(await columnExists('tournaments', 'squad_lock_at'))) {
    fail('missing column tournaments.squad_lock_at');
  }
  log('schema: 5 collaboration tables + tournaments.squad_lock_at present');

  // Owner membership backfill verification.
  const backfill = await pool.query(`
    SELECT COUNT(*)::int AS missing
      FROM tournaments t
     WHERE COALESCE(t.owner_user_id, t.created_by) IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM tournament_members m
          WHERE m.tournament_id = t.id
            AND m.user_id = COALESCE(t.owner_user_id, t.created_by)
            AND m.role = 'owner'
            AND m.status = 'active'
       )
  `);
  if (Number(backfill.rows[0].missing) !== 0) {
    fail(`owner membership backfill incomplete: ${backfill.rows[0].missing} tournament(s) missing owner member`);
  }
  const ownerRows = await pool.query(
    `SELECT COUNT(*)::int AS n FROM tournament_members WHERE role = 'owner' AND status = 'active'`,
  );
  log(`backfill: every owned tournament has an active owner member (owner members=${ownerRows.rows[0].n})`);

  // Idempotent rerun verification: applied_at must not move and ledger row count must stay stable.
  const beforeRerun = await pool.query(
    'SELECT COUNT(*)::int AS n, MAX(applied_at) FILTER (WHERE filename = $1) AS applied_at FROM schema_migrations',
    [MIGRATION_FILE],
  );
  {
    await runMigrationsViaRunner();
  }
  const afterRerun = await pool.query(
    'SELECT COUNT(*)::int AS n, MAX(applied_at) FILTER (WHERE filename = $1) AS applied_at FROM schema_migrations',
    [MIGRATION_FILE],
  );
  if (
    beforeRerun.rows[0].n !== afterRerun.rows[0].n ||
    String(beforeRerun.rows[0].applied_at) !== String(afterRerun.rows[0].applied_at)
  ) {
    fail('rerunning runMigrations changed the ledger (not idempotent)');
  }
  log('idempotency: second runMigrations was a no-op');

  // Advisory lock verification (same key the runner uses).
  if (deepVerify) {
    const lockProbe = async () => {
      const clientA = new pg.Client({ connectionString: databaseUrl, ssl });
      const clientB = new pg.Client({ connectionString: databaseUrl, ssl });
      await clientA.connect();
      await clientB.connect();
      try {
        await clientA.query('BEGIN');
        await clientA.query('SELECT pg_advisory_xact_lock($1)', [MIGRATION_LOCK_KEY]);
        await clientB.query('BEGIN');
        await clientB.query("SET LOCAL lock_timeout = '400ms'");
        let blocked = false;
        try {
          await clientB.query('SELECT pg_advisory_xact_lock($1)', [MIGRATION_LOCK_KEY]);
        } catch (err) {
          blocked = err.code === '55P03' || /lock timeout/i.test(String(err.message));
        }
        await clientB.query('ROLLBACK').catch(() => {});
        await clientA.query('ROLLBACK').catch(() => {});
        return blocked;
      } finally {
        await clientA.end().catch(() => {});
        await clientB.end().catch(() => {});
      }
    };
    if (!(await lockProbe())) {
      fail('advisory lock did not block a concurrent holder');
    }
    log(`advisory lock: key ${MIGRATION_LOCK_KEY} serialized a concurrent transaction holder`);

    // Checksum tamper verification: the runner must reject a changed checksum for 020.
    try {
      await pool.query('UPDATE schema_migrations SET checksum = $1 WHERE filename = $2', [
        '0'.repeat(64),
        MIGRATION_FILE,
      ]);
      let rejected = false;
      try {
        await runMigrationsViaRunner();
      } catch (err) {
        rejected = /checksum mismatch/i.test(String(err?.message || ''));
      }
      if (!rejected) fail('runner accepted a mismatched checksum for 020');
      log('checksum guard: tampered 020 checksum was rejected by runMigrations');
    } finally {
      await pool.query('UPDATE schema_migrations SET checksum = $1 WHERE filename = $2', [
        expectedChecksum,
        MIGRATION_FILE,
      ]);
    }
    const restored = await pool.query(
      'SELECT checksum FROM schema_migrations WHERE filename = $1',
      [MIGRATION_FILE],
    );
    if (restored.rows[0]?.checksum !== expectedChecksum) {
      fail('failed to restore the original checksum after guard verification');
    }
  }

  log('RESULT: PASS');
}

try {
  await main();
} catch (err) {
  if (!process.exitCode) {
    console.error(`[verify-020] ERROR: ${err?.message || err}`);
    process.exitCode = 1;
  }
} finally {
  await dbModule?.pool.end().catch(() => {});
  await pool.end().catch(() => {});
}
