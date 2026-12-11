// Task: orders-api - a JSON REST service for orders with an append-only journal that is replayed on
// start-up.
//
// The C++ standard library has neither HTTP, sockets nor JSON, so:
//   - HTTP/1.1 is served over the operating system's sockets (Winsock 2 on Windows, BSD sockets on
//     Linux and macOS), as in the http task: one request per connection, "Connection: close".
//   - JSON is parsed by the json task's recursive-descent parser, extended so that a number keeps
//     its text and whether it is an integer (the spec rejects 2.0 and 2e0); orders are serialised
//     by hand in the spec's fixed field order.
//
// Concurrency: the classic thread-per-connection server. Each accepted connection gets a detached
// std::thread that reads one request and answers it. The store (orders by id, each customer's order
// ids) is guarded by one std::mutex, held while an id is taken, the change applied and its journal
// line written and flushed (std::ofstream::flush hands it to the operating system), so ids are dense
// and the journal is in the order of the changes. /shutdown answers, stops the accept loop (with a
// connection to itself), waits for the other connection threads and returns 0. A silent connection
// cannot hold a thread for ever: receives time out after 5 s.
#include <atomic>
#include <charconv>
#include <condition_variable>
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
#include <system_error>
#include <thread>
#include <unordered_map>
#include <variant>
#include <vector>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
using socket_t = SOCKET;
constexpr int SHUT_SEND = SD_SEND;
inline void close_socket(socket_t s) { closesocket(s); }
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <signal.h>
#  include <sys/socket.h>
#  include <sys/time.h>
#  include <unistd.h>
using socket_t = int;
constexpr socket_t INVALID_SOCKET = -1;
constexpr int SHUT_SEND = SHUT_WR;
inline void close_socket(socket_t s) { close(s); }
#endif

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

// ------------------------------------------------------------------ HTTP/1.1 over sockets

struct Request {
    std::string method, path, query;              // target split at the first '?'
    std::string body;
};

struct Response {
    int status = 200;
    std::string content_type = "application/json";   // empty: no Content-Type (a 303)
    std::vector<std::pair<std::string, std::string>> headers;   // extra headers (Location, ...)
    std::string body;
};

const char* reason(int status)
{
    switch (status) {
    case 200: return "OK";
    case 201: return "Created";
    case 303: return "See Other";
    case 400: return "Bad Request";
    case 404: return "Not Found";
    case 409: return "Conflict";
    case 422: return "Unprocessable Entity";
    default: return "Error";
    }
}

bool iequals(std::string_view a, std::string_view b)
{
    if (a.size() != b.size()) return false;
    for (std::size_t i = 0; i < a.size(); ++i)
        if ((a[i] | 0x20) != (b[i] | 0x20)) return false;   // ASCII letters, '-' and digits only
    return true;
}

// Reads one request: the head up to the empty line, then Content-Length bytes of body.
std::optional<Request> read_request(socket_t s)
{
    std::string data;
    char buf[16384];
    std::size_t head_end;
    while ((head_end = data.find("\r\n\r\n")) == std::string::npos) {
        const int n = recv(s, buf, sizeof buf, 0);
        if (n <= 0) return std::nullopt;                       // closed (readiness probe), error or timeout
        data.append(buf, std::size_t(n));
    }
    std::size_t content_length = 0;
    for (std::size_t line = data.find("\r\n") + 2; line < head_end; line = data.find("\r\n", line) + 2) {
        const std::string_view header(data.data() + line, data.find("\r\n", line) - line);
        const std::size_t colon = header.find(':');
        if (colon != std::string_view::npos && iequals(header.substr(0, colon), "content-length")) {
            std::string_view v = header.substr(colon + 1);
            while (!v.empty() && v.front() == ' ') v.remove_prefix(1);
            std::from_chars(v.data(), v.data() + v.size(), content_length);
        }
    }
    while (data.size() < head_end + 4 + content_length) {
        const int n = recv(s, buf, sizeof buf, 0);
        if (n <= 0) return std::nullopt;
        data.append(buf, std::size_t(n));
    }
    Request r;
    const std::string_view line(data.data(), data.find("\r\n"));   // METHOD SP target SP version
    const std::size_t sp1 = line.find(' '), sp2 = line.find(' ', sp1 + 1);
    if (sp1 == std::string_view::npos || sp2 == std::string_view::npos) return std::nullopt;
    r.method = line.substr(0, sp1);
    const std::string_view target = line.substr(sp1 + 1, sp2 - sp1 - 1);
    const std::size_t q = target.find('?');
    r.path = target.substr(0, q);
    if (q != std::string_view::npos) r.query = target.substr(q + 1);
    r.body = data.substr(head_end + 4, content_length);
    return r;
}

