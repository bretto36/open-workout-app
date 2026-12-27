// Works out the targets for a planned session from the plan and the logs of one run of it.
// Follows "Applying progressions from logs" in the Open Workout README.

const LB_PER_KG = 1 / 0.45359237;
const RESULT_FIELD = { reps: 'reps', duration: 'durationSeconds', distance: 'distanceMetres', calories: 'calories' };
const BARS = ['barbell', 'trap-bar', 'ez-bar', 'smith-machine'];
// Smallest jumps, largest first. The first is what most gyms have; the rest are for plans that ask for less.
const PLATE_JUMPS = { kg: [2.5, 1.25, 1, 0.5, 0.25], lb: [5, 2.5, 1, 0.5] };

const tidy = (number) => Math.round(number * 100) / 100;

export function convertLoad(value, from, to) {
  if (from === to) return value;
  return from === 'kg' ? value * LB_PER_KG : value / LB_PER_KG;
}

/**
 * The targets for one planned session, holding only what differs from the workout.
 *
 * @param {object} input
 * @param {object} input.plan
 * @param {object[]} input.workouts the workouts the plan refers to
 * @param {object[]} input.logs finished logs. Logs from other plans or runs are ignored.
 * @param {string} input.startedOn identifies the run of the plan
 * @param {string} input.scheduleEntry
 * @param {number} input.week
 * @returns {Record<string, object>} step targets keyed by step ID, ready for a log's `targets`
 */
export function sessionTargets({ plan, workouts, logs, startedOn, scheduleEntry, week }) {
  const entry = plan.schedule.find(({ id }) => id === scheduleEntry);
  if (!entry) throw new Error(`"${scheduleEntry}" is not in the plan`);
  const workout = findWorkout(plan, workouts, entry.workout);
  const history = runLogs(plan, logs, startedOn);

  const targets = {};
  for (const stepId of new Set((plan.progressions ?? []).filter((p) => p.workout === entry.workout).map((p) => p.step))) {
    const progressed = progressStep({ plan, workout, workoutKey: entry.workout, stepId, history, week });
    if (Object.keys(progressed).length > 0) targets[stepId] = progressed;
  }
  // An adjustment wins over a progression of the same field.
  for (const { step, set } of entry.adjustments ?? []) targets[step] = { ...targets[step], ...set };
  return targets;
}

/**
 * What a just-finished log changes about the next time its workout is scheduled.
 *
 * @param {object} input as for sessionTargets, but with the finished `log` in place of a session.
 * `logs` may or may not already include it.
 * @returns {{ step: string, exercise: string, targets: object }[]}
 */
export function whatProgressed({ plan, workouts, logs, log }) {
  if (!log.plan) return [];
  const { startedOn } = log.plan;
  const current = plan.schedule.find(({ id }) => id === log.plan.scheduleEntry);
  const before = logs.filter(({ id }) => id !== log.id);

  const steps = findSteps(findWorkout(plan, workouts, current.workout));
  const position = (entry, week) => week * 7 + entry.day;
  const found = [];
  for (const progression of plan.progressions ?? []) {
    if (progression.workout !== current.workout || found.some(({ step }) => step === progression.step)) continue;
    // Look past deloads, whose own targets hide what was earned.
    const next = plan.schedule
      .filter((entry) => entry.workout === current.workout && !adjusts(entry, progression.step))
      .flatMap((entry) => entry.weeks.map((week) => ({ entry, week })))
      .filter(({ entry, week }) => position(entry, week) > position(current, log.plan.week))
      .sort((a, b) => position(a.entry, a.week) - position(b.entry, b.week))[0];
    if (!next) continue;

    const session = { plan, workouts, startedOn, scheduleEntry: next.entry.id, week: next.week };
    const old = sessionTargets({ ...session, logs: before })[progression.step];
    const targets = sessionTargets({ ...session, logs: [...before, log] })[progression.step];
    if (targets && JSON.stringify(old) !== JSON.stringify(targets)) {
      found.push({ step: progression.step, exercise: steps.get(progression.step).step.exercise, targets });
    }
  }
  return found;
}

const adjusts = (entry, stepId) => (entry.adjustments ?? []).some(({ step }) => step === stepId);

function findWorkout(plan, workouts, key) {
  const { id, version } = plan.workouts[key];
  const workout = workouts.find((candidate) => candidate.id === id && candidate.version === version);
  if (!workout) throw new Error(`workout "${id}" version ${version} was not provided`);
  return workout;
}

const findSteps = (workout) =>
  new Map(workout.blocks.flatMap((block) => block.steps.map((step) => [step.id, { step, block }])));

/** This run's logs, oldest first. */
function runLogs(plan, logs, startedOn) {
  return logs
    .filter((log) => log.plan?.id === plan.id && log.plan.version === plan.version && log.plan.startedOn === startedOn)
    .sort((a, b) => Date.parse(a.startedAt) - Date.parse(b.startedAt));
}

