#include "shaderfix.hpp"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <deque>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <vector>

namespace sw {

namespace {

struct Error : std::runtime_error {
    using std::runtime_error::runtime_error;
};

// ── Tokens ──────────────────────────────────────────────────────────────

enum class K { Id, Num, Op, End };
struct Tok {
    K k = K::End;
    std::string s;
    std::vector<std::string> hide; // macros it came from: not expanded again
};
using Toks = std::vector<Tok>;

bool id_char(char c) { return std::isalnum(static_cast<unsigned char>(c)) || c == '_'; }
bool digit(char c) { return std::isdigit(static_cast<unsigned char>(c)); }

Toks tokenize(const std::string& s) {
    static const char* const kOps[] = {"<<=", ">>=", "++", "--", "+=", "-=", "*=", "/=", "%=", "==", "!=", "<=",
                                       ">=",  "&&",  "||", "^^", "<<", ">>", "&=", "|=", "^=", "##"};
    Toks out;
    size_t i = 0;
    while (i < s.size()) {
        const char c = s[i];
        if (std::isspace(static_cast<unsigned char>(c))) { ++i; continue; }
        size_t j = i;
        if (digit(c) || (c == '.' && i + 1 < s.size() && digit(s[i + 1]))) {
            const bool hex = c == '0' && i + 1 < s.size() && (s[i + 1] == 'x' || s[i + 1] == 'X');
            while (j < s.size() && (id_char(s[j]) || s[j] == '.' ||
                                    (!hex && (s[j] == '+' || s[j] == '-') && (s[j - 1] == 'e' || s[j - 1] == 'E')))) ++j;
            out.push_back({K::Num, s.substr(i, j - i), {}});
        } else if (id_char(c)) {
            while (j < s.size() && id_char(s[j])) ++j;
            out.push_back({K::Id, s.substr(i, j - i), {}});
        } else {
            j = i + 1;
            for (const char* op : kOps) {
                const std::string o(op);
                if (s.compare(i, o.size(), o) == 0) { j = i + o.size(); break; }
            }
            out.push_back({K::Op, s.substr(i, j - i), {}});
        }
        i = j;
    }
    return out;
}

// ── Preprocessor ────────────────────────────────────────────────────────

class Preprocessor {
public:
    std::string header; // #version and #extension lines

    Toks run(const std::string& source) {
        Toks out, pending;
        auto flush = [&] {
            Toks e = expand(pending);
            out.insert(out.end(), e.begin(), e.end());
            pending.clear();
        };
        struct If { bool on, taken, outer; };
        std::vector<If> ifs;
        auto live = [&] { return ifs.empty() || ifs.back().on; };

        for (const std::string& line : lines(source)) {
            size_t p = line.find_first_not_of(" \t\r");
            if (p == std::string::npos) continue;
            if (line[p] != '#') {
                if (live()) {
                    Toks t = tokenize(line);
                    pending.insert(pending.end(), t.begin(), t.end());
                }
                continue;
            }
            ++p;
            while (p < line.size() && std::isspace(static_cast<unsigned char>(line[p]))) ++p;
            size_t q = p;
            while (q < line.size() && id_char(line[q])) ++q;
            const std::string d = line.substr(p, q - p), rest = line.substr(q);
            if (d == "if" || d == "ifdef" || d == "ifndef") {
                bool on = false;
                if (live()) {
                    if (d == "if") {
                        on = truth(rest);
                    } else {
                        Toks t = tokenize(rest);
                        on = (!t.empty() && macros_.count(t[0].s)) == (d == "ifdef");
                    }
                }
                ifs.push_back({on, on, live()});
            } else if (d == "elif" || d == "else") {
                if (ifs.empty()) throw Error("#" + d + " without #if");
                If& f = ifs.back();
                f.on = f.outer && !f.taken && (d == "else" || truth(rest));
                f.taken = f.taken || f.on;
            } else if (d == "endif") {
                if (ifs.empty()) throw Error("#endif without #if");
                ifs.pop_back();
            } else if (live()) {
                if (d == "version" || d == "extension") {
                    header += line + "\n";
                } else if (d == "define") {
                    flush();
                    define(rest);
                } else if (d == "undef") {
                    flush();
                    if (Toks t = tokenize(rest); !t.empty()) macros_.erase(t[0].s);
                }
            }
        }
        flush();
        return out;
    }

private:
    struct Macro {
        bool fn = false;
        std::vector<std::string> params;
        Toks body;
    };
    std::map<std::string, Macro> macros_;

    // Without comments, and with lines ending in a backslash joined
    static std::vector<std::string> lines(const std::string& s) {
        std::vector<std::string> out(1);
        for (size_t i = 0; i < s.size(); ++i) {
            if (s[i] == '/' && i + 1 < s.size() && s[i + 1] == '/') {
                while (i < s.size() && s[i] != '\n') ++i;
                out.emplace_back();
            } else if (s[i] == '/' && i + 1 < s.size() && s[i + 1] == '*') {
                i = std::min(s.find("*/", i + 2), s.size() - 2) + 1;
                out.back() += ' ';
            } else if (s[i] == '\\' && i + 1 < s.size() && (s[i + 1] == '\n' || s[i + 1] == '\r')) {
                i += s[i + 1] == '\r' && i + 2 < s.size() ? 2 : 1;
            } else if (s[i] == '\n') {
                out.emplace_back();
            } else {
                out.back() += s[i];
            }
        }
        return out;
    }

    void define(const std::string& text) {
        size_t p = text.find_first_not_of(" \t"), q = p;
        if (p == std::string::npos) return;
        while (q < text.size() && id_char(text[q])) ++q;
        Macro m;
        const std::string name = text.substr(p, q - p);
        if (q < text.size() && text[q] == '(') { // no space before it: a function
            m.fn = true;
            const size_t e = text.find(')', q);
            if (e == std::string::npos) throw Error("a macro without its )");
            for (const Tok& t : tokenize(text.substr(q + 1, e - q - 1)))
                if (t.k == K::Id) m.params.push_back(t.s);
            q = e + 1;
        }
        m.body = tokenize(text.substr(q));
        macros_[name] = std::move(m);
    }

