import test from 'node:test';
import assert from 'node:assert/strict';
import { passiveEstimate } from '../src/core/passive-estimate.mjs';
import { TaskStore } from '../src/core/store.mjs';

test('passive estimate updates only with evidence and discloses cold-start assumptions', () => {
  assert.equal(passiveEstimate(0).percent,null);
  assert.equal(passiveEstimate(6).percent,25);
  assert.equal(passiveEstimate(12).percent,50);
  assert.match(passiveEstimate(6).basis,/未校准/);
  assert.deepEqual(passiveEstimate(6),passiveEstimate(6));
  const long=passiveEstimate(100);
  assert.ok(long.totalWork>100 && long.percent<100);
});

test('historical samples change the estimate and raw task contents are not needed', () => {
  const estimate=passiveEstimate(6,[10,12,14]);
  assert.equal(estimate.percent,50);
  assert.match(estimate.basis,/3 个已结束轮次/);
  assert.notEqual(estimate.percent,passiveEstimate(6).percent);
});

test('local samples reset on revocation and a new question does not inherit the old numerator', () => {
  const store=new TaskStore();let seq=0;
  const send=(type,fields={})=>store.ingest({id:String(++seq),at:seq,source:'codex',sessionId:'s',type,...fields});
  for(let round=0;round<3;round++){
    send('start');for(let i=0;i<12;i++)send('tool-end',{toolId:String(i)});send('stopped');send('stopped');
  }
  assert.equal(store.workSamples.get('codex').length,3);
  send('input');send('tool-end',{toolId:'new'});
  assert.equal(store.snapshot()[0].toolsDone,1);
  assert.equal(store.snapshot()[0].progress.percent,8);
  const before=store.snapshot(1000)[0].progress.percent;
  assert.equal(store.snapshot(999999)[0].progress.percent,before);
  store.clearSource('codex');
  assert.equal(store.snapshot().length,0);assert.equal(store.workSamples.has('codex'),false);
});
