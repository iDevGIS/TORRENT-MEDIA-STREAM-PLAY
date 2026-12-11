import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import { setLang, t, WORDS } from '../_/i18n.js';

test('every text of the page has its Thai, with the same {slots}', () => {
  const src = readFileSync(new URL('../_/app.js', import.meta.url), 'utf8');
  const used = new Set();
  for (const m of src.matchAll(/\bt\((['"])((?:\\.|(?!\1).)*)\1/g)) used.add(m[2].replace(/\\'/g, "'"));
  assert.ok(used.size > 100);
  const slots = (s) => (s.match(/\{\w+\}/g) || []).sort().join();
  for (const text of used) {
    assert.ok(WORDS.th[text], 'no Thai for: ' + text);
    assert.equal(slots(WORDS.th[text]), slots(text), text);
  }
  for (const text of Object.keys(WORDS.th)) assert.ok(used.has(text), 'not used any more: ' + text);
});

test('t() fills the slots and falls back to English', () => {
  setLang('th-TH');
  assert.equal(t('{n} min left', { n: 7 }), 'เหลือ 7 นาที');
  assert.equal(t('Not in the table {n}', { n: 1 }), 'Not in the table 1');
  setLang('fr');
  assert.equal(t('{n} min left', { n: 7 }), '7 min left');
});
