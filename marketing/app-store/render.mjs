// Renders every screenshot with headless Chrome, then checks size and strips alpha.
// node render.mjs [lang] [device]   (defaults: all)
import { execFileSync } from 'node:child_process';
import { mkdirSync, existsSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
const here = dirname(fileURLToPath(import.meta.url));
const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const DEV = { 'iphone-6.9': [440, 956, 3], 'iphone-6.3': [440, 957, 1206 / 440], 'iphone-6.5': [440, 952, 1284 / 440], 'ipad-13': [1032, 1376, 2] };
const OUT = { 'iphone-6.9': [1320, 2868], 'iphone-6.3': [1206, 2622], 'iphone-6.5': [1284, 2778], 'ipad-13': [2064, 2752] };
const langs = process.argv[2] ? [process.argv[2]] : ['en', 'es'];
const devs = process.argv[3] ? [process.argv[3]] : Object.keys(DEV);
for (const lang of langs) for (const dev of devs) {
  const dir = resolve(here, 'export', lang, dev); mkdirSync(dir, { recursive: true });
  for (let n = 1; n <= 7; n++) {
    const [w, h, dsf] = DEV[dev], file = resolve(dir, `0${n}.png`);
    execFileSync(CHROME, ['--headless=new', '--disable-gpu', '--hide-scrollbars', `--force-device-scale-factor=${dsf}`,
      `--window-size=${w},${h}`, '--virtual-time-budget=8000', `--screenshot=${file}`,
      `file://${resolve(here, 'shot.html')}?lang=${lang}&n=${n}&device=${dev}`], { stdio: 'ignore' });
    if (!existsSync(file)) throw new Error('no output ' + file);
    execFileSync('python3', ['-I', resolve(here, 'finish.py'), file, String(OUT[dev][0]), String(OUT[dev][1])], { stdio: 'inherit' });
  }
}
