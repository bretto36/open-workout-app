// What the app calls. Every function takes and returns JSON text, so nothing depends on how
// Swift and JavaScript convert objects.
import { validate as validateDocument } from 'open-workout';
import { sessionTargets, whatProgressed } from './progressions.js';

const wrap = (run) => (text) => {
  try {
    return JSON.stringify({ result: run(JSON.parse(text)) });
  } catch (error) {
    return JSON.stringify({ error: String(error?.message ?? error) });
  }
};

/** Takes the document's own text, so a file that is not JSON gets the same treatment as any other bad file. */
export function validate(text, contextText) {
  let doc;
  try {
    doc = JSON.parse(text);
  } catch (error) {
    return JSON.stringify({ result: { valid: false, errors: [{ path: '/', message: `not valid JSON: ${error.message}` }], warnings: [] } });
  }
  return wrap((context) => validateDocument(doc, context))(contextText || '{}');
}

export const targets = wrap(sessionTargets);
export const progressed = wrap(whatProgressed);
