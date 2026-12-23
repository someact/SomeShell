// A Wallpaper Engine property's condition ("clock.value == true && mode.value
// != 'off'"), read by a small parser. It comes with a downloaded wallpaper, so
// it is never run as code: only property values, numbers, strings, true, false,
// null, ! && || ?: comparisons, + - * / % and parentheses are known.
//   met("clock.value == true", { clock: true })  -> true
//   met("x.value.toString()", { x: 1 })          -> null (cannot be read)
.pragma library

const TOKEN = /\s*(?:((?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)|("(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*')|([A-Za-z_$][\w$]*)\.value\b(?!\s*[.(\[])|(true|false|null|undefined)\b|(\+\+|--|===|!==|==|!=|<=|>=|&&|\|\||[-+*\/%<>!?:()]))/y;

// Escapes in strings; \x, \u and numbers are not read
const ESCAPES = { n: "\n", r: "\r", t: "\t", b: "\b", f: "\f", v: "\v" };

function tokenize(text) {
    const out = [];
    TOKEN.lastIndex = 0;
    text = text.trim();
    let at = 0;
    while (at < text.length) {
        TOKEN.lastIndex = at;
        const m = TOKEN.exec(text);
        // (++ and -- change a value: not a condition)
        if (!m || m[5] === "++" || m[5] === "--" || /\\[xu0-9]/.test(m[2] ?? ""))
            return null;
        at = TOKEN.lastIndex;
        if (m[1] !== undefined)
            out.push({ value: Number(m[1]) });
        else if (m[2] !== undefined)
            out.push({ value: m[2].slice(1, -1).replace(/\\(.)/g, (all, c) => ESCAPES[c] ?? c) });
        else if (m[3] !== undefined)
            out.push({ prop: m[3] });
        else if (m[4] !== undefined)
            out.push({ value: ({ "true": true, "false": false, "null": null })[m[4]] });
        else
            out.push({ op: m[5] });
    }
    return out;
}

const LEVELS = [["||"], ["&&"], ["==", "!=", "===", "!=="], ["<", ">", "<=", ">="], ["+", "-"], ["*", "/", "%"]];
const DEPTH = 60;

function apply(op, a, b) {
    switch (op) {
    case "||": return a || b;
    case "&&": return a && b;
    case "==": return a == b;
    case "!=": return a != b;
    case "===": return a === b;
    case "!==": return a !== b;
    case "<": return a < b;
    case ">": return a > b;
    case "<=": return a <= b;
    case ">=": return a >= b;
    case "+": return a + b;
    case "-": return a - b;
    case "*": return a * b;
    case "/": return a / b;
    }
    return a % b;
}

// true or false; null when it cannot be read
function met(text, values) {
    text = String(text);
    if (text.length > 2000)
        return null;
    const tokens = tokenize(text);
    if (!tokens || !tokens.length)
        return null;
    let at = 0, depth = 0;
    const is = op => at < tokens.length && tokens[at].op === op;
    const need = op => {
        if (!is(op))
            throw new Error("expected " + op);
        at++;
    };
    function ternary() {
        if (++depth > DEPTH)
            throw new Error("too deep");
        let v = level(0);
        if (is("?")) {
            at++;
            const yes = ternary();
            need(":");
            const no = ternary();
            v = v ? yes : no;
        }
        depth--;
        return v;
    }
    function level(n) {
        if (n === LEVELS.length)
            return unary();
        let v = level(n + 1);
        while (at < tokens.length && LEVELS[n].indexOf(tokens[at].op) >= 0) {
            const op = tokens[at++].op;
            v = apply(op, v, level(n + 1));
        }
        return v;
    }
    function unary() {
        // Signs in a row, applied from the inside out
        const signs = [];
        while (is("!") || is("-") || is("+"))
            signs.push(tokens[at++].op);
        let v = primary();
        while (signs.length) {
            const s = signs.pop();
            v = s === "!" ? !v : s === "-" ? -v : +v;
        }
        return v;
    }
    function primary() {
        if (is("(")) {
            at++;
            const v = ternary();
            need(")");
            return v;
        }
        const t = tokens[at++];
        if (!t || t.op !== undefined)
            throw new Error("expected a value");
        if (t.prop === undefined)
            return t.value;
        // Only the wallpaper's own properties, and only plain values
        const v = Object.prototype.hasOwnProperty.call(values, t.prop) ? values[t.prop] : null;
        return v !== null && typeof v === "object" ? null : v;
    }
    try {
        const v = ternary();
        return at === tokens.length ? !!v : null;
    } catch (e) {
        return null;
    }
}
