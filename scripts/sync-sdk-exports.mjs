// Generates or checks the SDK exported-name fixture consumed by
// tkwf-tsclient/src/codegen/emit-arkts.test.ts.
//
//   node scripts/sync-sdk-exports.mjs [--out <path>] [--check]
//
// Default target: ../tkwf-tsclient/test-fixtures/arkts/tkwf-sdk-exports.json
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
let check = false;
let outPath = resolve(root, "..", "tkwf-tsclient", "test-fixtures", "arkts", "tkwf-sdk-exports.json");
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--check") check = true;
  else if (a === "--out") {
    const v = args[++i];
    if (!v) {
      console.error("[sync-sdk-exports] --out 缺少路径");
      process.exit(1);
    }
    outPath = resolve(v);
  } else {
    console.error(`[sync-sdk-exports] 未知选项：${a}`);
    process.exit(1);
  }
}

const indexSource = readFileSync(resolve(root, "tkwf_sdk", "Index.ets"), "utf8");
const re = /export\s*\{([\s\S]*?)\}\s*from/g;
const names = new Set();
let match;
while ((match = re.exec(indexSource)) !== null) {
  for (const part of match[1].split(",")) {
    const name = part.trim();
    if (name && !name.startsWith("//")) names.add(name);
  }
}
const sorted = [...names].sort();
const rendered = JSON.stringify(sorted, null, 2) + "\n";

if (check) {
  if (!existsSync(outPath)) {
    console.error(`[sync-sdk-exports] --check 失败：fixture 不存在 ${outPath}`);
    process.exit(1);
  }
  const actual = readFileSync(outPath, "utf8");
  if (actual !== rendered) {
    console.error(`[sync-sdk-exports] --check 失败：Index.ets 导出名与 fixture 不一致 → ${outPath}`);
    process.exit(1);
  }
  console.log(`[sync-sdk-exports] OK (${sorted.length} exports) → ${outPath}`);
} else {
  mkdirSync(dirname(outPath), { recursive: true });
  writeFileSync(outPath, rendered, "utf8");
  console.log(`[sync-sdk-exports] wrote ${sorted.length} exports → ${outPath}`);
}
