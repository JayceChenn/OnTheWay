import { mkdir, copyFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { connectionPath } from '../src/connection.mjs';

const output = new URL('../.ontheway/deepseek-plugin/', import.meta.url);
await mkdir(output, { recursive: true });
for (const file of ['package.json', 'index.mjs', 'adapter.mjs']) await copyFile(new URL(`../integrations/deepseek/${file}`, import.meta.url), new URL(file, output));
await writeFile(new URL('cordis.patch.yml', output), `- insert:\n    - id: ontheway\n      name: ontheway-deepseek\n      config:\n        connectionFile: ${JSON.stringify(connectionPath)}\n`);
console.log(`DeepSeek 本地插件已生成：${fileURLToPath(output)}\n在 DeepSeek Harness 的 Plugins 页面安装这个目录。`);
