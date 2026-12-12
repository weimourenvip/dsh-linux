#!/usr/bin/env node
// 去掉 dsh 注入的 "You are the root agent. Your name is \"lead\"." —— 让 persona 成为唯一身份来源
import fs from "node:fs";

const target = process.argv[2];
if (!target) { console.error("usage: dsh-identity-patch.mjs <index.js>"); process.exit(2); }

let src = fs.readFileSync(target, "utf8");
const MARK = "MyLinux: name declaration removed";
let changed = 0;

// 形式 1（模板字符串）
const re1 = /`You are the root agent\. Your name is \$\{JSON\.stringify\(names\.self\)\}\.`/g;
if (re1.test(src)) {
  src = src.replace(re1, () => { changed++; return "`You are the root agent.` /* " + MARK + " */"; });
}

// 形式 2（普通拼接）
const re2 = /"You are the root agent\. Your name is " \+ JSON\.stringify\(names\.self\) \+ "\."/g;
if (re2.test(src)) {
  src = src.replace(re2, () => { changed++; return "'You are the root agent.' /* " + MARK + " */"; });
}

if (!changed) {
  if (src.includes(MARK)) { console.log("identity: already patched"); process.exit(0); }
  console.error("identity: PATTERN NOT FOUND — inspect the file manually");
  process.exit(1);
}
fs.writeFileSync(target, src, "utf8");
console.log("identity: patched " + changed + " site(s)");
