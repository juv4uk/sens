// Перевірка готової сторінки SENS так, як нею користується людина:
// відкрити у справжньому переглядачі, набрати рядки, звірити відповіді.
// Виклик: node scripts/check-portable-web.mjs <сторінка.html> <шлях до Chrome>
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [, , page, chrome] = process.argv;
if (!page || !chrome) throw new Error('Виклик: check-portable-web.mjs <сторінка.html> <chrome>');

const cases = [
  ['(+ 1/3 1/6)', '1/2'],
  ['(- 10 4)', '6'],
  ['(визначити квадрат (функція (х) (* х х)))', '<функція>'],
  ['(квадрат 12)', '144'],
  ['(відобразити квадрат (список 1 2 3))', '(1 4 9)'],
  ['(якщо (більше? (квадрат 12) 100) (як-є багато) (як-є мало))', 'багато'],
  ['(=? 1 1)', 'так'],
  ['(= ((а 2)) (+ а 1))', '3'],
  ['(перше (список 1 2 3))', '1'],
  ['(якщо так 1 2)', '1'],
  ['(тотожне? 1 1)', 'так'],
];

const typist = `<script>
(async () => {
  const input = document.getElementById('input');
  const log = document.getElementById('log');
  while (input.disabled) await new Promise((next) => setTimeout(next, 50));
  const answers = ${JSON.stringify(cases.map(([line]) => line))}.map((line) => {
    input.value = line;
    input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }));
    return log.lastChild.textContent;
  });
  const result = document.createElement('pre');
  result.id = 'check-result';
  result.textContent = encodeURIComponent(JSON.stringify(answers));
  document.body.appendChild(result);
})();
</script>`;

const folder = mkdtempSync(path.join(tmpdir(), 'sens-web-'));
const copy = path.join(folder, 'page.html');
const html = readFileSync(page, 'utf8');
const end = html.lastIndexOf('</body>');
if (end < 0) throw new Error('Сторінка без </body>');
writeFileSync(copy, html.slice(0, end) + typist + html.slice(end));

const dom = execFileSync(chrome, [
  '--headless=new', '--no-sandbox', '--disable-gpu', `--user-data-dir=${path.join(folder, 'profile')}`,
  '--virtual-time-budget=60000', '--dump-dom', pathToFileURL(copy).href,
], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024, timeout: 120000, stdio: ['ignore', 'pipe', 'ignore'] });

const found = dom.match(/<pre id="check-result">([^<]*)<\/pre>/);
if (!found) throw new Error('Сторінка не відповіла: SENS не завантажився у переглядачі');
const answers = JSON.parse(decodeURIComponent(found[1]));
let failed = 0;
cases.forEach(([line, expected], index) => {
  const good = answers[index] === expected;
  if (!good) failed += 1;
  console.log(`${good ? 'гаразд' : 'ХИБА  '}  ${line}  →  ${answers[index]}${good ? '' : `  (чекали ${expected})`}`);
});
if (failed) process.exit(1);
