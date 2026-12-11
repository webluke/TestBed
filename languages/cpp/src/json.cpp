// Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
//
// The C++ standard library has no JSON support, so this file contains an RFC 8259 parser and a
// small serializer. The document becomes a tree of `Value`s, each a std::variant over
// null / bool / double / std::string / Array / Object (Array and Object are std::vectors, which
// may hold the still-incomplete Value type since C++17). The parser is a plain recursive-descent
// class over a std::string_view; it decodes escapes to UTF-8, including \uXXXX surrogate pairs.
// The number grammar is checked by hand and the text converted with std::strtod (floating-point
// std::from_chars is still missing from some shipped standard libraries, e.g. older Apple libc++).
//
// The aggregation keeps std::string_view keys that point into the tree, so the distinct tags
// (std::unordered_set) and city counts (std::unordered_map) copy no strings. note_codepoints
// counts UTF-8 lead bytes, i.e. every byte that is not 10xxxxxx.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <variant>
#include <vector>

struct Value;
struct Member;
using Array = std::vector<Value>;
using Object = std::vector<Member>;

struct Value {
    std::variant<std::nullptr_t, bool, double, std::string, Array, Object> data;

    template <typename T> const T* as() const { return std::get_if<T>(&data); }

    // Object member lookup (linear: objects are small); nullptr if absent or not an object.
    const Value* operator[](std::string_view key) const;
};

struct Member {
    std::string key;
    Value value;
};

const Value* Value::operator[](std::string_view key) const
{
    if (const auto* obj = as<Object>())
        for (const auto& m : *obj)
            if (m.key == key) return &m.value;
    return nullptr;
}

class Parser {
public:
    explicit Parser(std::string_view text) : s_(text) {}

    Value parse_document()
    {
        Value v = parse_value(0);
        skip_ws();
        if (pos_ != s_.size()) fail("trailing characters after the document");
        return v;
    }

private:
    std::string_view s_;
    std::size_t pos_ = 0;

    [[noreturn]] void fail(const char* what) const
    {
        throw std::runtime_error(std::string(what) + " at byte " + std::to_string(pos_));
    }

    char peek() const { return pos_ < s_.size() ? s_[pos_] : '\0'; }

    void skip_ws()
    {
        while (pos_ < s_.size() && (s_[pos_] == ' ' || s_[pos_] == '\t' || s_[pos_] == '\n' || s_[pos_] == '\r'))
            ++pos_;
    }

    void expect(char c)
    {
        skip_ws();
        if (peek() != c) fail("unexpected character");
        ++pos_;
    }

    Value parse_value(int depth)
    {
        if (depth > 1000) fail("nesting too deep");
        skip_ws();
        switch (peek()) {
        case '{': return {parse_object(depth)};
        case '[': return {parse_array(depth)};
        case '"': return {parse_string()};
        case 't': literal("true"); return {true};
        case 'f': literal("false"); return {false};
        case 'n': literal("null"); return {nullptr};
        default: return {parse_number()};
        }
    }

    void literal(std::string_view word)
    {
        if (s_.substr(pos_, word.size()) != word) fail("bad literal");
        pos_ += word.size();
    }

    Array parse_array(int depth)
    {
        Array items;
        ++pos_;
        skip_ws();
        if (peek() == ']') { ++pos_; return items; }
        for (;;) {
            items.push_back(parse_value(depth + 1));
            skip_ws();
            if (peek() == ',') { ++pos_; continue; }
            if (peek() == ']') { ++pos_; return items; }
            fail("expected , or ] in array");
        }
    }

    Object parse_object(int depth)
    {
        Object members;
        ++pos_;
        skip_ws();
        if (peek() == '}') { ++pos_; return members; }
        for (;;) {
            skip_ws();
            if (peek() != '"') fail("expected a string key");
            std::string key = parse_string();
            expect(':');
            members.push_back({std::move(key), parse_value(depth + 1)});
            skip_ws();
            if (peek() == ',') { ++pos_; continue; }
            if (peek() == '}') { ++pos_; return members; }
            fail("expected , or } in object");
        }
    }

