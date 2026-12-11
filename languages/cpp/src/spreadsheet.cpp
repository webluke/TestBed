// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// The file is read whole; cells are indexed by (column, row) in a std::unordered_map keyed by one
// 64-bit integer. Each formula is tokenised and parsed by recursive descent (one member function
// per grammar rule) into an expression tree of std::unique_ptr<Node>. While parsing, a ref is
// resolved to its cell index (-1 = not in the file, value 0) and a range is expanded into the
// std::vector of its defined cells in row-major order; those also serve as the dependency lists.
//
// Evaluation order is Kahn's algorithm over the formula cells with an explicit std::deque, so the
// 10,000-cell reference chain never recurses over cells; formula cells the queue never reaches are
// on or behind a cycle and become #CYCLE. Recursion happens only inside one formula's tree. A value
// is a double plus an error code (std::optional would not carry which error); the first error found
// left to right wins. Numbers are parsed with std::strtod (correctly rounded) and printed with
// "%.10g" through std::snprintf, which is the format the spec spells out (-0 printed as 0).
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <fstream>
#include <iostream>
#include <iterator>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace {

enum class Err { None, Cycle, Div0, Num };

struct Value {
    double v = 0;
    Err err = Err::None;
};

Value num(double v) { return {v, Err::None}; }
Value error(Err e) { return {0, e}; }
Value finite_or_num(double v) { return std::isfinite(v) ? num(v) : error(Err::Num); }

const char* error_name(Err e)
{
    switch (e) {
    case Err::Cycle: return "#CYCLE";
    case Err::Div0: return "#DIV/0";
    case Err::Num: return "#NUM";
    default: return "";
    }
}

enum class Fn { Sum, Avg, Min, Max, If, Round, Abs };

struct Node {
    enum class Kind { Num, Ref, Range, Neg, Bin, Call } kind;
    double number = 0;                       // Num
    int cell = -1;                           // Ref
    std::vector<int> cells;                  // Range: defined cells, row-major
    std::string op;                          // Bin: + - * / ^ < > <= >= = <>
    Fn fn = Fn::Sum;                         // Call
    std::vector<std::unique_ptr<Node>> kids; // Neg: 1, Bin: 2, Call: arguments

    explicit Node(Kind k) : kind(k) {}
};

struct Cell {
    std::string_view ref;                    // "B12"
    std::size_t col_len = 0;
    std::int64_t col = 0, row = 0;
    std::unique_ptr<Node> formula;           // null for a number cell
    Value value;
    bool done = false;
};

std::uint64_t key_of(std::int64_t col, std::int64_t row) { return std::uint64_t(col) << 40 | std::uint64_t(row); }

class Sheet {
public:
    std::vector<Cell> cells;
    std::unordered_map<std::uint64_t, int> index;

    int find(std::int64_t col, std::int64_t row) const
    {
        auto it = index.find(key_of(col, row));
        return it == index.end() ? -1 : it->second;
    }

    std::unique_ptr<Node> parse(std::string_view text)
    {
        s_ = text;
        pos_ = 0;
        next();
        auto root = compare();
        if (tok_ != Tok::End) fail();
        return root;
    }

    Value eval(const Node& n) const;

private:
    enum class Tok { End, Num, Ref, Name, Op };
    std::string_view s_;
    std::size_t pos_ = 0;
    Tok tok_ = Tok::End;
    std::string_view text_;                  // the token's text
    double num_ = 0;
    std::int64_t col_ = 0, row_ = 0;

    [[noreturn]] void fail() const { throw std::runtime_error("bad formula: " + std::string(s_)); }

    static bool upper(char c) { return c >= 'A' && c <= 'Z'; }
    static bool digit(char c) { return c >= '0' && c <= '9'; }

    void next()
    {
        while (pos_ < s_.size() && s_[pos_] == ' ') ++pos_;
        if (pos_ == s_.size()) {
            tok_ = Tok::End;
            return;
        }
        const std::size_t start = pos_;
        if (digit(s_[pos_])) {                                // [0-9]+ ( . [0-9]+ )?
            while (pos_ < s_.size() && digit(s_[pos_])) ++pos_;
            if (pos_ + 1 < s_.size() && s_[pos_] == '.' && digit(s_[pos_ + 1])) {
                ++pos_;
                while (pos_ < s_.size() && digit(s_[pos_])) ++pos_;
            }
            tok_ = Tok::Num;
            num_ = std::strtod(std::string(s_.substr(start, pos_ - start)).c_str(), nullptr);
        } else if (upper(s_[pos_])) {                         // ref or function name
            col_ = 0;
            while (pos_ < s_.size() && upper(s_[pos_])) col_ = col_ * 26 + (s_[pos_++] - 'A' + 1);
            if (pos_ < s_.size() && digit(s_[pos_])) {
                row_ = 0;
                while (pos_ < s_.size() && digit(s_[pos_])) row_ = row_ * 10 + (s_[pos_++] - '0');
                tok_ = Tok::Ref;
            } else {
                tok_ = Tok::Name;
            }
        } else {
            const std::string_view two = s_.substr(pos_, 2);
            pos_ += (two == "<=" || two == ">=" || two == "<>") ? 2 : 1;
            if (std::string_view("+-*/^(),:<>=").find(s_[start]) == std::string_view::npos) fail();
            tok_ = Tok::Op;
        }
        text_ = s_.substr(start, pos_ - start);
    }

