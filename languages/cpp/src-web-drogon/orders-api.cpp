// Task: orders-api - a JSON REST service for orders with an append-only journal that is replayed on
// start-up.
//
// Third-party variant: Drogon 1.9.14 (MIT; with trantor 1.5.29 and jsoncpp 1.9.8, all static) is
// the HTTP server. Drogon parses the requests, routes them (registerHandler for POST /orders,
// registerHandlerViaRegex with the order or customer id as the handler's argument for the rest),
// decodes the query string into the request's parameters (the last value of a repeated key wins),
// writes the status line and headers (Content-Length included) and closes the connection after
// each response, since the driver sends "Connection: close". Drogon routes paths
// case-insensitively, answers HEAD with the GET handler and falls back to serving files from the
// working directory; contract_routing() narrows it to the contract, so anything else is answered
// with 404 {"error":"not_found"}. Bodies are read raw (req->body()) and parsed by the
// standard-library version's JSON parser, not Drogon's jsoncpp, so the contract's checks keep
// their order and error codes. /shutdown answers and calls app().quit(), so run() returns.
//
// Concurrency: Drogon runs one event loop per I/O thread (setThreadNum(0): one per CPU). The
// store (orders by id, each customer's order ids) is guarded by one std::mutex, held while an id
// is taken, the change applied and its journal line written and flushed (std::ofstream::flush
// hands it to the operating system; no fsync), so ids are dense and the journal is in the order of
// the changes - the standard-library version's store, JSON parser and serialiser, unchanged.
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

// What a store operation answers; to_drogon() turns it into Drogon's response.
struct Response {
    int status = 200;
    std::string content_type = "application/json";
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

// ------------------------------------------------------------------ the order store

constexpr std::string_view STATUS[] = {"new", "paid", "shipped", "cancelled"};
enum Status { NEW, PAID, SHIPPED, CANCELLED };

std::optional<Status> status_of(std::string_view s)
{
    for (int i = 0; i < 4; ++i)
        if (STATUS[i] == s) return Status(i);
    return std::nullopt;
}

struct OrderLine {
    std::string sku;
    std::int64_t qty;
};

struct Order {
    std::int64_t id = 0, customer_id = 0;
    Status status = NEW;
    std::vector<OrderLine> lines;
    std::int64_t total_qty = 0;
};

// {"id":7,"customer_id":17,"status":"new","lines":[{"sku":"ABC-1234","qty":2}],"total_qty":2}
void order_json(std::string& out, const Order& o)
{
    out.append("{\"id\":").append(std::to_string(o.id));
    out.append(",\"customer_id\":").append(std::to_string(o.customer_id));
    out.append(",\"status\":\"").append(STATUS[o.status]).append("\",\"lines\":[");
    for (std::size_t i = 0; i < o.lines.size(); ++i) {
        out.append(i ? ",{\"sku\":" : "{\"sku\":");
        write_string(out, o.lines[i].sku);
        out.append(",\"qty\":").append(std::to_string(o.lines[i].qty)).append("}");
    }
    out.append("],\"total_qty\":").append(std::to_string(o.total_qty)).append("}");
}

std::string error_json(std::string_view code) { return "{\"error\":\"" + std::string(code) + "\"}"; }

class Store {
public:
    void load_customers(const std::string& path)
    {
        const Value doc = Parser(read_file(path)).parse_document();
        const Array* list = doc["customers"] ? doc["customers"]->as<Array>() : nullptr;
        if (!list) throw std::runtime_error("no customers array");
        for (const Value& c : *list) {
            const auto id = as_int(c["id"]);
            if (!id) throw std::runtime_error("customer without an integer id");
            customers_[*id];
        }
    }

    // Replays the journal if it exists (complete lines only), then opens it for appending.
    void open_journal(const std::string& path)
    {
        if (std::ifstream probe(path, std::ios::binary); probe) {
            const std::string text = read_file(path);
            for (std::size_t pos = 0, nl; (nl = text.find('\n', pos)) != std::string::npos; pos = nl + 1) {
                const Value line = Parser(std::string_view(text).substr(pos, nl - pos)).parse_document();
                const std::string* op = as_string(line["op"]);
                if (op && *op == "create" && line["order"]) {
                    const Value& o = *line["order"];
                    Order order;
                    const auto id = as_int(o["id"]), customer = as_int(o["customer_id"]);
                    const std::string* status = as_string(o["status"]);
                    const Array* lines = o["lines"] ? o["lines"]->as<Array>() : nullptr;
                    if (!id || !customer || !status || !status_of(*status) || !lines || *id != std::int64_t(orders_.size()) + 1)
                        throw std::runtime_error("bad journal create");
                    order.id = *id;
                    order.customer_id = *customer;
                    order.status = *status_of(*status);
                    for (const Value& l : *lines) {
                        const std::string* sku = as_string(l["sku"]);
                        const auto qty = as_int(l["qty"]);
                        if (!sku || !qty) throw std::runtime_error("bad journal line");
                        order.lines.push_back({*sku, *qty});
                        order.total_qty += *qty;
                    }
                    apply_create(std::move(order));
                } else if (op && *op == "status") {
                    Order* o = find_order(as_int(line["id"]).value_or(0));
                    const std::string* status = as_string(line["status"]);
                    if (!o || !status || !status_of(*status)) throw std::runtime_error("bad journal status");
                    o->status = *status_of(*status);
                } else {
                    throw std::runtime_error("bad journal line");
                }
            }
        }
        journal_.open(path, std::ios::binary | std::ios::app);
        if (!journal_) throw std::runtime_error("cannot open the journal");
    }

