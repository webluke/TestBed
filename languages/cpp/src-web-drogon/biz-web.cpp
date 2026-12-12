// Task: biz-web - a server-rendered customer records web app: a paged list, an edit form, form posts
// with validation, redirect after a successful post.
//
// Third-party variant: Drogon 1.9.14 (MIT; with trantor 1.5.29 and jsoncpp 1.9.8, all static) is
// the HTTP server. Drogon parses the requests, routes them (registerHandler on exact paths,
// registerHandlerViaRegex with the customer id as the handler's argument), decodes the query
// string and the urlencoded form body into the request's parameters ('+' as space, %XX; one map
// for both, the last value of a repeated key wins), writes the status line and headers
// (Content-Length included) and closes the connection after each response, since the driver
// sends "Connection: close". It runs one event loop per I/O thread (setThreadNum(0): one per
// CPU); the customers (a vector sorted by id, found with std::lower_bound) are guarded by one
// std::mutex, as in the standard-library version. Drogon routes paths case-insensitively, answers
// HEAD with the GET handler and falls back to serving files from the working directory;
// contract_routing() narrows it to the contract (see there). /shutdown answers and calls
// app().quit(), so run() returns.
//
// The customers file is read by the json task's recursive-descent parser, and pages are built with
// std::string appends with every value HTML-escaped (& < > " '): the standard-library version's code.
#include <algorithm>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <mutex>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <variant>
#include <vector>

#include <drogon/drogon.h>

namespace {

// ------------------------------------------------------------------ JSON (as in json.cpp)
//
// The tree is the json task's: a std::variant over null / bool / Number / std::string / Array /
// Object. Here a Number keeps its source text and whether it is an integer (no fraction, no
// exponent), because "2.0" and "2e0" must be rejected where an integer is required.

struct Value;
struct Member;
using Array = std::vector<Value>;
using Object = std::vector<Member>;

struct Number {
    std::string text;
    bool is_int = false;
};

struct Value {
    std::variant<std::nullptr_t, bool, Number, std::string, Array, Object> data;

    template <typename T> const T* as() const { return std::get_if<T>(&data); }

    // Object member lookup (linear: objects are small; a repeated key: the last one); nullptr if
    // absent or not an object.
    const Value* operator[](std::string_view key) const;
};

struct Member {
    std::string key;
    Value value;
};

const Value* Value::operator[](std::string_view key) const
{
    const Value* found = nullptr;
    if (const auto* obj = as<Object>())
        for (const auto& m : *obj)
            if (m.key == key) found = &m.value;
    return found;
}

// The value of a JSON integer (no fraction or exponent) that fits in 64 bits.
std::optional<std::int64_t> as_int(const Value* v)
{
    const Number* n = v ? v->as<Number>() : nullptr;
    std::int64_t out = 0;
    if (!n || !n->is_int) return std::nullopt;
    const auto [end, ec] = std::from_chars(n->text.data(), n->text.data() + n->text.size(), out);
    if (ec != std::errc() || end != n->text.data() + n->text.size()) return std::nullopt;
    return out;
}

const std::string* as_string(const Value* v) { return v ? v->as<std::string>() : nullptr; }

struct JsonError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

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
        throw JsonError(std::string(what) + " at byte " + std::to_string(pos_));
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
            std::size_t start = pos_;                   // copy the run of plain characters in one go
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

    Number parse_number()
    {
        const std::size_t start = pos_;
        bool is_int = true;
        auto digits = [&] {
            const std::size_t from = pos_;
            while (pos_ < s_.size() && s_[pos_] >= '0' && s_[pos_] <= '9') ++pos_;
            if (pos_ == from) fail("bad number");
        };
        if (peek() == '-') ++pos_;
        if (peek() == '0') ++pos_;
        else digits();
        if (peek() == '.') { ++pos_; digits(); is_int = false; }
        if (peek() == 'e' || peek() == 'E') {
            ++pos_;
            if (peek() == '+' || peek() == '-') ++pos_;
            digits();
            is_int = false;
        }
        return {std::string(s_.substr(start, pos_ - start)), is_int};
    }
};

// A JSON string literal: " and \ escaped, control characters as \u00XX, everything else as is
// (raw UTF-8 is valid JSON).
void write_string(std::string& out, std::string_view s)
{
    out += '"';
    for (char ch : s) {
        const auto c = static_cast<unsigned char>(ch);
        if (c == '"' || c == '\\') {
            out += '\\';
            out += ch;
        } else if (c < 0x20) {
            char buf[8];
            std::snprintf(buf, sizeof buf, "\\u%04x", c);
            out += buf;
        } else {
            out += ch;
        }
    }
    out += '"';
}

