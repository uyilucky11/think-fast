// Copies the app's question bank into the functions package so the server
// checks answers against exactly the questions the app ships. Runs as part
// of `npm run build` (and therefore before every deploy and test run).
import { copyFileSync, mkdirSync, readdirSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(root, '..', 'assets', 'questions');
const target = join(root, 'data', 'questions');

rmSync(target, { recursive: true, force: true });
mkdirSync(target, { recursive: true });
const files = readdirSync(source).filter((name) => name.endsWith('.json'));
if (files.length === 0) {
  throw new Error(`No question files found in ${source}`);
}
for (const name of files) copyFileSync(join(source, name), join(target, name));
console.log(`Copied ${files.length} question files to data/questions.`);