    Toks expand(const Toks& in) {
        std::deque<Tok> work(in.begin(), in.end());
        Toks out;
        size_t steps = 0;
        while (!work.empty()) {
            if (++steps > 2000000) throw Error("macros without an end");
            Tok t = work.front();
            work.pop_front();
            auto it = t.k == K::Id ? macros_.find(t.s) : macros_.end();
            if (it == macros_.end() || std::find(t.hide.begin(), t.hide.end(), t.s) != t.hide.end()) {
                out.push_back(std::move(t));
                continue;
            }
            const Macro& m = it->second;
            std::map<std::string, Toks> args;
            if (m.fn) {
                if (work.empty() || work.front().s != "(") {
                    out.push_back(std::move(t));
                    continue;
                }
                work.pop_front();
                std::vector<Toks> list(1);
                for (int depth = 1;;) {
                    if (work.empty()) throw Error("a macro call without its )");
                    Tok a = work.front();
                    work.pop_front();
                    if (a.s == "(" || a.s == "[") ++depth;
                    if (a.s == ")" || a.s == "]") --depth;
                    if (depth == 0) break;
                    if (a.s == "," && depth == 1) list.emplace_back();
                    else list.back().push_back(std::move(a));
                }
                for (size_t i = 0; i < m.params.size(); ++i) args[m.params[i]] = expand(i < list.size() ? list[i] : Toks{});
            }
            Toks body;
            bool paste = false;
            for (const Tok& b : m.body) {
                if (b.s == "##") { paste = true; continue; }
                Toks piece{b};
                if (auto a = args.find(b.s); b.k == K::Id && a != args.end()) piece = a->second;
                if (paste && !body.empty() && !piece.empty()) {
                    body.back().s += piece[0].s;
                    piece.erase(piece.begin());
                }
                paste = false;
                body.insert(body.end(), piece.begin(), piece.end());
            }
            for (Tok& b : body) {
                b.hide.insert(b.hide.end(), t.hide.begin(), t.hide.end());
                b.hide.push_back(t.s);
            }
            work.insert(work.begin(), body.begin(), body.end());
        }
        return out;
    }

    bool truth(const std::string& text) {
        Toks in = tokenize(text), t;
        for (size_t i = 0; i < in.size(); ++i) {
            if (in[i].s != "defined") { t.push_back(in[i]); continue; }
            const bool paren = i + 1 < in.size() && in[i + 1].s == "(";
            const size_t n = i + (paren ? 2 : 1);
            t.push_back({K::Num, n < in.size() && macros_.count(in[n].s) ? "1" : "0", {}});
            i = n + (paren ? 1 : 0);
        }
        t = expand(t);
        size_t p = 0;
        return level(t, p, 0) != 0.0;
    }