    unsigned hex4()
    {
        if (s_.size() - pos_ < 4) fail("bad \\u escape");
        unsigned v = 0;
        for (int i = 0; i < 4; ++i) {
            char c = s_[pos_++];
            v <<= 4;
            if (c >= '0' && c <= '9') v |= unsigned(c - '0');
            else if (c >= 'a' && c <= 'f') v |= unsigned(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F') v |= unsigned(c - 'A' + 10);
            else fail("bad \\u escape");
        }
        return v;
    }

    static void append_utf8(std::string& out, std::uint32_t cp)
    {
        if (cp < 0x80) {
            out += char(cp);
        } else if (cp < 0x800) {
            out += char(0xC0 | (cp >> 6));
            out += char(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            out += char(0xE0 | (cp >> 12));
            out += char(0x80 | ((cp >> 6) & 0x3F));
            out += char(0x80 | (cp & 0x3F));
        } else {
            out += char(0xF0 | (cp >> 18));
            out += char(0x80 | ((cp >> 12) & 0x3F));
            out += char(0x80 | ((cp >> 6) & 0x3F));
            out += char(0x80 | (cp & 0x3F));
        }
    }

    std::string parse_string()
    {
        ++pos_;                                         // opening quote
        std::string out;
        for (;;) {
            // copy the run of plain characters in one go
            std::size_t start = pos_;
            while (pos_ < s_.size() && s_[pos_] != '"' && s_[pos_] != '\\') {
                if (static_cast<unsigned char>(s_[pos_]) < 0x20) fail("control character in string");
                ++pos_;
            }
            out.append(s_.substr(start, pos_ - start));
            if (pos_ >= s_.size()) fail("unterminated string");
            if (s_[pos_++] == '"') return out;
            if (pos_ >= s_.size()) fail("unterminated string");
            switch (s_[pos_++]) {                       // after a backslash
            case '"': out += '"'; break;
            case '\\': out += '\\'; break;
            case '/': out += '/'; break;
            case 'b': out += '\b'; break;
            case 'f': out += '\f'; break;
            case 'n': out += '\n'; break;
            case 'r': out += '\r'; break;
            case 't': out += '\t'; break;
            case 'u': {
                std::uint32_t cp = hex4();
                if (cp >= 0xD800 && cp <= 0xDBFF && s_.substr(pos_, 2) == "\\u") {
                    std::size_t save = pos_;
                    pos_ += 2;
                    std::uint32_t lo = hex4();
                    if (lo >= 0xDC00 && lo <= 0xDFFF)     // a surrogate pair is one code point
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    else
                        pos_ = save;
                }
                append_utf8(out, cp);                     // a lone surrogate is kept as-is (WTF-8)
                break;
            }
            default: fail("bad escape");
            }
        }
    }

    double parse_number()
    {
        const std::size_t start = pos_;
        auto digits = [&] {
            const std::size_t from = pos_;
            while (pos_ < s_.size() && s_[pos_] >= '0' && s_[pos_] <= '9') ++pos_;
            if (pos_ == from) fail("bad number");
        };
        if (peek() == '-') ++pos_;
        if (peek() == '0') ++pos_;
        else digits();
        if (peek() == '.') { ++pos_; digits(); }
        if (peek() == 'e' || peek() == 'E') {
            ++pos_;
            if (peek() == '+' || peek() == '-') ++pos_;
            digits();
        }
        // the input string is NUL-terminated and the grammar was checked, so strtod stops at pos_
        return std::strtod(s_.data() + start, nullptr);
    }
};

static void write_string(std::ostream& out, std::string_view s)
{
    out << '"';
    for (char ch : s) {
        const auto c = static_cast<unsigned char>(ch);
        if (c == '"' || c == '\\') {
            out << '\\' << ch;
        } else if (c < 0x20) {
            char buf[8];
            std::snprintf(buf, sizeof buf, "\\u%04x", c);
            out << buf;
        } else {
            out << ch;                                   // raw UTF-8 is valid JSON
        }
    }
    out << '"';
}

// Shortest of %.15g / %.17g that reads back as the same double.
static std::string format_number(double v)
{
    char buf[32];
    std::snprintf(buf, sizeof buf, "%.15g", v);
    if (std::strtod(buf, nullptr) != v) std::snprintf(buf, sizeof buf, "%.17g", v);
    return buf;
}

struct Pick {
    double id, score;
    std::string_view name, city;
};

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: json input.json output.json\n";
        return 1;
    }
    std::ifstream file(argv[1], std::ios::binary);
    if (!file) {
        std::cerr << "cannot open " << argv[1] << '\n';
        return 1;
    }
    const std::string text{std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};

