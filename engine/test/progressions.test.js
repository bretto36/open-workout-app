import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validate } from 'open-workout';
import { sessionTargets, whatProgressed } from '../src/progressions.js';
import { examples } from './parity-cases.mjs';

const startedOn = '2026-12-14';
const bundle = () => structuredClone(examples['bundles/hybrid-base-4wk.json']);
const kg = (value, basis) => ({ value, unit: 'kg', ...(basis && { basis }) });

const DAYS = { 'strength-base': 1, 'strength-deload': 1, 'intervals-base': 3, 'long-run-base': 6, 'long-run-deload': 6 };
const WORKOUTS = { strength: 'strength-a', intervals: 'intervals-a', long: 'long-run' };

function log(scheduleEntry, week, sets, extra = {}) {
  const day = new Date(Date.UTC(2026, 11, 13 + (week - 1) * 7 + DAYS[scheduleEntry])).toISOString().slice(0, 10);
  return {
    format: 'open-workout-log',
    formatVersion: '0.1.0',
    id: `${scheduleEntry}-${week}`,
    startedAt: `${day}T06:00:00+10:00`,
    completed: true,
    workout: { id: WORKOUTS[scheduleEntry.split('-')[0]], version: 1 },
    plan: { id: 'hybrid-base-4wk', version: 1, startedOn, scheduleEntry, week },
    exercises: {
      'back-squat': { name: 'Barbell Back Squat', category: 'strength' },
      'goblet-squat': { name: 'Goblet Squat', category: 'strength' },
      run: { name: 'Run', category: 'cardio' },
    },
    sets,
    ...extra,
  };
}
const squats = (reps, load = kg(60), extra = {}) =>
  reps.map((count, i) => ({ step: 'squat-work', set: i + 1, exercise: 'back-squat', reps: count, load: Array.isArray(load) ? load[i] : load, ...extra }));
const run = (distanceMetres) => [{ step: 'long-run', exercise: 'run', distanceMetres }];

function targets(logs, scheduleEntry, week, b = bundle()) {
  const result = sessionTargets({ ...b, logs, startedOn, scheduleEntry, week });
  // Whatever comes out must be allowed in a log.
  if (Object.keys(result).length > 0) {
    const doc = { ...log(scheduleEntry, week, []), targets: result };
    assert.deepEqual(validate(doc, { workouts: b.workouts, plans: [b.plan] }).errors, []);
  }
  return result;
}
const squatLoad = (logs, week = 2, b) => targets(logs, 'strength-base', week, b)['squat-work']?.intensity[0];
const progress = (change, when = 'all-sets-at-max-volume') => {
  const b = bundle();
  Object.assign(b.plan.progressions[0], { change, when });
  return b;
};

test('no logs means no changes', () => {
  assert.deepEqual(targets([], 'strength-base', 1), {});
});

test('load goes up when every set reaches the top, keeping the other targets as fallbacks', () => {
  assert.deepEqual(targets([log('strength-base', 1, squats([8, 8, 8]))], 'strength-base', 2), {
    'squat-work': { intensity: [{ type: 'load', value: 62.5, unit: 'kg' }, { type: 'rir', value: 2 }, { type: 'rpe', value: 8 }] },
  });
});

test('load stays when a set falls short, fails or is missing', () => {
  for (const reps of [[8, 8, 7], [8, 8, 0], [8, 8]]) assert.equal(squatLoad([log('strength-base', 1, squats(reps))]), undefined);
});

test('load builds on the lowest load used', () => {
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8], [kg(65), kg(60), kg(62.5)]))]).value, 62.5);
});

test('load builds on what was lifted last, not on the earlier target', () => {
  const logs = [log('strength-base', 1, squats([8, 8, 8])), log('strength-base', 2, squats([8, 8, 8], kg(70)))];
  assert.equal(squatLoad(logs, 3).value, 72.5);
  logs[1] = log('strength-base', 2, squats([7, 6, 6], kg(62.5)));
  assert.equal(squatLoad(logs, 3), undefined);
});

test('logs are put in date order', () => {
  const logs = [log('strength-base', 2, squats([8, 8, 8], kg(62.5))), log('strength-base', 1, squats([8, 8, 8]))];
  assert.equal(squatLoad(logs, 3).value, 65);
});

test('substitutes, warm-ups and extra work do not count', () => {
  const swapped = log('strength-base', 1, squats([8, 8, 8], kg(60), { exercise: 'goblet-squat' }));
  assert.equal(squatLoad([swapped]), undefined);
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8], kg(60), { warmup: true }))]), undefined);
  const extra = log('strength-base', 1, [...squats([8, 8, 8]), { exercise: 'back-squat', reps: 3, load: kg(40) }]);
  assert.equal(squatLoad([extra]).value, 62.5);
});

test('an increase still stands after a week with a substitute', () => {
  const logs = [log('strength-base', 1, squats([8, 8, 8])), log('strength-base', 2, squats([8, 8, 8], kg(20), { exercise: 'goblet-squat' }))];
  assert.equal(squatLoad(logs, 3).value, 62.5);
});

test('other runs, plans and versions are ignored', () => {
  for (const change of [{ startedOn: '2026-11-01' }, { version: 2 }, { id: 'other' }]) {
    const other = log('strength-base', 1, squats([8, 8, 8]));
    Object.assign(other.plan, change);
    assert.equal(squatLoad([other]), undefined);
  }
});

test('a deload keeps its own targets and never changes later ones', () => {
  const logs = [log('strength-base', 1, squats([8, 8, 8]))];
  assert.deepEqual(targets(logs, 'strength-deload', 4)['squat-work'], { sets: 2, intensity: [{ type: 'rir', value: 4 }] });

  const b = bundle();
  b.plan.durationWeeks = 5;
  b.plan.schedule[0].weeks = [1, 2, 3, 5];
  assert.equal(squatLoad([...logs, log('strength-deload', 4, squats([8, 8], kg(40)))], 5, b).value, 62.5);
});