    static double level(const Toks& t, size_t& p, int min) {
        static const std::map<std::string, int> kPrec = {{"||", 1}, {"&&", 2}, {"|", 3},  {"^", 4},  {"&", 5},  {"==", 6},
                                                         {"!=", 6}, {"<", 7},  {">", 7},  {"<=", 7}, {">=", 7}, {"<<", 8},
                                                         {">>", 8}, {"+", 9},  {"-", 9},  {"*", 10}, {"/", 10}, {"%", 10}};
        if (p >= t.size()) return 0.0;
        double a = 0.0;
        const Tok& f = t[p++];
        if (f.s == "!") a = level(t, p, 11) == 0.0;
        else if (f.s == "-") a = -level(t, p, 11);
        else if (f.s == "+") a = level(t, p, 11);
        else if (f.s == "~") a = static_cast<double>(~static_cast<long long>(level(t, p, 11)));
        else if (f.s == "(") {
            a = level(t, p, 0);
            if (p < t.size() && t[p].s == ")") ++p;
        } else if (f.k == K::Num) a = std::strtod(f.s.c_str(), nullptr);
        while (p < t.size()) {
            auto it = kPrec.find(t[p].s);
            if (it == kPrec.end() || it->second < min) break;
            const std::string op = t[p++].s;
            const double b = level(t, p, it->second + 1);
            const long long x = static_cast<long long>(a), y = static_cast<long long>(b);
            if (op == "||") a = a != 0.0 || b != 0.0;
            else if (op == "&&") a = a != 0.0 && b != 0.0;
            else if (op == "|") a = static_cast<double>(x | y);
            else if (op == "^") a = static_cast<double>(x ^ y);
            else if (op == "&") a = static_cast<double>(x & y);
            else if (op == "==") a = a == b;
            else if (op == "!=") a = a != b;
            else if (op == "<") a = a < b;
            else if (op == ">") a = a > b;
            else if (op == "<=") a = a <= b;
            else if (op == ">=") a = a >= b;
            else if (op == "<<") a = y >= 0 && y < 32 ? static_cast<double>(x * (1ll << y)) : 0.0;
            else if (op == ">>") a = y >= 0 && y < 32 ? static_cast<double>(x >> y) : 0.0;
            else if (op == "+") a += b;
            else if (op == "-") a -= b;
            else if (op == "*") a *= b;
            else if (op == "/") a = y != 0 ? static_cast<double>(x / y) : 0.0;
            else if (op == "%") a = y != 0 ? static_cast<double>(x % y) : 0.0;
        }
        return a;
    }
};

// ── Types ───────────────────────────────────────────────────────────────

struct Type {
    std::string n; // "" = not known: left as written
    bool array = false;
    bool operator==(const Type& o) const = default;
    bool known() const { return !n.empty() && !array; }
};

// Base (f, i, u, b), size of a scalar or vector (0: neither), of a matrix
struct Shape {
    char base = 0;
    int dim = 0;
    int cols = 0, rows = 0;
};

Shape shape(const Type& t) {
    static const std::map<std::string, Shape> kShapes = [] {
        std::map<std::string, Shape> m{{"float", {'f', 1}}, {"int", {'i', 1}}, {"uint", {'u', 1}}, {"bool", {'b', 1}}};
        for (int i = 2; i <= 4; ++i) {
            const std::string d = std::to_string(i);
            m["vec" + d] = {'f', i};
            m["ivec" + d] = {'i', i};
            m["uvec" + d] = {'u', i};
            m["bvec" + d] = {'b', i};
            m["mat" + d] = {'f', 0, i, i};
            for (int j = 2; j <= 4; ++j) m["mat" + d + "x" + std::to_string(j)] = {'f', 0, i, j};
        }
        return m;
    }();
    if (!t.known()) return {};
    auto it = kShapes.find(t.n);
    return it == kShapes.end() ? Shape{} : it->second;
}

Type make(char base, int dim) {
    if (dim == 1) return {base == 'f' ? "float" : base == 'i' ? "int" : base == 'u' ? "uint" : "bool"};
    return {(base == 'f' ? "vec" : base == 'i' ? "ivec" : base == 'u' ? "uvec" : "bvec") + std::to_string(dim)};
}

struct Ex {
    std::string s;
    Type t;
    std::string root; // the variable it is (a part of), when it can be written to
};

// HLSL's implicit conversion of a value
Ex coerce(Ex e, const Type& to) {
    if (e.t == to || !e.t.known() || !to.known()) return e;
    const Shape a = shape(e.t), b = shape(to);
    if (a.cols && b.cols) return {to.n + "(" + e.s + ")", to, ""};
    if (!a.dim || !b.dim) return e;
    std::string s = e.s;
    if (a.dim > b.dim) s = "(" + s + ")." + std::string("xyzw").substr(0, static_cast<size_t>(b.dim));
    const int have = std::min(a.dim, b.dim);
    if (a.base != b.base || (have == 1 && b.dim > 1)) {
        s = (have == 1 && b.dim > 1 ? to.n : make(b.base, have).n) + "(" + s + ")";
    }
    if (have > 1 && have < b.dim) {
        s = to.n + "(" + s;
        for (int i = have; i < b.dim; ++i) s += ", 0";
        s += ")";
    }
    return {s, to, ""};
}

char wider(char a, char b) {
    for (char c : {'f', 'u', 'i'})
        if (a == c || b == c) return c;
    return 'b';
}

// ── The program, with types ─────────────────────────────────────────────

class Fixer {
public:
    explicit Fixer(Toks t, bool frag, const std::map<std::string, Type>* varyings) : t_(std::move(t)), frag_(frag), varyings_(varyings) {
        rename();
        t_.push_back({});
        scopes_.emplace_back();
        scopes_[0]["gl_Position"] = {"vec4"};
        scopes_[0]["gl_FragCoord"] = {"vec4"};
        scopes_[0]["gl_PointCoord"] = {"vec2"};
        scopes_[0]["gl_PointSize"] = {"float"};
        scopes_[0]["gl_VertexID"] = {"int"};
        scopes_[0]["gl_InstanceID"] = {"int"};
        scopes_[0]["gl_FrontFacing"] = {"bool"};
    }

    std::string run() {
        while (cur().k != K::End) global();
        return text();
    }
    const std::map<std::string, Type>& outputs() const { return outs_; }

private:
    Toks t_;
    size_t p_ = 0;
    bool frag_;
    const std::map<std::string, Type>* varyings_;

    struct Param { Type t; bool out = false; };
    struct Fn { Type ret; std::vector<Param> params; };
    std::vector<std::map<std::string, Type>> scopes_;
    std::map<std::string, std::vector<Fn>> fns_;
    std::map<std::string, std::map<std::string, Type>> structs_;
    Type ret_;

    struct Chunk { std::string s, var; bool body = false, main = false; };
    std::vector<Chunk> chunks_;
    struct Input { Type t; size_t chunk; std::string init; };
    std::map<std::string, Input> inputs_;  // in and uniform
    std::set<std::string> copied_;         // those that need a copy of their own
    std::map<std::string, Type> outs_;

    // HLSL's names for things, and words GLSL keeps for itself
    void rename() {
        static const std::map<std::string, std::string> kNames = {
            {"half", "float"}, {"fixed", "float"}, {"float1", "float"}, {"fmod", "mod"}, {"rsqrt", "inversesqrt"},
            {"tex2D", "texture"}, {"input", "input_v"}, {"output", "output_v"}, {"common", "common_v"},
            {"partition", "partition_v"}, {"active", "active_v"}, {"filter", "filter_v"}, {"sample", "sample_v"}};
        for (size_t i = 0; i < t_.size(); ++i) {
            Tok& t = t_[i];
            if (t.k != K::Id || (i > 0 && t_[i - 1].s == ".")) continue;
            if (auto it = kNames.find(t.s); it != kNames.end()) { t.s = it->second; continue; }
            for (const auto& [from, to] : {std::pair<std::string, std::string>{"float", "vec"}, {"half", "vec"}, {"fixed", "vec"},
                                           {"int", "ivec"}, {"uint", "uvec"}, {"bool", "bvec"}}) {
                if (t.s.compare(0, from.size(), from) != 0) continue;
                const std::string d = t.s.substr(from.size());
                auto size = [](char c) { return c >= '2' && c <= '4'; };
                if (d.size() == 1 && size(d[0])) t.s = to + d;
                else if (d.size() == 3 && size(d[0]) && d[1] == 'x' && size(d[2]) && to == "vec") t.s = d[0] == d[2] ? "mat" + d.substr(0, 1) : "mat" + d;
                break;
            }
        }
    }