    Value doc;
    try {
        doc = Parser(text).parse_document();
    } catch (const std::exception& e) {
        std::cerr << "json: " << e.what() << '\n';
        return 1;
    }
    const Value* records_value = doc["records"];
    const Array* records = records_value ? records_value->as<Array>() : nullptr;
    if (!records) {
        std::cerr << "json: no records array\n";
        return 1;
    }

    std::int64_t active = 0, note_cp = 0;
    double score_sum = 0;
    std::unordered_set<std::string_view> tags;
    std::unordered_map<std::string_view, std::int64_t> cities;
    std::vector<Pick> picks;

    for (const Value& r : *records) {
        const Value* address = r["address"];
        const Value* city_value = address ? (*address)["city"] : nullptr;
        const auto* city = city_value ? city_value->as<std::string>() : nullptr;
        const auto* score = r["score"] ? r["score"]->as<double>() : nullptr;
        const auto* tag_list = r["tags"] ? r["tags"]->as<Array>() : nullptr;
        if (!city || !score || !tag_list) {
            std::cerr << "json: unexpected record layout\n";
            return 1;
        }
        const bool is_active = r["active"] && r["active"]->as<bool>() && *r["active"]->as<bool>();

        active += is_active;
        score_sum += *score;
        for (const Value& t : *tag_list)
            if (const auto* tag = t.as<std::string>()) tags.insert(*tag);
        if (const auto* notes = r["notes"] ? r["notes"]->as<std::string>() : nullptr)
            note_cp += std::count_if(notes->begin(), notes->end(),
                                     [](char c) { return (static_cast<unsigned char>(c) & 0xC0) != 0x80; });
        ++cities[*city];

        if (is_active && *score >= 90) {
            const auto* id = r["id"] ? r["id"]->as<double>() : nullptr;
            const auto* name = r["name"] ? r["name"]->as<std::string>() : nullptr;
            if (!id || !name) {
                std::cerr << "json: unexpected record layout\n";
                return 1;
            }
            picks.push_back({*id, *score, *name, *city});
        }
    }

    std::sort(picks.begin(), picks.end(), [](const Pick& a, const Pick& b) {
        return a.score != b.score ? a.score > b.score : a.id < b.id;
    });
    std::ofstream out(argv[2], std::ios::binary | std::ios::trunc);
    out << '[';
    for (std::size_t i = 0; i < picks.size(); ++i) {
        out << (i ? ",\n{\"id\":" : "\n{\"id\":") << format_number(picks[i].id) << ",\"name\":";
        write_string(out, picks[i].name);
        out << ",\"city\":";
        write_string(out, picks[i].city);
        out << ",\"score\":" << format_number(picks[i].score) << '}';
    }
    out << "\n]\n";
    out.close();
    if (!out) {
        std::cerr << "json: cannot write " << argv[2] << '\n';
        return 1;
    }

    std::vector<std::pair<std::string_view, std::int64_t>> top(cities.begin(), cities.end());
    std::sort(top.begin(), top.end(), [](const auto& a, const auto& b) {
        return a.second != b.second ? a.second > b.second : a.first < b.first;   // byte order = code point order
    });

    std::cout << "records=" << records->size() << '\n'
              << "active=" << active << '\n'
              << "score_sum=" << std::fixed << std::setprecision(2) << score_sum << '\n'
              << "unique_tags=" << tags.size() << '\n'
              << "note_codepoints=" << note_cp << '\n';
    for (std::size_t k = 0; k < top.size() && k < 5; ++k)
        std::cout << "city=" << top[k].first << ' ' << top[k].second << '\n';
}