// ------------------------------------------------------------------ responses

// What a route answers; to_drogon() turns it into Drogon's response.
struct Response {
    int status = 200;
    std::string content_type = "text/html; charset=utf-8";   // empty: no Content-Type (a 303)
    std::vector<std::pair<std::string, std::string>> headers;   // extra headers (Location)
    std::string body;
};

drogon::HttpResponsePtr to_drogon(const Response& r)
{
    auto res = drogon::HttpResponse::newHttpResponse(static_cast<drogon::HttpStatusCode>(r.status), drogon::CT_NONE);
    for (const auto& [name, value] : r.headers) res->addHeader(name, value);
    if (!r.content_type.empty()) res->setContentTypeString(r.content_type);
    res->setBody(r.body);
    return res;
}

Response not_found()
{
    Response r;
    r.status = 404;
    r.content_type = "text/plain";
    r.body = "Not Found";
    return r;
}

// The value of `key` in the query string or form body (the last one if repeated).
std::optional<std::string> param(const drogon::HttpRequestPtr& req, const std::string& key)
{
    const auto& params = req->getParameters();
    const auto it = params.find(key);
    if (it == params.end()) return std::nullopt;
    return it->second;
}

// ------------------------------------------------------------------ customers

// The six editable values as a form holds them (credit_limit as text, active as a flag).
struct Values {
    std::string name, email, phone, credit_limit, notes;
    bool active = false;
};

struct Customer {
    std::int64_t id;
    Values v;                                   // credit_limit holds the decimal text of the integer
};

