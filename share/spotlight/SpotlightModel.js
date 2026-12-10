// Omagami Spotlight: what a query asks for, and the answers that need no
// shell (the calculator and unit conversions). Plain JS so it can be tested
// outside the shell (tests/spotlight.test.js).

// Which source a prefix picks. A source with an empty prefix can only be
// reached by an unprefixed search ("apps" and "commands" are both searched
// there anyway).
var SOURCES = ["apps", "commands", "files", "calc", "emoji"]
var DEFAULT_PREFIXES = { apps: "", commands: ">", files: "@", calc: "=", emoji: ":" }

// Prefixes from the settings file, falling back to the defaults. A prefix is
// 1-3 visible characters with no spaces; a bad or duplicate one is dropped.
function prefixesFrom(raw) {
  var out = {}
  var given = raw && typeof raw === "object" ? raw : {}
  var taken = {}
  for (var i = 0; i < SOURCES.length; i++) {
    var source = SOURCES[i]
    var value = given[source] !== undefined ? given[source] : DEFAULT_PREFIXES[source]
    value = String(value === null ? "" : value)
    if (value.length > 3 || /\s/.test(value)) value = DEFAULT_PREFIXES[source]
    if (value && taken[value]) value = ""
    if (value) taken[value] = true
    out[source] = value
  }
  return out
}

// { source, text }: source is "" for an unprefixed search. The longest
// matching prefix wins, so "=>" can sit beside "=".
function parseQuery(query, prefixes) {
  var q = String(query || "")
  var best = ""
  var bestSource = ""
  for (var i = 0; i < SOURCES.length; i++) {
    var p = prefixes[SOURCES[i]]
    if (p && q.indexOf(p) === 0 && p.length > best.length) {
      best = p
      bestSource = SOURCES[i]
    }
  }
  return { source: bestSource, text: (bestSource ? q.substring(best.length) : q).trim() }
}

// ---- calculator ----------------------------------------------------------

var FUNCTIONS = {
  sqrt: Math.sqrt, abs: Math.abs, round: Math.round, floor: Math.floor, ceil: Math.ceil,
  sin: Math.sin, cos: Math.cos, tan: Math.tan, asin: Math.asin, acos: Math.acos, atan: Math.atan,
  ln: Math.log, log: function(x) { return Math.log(x) / Math.LN10 }, exp: Math.exp
}
var CONSTANTS = { pi: Math.PI, e: Math.E, tau: Math.PI * 2 }