    const Tok& cur(size_t n = 0) const { return t_[std::min(p_ + n, t_.size() - 1)]; }
    bool is(const char* s, size_t n = 0) const { return cur(n).s == s && cur(n).k != K::End; }
    bool eat(const char* s) {
        if (!is(s)) return false;
        ++p_;
        return true;
    }
    void need(const char* s) {
        if (!eat(s)) throw Error(std::string("expected ") + s + ", found " + (cur().k == K::End ? "the end" : cur().s) + near());
    }
    std::string near() const {
        std::string s = " near:";
        for (size_t i = p_ > 6 ? p_ - 6 : 0; i < p_ + 4 && i + 1 < t_.size(); ++i) s += " " + t_[i].s;
        return s;
    }
    std::string name() {
        if (cur().k != K::Id) throw Error("expected a name" + near());
        return t_[p_++].s;
    }

    bool type_name(size_t n = 0) const {
        const Tok& t = cur(n);
        return t.k == K::Id && (t.s == "void" || shape({t.s}).base || t.s.compare(0, 7, "sampler") == 0 ||
                                t.s.compare(0, 8, "isampler") == 0 || t.s.compare(0, 8, "usampler") == 0 || structs_.count(t.s));
    }
    static bool qualifier(const std::string& s) {
        static const std::set<std::string> k = {"const", "in", "out", "inout", "uniform", "flat", "smooth", "noperspective", "centroid",
                                                "highp", "mediump", "lowp", "invariant", "static", "precise", "layout"};
        return k.count(s) > 0;
    }
    Type var(const std::string& n) const {
        for (auto it = scopes_.rbegin(); it != scopes_.rend(); ++it)
            if (auto v = it->find(n); v != it->end()) return v->second;
        return {};
    }

    // ── Expressions

    Ex expr() {
        Ex a = assign();
        while (eat(",")) {
            Ex b = assign();
            a = {a.s + ", " + b.s, b.t, ""};
        }
        return a;
    }

    void written(const Ex& e) {
        if (!e.root.empty() && inputs_.count(e.root)) {
            bool local = false;
            for (size_t i = 1; i < scopes_.size(); ++i) local = local || scopes_[i].count(e.root);
            if (!local) copied_.insert(e.root);
        }
    }

    Ex assign() {
        Ex l = ternary();
        const std::string op = cur().s;
        static const std::set<std::string> kOps = {"=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="};
        if (cur().k != K::Op || !kOps.count(op)) return l;
        ++p_;
        Ex r = assign();
        written(l);
        if (op == "=") return {l.s + " = " + coerce(r, l.t).s, l.t, ""};
        const Shape a = shape(l.t), b = shape(r.t);
        if (a.dim && b.dim) {
            const std::string bin = op.substr(0, op.size() - 1);
            if ((a.base != 'f' && b.base == 'f') || (a.base == 'f' && op == "%=")) {
                return {l.s + " = " + coerce(binary({l.s, l.t, ""}, bin, {"(" + r.s + ")", r.t, ""}), l.t).s, l.t, ""};
            }
            r = coerce(r, make(a.base, b.dim == 1 ? 1 : a.dim));
        }
        return {l.s + " " + op + " " + r.s, l.t, ""};
    }

    static Ex boolean(const Ex& e) { return shape(e.t).dim ? coerce(e, {"bool"}) : e; }

    // Both sides as the one type they meet in
    static bool unify(Ex& a, Ex& b, bool numbers) {
        const Shape x = shape(a.t), y = shape(b.t);
        if (!x.dim || !y.dim) return false;
        char base = wider(x.base, y.base);
        if (numbers && base == 'b') base = 'i';
        const int dim = x.dim == 1 ? y.dim : y.dim == 1 ? x.dim : std::min(x.dim, y.dim);
        a = coerce(a, make(base, x.dim == 1 ? 1 : dim));
        b = coerce(b, make(base, y.dim == 1 ? 1 : dim));
        return true;
    }

    Ex ternary() {
        Ex c = level(0);
        if (!eat("?")) return c;
        Ex a = assign();
        need(":");
        Ex b = assign();
        if (unify(a, b, false)) {
            const Type t = make(shape(a.t).base, std::max(shape(a.t).dim, shape(b.t).dim));
            a = coerce(a, t);
            b = coerce(b, t);
        }
        return {boolean(c).s + " ? " + a.s + " : " + b.s, a.t, ""};
    }

    static int precedence(const std::string& op) {
        static const std::map<std::string, int> k = {{"||", 1}, {"^^", 2}, {"&&", 3}, {"|", 4},  {"^", 5},   {"&", 6},   {"==", 7},
                                                     {"!=", 7}, {"<", 8},  {">", 8},  {"<=", 8}, {">=", 8},  {"<<", 9},  {">>", 9},
                                                     {"+", 10}, {"-", 10}, {"*", 11}, {"/", 11}, {"%", 11}};
        auto it = k.find(op);
        return it == k.end() ? 0 : it->second;
    }

    Ex level(int min) {
        Ex a = unary();
        for (;;) {
            const int p = cur().k == K::Op ? precedence(cur().s) : 0;
            if (p == 0 || p < min) return a;
            const std::string op = t_[p_++].s;
            a = binary(a, op, level(p + 1));
        }
    }