function progressStep({ plan, workout, workoutKey, stepId, history, week }) {
  const { step, block } = findSteps(workout).get(stepId);

  // A session counts if it was this workout, was not a deload of this step, and included the step's own exercise.
  const sessions = history.flatMap((log) => {
    const entry = plan.schedule.find(({ id }) => id === log.plan.scheduleEntry);
    if (entry?.workout !== workoutKey || adjusts(entry, stepId)) return [];
    const sets = log.sets.filter((set) => set.step === stepId && set.exercise === step.exercise && !set.warmup);
    return sets.length > 0 ? [{ log, sets }] : [];
  });

  const result = {};
  for (const { when, change } of plan.progressions.filter((p) => p.workout === workoutKey && p.step === stepId)) {
    const relevant = when === 'week-completed' ? sessions.filter(({ log }) => log.plan.week < week) : sessions;
    const earned = ({ log, sets }) => (when === 'all-sets-at-max-volume' ? reachedMaximum(step, block, log, sets) : log.completed);

    if (change.type === 'load') {
      // Build on what was last lifted, not on earlier targets.
      const last = relevant.at(-1);
      const met = when === 'week-completed' ? relevant.some((s) => s.log.plan.week === last.log.plan.week && earned(s)) : last && earned(last);
      if (!met) continue;
      const load = addLoad(last.sets, change, workout.exercises[step.exercise].equipment, result.intensity?.[0]);
      if (load) result.intensity = [load, ...(step.intensity ?? []).filter(({ type }) => type !== 'load')];
      continue;
    }

    const successes = relevant.filter(earned);
    const times = when === 'week-completed' ? new Set(successes.map(({ log }) => log.plan.week)).size : successes.length;
    if (times === 0) continue;
    if (change.type === 'sets') result.sets = (result.sets ?? step.sets ?? 1) + times * change.add;
    if (change.type === 'volume') result.volume = addVolume(result.volume ?? step.volume, times * change.add);
  }
  return result;
}

/** Whether every prescribed set in every round reached the top of its target. */
function reachedMaximum(step, block, log, sets) {
  const asked = log.targets?.[step.id];
  const volume = asked?.volume ?? step.volume;
  const goal = volume.max ?? volume.value;
  const field = RESULT_FIELD[volume.type];
  if (goal === undefined || !field) return false;

  const setsPerRound = asked?.sets ?? step.sets ?? 1;
  // An AMRAP has no set number of rounds, so use the ones that were logged.
  const rounds = block.structure.count ?? Math.max(...sets.map(({ round = 1 }) => round));
  for (let round = 1; round <= rounds; round += 1) {
    for (let number = 1; number <= setsPerRound; number += 1) {
      const done = sets.filter((set) => (set.round ?? 1) === round && (set.set ?? 1) === number);
      const sides = new Set(done.map(({ side = 'each' }) => side));
      const bothSides = sides.has('each') || (sides.has('left') && sides.has('right'));
      if (!bothSides || !done.every((set) => set[field] >= goal)) return false;
    }
  }
  return true;
}

function addVolume(volume, add) {
  const result = { ...volume };
  for (const key of ['value', 'min', 'max']) {
    if (result[key] === undefined) continue;
    const total = tidy(result[key] + add);
    result[key] = volume.type === 'reps' ? Math.floor(total) : total;
  }
  return result;
}

/** Adds to the lowest load used, in the unit the person lifted in. */
function addLoad(sets, change, equipment, alreadyAdded) {
  const loads = sets.flatMap(({ load }) => (load ? [load] : []));
  if (loads.length === 0) return undefined;
  const basis = loads[0].basis ?? 'total';
  // The format cannot ask for added weight or assistance, and different bases cannot be compared.
  if (!['total', 'per-implement'].includes(basis) || loads.some((load) => (load.basis ?? 'total') !== basis)) return undefined;

  const inKg = ({ value, unit }) => convertLoad(value, unit, 'kg');
  const base = alreadyAdded?.type === 'load' ? alreadyAdded : loads.reduce((low, load) => (inKg(load) < inKg(low) ? load : low));
  const { unit } = base;
  const add = convertLoad(change.add, change.unit, unit);
  let value = base.value + add;

  const usesBar = basis === 'total' && equipment.some((item) => BARS.includes(item));
  // Never round by more than half of what was added, or small progressions would vanish.
  const jump = usesBar ? PLATE_JUMPS[unit].find((size) => size <= tidy(add)) : unit !== change.unit ? 0.5 : undefined;
  if (jump) value = Math.round(value / jump) * jump;

  return { type: 'load', value: tidy(value), unit, ...(basis === 'total' ? {} : { basis }) };
}
