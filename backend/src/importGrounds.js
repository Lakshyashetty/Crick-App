/**
 * Fills the ground list from OpenStreetMap, a few cities at a time:
 *
 *   node src/importGrounds.js Mumbai Thane "Navi Mumbai"
 *
 * Run it once per city, not on a schedule: it uses the free public Overpass
 * server. Running it again only adds grounds that are new. The data is
 * (c) OpenStreetMap contributors (ODbL), which the ground picker shows.
 */
import { pathToFileURL } from 'node:url';
import { cityKey, groundKey, groundRow } from './v1/grounds.js';

const OVERPASS_URL = process.env.OVERPASS_URL || 'https://overpass-api.de/api/interpreter';
const RADIUS_M = 25_000;

/** City centres: [lat, lng]. Names match the app's city list. */
export const CITIES = {
  Ahmedabad: [23.0225, 72.5714], Surat: [21.1702, 72.8311], Vadodara: [22.3072, 73.1812],
  Rajkot: [22.3039, 70.8022], Bhavnagar: [21.7645, 72.1519], Jamnagar: [22.4707, 70.0577],
  Junagadh: [21.5222, 70.4579], Gandhidham: [23.0753, 70.1337], Nadiad: [22.6916, 72.8634],
  Gandhinagar: [23.2156, 72.6369], Anand: [22.5645, 72.9289], Morbi: [22.8173, 70.8377],
  Surendranagar: [22.7277, 71.6480], Mumbai: [19.0760, 72.8777], Pune: [18.5204, 73.8567],
  Thane: [19.2183, 72.9781], 'Navi Mumbai': [19.0330, 73.0297], Nagpur: [21.1458, 79.0882],
  Nashik: [19.9975, 73.7898], Aurangabad: [19.8762, 75.3433], Delhi: [28.6139, 77.2090],
  Gurugram: [28.4595, 77.0266], Noida: [28.5355, 77.3910], Faridabad: [28.4089, 77.3178],
  Bengaluru: [12.9716, 77.5946], Mysuru: [12.2958, 76.6394], Mangaluru: [12.9141, 74.8560],
  Hubballi: [15.3647, 75.1240], Chennai: [13.0827, 80.2707], Coimbatore: [11.0168, 76.9558],
  Madurai: [9.9252, 78.1198], Hyderabad: [17.3850, 78.4867], Warangal: [17.9689, 79.5941],
  Vijayawada: [16.5062, 80.6480], Visakhapatnam: [17.6868, 83.2185], Kolkata: [22.5726, 88.3639],
  Howrah: [22.5958, 88.2636], Siliguri: [26.7271, 88.3953], Jaipur: [26.9124, 75.7873],
  Jodhpur: [26.2389, 73.0243], Udaipur: [24.5854, 73.7125], Kota: [25.2138, 75.8648],
  Lucknow: [26.8467, 80.9462], Kanpur: [26.4499, 80.3319], Varanasi: [25.3176, 82.9739],
  Agra: [27.1767, 78.0081], Indore: [22.7196, 75.8577], Bhopal: [23.2599, 77.4126],
  Gwalior: [26.2183, 78.1828], Chandigarh: [30.7333, 76.7794], Ludhiana: [30.9010, 75.8573],
  Amritsar: [31.6340, 74.8723], Jalandhar: [31.3260, 75.5762], Dehradun: [30.3165, 78.0322],
  Haridwar: [29.9457, 78.1642], Patna: [25.5941, 85.1376], Ranchi: [23.3441, 85.3096],
  Raipur: [21.2514, 81.6296], Bhubaneswar: [20.2961, 85.8245], Cuttack: [20.4625, 85.8830],
  Guwahati: [26.1445, 91.7362], Thiruvananthapuram: [8.5241, 76.9366], Kochi: [9.9312, 76.2673],
  Kozhikode: [11.2588, 75.7804], Thrissur: [10.5276, 76.2144], Goa: [15.4909, 73.8278],
};

const GENERIC = new Set(['ground', 'cricket', 'cricket ground', 'cricket pitch', 'play ground', 'playground', 'stadium', 'turf', 'maidan', 'open ground', 'sports ground']);
const OTHER_SPORT = /tennis|football|soccer|basket|badminton|skating|swimming|volley|hockey|kabaddi|golf|squash|karting/i;
const PITCH = { artificial_turf: 'Astroturf', concrete: 'Cement', grass: 'Turf' };