test('progressions of other fields still apply in an adjusted session', () => {
  const b = progress({ type: 'volume', add: 1 }, 'session-completed');
  const result = targets([log('strength-base', 1, squats([6, 6, 6]))], 'strength-deload', 4, b)['squat-work'];
  assert.deepEqual(result.volume, { type: 'reps', min: 7, max: 9 });
  assert.equal(result.sets, 2);
});

test('targets recorded in the log decide whether the maximum was reached', () => {
  const asked = { targets: { 'squat-work': { sets: 2, volume: { type: 'reps', value: 5 } } } };
  assert.equal(squatLoad([log('strength-base', 1, squats([5, 5]), asked)]).value, 62.5);
  asked.targets['squat-work'].sets = 4;
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8]), asked)]), undefined);
});

test('every round counts, and each side must reach the maximum', () => {
  const b = bundle();
  b.plan.progressions = [{ workout: 'strength', step: 'row', when: 'all-sets-at-max-volume', change: { type: 'load', add: 2, unit: 'kg' } }];
  const row = (round, side, reps = 12) => ({ step: 'row', round, side, exercise: 'one-arm-dumbbell-row', reps, load: kg(20, 'per-implement') });
  const result = (sets) => targets([log('strength-base', 1, sets)], 'strength-base', 2, b).row?.intensity[0];
  assert.deepEqual(result([row(1, 'each'), row(2, 'each'), row(3, 'each')]), { type: 'load', value: 22, unit: 'kg', basis: 'per-implement' });
  assert.ok(result([row(1, 'each'), row(2, 'each'), row(3, 'left'), row(3, 'right')]));
  assert.equal(result([row(1, 'each'), row(2, 'each')]), undefined);
  assert.equal(result([row(1, 'each'), row(2, 'each'), row(3, 'left')]), undefined);
  assert.equal(result([row(1, 'each'), row(2, 'each'), row(3, 'left'), row(3, 'right', 11)]), undefined);
});

test('volume builds once per completed week, and only for past weeks', () => {
  const logs = [log('long-run-base', 1, run(6000)), log('long-run-base', 2, run(6500))];
  const distance = (all, week) => targets(all, 'long-run-base', week)['long-run']?.volume.value;
  assert.equal(distance(logs, 1), undefined);
  assert.equal(distance(logs, 2), 6500);
  assert.equal(distance(logs, 3), 7000);
  assert.equal(distance([logs[0], { ...logs[0], id: 'again' }], 2), 6500);
  assert.equal(distance([{ ...logs[0], completed: false }], 2), undefined);
  assert.deepEqual(targets(logs, 'long-run-deload', 4)['long-run'].volume, { type: 'distance', value: 5000 });
});

test('sets build up, and a volume increase raises the bar for the next one', () => {
  const logs = [log('strength-base', 1, squats([8, 8, 8])), log('strength-base', 2, squats([8, 8, 8]))];
  assert.equal(targets(logs, 'strength-base', 3, progress({ type: 'sets', add: 1 }, 'session-completed'))['squat-work'].sets, 5);

  const byVolume = progress({ type: 'volume', add: 1 });
  logs[1].targets = { 'squat-work': { volume: { type: 'reps', min: 7, max: 9 } } };
  assert.deepEqual(targets(logs, 'strength-base', 3, byVolume)['squat-work'].volume, { type: 'reps', min: 7, max: 9 });
});

test('reps stay whole when a plan adds half a rep', () => {
  const b = progress({ type: 'volume', add: 0.5 }, 'session-completed');
  const logs = [log('strength-base', 1, squats([6, 6, 6]))];
  assert.deepEqual(targets(logs, 'strength-base', 2, b)['squat-work'].volume, { type: 'reps', min: 6, max: 8 });
});

test('barbell loads round to plates, but small progressions survive', () => {
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8], kg(61)))]).value, 62.5);
  const small = progress({ type: 'load', add: 1, unit: 'kg' });
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8], kg(60)))], 2, small).value, 61);
});

test('loads stay in the unit the person used', () => {
  const lb = { value: 135, unit: 'lb' };
  assert.deepEqual(squatLoad([log('strength-base', 1, squats([8, 8, 8], lb))]), { type: 'load', value: 140, unit: 'lb' });
  // 130 lb is lighter than 60 kg.
  const mixed = [kg(60), { value: 130, unit: 'lb' }, kg(60)];
  assert.deepEqual(squatLoad([log('strength-base', 1, squats([8, 8, 8], mixed))]), { type: 'load', value: 135, unit: 'lb' });
});

test('no load target without a usable load', () => {
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8]).map(({ load, ...set }) => set))]), undefined);
  assert.equal(squatLoad([log('strength-base', 1, squats([8, 8, 8], kg(10, 'added')))]), undefined);
});

test('reports what a finished session changed', () => {
  const done = log('strength-base', 1, squats([8, 8, 8]));
  const report = (logs, finished) => whatProgressed({ ...bundle(), logs, log: finished });
  assert.deepEqual(report([], done).map(({ step, exercise, targets: t }) => [step, exercise, t.intensity[0].value]), [['squat-work', 'back-squat', 62.5]]);
  assert.deepEqual(report([done], done), report([], done));
  assert.deepEqual(report([], log('strength-base', 1, squats([8, 8, 7]))), []);
  assert.deepEqual(report([], log('strength-base', 3, squats([8, 8, 8]))), [], 'only the deload is left');
  assert.equal(report([], log('long-run-base', 1, run(6000)))[0].targets.volume.value, 6500);
});
