#!/opt/nodejs/bin/node
// 关闭 dsh 的 launch token 校验：替换 tokenMatches 函数体
import fs from "fs";
const p = process.argv[2];
if (!p || !fs.existsSync(p)) { console.log("patch: file not found: " + p); process.exit(2); }
let s = fs.readFileSync(p, "utf8");
if (s.includes("MyLinux patch: skip launch-token")) { console.log("patch: already applied"); process.exit(0); }
const re = /function tokenMatches\(actual, expected\) \{[\s\S]*?\n\}/;
if (!re.test(s)) { console.log("patch: pattern NOT found (dsh 版本变了?)"); process.exit(3); }
s = s.replace(re, [
  "function tokenMatches(actual, expected) {",
  "\t// MyLinux patch: skip launch-token comparison.",
  "\t// Access control is delegated to the nginx layer (Basic Auth / subnet).",
  "\treturn true;",
  "}"
].join("\n"));
fs.writeFileSync(p, s);
console.log("patch: applied");