    static Ex binary(Ex a, const std::string& op, Ex b) {
        const std::string mid = " " + op + " ";
        if (op == "||" || op == "&&" || op == "^^") return {boolean(a).s + mid + boolean(b).s, {"bool"}, ""};
        if (op == "==" || op == "!=") {
            if (unify(a, b, false)) {
                const Type t = make(shape(a.t).base, std::max(shape(a.t).dim, shape(b.t).dim));
                a = coerce(a, t);
                b = coerce(b, t);
            }
            return {a.s + mid + b.s, {"bool"}, ""};
        }
        if (op == "<" || op == ">" || op == "<=" || op == ">=") {
            if (unify(a, b, true)) {
                const int dim = std::max(shape(a.t).dim, shape(b.t).dim);
                if (dim > 1) {
                    const Type t = make(shape(a.t).base, dim);
                    const char* f = op == "<" ? "lessThan" : op == ">" ? "greaterThan" : op == "<=" ? "lessThanEqual" : "greaterThanEqual";
                    return {std::string(f) + "(" + coerce(a, t).s + ", " + coerce(b, t).s + ")", make('b', dim), ""};
                }
            }
            return {a.s + mid + b.s, {"bool"}, ""};
        }
        const Shape x = shape(a.t), y = shape(b.t);
        if (op == "|" || op == "&" || op == "^" || op == "<<" || op == ">>") {
            if (!x.dim || !y.dim) return {a.s + mid + b.s, {}, ""};
            if (x.base == 'f' || x.base == 'b') a = coerce(a, make('i', x.dim));
            if (y.base == 'f' || y.base == 'b') b = coerce(b, make('i', y.dim));
            if (op != "<<" && op != ">>") unify(a, b, true);
            return {a.s + mid + b.s, a.t, ""};
        }
        // Arithmetic. Matrices mostly go through mul(); these are the plain ones
        if (x.cols || y.cols) {
            Type t;
            if (x.cols && y.cols) t = x.rows == y.cols || op != "*" ? a.t : Type{};
            else if (x.cols) t = y.dim == 1 ? a.t : y.dim == x.cols && op == "*" ? make('f', x.rows) : Type{};
            else t = x.dim == 1 ? b.t : x.dim == y.rows && op == "*" ? make('f', y.cols) : Type{};
            return {a.s + mid + b.s, t, ""};
        }
        if (!unify(a, b, true)) return {a.s + mid + b.s, {}, ""};
        const Type t = make(shape(a.t).base, std::max(shape(a.t).dim, shape(b.t).dim));
        if (op == "%" && shape(t).base == 'f') return {"mod(" + coerce(a, t).s + ", " + b.s + ")", t, ""};
        return {a.s + mid + b.s, t, ""};
    }

    Ex unary() {
        if (cur().k == K::Op) {
            const std::string op = cur().s;
            if (op == "-" || op == "+" || op == "~") {
                ++p_;
                Ex e = unary();
                if (const Shape s = shape(e.t); s.base == 'b' || (op == "~" && s.base == 'f')) e = coerce(e, make('i', s.dim));
                return {op + (e.s[0] == op[0] ? " " : "") + e.s, e.t, ""};
            }
            if (op == "!") {
                ++p_;
                return {"!" + boolean(unary()).s, {"bool"}, ""};
            }
            if (op == "++" || op == "--") {
                ++p_;
                Ex e = unary();
                written(e);
                return {op + e.s, e.t, ""};
            }
            // (float3)x
            if (op == "(" && type_name(1) && is(")", 2)) {
                const Tok& n = cur(3);
                if (n.k == K::Id || n.k == K::Num || n.s == "(" || n.s == "-") {
                    const Type t{cur(1).s};
                    p_ += 3;
                    const Ex e = unary();
                    return coerce({"(" + e.s + ")", e.t, ""}, t);
                }
            }
        }
        return postfix(primary());
    }

    Ex postfix(Ex e) {
        for (;;) {
            if (eat(".")) {
                const std::string m = name();
                const Shape s = shape(e.t);
                if (is("(")) { // array.length()
                    ++p_;
                    need(")");
                    e = {e.s + "." + m + "()", {"int"}, ""};
                } else if (s.dim == 1) { // 1.0.xxx, only HLSL has it
                    e = coerce({"(" + e.s + ")", e.t, ""}, make(s.base, static_cast<int>(m.size())));
                } else if (s.dim) {
                    e = {e.s + "." + m, make(s.base, static_cast<int>(m.size())), e.root};
                } else {
                    Type t;
                    if (auto st = structs_.find(e.t.n); e.t.known() && st != structs_.end())
                        if (auto f = st->second.find(m); f != st->second.end()) t = f->second;
                    e = {e.s + "." + m, t, e.root};
                }
            } else if (eat("[")) {
                Ex i = expr();
                need("]");
                if (const Shape s = shape(i.t); s.dim && (s.base == 'f' || s.base == 'b' || s.dim > 1)) i = coerce(i, {"int"});
                const Shape s = shape(e.t);
                const Type t = e.t.array ? Type{e.t.n} : s.cols ? make('f', s.rows) : s.dim > 1 ? make(s.base, 1) : Type{};
                e = {e.s + "[" + i.s + "]", t, e.root};
            } else if (is("++") || is("--")) {
                written(e);
                e = {e.s + t_[p_++].s, e.t, ""};
            } else {
                return e;
            }
        }
    }

    std::vector<Ex> args(const char* close) {
        std::vector<Ex> a;
        if (eat(close)) return a;
        do {
            if (is("void") && is(close, 1)) ++p_;
            else a.push_back(assign());
        } while (eat(","));
        need(close);
        return a;
    }
    static std::string join(const std::vector<Ex>& a) {
        std::string s;
        for (const Ex& e : a) s += (s.empty() ? "" : ", ") + e.s;
        return s;
    }