    bool is(std::string_view op) const { return tok_ == Tok::Op && text_ == op; }

    void expect(std::string_view op)
    {
        if (!is(op)) fail();
        next();
    }

    static std::unique_ptr<Node> bin(std::string op, std::unique_ptr<Node> a, std::unique_ptr<Node> b)
    {
        auto n = std::make_unique<Node>(Node::Kind::Bin);
        n->op = std::move(op);
        n->kids.push_back(std::move(a));
        n->kids.push_back(std::move(b));
        return n;
    }

    // compare = additive [ ( "<" | ">" | "<=" | ">=" | "=" | "<>" ) additive ]
    std::unique_ptr<Node> compare()
    {
        auto a = additive();
        if (tok_ == Tok::Op && (is("<") || is(">") || is("<=") || is(">=") || is("=") || is("<>"))) {
            std::string op(text_);
            next();
            return bin(op, std::move(a), additive());
        }
        return a;
    }

    std::unique_ptr<Node> additive()
    {
        auto a = term();
        while (is("+") || is("-")) {
            std::string op(text_);
            next();
            a = bin(op, std::move(a), term());
        }
        return a;
    }

    std::unique_ptr<Node> term()
    {
        auto a = unary();
        while (is("*") || is("/")) {
            std::string op(text_);
            next();
            a = bin(op, std::move(a), unary());
        }
        return a;
    }

    // unary = "-" unary | power ;  power = primary [ "^" unary ]
    std::unique_ptr<Node> unary()
    {
        if (is("-")) {
            next();
            auto n = std::make_unique<Node>(Node::Kind::Neg);
            n->kids.push_back(unary());
            return n;
        }
        auto base = primary();
        if (is("^")) {
            next();
            return bin("^", std::move(base), unary());
        }
        return base;
    }

    std::unique_ptr<Node> primary()
    {
        if (tok_ == Tok::Num) {
            auto n = std::make_unique<Node>(Node::Kind::Num);
            n->number = num_;
            next();
            return n;
        }
        if (tok_ == Tok::Ref) {
            auto n = std::make_unique<Node>(Node::Kind::Ref);
            n->cell = find(col_, row_);
            next();
            return n;
        }
        if (tok_ == Tok::Name) {
            static const std::pair<std::string_view, Fn> names[] = {
                {"SUM", Fn::Sum}, {"AVG", Fn::Avg}, {"MIN", Fn::Min}, {"MAX", Fn::Max},
                {"IF", Fn::If}, {"ROUND", Fn::Round}, {"ABS", Fn::Abs}};
            auto it = std::find_if(std::begin(names), std::end(names), [&](const auto& p) { return p.first == text_; });
            if (it == std::end(names)) fail();
            auto n = std::make_unique<Node>(Node::Kind::Call);
            n->fn = it->second;
            next();
            expect("(");
            n->kids.push_back(argument());
            while (is(",")) {
                next();
                n->kids.push_back(argument());
            }
            expect(")");
            const std::size_t argc = n->kids.size();
            if ((n->fn == Fn::If && argc != 3) || (n->fn == Fn::Round && argc != 2) || (n->fn == Fn::Abs && argc != 1)) fail();
            return n;
        }
        if (is("(")) {
            next();
            auto n = compare();
            expect(")");
            return n;
        }
        fail();
    }

    // arg = ref ":" ref | compare
    std::unique_ptr<Node> argument()
    {
        if (tok_ == Tok::Ref) {
            const std::size_t save_pos = pos_;
            const std::string_view save_text = text_;
            std::int64_t c1 = col_, r1 = row_;
            next();
            if (is(":")) {
                next();
                if (tok_ != Tok::Ref) fail();
                std::int64_t c2 = col_, r2 = row_;
                next();
                auto n = std::make_unique<Node>(Node::Kind::Range);
                for (std::int64_t r = std::min(r1, r2); r <= std::max(r1, r2); ++r)
                    for (std::int64_t c = std::min(c1, c2); c <= std::max(c1, c2); ++c)
                        if (int j = find(c, r); j >= 0) n->cells.push_back(j);
                return n;
            }
            pos_ = save_pos;                                  // not a range: back to the ref
            text_ = save_text;
            tok_ = Tok::Ref;
            col_ = c1;
            row_ = r1;
        }
        return compare();
    }
};

