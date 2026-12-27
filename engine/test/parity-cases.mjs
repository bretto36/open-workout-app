// Every example in the format repo, plus broken files, with the answer Node gives for each.
// The app's tests run the same cases through JavaScriptCore and expect the same answers.
//   node test/parity-cases.mjs   rewrite the fixtures after changing a case or updating the format
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { validate } from 'open-workout';

const format = dirname(dirname(createRequire(import.meta.url).resolve('open-workout')));
export const fixtures = join(dirname(fileURLToPath(import.meta.url)), '../../OpenWorkoutKit/Tests/OpenWorkoutKitTests/Fixtures');

const readAll = (dir) =>
  readdirSync(join(format, 'examples', dir)).map((file) => [`${dir}/${file}`, JSON.parse(readFileSync(join(format, 'examples', dir, file), 'utf8'))]);
export const examples = Object.fromEntries(['bundles', 'logs', 'plans', 'workouts'].flatMap(readAll));

const bundle = 'bundles/hybrid-base-4wk.json';
const strength = 'workouts/strength-a.json';
const log = 'logs/strength-a-week-2.json';
const squat = (w) => w.blocks[1].steps[0];

const broken = [
  ['bundle: missing workout', bundle, (d) => { d.workouts.shift(); }],
  ['bundle: duplicate workout', bundle, (d) => { d.workouts.push(d.workouts[0]); }],
  ['bundle: newer format version', bundle, (d) => { d.formatVersion = '0.2.0'; }],
  ['bundle: unknown step in a progression', bundle, (d) => { d.plan.progressions[0].step = 'squats'; }],
  ['bundle: week beyond the plan', bundle, (d) => { d.plan.schedule[0].weeks = [1, 9]; }],
  ['bundle: sets on a rest step', bundle, (d) => { d.plan.schedule[1].adjustments = [{ step: 'recovery', set: { sets: 2 } }]; }],
  ['bundle: several errors at once', bundle, (d) => { squat(d.workouts[0]).volume = '3x8'; d.plan.durationWeeks = 0; d.extra = true; }],
  ['bundle: warning for an overlapping week', bundle, (d) => { d.plan.schedule[0].weeks = [1, 2, 3, 4]; }],
  ['workout: string volume', strength, (d) => { squat(d).volume = '3x8-10'; }],
  ['workout: unknown volume type', strength, (d) => { squat(d).volume = { type: 'miles', value: 3 }; }],
  ['workout: value with a range', strength, (d) => { squat(d).volume.value = 7; }],
  ['workout: min above max', strength, (d) => { squat(d).volume = { type: 'reps', min: 10, max: 8 }; }],
  ['workout: fraction for a percentage', strength, (d) => { squat(d).intensity = [{ type: 'percent-1rm', value: 0.8 }]; }],
  ['workout: undefined exercise', strength, (d) => { squat(d).exercise = 'nope'; }],
  ['workout: repeated step ID', strength, (d) => { squat(d).id = 'press'; }],
  ['workout: unknown property', strength, (d) => { squat(d).tempo = '3-1-1'; }],
  ['workout: ID with capitals', strength, (d) => { d.id = 'Strength A'; }],
  ['workout: title too long, counted in characters', strength, (d) => { d.title = '💪'.repeat(201); }],
  ['workout: long emoji title that fits', strength, (d) => { d.title = '💪'.repeat(200); }],
  ['workout: warning for a non-catalogue name', strength, (d) => { d.exercises['barbell-squat'] = { name: 'DB’s Squat', category: 'strength', equipment: [] }; }],
  ['workout: extensions accept anything', strength, (d) => { d.extensions = { app: { min: 5, max: 1 } }; }],
  ['log: set with no result', log, (d) => { delete d.sets[2].reps; }],
  ['log: same set twice', log, (d) => { d.sets.push({ ...d.sets[2] }); }],
  ['log: date that does not exist', log, (d) => { d.plan.startedOn = '2026-02-30'; }],
  ['log: time without an offset', log, (d) => { d.startedAt = '2026-12-21T06:30:00'; }],
  ['log: end before start', log, (d) => { d.endedAt = '2026-12-21T06:00:00+10:00'; }],
  ['log: week the entry does not cover', log, (d) => { d.plan.week = 4; }],
  ['log: round beyond the block', log, (d) => { d.sets[5].round = 4; }],
];

const context = {
  workouts: Object.entries(examples).filter(([name]) => name.startsWith('workouts/')).map(([, doc]) => doc),
  plans: [examples['plans/hybrid-base-4wk.json']],
};

const documents = [
  ...Object.entries(examples),
  ...broken.map(([name, from, change]) => {
    const doc = structuredClone(examples[from]);
    change(doc);
    return [name, doc];
  }),
  ['no format', {}], ['null', null], ['array', []], ['text', 'text'], ['inherited name as format', { format: 'constructor' }],
];

export const cases = documents.flatMap(([name, doc]) => [
  { name, text: JSON.stringify(doc), expected: validate(doc) },
  { name: `${name} (with context)`, text: JSON.stringify(doc), withContext: true, expected: validate(doc, context) },
]);
export const parity = { context: JSON.stringify(context), cases };

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  mkdirSync(fixtures, { recursive: true });
  writeFileSync(join(fixtures, 'parity.json'), `${JSON.stringify(parity, null, 1)}\n`);
  for (const [name, doc] of Object.entries(examples)) {
    writeFileSync(join(fixtures, name.replace('/', '-')), `${JSON.stringify(doc, null, 2)}\n`);
  }
  console.log(`Wrote ${cases.length} cases`);
}
