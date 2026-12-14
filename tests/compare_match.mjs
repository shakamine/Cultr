import assert from 'node:assert/strict';

globalThis.window = {};
await import('../src/compare_match.js');
const match = window.cultrCompareMatch;
const reference = Object.freeze({
  passage: 10, vessel: 'Demo A', medium: 'Blue', treatment: 'Tag A',
  initial: 500000, unit: 'plate', basis: 'recorded', start_type: 'Registration'
});
const compare = (changes, settings) => match(reference, {...reference, ...changes}, settings);

for (const [passage, initial] of [[5, 250000], [15, 750000]]) {
  const hit = compare({passage, initial});
  assert.equal(hit.score, 100);
  assert.equal(hit.possible, 6);
}
for (const [passage, initial] of [[4, 249999], [16, 750001]]) {
  const miss = compare({passage, initial});
  assert.equal(miss.fields.passage, 'different');
  assert.equal(miss.fields.initial, 'different');
  assert.equal(miss.score, 67);
}

const selected = compare({passage: 11, initial: 500001, medium: 'Gold'},
  {passage: 0, initial: 0, checked: {passage: false}});
assert.deepEqual(selected.fields, {
  passage: 'different', vessel: 'same', medium: 'different', treatment: 'same',
  initial: 'different', start_type: 'same'
});
assert.deepEqual([selected.earned, selected.possible, selected.score], [3, 5, 60]);
for (const key of ['unit','basis']) assert.equal(match({...reference,[key]:null},reference).possible,5);
for (const change of [{initial:null},{unit:'dish'},{basis:null},{basis:'target'}]) {
  const result=compare(change);
  assert.deepEqual([result.earned,result.possible,result.score],[5,6,83]);
}
assert.equal(compare({initial: null, unit: 'dish'}).fields.initial, 'unknown');
assert.equal(compare({unit: 'dish'}).fields.initial, 'incompatible');
assert.equal(compare({basis: 'target'}).fields.initial, 'incompatible');
assert.equal(compare({basis: null}).fields.initial, 'unknown');
assert.equal(compare({treatment: ' '}).fields.treatment, 'unknown');
assert.equal(compare({start_type: 'Passage'}).fields.start_type, 'different');
assert.equal(compare({vessel: 'Demo B'}).fields.vessel, 'different');
assert.equal(match(reference, {}).score, 0);
assert.equal(match({}, {}).score, null);
assert.equal(match({passage: 0}, {passage: 0}, {checked: {passage: false}}).score, null);
const zero = {...reference, initial: 0, passage: 0};
assert.equal(match(zero, zero).score, 100);
assert.equal(match(zero, reference, {initial: 100}).fields.initial, 'different');
assert.equal(match({...reference, initial: 0.3}, {...reference, initial: 0.45}).fields.initial, 'same');
console.log('PASS: equal match fields, inclusive tolerances, missing data and incompatible quantities.');
