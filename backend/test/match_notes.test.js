import test from 'node:test';
import assert from 'node:assert/strict';
import { buildMatchNotes } from '../src/match_notes.js';

const teams = [{ id: 'a', name: 'Tigers' }, { id: 'b', name: 'Lions' }];
const first = { id: 'i1', number: 1, batting_team_id: 'a' };
const second = { id: 'i2', number: 2, batting_team_id: 'b' };
const text = (match, innings) =>
  buildMatchNotes({ match: { created_at: 1, updated_at: 2, teams, ...match }, innings, eventsByInnings: {} })
    .groups.flatMap((group) => group.lines)
    .join('\n');

test('a live match is never described as ended', () => {
  const notes = text({ status: 'live' }, [first]);
  assert.match(notes, /Match started at/);
  assert.match(notes, /Score: Tigers - 0\/0 in 0\.0 overs/);
  assert.doesNotMatch(notes, /ended|Break|Final/);
  const chase = text({ status: 'live' }, [first, second]);
  assert.match(chase, /Innings Break: Tigers/);
  assert.doesNotMatch(chase, /ended|Final/);
});

test('a completed match has its final score, end time and result', () => {
  const notes = text({ status: 'completed', completed_at: 3, result_text: 'Lions won' }, [first, second]);
  assert.match(notes, /Final score: Lions/);
  assert.match(notes, /Match ended at/);
  assert.match(notes, /Lions won/);
});