    void post_order(const std::string& body, Response& r)
    {
        // 1. bad_request: the shape of the body.
        Value doc;
        try {
            doc = Parser(body).parse_document();
        } catch (const JsonError&) {
            return fail(r, 400, "bad_request");
        }
        const auto customer = as_int(doc["customer_id"]);
        const Array* lines = doc["lines"] ? doc["lines"]->as<Array>() : nullptr;
        if (!customer || !lines) return fail(r, 400, "bad_request");
        for (const Value& l : *lines)
            if (!l.as<Object>() || !as_string(l["sku"]) || !as_int(l["qty"])) return fail(r, 400, "bad_request");

        // 2.-4. the values, in the spec's order.
        Order order;
        order.customer_id = *customer;
        for (const Value& l : *lines) {
            const std::string& sku = *as_string(l["sku"]);
            const std::int64_t qty = *as_int(l["qty"]);
            order.lines.push_back({sku, qty});
            order.total_qty += qty;
        }
        std::lock_guard lock(mutex_);
        if (!customers_.count(*customer)) return fail(r, 422, "unknown_customer");
        if (lines->empty() || lines->size() > 50) return fail(r, 422, "invalid_lines");
        for (const OrderLine& l : order.lines) {
            if (!is_sku(l.sku)) return fail(r, 422, "invalid_sku");
            if (l.qty < 1 || l.qty > 999) return fail(r, 422, "invalid_qty");
        }
        order.id = std::int64_t(orders_.size()) + 1;
        std::string line = "{\"op\":\"create\",\"order\":";
        order_json(line, order);
        line += "}\n";
        write_journal(line);
        r.status = 201;
        order_json(r.body, order);
        r.headers.emplace_back("Location", "/orders/" + std::to_string(order.id));
        apply_create(std::move(order));
    }

    void get_order(std::int64_t id, Response& r)
    {
        std::lock_guard lock(mutex_);
        const Order* o = find_order(id);
        if (!o) return fail(r, 404, "not_found");
        order_json(r.body, *o);
    }

    void patch_order(std::int64_t id, const std::string& body, Response& r)
    {
        std::lock_guard lock(mutex_);
        Order* o = find_order(id);
        if (!o) return fail(r, 404, "not_found");                 // checked before the body
        std::optional<Status> to;
        try {
            const Value doc = Parser(body).parse_document();
            if (const std::string* s = as_string(doc["status"])) to = status_of(*s);
        } catch (const JsonError&) {
        }
        if (!to) return fail(r, 400, "bad_request");
        const bool allowed = (o->status == NEW && (*to == PAID || *to == CANCELLED)) || (o->status == PAID && *to == SHIPPED);
        if (!allowed) return fail(r, 409, "invalid_transition");
        o->status = *to;
        write_journal("{\"op\":\"status\",\"id\":" + std::to_string(id) + ",\"status\":\"" + std::string(STATUS[*to]) + "\"}\n");
        order_json(r.body, *o);
    }

    void list_orders(std::int64_t customer, const std::optional<std::string>& limit_text, Response& r)
    {
        std::lock_guard lock(mutex_);
        const auto it = customers_.find(customer);
        if (it == customers_.end()) return fail(r, 404, "not_found");   // checked before limit
        std::int64_t limit = 10;
        if (limit_text) limit = path_id(*limit_text).value_or(0);
        if (limit < 1 || limit > 100) return fail(r, 400, "bad_request");
        r.body = "{\"customer_id\":" + std::to_string(customer) + ",\"orders\":[";
        const std::vector<std::int64_t>& ids = it->second;
        for (std::size_t i = 0; i < ids.size() && std::int64_t(i) < limit; ++i) {
            if (i) r.body += ',';
            order_json(r.body, orders_[std::size_t(ids[ids.size() - 1 - i] - 1)]);   // highest id first
        }
        r.body += "]}";
    }

