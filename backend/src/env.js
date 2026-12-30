import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * Minimal .env loader. It only fills variables that are NOT already set, so a
 * hosting platform (Render, Railway, Fly…) always wins over the local file.
 */
const envPath = join(dirname(fileURLToPath(import.meta.url)), '..', '.env');

if (existsSync(envPath)) {
  // Strip a UTF-8 BOM (some Windows editors add one) so the first key still parses.
  const contents = readFileSync(envPath, 'utf8').replace(/^\uFEFF/, '');
  for (const rawLine of contents.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const match = line.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/);
    if (!match) continue;
    if (process.env[match[1]] !== undefined) continue;
    process.env[match[1]] = match[2].replace(/^["']|["']$/g, '');
  }
}
