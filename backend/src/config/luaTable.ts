// Reads a Lua file that contains ONLY a data table, for example Games.lua:
//
//   local Games = { { Name = "A", UniverseId = 1, Enabled = true } }
//   return Games
//
// This is a small parser, not a Lua interpreter: nothing in the file is executed.
// Allowed: comments, strings, numbers, true/false/nil, tables with `Key = value`
// or positional entries, `local <name> = <table>` and `return <name | table>`.
// Anything else (function calls, operators, other variables) is a parse error.

export type LuaValue = string | number | boolean | null | LuaValue[] | { [key: string]: LuaValue };

type Token =
  | { t: "str"; v: string; line: number }
  | { t: "num"; v: number; line: number }
  | { t: "name"; v: string; line: number }
  | { t: "sym"; v: string; line: number }
  | { t: "eof"; line: number };

const KEYWORDS_BLOCKED = new Set(["function", "end", "if", "then", "for", "while", "do", "repeat", "until", "require", "and", "or", "not"]);

function tokenize(src: string): Token[] {
  const tokens: Token[] = [];
  let i = 0;
  let line = 1;
  const err = (msg: string): never => {
    throw new Error(`line ${line}: ${msg}`);
  };
  const longBracket = (start: number): { level: number; end: number } | null => {
    // matches [[ or [=[ ... at `start`
    let j = start + 1;
    let level = 0;
    while (src[j] === "=") {
      level++;
      j++;
    }
    return src[j] === "[" ? { level, end: j + 1 } : null;
  };
  const skipLong = (from: number, level: number): number => {
    const close = "]" + "=".repeat(level) + "]";
    const end = src.indexOf(close, from);
    if (end < 0) err("unclosed long bracket");
    for (let k = from; k < end; k++) if (src[k] === "\n") line++;
    return end + close.length;
  };

  while (i < src.length) {
    const c = src[i];
    if (c === "\n") {
      line++;
      i++;
    } else if (c === " " || c === "\t" || c === "\r" || c === "﻿") {
      i++;
    } else if (c === "-" && src[i + 1] === "-") {
      const lb = src[i + 2] === "[" ? longBracket(i + 2) : null;
      if (lb) {
        i = skipLong(lb.end, lb.level);
      } else {
        while (i < src.length && src[i] !== "\n") i++;
      }
    } else if (c === '"' || c === "'") {
      let j = i + 1;
      let out = "";
      for (;;) {
        const ch = src[j];
        if (ch === undefined || ch === "\n") err("unclosed string");
        if (ch === c) break;
        if (ch === "\\") {
          const n = src[j + 1];
          const map: Record<string, string> = { n: "\n", t: "\t", r: "\r", "\\": "\\", '"': '"', "'": "'" };
          if (!(n in map)) err(`unsupported escape \\${n}`);
          out += map[n];
          j += 2;
        } else {
          out += ch;
          j++;
        }
      }
      tokens.push({ t: "str", v: out, line });
      i = j + 1;
    } else if (c === "[" && longBracket(i)) {
      const lb = longBracket(i)!;
      const startLine = line;
      const end = skipLong(lb.end, lb.level);
      tokens.push({ t: "str", v: src.slice(lb.end, end - lb.level - 2).replace(/^\r?\n/, ""), line: startLine });
      i = end;
    } else if (/[0-9]/.test(c) || (c === "-" && /[0-9]/.test(src[i + 1] ?? ""))) {
      const m = /^-?(?:0[xX][0-9a-fA-F_]+|[0-9][0-9_]*(?:\.[0-9_]+)?(?:[eE][+-]?[0-9]+)?)/.exec(src.slice(i));
      if (!m) err("invalid number");
      const text = m![0].replace(/_/g, "");
      tokens.push({ t: "num", v: Number(text), line });
      i += m![0].length;
      if (/[A-Za-z_]/.test(src[i] ?? "")) err("invalid number");
    } else if (/[A-Za-z_]/.test(c)) {
      const m = /^[A-Za-z_][A-Za-z0-9_]*/.exec(src.slice(i))!;
      tokens.push({ t: "name", v: m[0], line });
      i += m[0].length;
    } else if ("{}=,;".includes(c)) {
      tokens.push({ t: "sym", v: c, line });
      i++;
    } else {
      err(`unexpected character "${c}" (only plain data is allowed)`);
    }
  }
  tokens.push({ t: "eof", line });
  return tokens;
}

/** Parses a data-only Lua chunk and returns the value it returns. */
export function parseLuaData(src: string): LuaValue {
  const tokens = tokenize(src);
  let p = 0;
  const peek = () => tokens[p];
  const next = () => tokens[p++];
  const fail = (msg: string, tok: Token = peek()): never => {
    throw new Error(`line ${tok.line}: ${msg}`);
  };
  const isSym = (v: string) => peek().t === "sym" && (peek() as { v: string }).v === v;
  const expectSym = (v: string) => {
    if (!isSym(v)) fail(`expected "${v}"`);
    p++;
  };
  const isName = (v: string) => peek().t === "name" && (peek() as { v: string }).v === v;

  const parseValue = (): LuaValue => {
    const tok = next();
    if (tok.t === "str" || tok.t === "num") return tok.v;
    if (tok.t === "name") {
      if (tok.v === "true") return true;
      if (tok.v === "false") return false;
      if (tok.v === "nil") return null;
      fail(`"${tok.v}" is not allowed here (only plain values)`, tok);
    }
    if (tok.t === "sym" && tok.v === "{") return parseTableBody();
    return fail("expected a value", tok);
  };

  const parseTableBody = (): LuaValue => {
    const named: Record<string, LuaValue> = {};
    const list: LuaValue[] = [];
    let hasNamed = false;
    while (!isSym("}")) {
      const tok = peek();
      if (tok.t === "eof") fail("unclosed table");
      const after = tokens[p + 1];
      if (tok.t === "name" && after.t === "sym" && after.v === "=") {
        if (tok.v in named) fail(`key "${tok.v}" appears twice`, tok);
        p += 2;
        named[tok.v] = parseValue();
        hasNamed = true;
      } else {
        list.push(parseValue());
      }
      if (isSym(",") || isSym(";")) p++;
      else if (!isSym("}")) fail('expected "," or "}"');
    }
    p++; // }
    if (hasNamed && list.length > 0) fail("a table cannot mix named and positional entries");
    return hasNamed ? named : list;
  };

  const locals = new Map<string, LuaValue>();
  for (;;) {
    const tok = peek();
    if (tok.t === "name" && tok.v === "local") {
      p++;
      const nameTok = next();
      if (nameTok.t !== "name" || KEYWORDS_BLOCKED.has(nameTok.v)) fail("expected a variable name", nameTok);
      expectSym("=");
      locals.set((nameTok as { v: string }).v, parseValue());
    } else if (isName("return")) {
      p++;
      let value: LuaValue;
      const r = peek();
      if (r.t === "name" && !["true", "false", "nil"].includes(r.v)) {
        p++;
        if (!locals.has(r.v)) fail(`unknown variable "${r.v}"`, r);
        value = locals.get(r.v)!;
      } else {
        value = parseValue();
      }
      if (isSym(";")) p++;
      if (peek().t !== "eof") fail("nothing may follow return");
      return value;
    } else if (tok.t === "eof") {
      return fail("the file must end with a return statement");
    } else {
      return fail("only `local name = {...}` and `return ...` are allowed at the top level");
    }
  }
}
