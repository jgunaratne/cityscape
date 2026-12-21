import assert from 'node:assert/strict';
import test from 'node:test';
import { View } from '../src/render/view.ts';
import { Soundtrack, score } from '../src/audio/music.ts';

const camera = (): View =>
  Object.assign(Object.create(View.prototype) as View, { mode: '3D' as const, yaw: 0, pitch: 0.8 });

test('Camera eases to the same exact angle at different frame rates, even after repeated presses', () => {
  const step = Math.PI / 8;
  for (const hz of [30, 60, 120]) {
    const v = camera();
    v.turn(step);
    assert.equal(v.yaw, 0);
    v.stepTurn(1 / hz);
    assert.ok(v.yaw > 0 && v.yaw < step / 2);
    v.turn(step, 0.12);
    for (let i = 0; i < hz; i++) {
      const prev = v.yaw;
      v.stepTurn(1 / hz);
      assert.ok(v.yaw >= prev && v.yaw <= 2 * step);
    }
    assert.equal(v.yaw, 2 * step);
    assert.equal(v.pitch, 0.8 + 0.12);
    assert.equal(v.orbit, null);
  }
});

test('Right drag interrupts a turn; reduced motion and isometric turns stay immediate', () => {
  const v = camera();
  v.turn(1);
  v.stepTurn(0.02);
  const now = v.yaw;
  v.turn(-0.2, 0, true);
  v.stepTurn(0.07);
  assert.equal(v.yaw, now - 0.2);
  v.reduced = true;
  v.turn(0.5);
  assert.equal(v.yaw, now - 0.2 + 0.5);
  v.reduced = false;
  v.turn(0.8);
  v.setMode('ISO');
  v.stepTurn(0.03);
  v.turn(Math.PI / 2);
  assert.equal(v.yaw, (3 * Math.PI) / 4);
  v.setMode('2D');
  v.turn(1);
  assert.equal(v.yaw, 0);
});

test('Playback skips an unavailable track, preserves the playhead and stops after one failed pass', async (t) => {
  const attempts: string[] = [];
  const errors: string[] = [];
  const music = new Soundtrack(
    0.5,
    () => {},
    (message) => errors.push(message),
    () => 0,
  );
  const g = globalThis as unknown as { document?: { hidden: boolean } };
  g.document = { hidden: false };
  t.after(() => {
    delete g.document;
  });
  let unavailable = false;
  const fakeAudio = {
    src: '',
    currentTime: 0,
    async play() {
      attempts.push(this.src);
      if (unavailable || this.src.includes(score[0].file)) throw new Error('Unavailable audio');
    },
    pause() {},
  };
  music.audio = fakeAudio as unknown as HTMLAudioElement;
  await music.toggle();
  assert.equal(attempts.length, 2);
  assert.equal(music.index, 1);
  music.audio.currentTime = 42;
  await music.toggle();
  await music.toggle();
  assert.equal(music.audio.currentTime, 42);
  assert.equal(music.active?.index, 1);
  assert.equal(errors.length, 0);
  unavailable = true;
  attempts.length = 0;
  await music.select(4);
  assert.equal(new Set(attempts).size, 12);
  assert.equal(music.enabled, false);
  assert.equal(errors.length, 1);
});

test('Any of twelve songs can open the game and lighting does not override a paused selection', () => {
  assert.equal(new Set(score.map((t) => t.file)).size, 12);
  for (let i = 0; i < score.length; i++) {
    const music = new Soundtrack(
      0.5,
      () => {},
      assert.fail,
      () => (i + 0.5) / score.length,
    );
    for (const light of ['day', 'sunset', 'night'] as const) music.followLight(light);
    assert.equal(music.index, i);
  }
});