// ROUND(x, n): half away from zero to n decimals, exactly the double operations of the spec.
Value round_fn(double x, double d)
{
    if (std::fabs(d) >= 16) return error(Err::Num);           // |trunc(n)| > 15
    const int k = int(d);                                     // truncates toward zero
    double m = 1;
    for (int i = 0; i < std::abs(k); ++i) m *= 10;
    const double t = k >= 0 ? std::fabs(x) * m + 0.5 : std::fabs(x) / m + 0.5;
    if (!std::isfinite(t)) return error(Err::Num);
    const double r = k >= 0 ? std::floor(t) / m : std::floor(t) * m;
    return num(x < 0 ? -r : r);
}

Value Sheet::eval(const Node& n) const
{
    switch (n.kind) {
    case Node::Kind::Num: return num(n.number);
    case Node::Kind::Ref: return n.cell >= 0 ? cells[std::size_t(n.cell)].value : num(0);
    case Node::Kind::Range: return error(Err::Num);           // only valid as a function argument
    case Node::Kind::Neg: {
        Value v = eval(*n.kids[0]);
        return v.err != Err::None ? v : num(-v.v);
    }
    case Node::Kind::Bin: {
        Value a = eval(*n.kids[0]);
        if (a.err != Err::None) return a;
        Value b = eval(*n.kids[1]);
        if (b.err != Err::None) return b;
        const std::string& op = n.op;
        if (op == "+") return finite_or_num(a.v + b.v);
        if (op == "-") return finite_or_num(a.v - b.v);
        if (op == "*") return finite_or_num(a.v * b.v);
        if (op == "/") return b.v == 0 ? error(Err::Div0) : finite_or_num(a.v / b.v);
        if (op == "^") return finite_or_num(std::pow(a.v, b.v));
        if (op == "<") return num(a.v < b.v);
        if (op == ">") return num(a.v > b.v);
        if (op == "<=") return num(a.v <= b.v);
        if (op == ">=") return num(a.v >= b.v);
        if (op == "=") return num(a.v == b.v);
        return num(a.v != b.v);
    }
    case Node::Kind::Call: break;
    }
    switch (n.fn) {
    case Fn::If: {
        Value c = eval(*n.kids[0]);
        if (c.err != Err::None) return c;
        return eval(*n.kids[c.v != 0 ? 1 : 2]);              // only the chosen branch
    }
    case Fn::Abs: {
        Value v = eval(*n.kids[0]);
        return v.err != Err::None ? v : num(std::fabs(v.v));
    }
    case Fn::Round: {
        Value x = eval(*n.kids[0]);
        if (x.err != Err::None) return x;
        Value d = eval(*n.kids[1]);
        return d.err != Err::None ? d : round_fn(x.v, d.v);
    }
    default: break;
    }
    // SUM / AVG / MIN / MAX: values argument by argument, ranges row-major; the first error wins.
    double sum = 0, lo = 0, hi = 0;
    std::size_t count = 0;
    auto take = [&](double v) {
        sum += v;
        lo = count == 0 ? v : std::min(lo, v);
        hi = count == 0 ? v : std::max(hi, v);
        ++count;
    };
    for (const auto& arg : n.kids) {
        if (arg->kind == Node::Kind::Range) {
            for (int c : arg->cells) {
                const Value& v = cells[std::size_t(c)].value;
                if (v.err != Err::None) return v;
                take(v.v);
            }
        } else {
            Value v = eval(*arg);
            if (v.err != Err::None) return v;
            take(v.v);
        }
    }
    switch (n.fn) {
    case Fn::Sum: return finite_or_num(sum);
    case Fn::Avg: return count ? finite_or_num(sum / double(count)) : error(Err::Div0);
    case Fn::Min: return num(count ? lo : 0);
    default: return num(count ? hi : 0);
    }
}

// Appends every cell node n mentions (refs and ranges, in every branch).
void collect(const Node& n, std::vector<int>& deps)
{
    if (n.kind == Node::Kind::Ref && n.cell >= 0) deps.push_back(n.cell);
    if (n.kind == Node::Kind::Range) deps.insert(deps.end(), n.cells.begin(), n.cells.end());
    for (const auto& k : n.kids) collect(*k, deps);
}