std::string read_file(const std::string& path)
{
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open " + path);
    return {std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
}

std::vector<Customer> load_customers(const std::string& path)
{
    const Value doc = Parser(read_file(path)).parse_document();
    const Array* list = doc["customers"] ? doc["customers"]->as<Array>() : nullptr;
    if (!list) throw std::runtime_error("no customers array");
    std::vector<Customer> customers;
    for (const Value& c : *list) {
        const auto id = as_int(c["id"]), limit = as_int(c["credit_limit"]);
        const std::string *name = as_string(c["name"]), *email = as_string(c["email"]),
                          *phone = as_string(c["phone"]), *notes = as_string(c["notes"]);
        const bool* active = c["active"] ? c["active"]->as<bool>() : nullptr;
        if (!id || !limit || !name || !email || !phone || !notes || !active) throw std::runtime_error("bad customer record");
        customers.push_back({*id, {*name, *email, *phone, std::to_string(*limit), *notes, *active}});
    }
    std::sort(customers.begin(), customers.end(), [](const Customer& a, const Customer& b) { return a.id < b.id; });
    return customers;
}

// ------------------------------------------------------------------ validation

enum : unsigned { ERR_NAME = 1, ERR_EMAIL = 2, ERR_CREDIT = 4 };

unsigned validate(const Values& v)
{
    unsigned errors = 0;
    // name: 1-100 code points (of valid UTF-8: the bytes that are not 10xxxxxx)
    const auto cps = std::count_if(v.name.begin(), v.name.end(), [](char c) { return (static_cast<unsigned char>(c) & 0xC0) != 0x80; });
    if (cps < 1 || cps > 100) errors |= ERR_NAME;
    // email: exactly one '@', something before it, a '.' after it that is not the domain's first or
    // last character ('.' and '@' are ASCII, so bytes give the same answer as code points)
    const std::size_t at = v.email.find('@');
    const bool one_at = at != std::string::npos && v.email.find('@', at + 1) == std::string::npos;
    const bool dot = one_at && v.email.size() > at + 3 &&
                     v.email.substr(at + 2, v.email.size() - at - 3).find('.') != std::string::npos;
    if (!one_at || at < 1 || !dot) errors |= ERR_EMAIL;
    // credit limit: 1-7 ASCII digits, at most 1000000
    const std::string& c = v.credit_limit;
    const bool digits = !c.empty() && c.size() <= 7 && std::all_of(c.begin(), c.end(), [](char ch) { return ch >= '0' && ch <= '9'; });
    if (!digits || std::stol(c) > 1000000) errors |= ERR_CREDIT;
    return errors;
}

// ------------------------------------------------------------------ pages

constexpr std::size_t PAGE_SIZE = 50;

// HTML-escapes & < > " ' (the same five as Python's html.escape).
void escaped(std::string& out, std::string_view s)
{
    for (char ch : s) {
        switch (ch) {
        case '&': out += "&amp;"; break;
        case '<': out += "&lt;"; break;
        case '>': out += "&gt;"; break;
        case '"': out += "&quot;"; break;
        case '\'': out += "&#x27;"; break;
        default: out += ch;
        }
    }
}

std::string list_page(const std::vector<Customer>& customers, std::size_t page, std::size_t pages)
{
    std::string b = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n"
                    "<h1>Customers</h1>\n<table data-page=\"" + std::to_string(page) + "\" data-pages=\"" +
                    std::to_string(pages) + "\" data-total=\"" + std::to_string(customers.size()) +
                    "\">\n<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n";
    for (std::size_t i = (page - 1) * PAGE_SIZE; i < page * PAGE_SIZE && i < customers.size(); ++i) {
        const Customer& c = customers[i];
        const std::string id = std::to_string(c.id);
        b.append("<tr data-id=\"").append(id).append("\"><td data-field=\"name\">");
        escaped(b, c.v.name);
        b.append("</td><td data-field=\"email\">");
        escaped(b, c.v.email);
        b.append("</td><td data-field=\"credit_limit\">").append(c.v.credit_limit);
        b.append("</td><td data-field=\"active\">").append(c.v.active ? "yes" : "no");
        b.append("</td><td><a href=\"/customers/").append(id).append("/edit\">Edit</a></td></tr>\n");
    }
    b += "</table>\n<p>";
    if (page > 1) b.append("<a href=\"/?page=").append(std::to_string(page - 1)).append("\">Previous</a> ");
    if (page < pages) b.append("<a href=\"/?page=").append(std::to_string(page + 1)).append("\">Next</a>");
    b += "</p>\n</body></html>\n";
    return b;
}

void input(std::string& b, std::string_view label, std::string_view name, std::string_view value)
{
    b.append("<label>").append(label).append(" <input type=\"text\" name=\"").append(name).append("\" value=\"");
    escaped(b, value);
    b.append("\"></label><br>\n");
}

std::string edit_page(std::int64_t id, const Values& v, bool saved, unsigned errors)
{
    const std::string ids = std::to_string(id);
    std::string b = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer " + ids +
                    "</title></head><body>\n<h1>Customer " + ids + "</h1>\n";
    if (saved) b += "<p data-saved=\"1\">Saved</p>\n";
    if (errors) {
        b.append("<ul data-errors=\"").append(std::to_string((errors & 1) + (errors >> 1 & 1) + (errors >> 2 & 1))).append("\">\n");
        if (errors & ERR_NAME) b += "<li data-error=\"name\">Name must be 1 to 100 characters.</li>\n";
        if (errors & ERR_EMAIL) b += "<li data-error=\"email\">Email must look like name@example.com.</li>\n";
        if (errors & ERR_CREDIT) b += "<li data-error=\"credit_limit\">Credit limit must be a whole number from 0 to 1000000.</li>\n";
        b += "</ul>\n";
    }
    b.append("<form method=\"post\" action=\"/customers/").append(ids).append("\">\n");
    input(b, "Name", "name", v.name);
    input(b, "Email", "email", v.email);
    input(b, "Phone", "phone", v.phone);
    input(b, "Credit limit", "credit_limit", v.credit_limit);
    b += v.active ? "<label><input type=\"checkbox\" name=\"active\" value=\"1\" checked> Active</label><br>\n"
                  : "<label><input type=\"checkbox\" name=\"active\" value=\"1\"> Active</label><br>\n";
    b += "<label>Notes <textarea name=\"notes\">";
    escaped(b, v.notes);
    b += "</textarea></label><br>\n<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n";
    return b;
}

// ------------------------------------------------------------------ forms and routing

// A decimal number made of ASCII digits only (leading zeros allowed).
std::optional<std::int64_t> parse_digits(std::string_view s)
{
    if (s.empty() || s.size() > 18) return std::nullopt;
    std::int64_t v = 0;
    for (char c : s) {
        if (c < '0' || c > '9') return std::nullopt;
        v = v * 10 + (c - '0');
    }
    return v;
}

class App {
public:
    explicit App(std::vector<Customer> customers) : customers_(std::move(customers)) {}

    // GET /?page=N
    Response list(const drogon::HttpRequestPtr& req)
    {
        const std::size_t pages = (customers_.size() + PAGE_SIZE - 1) / PAGE_SIZE;
        const auto text = param(req, "page");
        const std::int64_t page = text ? parse_digits(*text).value_or(0) : 1;
        if (page < 1 || std::size_t(page) > pages) return not_found();
        Response r;
        std::lock_guard lock(mutex_);
        r.body = list_page(customers_, std::size_t(page), pages);
        return r;
    }

    // GET /customers/<id>/edit[?saved=1]
    Response edit(const drogon::HttpRequestPtr& req, const std::string& id)
    {
        std::lock_guard lock(mutex_);
        const Customer* c = find(parse_digits(id));
        if (!c) return not_found();
        Response r;
        r.body = edit_page(c->id, c->v, param(req, "saved") == "1", 0);
        return r;
    }

    // POST /customers/<id> with an urlencoded form
    Response save(const drogon::HttpRequestPtr& req, const std::string& id)
    {
        std::lock_guard lock(mutex_);
        Customer* c = find(parse_digits(id));
        if (!c) return not_found();
        Values v;
        v.name = param(req, "name").value_or("");
        v.email = param(req, "email").value_or("");
        v.phone = param(req, "phone").value_or("");
        v.credit_limit = param(req, "credit_limit").value_or("");
        v.notes = param(req, "notes").value_or("");
        v.active = param(req, "active").has_value();
        Response r;
        if (const unsigned errors = validate(v)) {
            r.status = 422;
            r.body = edit_page(c->id, v, false, errors);
            return r;
        }
        v.credit_limit = std::to_string(std::stol(v.credit_limit));   // "007" is stored as 7
        c->v = std::move(v);
        r.status = 303;
        r.content_type.clear();
        r.headers.emplace_back("Location", "/customers/" + std::to_string(c->id) + "/edit?saved=1");
        return r;
    }

private:
    std::mutex mutex_;                            // guards the customers' values
    std::vector<Customer> customers_;             // sorted by id

    Customer* find(std::optional<std::int64_t> id)
    {
        if (!id) return nullptr;
        auto it = std::lower_bound(customers_.begin(), customers_.end(), *id, [](const Customer& c, std::int64_t x) { return c.id < x; });
        return it != customers_.end() && it->id == *id ? &*it : nullptr;
    }
};

// ------------------------------------------------------------------ Drogon glue

// Exact paths only: no HEAD, no trailing "/", no upper-case letters (Drogon matches paths
// case-insensitively; every path of the contract is lower-case).
bool exact(const drogon::HttpRequestPtr& req)
{
    const std::string& p = req->path();
    if (req->isHead() || (p.size() > 1 && p.back() == '/')) return false;
    for (char c : p)
        if (c >= 'A' && c <= 'Z') return false;
    return true;
}

// Narrows Drogon to the contract: the pre-routing advice, no static files, and every
// "not routed" answer (no route, another method: 405, the file router's 403) is not_found().
void contract_routing()
{
    using namespace drogon;
    app().registerPreRoutingAdvice([](const HttpRequestPtr& req, AdviceCallback&& stop, AdviceChainCallback&& next) {
        exact(req) ? next() : stop(to_drogon(not_found()));
    });
    app().setFileTypes({});
    app().setDefaultHandler([](const HttpRequestPtr&, std::function<void(const HttpResponsePtr&)>&& cb) { cb(to_drogon(not_found())); });
    app().setCustomErrorHandler([](HttpStatusCode code, const HttpRequestPtr&) {
        if (code == k403Forbidden || code == k404NotFound || code == k405MethodNotAllowed) return to_drogon(not_found());
        return HttpResponse::newHttpResponse(code, CT_NONE);
    });
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: biz-web port customers.json\n";
        return 2;
    }
    try {
        using namespace drogon;
        using Callback = std::function<void(const HttpResponsePtr&)>;
        App app_(load_customers(argv[2]));
        app().registerHandler("/", [&](const HttpRequestPtr& req, Callback&& cb) { cb(to_drogon(app_.list(req))); }, {Get});
        app().registerHandlerViaRegex(R"(/customers/(\d+)/edit)", [&](const HttpRequestPtr& req, Callback&& cb, const std::string& id) {
            cb(to_drogon(app_.edit(req, id)));
        }, {Get});
        app().registerHandlerViaRegex(R"(/customers/(\d+))", [&](const HttpRequestPtr& req, Callback&& cb, const std::string& id) {
            cb(to_drogon(app_.save(req, id)));
        }, {Post});
        app().registerHandler("/shutdown", [](const HttpRequestPtr&, Callback&& cb) {
            Response r;
            r.content_type = "text/plain";
            r.body = "bye";
            cb(to_drogon(r));                           // written to the socket here, in the I/O thread
            app().quit();
        }, {Get});
        contract_routing();
        app().setLogLevel(trantor::Logger::kWarn).setThreadNum(0).addListener("127.0.0.1", std::atoi(argv[1])).run();
    } catch (const std::exception& e) {
        std::cerr << "biz-web: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
