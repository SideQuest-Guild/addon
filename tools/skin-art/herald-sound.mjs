// Original mono foley for the Herald, no samples. Run with node and SoX (Vorbis).
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
const dir = fileURLToPath(new URL('../../SideQuest/Media/Sounds/', import.meta.url));
mkdirSync(dir, { recursive: true });
const rate = 44100;
let seed = 713;
const random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 2**32;
for (const open of [true, false]) {
  const stop = open ? .61 : .23;
  const data = new Float32Array(Math.ceil(rate * (stop + .17)));
  function layer(at, duration, voice) {
    const offset = Math.round(at * rate);
    for (let i = 0; i < duration * rate; ++i) data[offset + i] += voice(i / rate, i / (duration * rate));
  }
  function knock(at, pitch, gain) {
    layer(at, .16, (t, x) => {
      const phase = t * pitch * Math.PI * 2;
      return gain * Math.min(t * 1700, 1) * (1 - x) * (Math.exp(-70*t) *
        (Math.sin(phase) + .42*Math.sin(2.76*phase) + .35*(random()-.5)) + .09*Math.exp(-20*t)*Math.sin(5.23*phase));
    });
  }
  if (open) {
    knock(.012, 630, .35);
    knock(.038, 395, .43);
    knock(.052, 880, .14);
  }
  // Short, overlapping bursts with different cutoffs sound like folds passing under the rod.
  const start = open ? .075 : 0;
  for (let at = start; at < stop; at += .002 + random() * .008) {
    const intensity = Math.sin(Math.PI * (at - start)/(stop - start));
    const amplitude = (.014 + .135 * random()**3) * intensity;
    const cutoff = .16 + random()*.53;
    let low = 0, high = 0;
    layer(at, .009 + random() * .069, (_, x) => {
      low += cutoff * (random()*2 - 1 - low);
      high += .09 * (low - high);
      return amplitude * (low - high) * Math.sin(Math.PI*x)**2;
    });
  }
  knock(stop - .025, 235, .20);
  knock(stop, 311, .14);
  const temp = mkdtempSync(join(tmpdir(), 'sq-foley-'));
  try {
    const pcm = join(temp, 'paper.f32');
    writeFileSync(pcm, Buffer.from(data.buffer));
    execFileSync('sox', ['-L','-r',String(rate),'-c','1',pcm,'-C','5',
      dir + (open ? 'Unseal' : 'RollUp') + '.ogg']);
  } finally {
    rmSync(temp, {recursive:true, force:true});
  }
}