function tokenize(text) {
  var tokens = []
  var s = String(text).replace(/×/g, "*").replace(/÷/g, "/").replace(/,/g, "")
  var i = 0
  while (i < s.length) {
    var c = s[i]
    if (/\s/.test(c)) { i++; continue }
    var num = /^(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i.exec(s.substring(i))
    if (num) { tokens.push({ t: "n", v: parseFloat(num[0]) }); i += num[0].length; continue }
    var word = /^[a-z]+/i.exec(s.substring(i))
    if (word) { tokens.push({ t: "w", v: word[0].toLowerCase() }); i += word[0].length; continue }
    if ("+-*/%^()".indexOf(c) >= 0) {
      if (c === "*" && s[i + 1] === "*") { tokens.push({ t: "o", v: "^" }); i += 2; continue }
      tokens.push({ t: "o", v: c }); i++; continue
    }
    return null
  }
  return tokens
}

// Recursive descent: expr = term (+|- term)*, term = unary ((*|/|%) unary)*,
// unary = -unary | power, power = atom (^ unary)?. Implicit multiplication
// ("2pi", "3(4+1)") binds like *.
function evaluate(text) {
  var tokens = tokenize(text)
  if (!tokens || tokens.length === 0) return null
  var pos = 0
  function peek() { return tokens[pos] }
  function isOp(v) { var t = tokens[pos]; return t && t.t === "o" && t.v === v }
  function atom() {
    var t = tokens[pos]
    if (!t) throw "end"
    if (t.t === "n") { pos++; return t.v }
    if (isOp("(")) {
      pos++
      var v = expr()
      if (!isOp(")")) throw "paren"
      pos++
      return v
    }
    if (t.t === "w") {
      pos++
      if (FUNCTIONS[t.v]) {
        if (!isOp("(")) throw "call"
        return FUNCTIONS[t.v](atom())
      }
      if (CONSTANTS[t.v] !== undefined) return CONSTANTS[t.v]
      throw "word"
    }
    throw "token"
  }
  function power() {
    var base = atom()
    if (isOp("^")) { pos++; return Math.pow(base, unary()) }
    return base
  }
  function unary() {
    if (isOp("-")) { pos++; return -unary() }
    if (isOp("+")) { pos++; return unary() }
    return power()
  }
  function term() {
    var v = unary()
    for (;;) {
      if (isOp("*")) { pos++; v *= unary() }
      else if (isOp("/")) { pos++; v /= unary() }
      else if (isOp("%")) { pos++; v %= unary() }
      else if (peek() && (peek().t === "n" || peek().t === "w" || isOp("("))) v *= unary()
      else return v
    }
  }
  function expr() {
    var v = term()
    for (;;) {
      if (isOp("+")) { pos++; v += term() }
      else if (isOp("-")) { pos++; v -= term() }
      else return v
    }
  }
  try {
    var value = expr()
    if (pos !== tokens.length) return null
    return isFinite(value) ? value : null
  } catch (e) {
    return null
  }
}

// Worth answering without a prefix: it has an operator or a function, not
// just a bare number or word ("2" or "pi" alone is more likely a search).
function looksLikeMath(text) {
  var s = String(text || "").trim()
  if (!/\d/.test(s) && !/\b(pi|tau)\b/i.test(s)) return false
  return /[+\-*/%^×÷()]/.test(s.replace(/^-/, "")) || /^[a-z]+\(/i.test(s)
}

// ---- units ---------------------------------------------------------------

// Each unit: [kind, factor to the kind's base unit]. Temperature is special.
var UNITS = {
  mm: ["length", 0.001], cm: ["length", 0.01], m: ["length", 1], km: ["length", 1000],
  "in": ["length", 0.0254], inch: ["length", 0.0254], inches: ["length", 0.0254],
  ft: ["length", 0.3048], foot: ["length", 0.3048], feet: ["length", 0.3048],
  yd: ["length", 0.9144], mi: ["length", 1609.344], mile: ["length", 1609.344], miles: ["length", 1609.344],
  mg: ["mass", 0.001], g: ["mass", 1], kg: ["mass", 1000], t: ["mass", 1e6],
  oz: ["mass", 28.349523125], lb: ["mass", 453.59237], lbs: ["mass", 453.59237], st: ["mass", 6350.29318],
  ml: ["volume", 0.001], l: ["volume", 1], floz: ["volume", 0.0284130625], pt: ["volume", 0.56826125],
  gal: ["volume", 4.54609], usgal: ["volume", 3.785411784], cup: ["volume", 0.25],
  ms: ["time", 0.001], s: ["time", 1], sec: ["time", 1], min: ["time", 60], h: ["time", 3600], hr: ["time", 3600],
  day: ["time", 86400], days: ["time", 86400], week: ["time", 604800], weeks: ["time", 604800],
  b: ["data", 1], kb: ["data", 1e3], mb: ["data", 1e6], gb: ["data", 1e9], tb: ["data", 1e12],
  kib: ["data", 1024], mib: ["data", 1048576], gib: ["data", 1073741824], tib: ["data", 1099511627776],
  "kmh": ["speed", 1 / 3.6], "km/h": ["speed", 1 / 3.6], mph: ["speed", 0.44704], "m/s": ["speed", 1], kn: ["speed", 0.514444],
  c: ["temp", 0], f: ["temp", 0], k: ["temp", 0]
}

function toKelvin(v, u) { return u === "c" ? v + 273.15 : u === "f" ? (v - 32) * 5 / 9 + 273.15 : v }
function fromKelvin(v, u) { return u === "c" ? v - 273.15 : u === "f" ? (v - 273.15) * 9 / 5 + 32 : v }

function unitKey(raw) {
  var u = String(raw || "").toLowerCase().replace(/°/g, "")
  if (u === "celsius") return "c"
  if (u === "fahrenheit") return "f"
  if (u === "kelvin") return "k"
  return UNITS[u] ? u : ""
}

// "30c in f", "5 km to mi", "2.5 gb in mib": { value, unit } or null.
function convert(text) {
  var m = /^\s*(.+?)\s*([a-z°/]+)\s+(?:to|in|as|=|->)\s+([a-z°/]+)\s*$/i.exec(String(text || ""))
  if (!m) return null
  var amount = evaluate(m[1])
  var from = unitKey(m[2]), to = unitKey(m[3])
  if (amount === null || !from || !to) return null
  var a = UNITS[from], b = UNITS[to]
  if (a[0] !== b[0]) return null
  var value = a[0] === "temp" ? fromKelvin(toKelvin(amount, from), to) : amount * a[1] / b[1]
  return isFinite(value) ? { value: value, unit: to } : null
}

// Ten significant digits, without float noise or a trailing ".0".
function formatNumber(value) {
  if (value === 0) return "0"
  var abs = Math.abs(value)
  if (abs >= 1e15 || abs < 1e-9) return value.toExponential(6).replace(/\.?0+e/, "e")
  var s = String(parseFloat(value.toPrecision(10)))
  return s
}

// The calculator's answer for a query, or null: { result, expression }.
function calculate(text) {
  var conv = convert(text)
  if (conv) {
    var shown = { c: "°C", f: "°F", k: "K" }[conv.unit]
    return { result: formatNumber(conv.value) + (shown ? (conv.unit === "k" ? " " : "") + shown : " " + conv.unit), value: formatNumber(conv.value) }
  }
  var v = evaluate(text)
  if (v === null) return null
  return { result: formatNumber(v), value: formatNumber(v) }
}

// The answer shown among the results of an unprefixed search: a
// conversion, or maths that has an operator in it.
function inlineAnswer(text) {
  if (convert(text)) return calculate(text)
  return looksLikeMath(text) ? calculate(text) : null
}

// ---- files and emoji -----------------------------------------------------

// Best first: name equal, name starts with, name contains, path contains;
// then shallower and shorter. Paths come from fd, one per line.
function rankFiles(lines, query, home, limit) {
  var needle = String(query || "").toLowerCase()
  var rows = []
  for (var i = 0; i < lines.length; i++) {
    var path = String(lines[i] || "").replace(/\/$/, "")
    if (!path) continue
    var isDir = /\/$/.test(String(lines[i]))
    var slash = path.lastIndexOf("/")
    var name = path.substring(slash + 1)
    var lower = name.toLowerCase()
    var tier = lower === needle ? 0 : lower.indexOf(needle) === 0 ? 1 : lower.indexOf(needle) >= 0 ? 2 : 3
    var depth = path.split("/").length
    var parent = path.substring(0, slash)
    if (home && parent.indexOf(home) === 0) parent = "~" + parent.substring(home.length)
    rows.push({ path: path, name: name, parent: parent || "/", dir: isDir, score: tier * 10000 + depth * 100 + Math.min(99, name.length) })
  }
  rows.sort(function(a, b) { return a.score - b.score })
  return rows.slice(0, limit || 40)
}

function filterEmojis(emojis, query, limit) {
  var needle = String(query || "").trim().toLowerCase()
  var terms = needle ? needle.split(/\s+/) : []
  var out = []
  for (var i = 0; i < emojis.length && out.length < (limit || 60); i++) {
    var item = emojis[i]
    if (!item || !item.e) continue
    var k = String(item.k || "").toLowerCase()
    var ok = true
    for (var j = 0; j < terms.length; j++) if (k.indexOf(terms[j]) < 0) { ok = false; break }
    if (ok) out.push(item)
  }
  return out
}

// The first few keywords, as a name for the emoji ("grinning face").
function emojiName(item) {
  var words = String(item && item.k || "").split(/\s+/)
  if (words[0] && words[0].indexOf("_") > 0) return words[0].replace(/_/g, " ")
  return words.slice(0, Math.min(words.length, 3)).join(" ")
}

if (typeof module !== "undefined") {
  module.exports = {
    SOURCES: SOURCES, DEFAULT_PREFIXES: DEFAULT_PREFIXES, prefixesFrom: prefixesFrom, parseQuery: parseQuery,
    evaluate: evaluate, looksLikeMath: looksLikeMath, convert: convert, calculate: calculate, inlineAnswer: inlineAnswer,
    formatNumber: formatNumber, rankFiles: rankFiles, filterEmojis: filterEmojis, emojiName: emojiName
  }
}
