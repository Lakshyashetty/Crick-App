import { randomInt } from 'node:crypto';
import { ApiError, validateString } from './http.js';

/** Phone sign-ups get a stand-in address until the player adds a real one. */
const PLACEHOLDER_EMAIL = /@phone\.actiscore\.local$/i;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@.]{2,}$/;
const USERNAME = /^[a-z0-9_]{3,24}$/;
/** Handles issued before the player has told us their name. */
const DEFAULT_USERNAME = /^user_([0-9a-f]{6}|\d{1,6}_[0-9a-f]{4})$/;

export const isPlaceholderEmail = (email) => !email || PLACEHOLDER_EMAIL.test(String(email));
export const isDefaultUsername = (username) => !username || DEFAULT_USERNAME.test(String(username));
export const isValidUsername = (username) => USERNAME.test(username);

export const usernameTaken = (suggestion = null) =>
  ApiError.conflict(
    'USERNAME_TAKEN',
    'This username is already taken. Please choose a different one.',
    { field: 'username', suggestion },
  );

export const emailTaken = () =>
  ApiError.conflict(
    'EMAIL_TAKEN',
    'This email is already linked to another account. Please use a different one.',
    { field: 'email' },
  );

export function validateEmail(value) {
  const email = validateString(value, 'email', { min: 5, max: 200 }).toLowerCase();
  if (!EMAIL.test(email) || isPlaceholderEmail(email)) {
    throw ApiError.validation('Enter a valid email address', { field: 'email' });
  }
  return email;
}

/** A free handle made from the player's name and a random number. */
export async function suggestUsername(store, seed, pick = randomInt) {
  const base =
    String(seed || '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '_')
      .replace(/_\d+$/, '')
      .replace(/^_+|_+$/g, '')
      .slice(0, 17)
      .replace(/_+$/, '') || 'player';
  for (let i = 0; i < 12; i += 1) {
    // Widen the range once the short numbers keep colliding.
    const number = i < 6 ? pick(1000, 10_000) : pick(100_000, 1_000_000);
    const candidate = `${base}_${number}`;
    if (!(await store.findUserByUsername(candidate))) return candidate;
  }
  return null;
}

/** Two people can pass the "is it free" check together; the index decides. */
export function rethrowIdentityConflict(err) {
  if (err?.code === '23505') {
    const where = `${err.constraint || ''} ${err.detail || ''}`;
    if (/username/i.test(where)) throw usernameTaken();
    if (/email/i.test(where)) throw emailTaken();
  }
  throw err;
}