    // A path id or a limit: decimal digits only (leading zeros allowed).
    static std::optional<std::int64_t> path_id(std::string_view s)
    {
        if (s.empty() || s.size() > 18) return std::nullopt;
        std::int64_t v = 0;
        for (char c : s) {
            if (c < '0' || c > '9') return std::nullopt;
            v = v * 10 + (c - '0');
        }
        return v;
    }

private:
    std::mutex mutex_;
    std::vector<Order> orders_;                                        // orders_[id - 1]
    std::unordered_map<std::int64_t, std::vector<std::int64_t>> customers_;   // id -> order ids, ascending
    std::ofstream journal_;

    static std::string read_file(const std::string& path)
    {
        std::ifstream in(path, std::ios::binary);
        if (!in) throw std::runtime_error("cannot open " + path);
        return {std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
    }

    static void fail(Response& r, int status, std::string_view code)
    {
        r.status = status;
        r.body = error_json(code);
    }

    // ^[A-Z]{3}-[0-9]{4}$, ASCII only
    static bool is_sku(std::string_view s)
    {
        if (s.size() != 8 || s[3] != '-') return false;
        for (std::size_t i = 0; i < 8; ++i) {
            if (i < 3 && !(s[i] >= 'A' && s[i] <= 'Z')) return false;
            if (i > 3 && !(s[i] >= '0' && s[i] <= '9')) return false;
        }
        return true;
    }

    Order* find_order(std::int64_t id) { return id >= 1 && id <= std::int64_t(orders_.size()) ? &orders_[std::size_t(id - 1)] : nullptr; }

    void apply_create(Order&& o)
    {
        customers_.at(o.customer_id).push_back(o.id);
        orders_.push_back(std::move(o));
    }

    void write_journal(const std::string& line)                       // caller holds mutex_
    {
        journal_ << line;
        journal_.flush();                                              // to the OS before the response
        if (!journal_) throw std::runtime_error("cannot write the journal");
    }
};

Response not_found()
{
    Response r;
    r.status = 404;
    r.body = error_json("not_found");
    return r;
}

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
    if (argc < 4) {
        std::cerr << "usage: orders-api port customers.json journal.jsonl\n";
        return 2;
    }
    try {
        using namespace drogon;
        using Callback = std::function<void(const HttpResponsePtr&)>;
        Store store;
        store.load_customers(argv[2]);
        store.open_journal(argv[3]);

        // Runs a store operation on the id captured from the path (decimal digits, at most 18).
        auto with_id = [](const std::string& text, const Callback& cb, auto op) {
            Response r;
            if (const auto id = Store::path_id(text)) op(*id, r);
            else r = not_found();
            cb(to_drogon(r));
        };
        app().registerHandler("/orders", [&](const HttpRequestPtr& req, Callback&& cb) {
            Response r;
            store.post_order(std::string(req->body()), r);
            cb(to_drogon(r));
        }, {Post});
        app().registerHandlerViaRegex(R"(/orders/(\d+))", [&](const HttpRequestPtr&, Callback&& cb, const std::string& id) {
            with_id(id, cb, [&](std::int64_t n, Response& r) { store.get_order(n, r); });
        }, {Get});
        app().registerHandlerViaRegex(R"(/orders/(\d+))", [&](const HttpRequestPtr& req, Callback&& cb, const std::string& id) {
            with_id(id, cb, [&](std::int64_t n, Response& r) { store.patch_order(n, std::string(req->body()), r); });
        }, {Patch});
        app().registerHandlerViaRegex(R"(/customers/(\d+)/orders)", [&](const HttpRequestPtr& req, Callback&& cb, const std::string& id) {
            with_id(id, cb, [&](std::int64_t n, Response& r) {
                const auto& params = req->getParameters();
                const auto it = params.find("limit");
                store.list_orders(n, it != params.end() ? std::optional(it->second) : std::nullopt, r);
            });
        }, {Get});
        app().registerHandler("/shutdown", [](const HttpRequestPtr&, Callback&& cb) {
            auto res = HttpResponse::newHttpResponse(k200OK, CT_NONE);
            res->setContentTypeString("text/plain");
            res->setBody("bye");
            cb(res);                                    // written to the socket here, in the I/O thread
            app().quit();
        }, {Get});
        contract_routing();
        app().setLogLevel(trantor::Logger::kWarn).setThreadNum(0).addListener("127.0.0.1", std::atoi(argv[1])).run();
    } catch (const std::exception& e) {
        std::cerr << "orders-api: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