    Ex primary() {
        const Tok t = cur();
        if (t.k == K::Num) {
            ++p_;
            const bool hex = t.s.size() > 1 && (t.s[1] == 'x' || t.s[1] == 'X');
            if (!hex && t.s.find_first_of(".eEfFhH") != std::string::npos) {
                std::string s = t.s;
                while (!s.empty() && std::isalpha(static_cast<unsigned char>(s.back()))) s.pop_back();
                if (s.find_first_of(".eE") == std::string::npos) s += ".0";
                return {s, {"float"}, ""};
            }
            return {t.s, {t.s.back() == 'u' || t.s.back() == 'U' ? "uint" : "int"}, ""};
        }
        if (eat("(")) {
            const Ex e = expr();
            need(")");
            return {"(" + e.s + ")", e.t, ""};
        }
        if (t.k != K::Id) throw Error("unexpected " + (t.k == K::End ? std::string("end") : t.s) + near());
        ++p_;
        if (t.s == "true" || t.s == "false") return {t.s, {"bool"}, ""};
        if (is("(") && (shape({t.s}).base || structs_.count(t.s))) {
            ++p_;
            return construct({t.s}, args(")"));
        }
        if (is("[") && shape({t.s}).base) { // vec2[4](...)
            std::string s = t.s + "[";
            ++p_;
            if (!is("]")) s += expr().s;
            need("]");
            need("(");
            std::vector<Ex> a = args(")");
            for (Ex& e : a) e = coerce(e, {t.s});
            return {s + "](" + join(a) + ")", {t.s, true}, ""};
        }
        if (eat("(")) return call(t.s, args(")"));
        return {t.s, var(t.s), t.s};
    }

    static Ex construct(const Type& t, std::vector<Ex> a) {
        const Shape s = shape(t);
        if (s.dim > 1) {
            // Exactly as many parts as it holds
            int have = 0;
            bool sure = true;
            std::vector<Ex> b;
            for (Ex& e : a) {
                const int d = shape(e.t).dim;
                if (!d) sure = false;
                if (sure && have >= s.dim) break;
                have += d;
                b.push_back(e);
            }
            if (sure && have < s.dim && !(b.size() == 1 && have == 1))
                for (; have < s.dim; ++have) b.push_back({"0", {"int"}, ""});
            a = std::move(b);
        }
        return {t.n + "(" + join(a) + ")", t, ""};
    }

    Ex call(const std::string& f, std::vector<Ex> a) {
        if (auto it = fns_.find(f); it != fns_.end()) {
            const Fn* best = nullptr;
            int cost = 0;
            for (const Fn& fn : it->second) {
                if (fn.params.size() != a.size()) continue;
                int c = 0;
                for (size_t i = 0; i < a.size(); ++i) c += distance(a[i].t, fn.params[i].t);
                if (!best || c < cost) { best = &fn; cost = c; }
            }
            if (best) {
                for (size_t i = 0; i < a.size(); ++i) {
                    if (best->params[i].out) written(a[i]);
                    else a[i] = coerce(a[i], best->params[i].t);
                }
                return {f + "(" + join(a) + ")", best->ret, ""};
            }
            return {f + "(" + join(a) + ")", {}, ""};
        }
        return builtin(f, std::move(a));
    }

    static int distance(const Type& a, const Type& b) {
        if (a == b) return 0;
        if (!a.known() || !b.known()) return a.array != b.array ? 100 : 1;
        const Shape x = shape(a), y = shape(b);
        if (x.cols && y.cols) return 5;
        if (!x.dim || !y.dim) return 100;
        return (x.base != y.base ? 1 : 0) + (x.dim == y.dim ? 0 : x.dim > y.dim ? 2 : x.dim == 1 ? 3 : 20);
    }

    static Ex builtin(const std::string& f, std::vector<Ex> a) {
        auto done = [&](const Type& t) { return Ex{f + "(" + join(a) + ")", t, ""}; };
        if (f.compare(0, 7, "texture") == 0 || f == "texelFetch") {
            const std::string s = a.empty() ? "" : a[0].t.n;
            const bool shadow = s.find("Shadow") != std::string::npos;
            const int dim = s == "sampler2D" ? 2 : s == "sampler2DShadow" || s == "sampler3D" || s == "samplerCube" ? 3 : 0;
            if (f == "textureSize") return done(dim == 2 ? Type{"ivec2"} : Type{});
            if (dim && a.size() > 1 && f != "textureProj") a[1] = coerce(a[1], make(f == "texelFetch" ? 'i' : 'f', dim));
            if (a.size() > 2 && shape(a[2].t).dim == 1) a[2] = coerce(a[2], {f == "texelFetch" ? "int" : "float"});
            return done({shadow ? "float" : "vec4"});
        }
        static const std::set<std::string> kSame = {
            "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh", "radians", "degrees", "exp",
            "log", "exp2", "log2", "sqrt", "inversesqrt", "abs", "sign", "floor", "ceil", "trunc", "round", "roundEven", "fract",
            "normalize", "dFdx", "dFdy", "fwidth", "pow", "mod", "min", "max", "clamp", "mix", "step", "smoothstep", "faceforward",
            "reflect", "refract", "distance", "dot", "cross", "length"};
        if (kSame.count(f) && !a.empty()) {
            int dim = 0;
            char base = 'b';
            for (const Ex& e : a) {
                const Shape s = shape(e.t);
                if (!s.dim) return done({});
                base = wider(base, s.base);
                if (s.dim > 1) dim = dim ? std::min(dim, s.dim) : s.dim;
            }
            if (!dim) dim = 1;
            if (f == "cross") dim = 3;
            if (base == 'b' || !(f == "min" || f == "max" || f == "clamp" || f == "abs" || f == "sign")) base = 'f';
            // Where GLSL takes one number for a whole vector
            auto scalar = [&](size_t i) { return i < a.size() && shape(a[i].t).dim == 1; };
            for (size_t i = 0; i < a.size(); ++i) {
                bool one = false;
                if (scalar(i)) {
                    if (f == "min" || f == "max" || f == "mod") one = i == 1;
                    else if (f == "clamp") one = i > 0 && scalar(1) && scalar(2);
                    else if (f == "mix" || f == "refract") one = i == 2;
                    else if (f == "step") one = i == 0;
                    else if (f == "smoothstep") one = i < 2 && scalar(0) && scalar(1);
                }
                const bool index = f == "refract" && i == 2;
                Ex e = a[i];
                if (!one && scalar(i)) e.t = shape(e.t).base ? e.t : Type{};
                a[i] = coerce(e, make(base, one || index ? 1 : dim));
            }
            if (f == "dot" || f == "distance" || f == "length") return done({"float"});
            return done(make(base, dim));
        }
        if (f == "any" || f == "all") return done({"bool"});
        if (f == "not" || f == "transpose" || f == "inverse" || f == "matrixCompMult") {
            const Shape s = a.empty() ? Shape{} : shape(a[0].t);
            return done(f == "transpose" && s.cols != s.rows ? Type{} : a.empty() ? Type{} : a[0].t);
        }
        if (f == "lessThan" || f == "lessThanEqual" || f == "greaterThan" || f == "greaterThanEqual" || f == "equal" || f == "notEqual") {
            const int d = a.empty() ? 0 : shape(a[0].t).dim;
            return done(d ? make('b', d) : Type{});
        }
        if (f == "determinant") return done({"float"});
        return done({});
    }