void send_response(socket_t s, const Response& r)
{
    std::string out = "HTTP/1.1 " + std::to_string(r.status) + " " + reason(r.status) + "\r\n";
    if (!r.content_type.empty()) out.append("Content-Type: ").append(r.content_type).append("\r\n");
    out.append("Content-Length: ").append(std::to_string(r.body.size())).append("\r\n");
    for (const auto& [name, value] : r.headers) out.append(name).append(": ").append(value).append("\r\n");
    out.append("Connection: close\r\n\r\n").append(r.body);       // one send: head and body together
    for (std::size_t sent = 0; sent < out.size();) {
        const int n = send(s, out.data() + sent, int(out.size() - sent), 0);
        if (n <= 0) return;
        sent += std::size_t(n);
    }
}

// The value of query key `key` (the last one if repeated).
std::optional<std::string_view> query_value(std::string_view query, std::string_view key)
{
    std::optional<std::string_view> found;
    while (!query.empty()) {
        const std::size_t amp = query.find('&');
        const std::string_view pair = query.substr(0, amp);
        const std::size_t eq = pair.find('=');
        if (pair.substr(0, eq) == key) found = eq == std::string_view::npos ? std::string_view() : pair.substr(eq + 1);
        query = amp == std::string_view::npos ? std::string_view() : query.substr(amp + 1);
    }
    return found;
}

// Accepts connections on 127.0.0.1:port, one thread per connection, until handle() returns true
// (the shutdown request); then waits for the other connection threads and returns.
template <typename Handler> void serve(unsigned short port, Handler handle)
{
#ifdef _WIN32
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) throw std::runtime_error("WSAStartup failed");
#else
    signal(SIGPIPE, SIG_IGN);
#endif
    const socket_t server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
#ifndef _WIN32
    int yes = 1;
    setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
#endif
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (server == INVALID_SOCKET || bind(server, reinterpret_cast<sockaddr*>(&addr), sizeof addr) != 0 ||
        listen(server, SOMAXCONN) != 0)
        throw std::runtime_error("cannot listen on port " + std::to_string(port));

    std::atomic<bool> stopping{false};
    std::mutex m;
    std::condition_variable cv;
    int running = 0;
    for (;;) {
        const socket_t client = accept(server, nullptr, nullptr);
        if (stopping) {
            if (client != INVALID_SOCKET) close_socket(client);
            break;
        }
        if (client == INVALID_SOCKET) continue;
        {
            std::lock_guard lock(m);
            ++running;
        }
        std::thread([&, client] {
#ifdef _WIN32
            DWORD timeout = 5000;
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout), sizeof timeout);
#else
            timeval timeout{5, 0};
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
#endif
            bool stop = false;
            if (auto request = read_request(client)) {
                Response response;
                stop = handle(*request, response);
                send_response(client, response);
            }
            shutdown(client, SHUT_SEND);                         // FIN after the response
            close_socket(client);
            if (stop && !stopping.exchange(true)) {             // wake the blocked accept
                const socket_t wake = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
                connect(wake, reinterpret_cast<const sockaddr*>(&addr), sizeof addr);
                close_socket(wake);
            }
            {
                std::lock_guard lock(m);
                --running;
            }
            cv.notify_all();
        }).detach();
    }
    std::unique_lock lock(m);
    cv.wait(lock, [&] { return running == 0; });
    close_socket(server);
#ifdef _WIN32
    WSACleanup();
#endif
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

    void list_orders(std::int64_t customer, std::string_view query, Response& r)
    {
        std::lock_guard lock(mutex_);
        const auto it = customers_.find(customer);
        if (it == customers_.end()) return fail(r, 404, "not_found");   // checked before limit
        std::int64_t limit = 10;
        if (const auto text = query_value(query, "limit")) limit = path_id(*text).value_or(0);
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

// Routes one request; returns true for /shutdown.
bool route(Store& store, const Request& q, Response& r)
{
    const bool get = q.method == "GET", post = q.method == "POST", patch = q.method == "PATCH";
    const std::string_view path = q.path;
    if (get && path == "/shutdown") {
        r.content_type = "text/plain";
        r.body = "bye";
        return true;
    }
    if (post && path == "/orders") {
        store.post_order(q.body, r);
    } else if ((get || patch) && path.substr(0, 8) == "/orders/") {
        const auto id = Store::path_id(path.substr(8));
        if (!id) {
            r.status = 404;
            r.body = error_json("not_found");
        } else if (get) {
            store.get_order(*id, r);
        } else {
            store.patch_order(*id, q.body, r);
        }
    } else if (get && path.size() > 18 && path.substr(0, 11) == "/customers/" && path.substr(path.size() - 7) == "/orders" &&
               Store::path_id(path.substr(11, path.size() - 18))) {
        store.list_orders(*Store::path_id(path.substr(11, path.size() - 18)), q.query, r);
    } else {
        r.status = 404;                                                // anything else, any other method
        r.body = error_json("not_found");
    }
    return false;
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 4) {
        std::cerr << "usage: orders-api port customers.json journal.jsonl\n";
        return 2;
    }
    try {
        Store store;
        store.load_customers(argv[2]);
        store.open_journal(argv[3]);
        serve(static_cast<unsigned short>(std::atoi(argv[1])),
              [&](const Request& q, Response& r) { return route(store, q, r); });
    } catch (const std::exception& e) {
        std::cerr << "orders-api: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
