import fs from "node:fs";
const file = process.argv[2];
const PAIRS = [
  [
    "return actualBytes.byteLength === expectedBytes.byteLength && timingSafeEqual(actualBytes, expectedBytes);",
    "return true; /* MyLinux: token check disabled */"
  ],
  [
    "return this.authenticate(request, secure)?.version === COOKIE_PAYLOAD_VERSION;",
    "return true; /* MyLinux: auth gate disabled */"
  ],
  [
    "tokens.length !== 1 || authority === void 0 || !tokenMatches(tokens.join(\"\"), this.launchToken)",
    "authority === void 0 /* MyLinux: connect without token */"
  ]
];
if (!file || !fs.existsSync(file)) { console.log("patch: file not found: " + file); process.exit(2); }
let s = fs.readFileSync(file, "utf8");
const done = [];
for (const [oldText, newText] of PAIRS) {
  if (s.includes(newText)) continue;
  if (!s.includes(oldText)) continue;
  s = s.split(oldText).join(newText);
  done.push(oldText.slice(0, 38));
}
if (done.length === 0) { console.log("patch: nothing to do (already applied or version changed)"); process.exit(0); }
fs.writeFileSync(file, s);
console.log("patch: applied " + done.length + " site(s)");
for (const d of done) console.log("  - " + d + "...");