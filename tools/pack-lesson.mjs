// Pack a single lesson directory (e.g. U01-01) into a .tar.gz archive ready
// for one-click upload in Leo Speak Admin (https://www.pillrill.com/admin/#courses).
// Usage: node tools/pack-lesson.mjs U01-01 [output-dir]
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const repoRoot = fileURLToPath(new URL('../', import.meta.url));
const arg = process.argv[2];
if (!arg) {
  console.error('Usage: node tools/pack-lesson.mjs <courseId-or-lessonDir> [outputDir]');
  process.exit(1);
}

const defaultMediaLessons = path.resolve(repoRoot, '../leo-speak-media/lessons');
const lessonDir = fs.existsSync(arg)
  ? path.resolve(arg)
  : path.join(defaultMediaLessons, arg);

if (!fs.existsSync(lessonDir) || !fs.statSync(lessonDir).isDirectory()) {
  console.error(`Lesson directory not found: ${lessonDir}`);
  process.exit(1);
}

const courseId = path.basename(lessonDir);
const lessonJson = path.join(lessonDir, 'lessons', `${courseId}.json`);
const altJson = path.join(lessonDir, 'lesson.json');
if (!fs.existsSync(lessonJson) && !fs.existsSync(altJson)) {
  console.error(`Missing lessons/${courseId}.json or lesson.json inside ${lessonDir}`);
  process.exit(1);
}

const outDir = path.resolve(process.argv[3] || path.join(repoRoot, 'work'));
fs.mkdirSync(outDir, {recursive: true});
const outArchive = path.join(outDir, `${courseId}.tar.gz`);

const res = spawnSync('tar', ['-czf', outArchive, '-C', lessonDir, '.'], {stdio: 'inherit'});
if (res.status !== 0) process.exit(res.status || 1);
const bytes = fs.statSync(outArchive).size;
console.log(`Packed ${courseId} -> ${outArchive} (${(bytes / 1024 / 1024).toFixed(2)} MB)`);