export function overpassQuery([lat, lng]) {
  const near = `(around:${RADIUS_M},${lat},${lng})`;
  return `[out:json][timeout:60];(
nwr${near}[sport~"cricket"][name];
nwr${near}[leisure~"^(pitch|stadium|sports_centre|recreation_ground)$"][name~"cricket|turf|maidan|gymkhana|ground|stadium",i];
);out center tags;`;
}

function nearestCity(lat, lng) {
  let best = null;
  for (const [city, [cLat, cLng]] of Object.entries(CITIES)) {
    const d = (lat - cLat) ** 2 + ((lng - cLng) * Math.cos((lat * Math.PI) / 180)) ** 2;
    if (!best || d < best.d) best = { city, d };
  }
  return best.city;
}

/** OpenStreetMap elements to ground rows: named, cricket, each one once. */
export function toGrounds(elements, timestamp = Date.now()) {
  const rows = new Map();
  for (const el of elements || []) {
    const tags = el.tags || {};
    const name = String(tags['name:en'] || tags.name || '').replace(/\s+/g, ' ').trim();
    const lat = el.lat ?? el.center?.lat;
    const lng = el.lon ?? el.center?.lon;
    const key = groundKey(name);
    if (lat == null || lng == null || name.length < 3 || name.length > 80 || !key || GENERIC.has(key)) continue;
    const sport = String(tags.sport || '');
    const cricket = /cricket/i.test(sport);
    if (!cricket && ((sport && !/multi/i.test(sport)) || OTHER_SPORT.test(name))) continue;
    const row = groundRow({
      name, city: nearestCity(lat, lng), pitch: PITCH[tags.surface] || '', source: 'osm', lat, lng, timestamp,
    });
    const id = `${row.city_key}|${row.name_key}`;
    if (!rows.has(id)) rows.set(id, row);
  }
  return [...rows.values()];
}

async function fetchCity(centre) {
  for (let attempt = 1; ; attempt += 1) {
    const res = await fetch(OVERPASS_URL, {
      method: 'POST',
      headers: {
        'content-type': 'application/x-www-form-urlencoded',
        'user-agent': `ActiScore-ground-import/1.0 (${process.env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com'})`,
      },
      body: new URLSearchParams({ data: overpassQuery(centre) }),
      signal: AbortSignal.timeout(90_000),
    }).catch((error) => ({ ok: false, status: error.name === 'TimeoutError' ? 'timeout' : 'no connection' }));
    if (res.ok) return (await res.json()).elements || [];
    if (attempt === 3) throw new Error(`OpenStreetMap server did not answer (${res.status}). Try again in a few minutes.`);
    await new Promise((resolve) => setTimeout(resolve, attempt * Number(process.env.OVERPASS_RETRY_MS || 15_000)));
  }
}

async function main(names) {
  const known = new Map(Object.keys(CITIES).map((city) => [cityKey(city), city]));
  const cities = names.map((name) => known.get(cityKey(name)));
  const unknown = names.filter((_, i) => !cities[i]);
  if (!names.length || unknown.length) {
    console.log(unknown.length ? `City not in the list: ${unknown.join(', ')}` : 'Write at least one city, e.g. node src/importGrounds.js Mumbai');
    console.log(`Cities: ${Object.keys(CITIES).join(', ')}`);
    process.exitCode = 1;
    return;
  }
  const { pool } = await import('./db.js');
  const { createPgStore } = await import('./v1/store.js');
  const store = createPgStore();
  try {
    for (const [i, city] of cities.entries()) {
      if (i) await new Promise((resolve) => setTimeout(resolve, 3000));
      const grounds = toGrounds(await fetchCity(CITIES[city]));
      let added = 0;
      for (const ground of grounds) if (await store.insertGround(ground)) added += 1;
      console.log(`${city}: ${grounds.length} grounds found in and around the city, ${added} new`);
    }
  } catch (error) {
    console.error(error.code === '42P01' ? 'Run "npm start" once first: it creates the grounds table.' : error.message);
    process.exitCode = 1;
  } finally {
    await pool.end();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main(process.argv.slice(2));
}
