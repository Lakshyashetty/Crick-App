import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute, parseLimit, validateString } from './http.js';

/** "New Delhi" and "Delhi" share one list. */
export function cityKey(city) {
  const key = String(city || '').trim().toLowerCase().replace(/\s+/g, ' ');
  return key === 'new delhi' ? 'delhi' : key;
}

/** Same key for "Sec 9", "Sector-9" and "sector 09", so a ground is listed once. */
export function groundKey(name) {
  return String(name || '')
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ')
    .replace(/(^| )sec(?:tor)?(?= |\d|$)/g, '$1sector')
    .replace(/sector(?=\d)/g, 'sector ')
    .replace(/(^| )0+(?=\d)/g, '$1')
    .trim();
}

export function groundRow({ name, city, pitch = '', source = 'user', lat = null, lng = null, createdBy = null, timestamp }) {
  return {
    id: `gr_${randomBytes(8).toString('hex')}`,
    name,
    name_key: groundKey(name),
    city,
    city_key: cityKey(city),
    pitch,
    source,
    lat,
    lng,
    created_by: createdBy,
    created_at: timestamp,
  };
}

const publicGround = (row) => ({
  id: row.id,
  name: row.name,
  city: row.city,
  pitch: row.pitch || '',
  matches: Number(row.match_count || 0),
});

export function registerGroundRoutes(router, { store, requireAuth, audit, now }) {
  const addLimiter = rateLimit({
    windowMs: 60 * 60_000,
    limit: 30,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many new grounds. Please try again later.')),
  });

  router.get(
    '/grounds',
    asyncRoute(async (req, res) => {
      const rows = await store.searchGrounds({
        cityKey: cityKey(String(req.query.city || '').slice(0, 80)),
        words: groundKey(String(req.query.q || '').slice(0, 80)).split(' ').filter(Boolean).slice(0, 8),
        limit: parseLimit(req.query.limit, { fallback: 60, max: 100 }),
      });
      res.json({ items: rows.map(publicGround) });
    }),
  );

  router.post(
    '/grounds',
    requireAuth,
    addLimiter,
    asyncRoute(async (req, res) => {
      const name = validateString(req.body?.name, 'name', { min: 3, max: 80 }).replace(/\s+/g, ' ');
      const city = validateString(req.body?.city, 'city', { min: 2, max: 80 });
      // Everyone sees this list, so no phone numbers or links.
      if (!groundKey(name) || /\d{7,}/.test(name.replace(/[\s-]/g, '')) || /https?:|www\.|@/i.test(name)) {
        throw ApiError.validation('Enter only the name of the ground', { field: 'name' });
      }
      const row = groundRow({ name, city, createdBy: req.user.sub, timestamp: now() });
      const added = await store.insertGround(row);
      if (added) await audit(req, 'ground.added', 'ground', added.id, { city });
      const ground = added || (await store.findGround(row.city_key, row.name_key));
      res.status(added ? 201 : 200).json({ ground: publicGround(ground) });
    }),
  );
}
