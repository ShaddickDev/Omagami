// The Spotlight's prefixes, calculator, conversions and file ranking.
const assert = require("assert")
const M = require("../share/spotlight/SpotlightModel.js")

const P = M.prefixesFrom({})
assert.deepStrictEqual(M.parseQuery("@notes", P), { source: "files", text: "notes" })
assert.deepStrictEqual(M.parseQuery(">  theme ", P), { source: "commands", text: "theme" })
assert.deepStrictEqual(M.parseQuery(":smile", P), { source: "emoji", text: "smile" })
assert.deepStrictEqual(M.parseQuery("=2+2", P), { source: "calc", text: "2+2" })
assert.deepStrictEqual(M.parseQuery("firefox", P), { source: "", text: "firefox" })

// Custom prefixes: the longest wins; bad and duplicate ones are dropped.
const C = M.prefixesFrom({ files: "//", calc: "/", emoji: "//", commands: "a b" })
assert.strictEqual(C.files, "//")
assert.strictEqual(C.emoji, "")
assert.strictEqual(C.commands, ">")
assert.deepStrictEqual(M.parseQuery("//x", C), { source: "files", text: "x" })
assert.deepStrictEqual(M.parseQuery("/3*3", C), { source: "calc", text: "3*3" })
assert.deepStrictEqual(M.parseQuery(":x", M.prefixesFrom({ emoji: "" })), { source: "", text: ":x" })

const calc = (q) => (M.calculate(q) || {}).result
assert.strictEqual(calc("12*7.5"), "90")
assert.strictEqual(calc("2^10"), "1024")
assert.strictEqual(calc("-(3+4)*2"), "-14")
assert.strictEqual(calc("sqrt(16)+1"), "5")
assert.strictEqual(calc("3(4+1)"), "15")
assert.strictEqual(calc("0.1+0.2"), "0.3")
assert.strictEqual(M.calculate("1/0"), null)
assert.strictEqual(M.calculate("2+"), null)
assert.strictEqual(M.calculate("alert(1)"), null)
assert.strictEqual(calc("30c in f"), "86°F")
assert.strictEqual(calc("5 km to mi"), "3.106855961 mi")
assert.strictEqual(calc("1 gib in mb"), "1073.741824 mb")
assert.strictEqual(M.calculate("5 km in kg"), null)

// Only real maths or conversions answer inline, never a bare word or number.
assert.strictEqual(M.inlineAnswer("firefox"), null)
assert.strictEqual(M.inlineAnswer("2"), null)
assert.strictEqual(M.inlineAnswer("2+2").result, "4")
assert.strictEqual(M.inlineAnswer("100 f to c").result, "37.77777778°C")

const files = M.rankFiles(["/h/a/b/my-notes.txt", "/h/a/notes.md", "/h/Notes/"], "notes", "/h")
assert.deepStrictEqual(files.map((f) => f.name), ["Notes", "notes.md", "my-notes.txt"])
assert.strictEqual(files[0].dir, true)
assert.strictEqual(files[1].parent, "~/a")

const emoji = M.filterEmojis([{ e: "😀", k: "grinning face smile" }, { e: "🐶", k: "dog face" }], "face smile")
assert.deepStrictEqual(emoji.map((x) => x.e), ["😀"])

assert.strictEqual(M.emojiName({ e: "🥰", k: "smiling_face_with_three_hearts smiling face" }), "smiling face with three hearts")
assert.strictEqual(M.emojiName({ e: "😀", k: "grinning face smile happy" }), "grinning face smile")

console.log("spotlight model: ok")
