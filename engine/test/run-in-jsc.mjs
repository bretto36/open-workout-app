// Runs the parity cases in WebKit's own JavaScriptCore shell (`jsc`), without a Mac.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parity } from './parity-cases.mjs';

const engine = fileURLToPath(new URL('../../OpenWorkoutKit/Sources/OpenWorkoutKit/Resources/engine.js', import.meta.url));
const script = join(mkdtempSync(join(tmpdir(), 'parity-')), 'parity.js');
writeFileSync(script, `
const start = Date.now();
load(${JSON.stringify(engine)});
const loaded = Date.now();
const { context, cases } = ${JSON.stringify(parity)};
let failed = 0;
for (const { name, text, withContext, expected } of cases) {
  const actual = JSON.stringify(JSON.parse(OpenWorkout.validate(text, withContext ? context : undefined)).result);
  if (actual !== JSON.stringify(expected)) { failed += 1; print('FAIL ' + name + '\\n  ' + actual + '\\n  ' + JSON.stringify(expected)); }
}
print(cases.length - failed + ' of ' + cases.length + ' match; engine loaded in ' + (loaded - start) + ' ms, checks took ' + (Date.now() - loaded) + ' ms');
quit(failed ? 1 : 0);
`);
for (const options of [[], ['--useJIT=false']]) {
  console.log(options[0] ?? 'default');
  process.stdout.write(execFileSync('jsc', [...options, script], { encoding: 'utf8' }));
}