// %.10g, with 0 and -0 both printed as "0"; errors by name.
std::string format(const Value& v)
{
    if (v.err != Err::None) return error_name(v.err);
    if (v.v == 0) return "0";
    char buf[32];
    std::snprintf(buf, sizeof buf, "%.10g", v.v);
    return buf;
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: spreadsheet sheet.txt\n";
        return 2;
    }
    try {
        std::ifstream in(argv[1], std::ios::binary);
        if (!in) throw std::runtime_error("cannot open the sheet");
        const std::string text{std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};

        Sheet sheet;
        std::vector<std::string_view> contents;
        for (std::size_t pos = 0; pos < text.size();) {      // pass 1: cells and their index
            std::size_t nl = text.find('\n', pos);
            if (nl == std::string::npos) nl = text.size();
            const std::string_view line(text.data() + pos, nl - pos);
            const std::size_t eq = line.find('=');
            if (eq == std::string_view::npos) throw std::runtime_error("line without '='");
            Cell c;
            c.ref = line.substr(0, eq);
            while (c.col_len < eq && c.ref[c.col_len] >= 'A' && c.ref[c.col_len] <= 'Z')
                c.col = c.col * 26 + (c.ref[c.col_len++] - 'A' + 1);
            for (std::size_t i = c.col_len; i < eq; ++i) c.row = c.row * 10 + (c.ref[i] - '0');
            sheet.index[key_of(c.col, c.row)] = int(sheet.cells.size());
            sheet.cells.push_back(std::move(c));
            contents.push_back(line.substr(eq + 1));
            pos = nl + 1;
        }

        std::size_t formulas = 0;                             // pass 2: parse (refs need the index)
        for (std::size_t i = 0; i < sheet.cells.size(); ++i) {
            Cell& c = sheet.cells[i];
            if (!contents[i].empty() && contents[i][0] == '=') {
                ++formulas;
                c.formula = sheet.parse(contents[i].substr(1));
            } else {
                c.value = num(std::strtod(std::string(contents[i]).c_str(), nullptr));
                c.done = true;
            }
        }

        // Kahn's algorithm: waiting = unfinished formula cells each cell depends on.
        const std::size_t n = sheet.cells.size();
        std::vector<int> waiting(n, 0);
        std::vector<std::vector<int>> users(n);
        std::vector<int> deps;
        for (std::size_t i = 0; i < n; ++i) {
            if (!sheet.cells[i].formula) continue;
            deps.clear();
            collect(*sheet.cells[i].formula, deps);
            for (int d : deps)
                if (sheet.cells[std::size_t(d)].formula) {
                    ++waiting[i];
                    users[std::size_t(d)].push_back(int(i));
                }
        }
        std::deque<int> ready;
        for (std::size_t i = 0; i < n; ++i)
            if (sheet.cells[i].formula && waiting[i] == 0) ready.push_back(int(i));
        while (!ready.empty()) {
            const std::size_t i = std::size_t(ready.front());
            ready.pop_front();
            sheet.cells[i].value = sheet.eval(*sheet.cells[i].formula);
            sheet.cells[i].done = true;
            for (int u : users[i])
                if (--waiting[std::size_t(u)] == 0) ready.push_back(u);
        }
        std::size_t cycles = 0, errors = 0;
        for (Cell& c : sheet.cells) {
            if (!c.done) {
                c.value = error(Err::Cycle);
                ++cycles;
            }
            errors += c.value.err != Err::None;
        }

        std::string out = "cells=" + std::to_string(n) + "\nformulas=" + std::to_string(formulas) +
                          "\nerrors=" + std::to_string(errors) + "\ncycles=" + std::to_string(cycles) + "\n";
        for (std::size_t i = 0; i < n; i += 97)
            out += "cell " + std::string(sheet.cells[i].ref) + " " + format(sheet.cells[i].value) + "\n";

        std::vector<int> order(n);                            // column sums in (column, row) order
        for (std::size_t i = 0; i < n; ++i) order[i] = int(i);
        std::sort(order.begin(), order.end(), [&](int a, int b) {
            const Cell &x = sheet.cells[std::size_t(a)], &y = sheet.cells[std::size_t(b)];
            return x.col != y.col ? x.col < y.col : x.row < y.row;
        });
        for (std::size_t i = 0; i < n;) {
            const Cell& first = sheet.cells[std::size_t(order[i])];
            double sum = 0;
            std::size_t errs = 0;
            for (; i < n && sheet.cells[std::size_t(order[i])].col == first.col; ++i) {
                const Value& v = sheet.cells[std::size_t(order[i])].value;
                if (v.err != Err::None) ++errs;
                else sum += v.v;
            }
            out += "col " + std::string(first.ref.substr(0, first.col_len)) + " " + format(num(sum)) + " " + std::to_string(errs) + "\n";
        }
        std::fwrite(out.data(), 1, out.size(), stdout);
    } catch (const std::exception& e) {
        std::cerr << "spreadsheet: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