    // ── Declarations and statements

    // The rest of "type a = 1, b[2], ...;" after the type
    std::string declare(const Type& type, bool global, const std::string& storage, std::vector<std::string>& names) {
        std::string s;
        do {
            const std::string n = name();
            Type t = type;
            s += (s.empty() ? " " : ", ") + n;
            if (eat("[")) {
                t.array = true;
                s += "[";
                if (!is("]")) s += expr().s;
                need("]");
                s += "]";
            }
            if (eat("=")) {
                if (eat("{")) { // {1, 2}, as HLSL fills an array
                    std::vector<Ex> a;
                    while (!eat("}")) {
                        a.push_back(assign());
                        eat(",");
                    }
                    if (t.array) {
                        for (Ex& e : a) e = coerce(e, {t.n});
                        s += " = " + t.n + "[](" + join(a) + ")";
                    } else {
                        s += " = " + construct(t, a).s;
                    }
                } else {
                    const Ex e = assign();
                    if (!(global && storage == "uniform")) s += " = " + coerce(e, t).s;
                }
            }
            scopes_.back()[n] = t; // after its own value: "float x = x;"
            names.push_back(n);
        } while (eat(","));
        need(";");
        return s + ";";
    }

    std::string qualifiers(std::string& storage) {
        std::string s;
        while (cur().k == K::Id && qualifier(cur().s)) {
            const std::string q = t_[p_++].s;
            if (q == "static") continue;
            if (q == "in" || q == "out" || q == "inout" || q == "uniform") storage = q;
            s += q;
            if (q == "layout") {
                need("(");
                s += "(";
                while (!is(")")) {
                    if (cur().k == K::End) throw Error("layout without its )");
                    s += t_[p_++].s;
                }
                ++p_;
                s += ")";
            }
            s += " ";
        }
        return s;
    }

    void global() {
        if (eat(";")) return;
        if (eat("precision")) {
            std::string s = "precision";
            while (!is(";") && cur().k != K::End) s += " " + t_[p_++].s;
            need(";");
            chunks_.push_back({s + ";", ""});
            return;
        }
        if (eat("struct")) {
            const std::string n = name();
            auto& members = structs_[n];
            std::string s = "struct " + n + " {";
            need("{");
            while (!eat("}")) {
                std::string storage, q = qualifiers(storage);
                const Type t{name()};
                scopes_.emplace_back();
                std::vector<std::string> names;
                s += " " + q + t.n + declare(t, false, "", names);
                for (const auto& m : names) members[m] = scopes_.back()[m];
                scopes_.pop_back();
            }
            need(";");
            chunks_.push_back({s + " };", ""});
            return;
        }
        std::string storage;
        const std::string q = qualifiers(storage);
        if (!type_name()) throw Error("not a type: " + cur().s + near());
        Type type{name()};
        std::string dims;
        if (eat("[")) {
            type.array = true;
            dims = "[" + (is("]") ? std::string() : expr().s) + "]";
            need("]");
        }
        if (cur().k == K::Id && is("(", 1)) {
            function(type);
            return;
        }
        if ((storage == "in" || storage == "uniform" || storage == "out") && dims.empty()) {
            // One each, so that a copy can follow
            do {
                const std::string n = name();
                Type t = type;
                std::string d;
                if (eat("[")) {
                    t.array = true;
                    d = "[" + expr().s + "]";
                    need("]");
                }
                if (eat("=")) assign();
                scopes_[0][n] = t;
                std::string line = q + type.n + " " + n + d + ";";
                if (storage == "out") outs_[n] = t;
                else {
                    std::string init = n;
                    if (frag_ && storage == "in" && varyings_) {
                        auto v = varyings_->find(n);
                        if (v == varyings_->end()) {
                            if (shape(t).dim) {
                                line.clear();
                                init = t.n + "(0)";
                                copied_.insert(n);
                            }
                        } else if (!(v->second == t) && shape(t).dim && shape(v->second).dim) {
                            line = q + v->second.n + " " + n + ";";
                            init = coerce({n, v->second, ""}, t).s;
                            copied_.insert(n);
                        }
                    }
                    inputs_[n] = {t, chunks_.size(), init};
                }
                chunks_.push_back({line, n});
            } while (eat(","));
            need(";");
            return;
        }
        std::vector<std::string> names;
        const std::string rest = declare(type, true, storage, names);
        chunks_.push_back({q + type.n + dims + rest, ""});
    }

    void function(const Type& ret) {
        const std::string n = name();
        need("(");
        Fn fn;
        fn.ret = ret;
        std::map<std::string, Type> locals;
        std::string s = ret.n + " " + n + "(";
        if (is("void") && is(")", 1)) ++p_;
        while (!eat(")")) {
            std::string storage, q = qualifiers(storage);
            if (!type_name()) throw Error("not a type: " + cur().s + near());
            Param p{{name()}, storage == "out" || storage == "inout"};
            if (!fn.params.empty()) s += ", ";
            if (storage == "uniform") q.clear();
            s += q + p.t.n;
            std::string pn;
            if (cur().k == K::Id) pn = name();
            s += " " + pn;
            if (eat("[")) {
                p.t.array = true;
                s += "[" + expr().s + "]";
                need("]");
            }
            if (!pn.empty()) locals[pn] = p.t;
            fn.params.push_back(p);
            eat(",");
        }
        s += ")";
        auto& list = fns_[n];
        if (std::none_of(list.begin(), list.end(), [&](const Fn& o) {
                return o.params.size() == fn.params.size() &&
                       std::equal(o.params.begin(), o.params.end(), fn.params.begin(), [](const Param& a, const Param& b) { return a.t == b.t; });
            })) list.push_back(fn);
        if (eat(";")) {
            chunks_.push_back({s + ";", "", true});
            return;
        }
        scopes_.push_back(std::move(locals));
        ret_ = ret;
        need("{");
        std::string body;
        while (!eat("}")) body += statement();
        scopes_.pop_back();
        if (n == "main") {
            chunks_.push_back({s + " {\n", "", true, true});
            chunks_.push_back({body + "}", "", true});
        } else {
            chunks_.push_back({s + " {\n" + body + "}", "", true});
        }
    }

    std::string statement() {
        if (cur().k == K::End) throw Error("the source ends inside a function");
        if (eat(";")) return ";\n";
        if (eat("{")) {
            scopes_.emplace_back();
            std::string s = "{\n";
            while (!eat("}")) s += statement();
            scopes_.pop_back();
            return s + "}\n";
        }
        if (eat("if")) {
            need("(");
            const Ex c = expr();
            need(")");
            std::string s = "if (" + boolean(c).s + ") " + statement();
            if (eat("else")) s += "else " + statement();
            return s;
        }
        if (eat("while")) {
            need("(");
            const Ex c = expr();
            need(")");
            return "while (" + boolean(c).s + ") " + statement();
        }
        if (eat("do")) {
            std::string s = "do " + statement();
            need("while");
            need("(");
            const Ex c = expr();
            need(")");
            need(";");
            return s + "while (" + boolean(c).s + ");\n";
        }
        if (eat("for")) {
            need("(");
            scopes_.emplace_back();
            std::string s = "for (" + simple();
            if (!is(";")) s += " " + boolean(expr()).s;
            need(";");
            s += ";";
            if (!is(")")) s += " " + expr().s;
            need(")");
            s += ") " + statement();
            scopes_.pop_back();
            return s;
        }
        if (eat("switch")) {
            need("(");
            const Ex c = expr();
            need(")");
            return "switch (" + coerce(c, {shape(c.t).base == 'u' ? "uint" : "int"}).s + ") " + statement();
        }
        if (eat("case")) {
            const Ex c = expr();
            need(":");
            return "case " + c.s + ":\n";
        }
        if (is("default") && is(":", 1)) {
            p_ += 2;
            return "default:\n";
        }
        if (eat("return")) {
            if (eat(";")) return "return;\n";
            const Ex e = expr();
            need(";");
            return "return " + coerce(e, ret_).s + ";\n";
        }
        if (is("break") || is("continue") || is("discard")) {
            const std::string s = t_[p_++].s;
            need(";");
            return s + ";\n";
        }
        return simple() + "\n";
    }

    // A declaration or an expression, with its ;
    std::string simple() {
        if (eat(";")) return ";";
        const bool decl = (cur().k == K::Id && qualifier(cur().s)) || (type_name() && (cur(1).k == K::Id || (is("[", 1) && declares_array())));
        if (!decl) {
            const Ex e = expr();
            need(";");
            return e.s + ";";
        }
        std::string storage;
        const std::string q = qualifiers(storage);
        Type t{name()};
        std::string dims;
        if (eat("[")) {
            t.array = true;
            dims = "[" + (is("]") ? std::string() : expr().s) + "]";
            need("]");
        }
        std::vector<std::string> names;
        return q + t.n + dims + declare(t, false, "", names);
    }
    bool declares_array() const { // "vec2[4] x", not "vec2[4](...)"
        size_t n = 2;
        while (!is("]", n) && cur(n).k != K::End) ++n;
        return cur(n + 1).k == K::Id;
    }

    // ── Output

    std::string text() const {
        std::string init;
        std::map<size_t, std::string> after;
        for (const auto& n : copied_) {
            const Input& in = inputs_.at(n);
            if (!shape(in.t).dim) throw Error("writes to " + n);
            after[in.chunk] = in.t.n + " " + n + "_rw;\n";
            init += n + "_rw = " + in.init + ";\n";
        }
        std::string s;
        for (size_t i = 0; i < chunks_.size(); ++i) {
            s += (chunks_[i].body ? copies(chunks_[i].s) : chunks_[i].s) + "\n";
            if (auto a = after.find(i); a != after.end()) s += a->second;
            if (chunks_[i].main) s += init;
        }
        return s;
    }

    // Every use of a copied input means the copy
    std::string copies(const std::string& s) const {
        if (copied_.empty()) return s;
        std::string out;
        for (size_t i = 0; i < s.size();) {
            if (!id_char(s[i])) { out += s[i++]; continue; }
            size_t j = i;
            while (j < s.size() && id_char(s[j])) ++j;
            const std::string w = s.substr(i, j - i);
            out += w;
            if ((i == 0 || s[i - 1] != '.') && copied_.count(w)) out += "_rw";
            i = j;
        }
        return out;
    }
};

} // namespace

bool repair_glsl(std::string& vert, std::string& frag) {
    try {
        Preprocessor pv, pf;
        Fixer v(pv.run(vert), false, nullptr);
        const std::string vs = pv.header + v.run();
        Fixer f(pf.run(frag), true, &v.outputs());
        const std::string fs = pf.header + f.run();
        vert = vs;
        frag = fs;
        return true;
    } catch (const std::exception& e) {
        std::cerr << "[shader] cannot be repaired: " << e.what() << "\n";
        return false;
    }
}

} // namespace sw
