// Task: biz-web - a server-rendered customer records web app: a paged list, an edit form, form posts
// with validation, redirect after a successful post.
//
// The C++ standard library has neither HTTP, sockets nor JSON, so:
//   - HTTP/1.1 is served over the operating system's sockets (Winsock 2 on Windows, BSD sockets on
//     Linux and macOS), as in the http task: one request per connection, "Connection: close".
//   - The customers file is read by the json task's recursive-descent parser (numbers keep their
//     text, so the integer ids and credit limits are exact).
//   - Pages are built with std::string appends; every value is HTML-escaped (& < > " ').
//
// Concurrency: one detached std::thread per connection (as in orders-api); the customers (a vector
// sorted by id, found with std::lower_bound) are guarded by one std::mutex. /shutdown answers, stops
// the accept loop, waits for the other connection threads and returns 0.
#include <algorithm>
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

int hex_digit(char c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

// Decodes application/x-www-form-urlencoded text: '+' -> space, %XX -> byte.
std::string url_decode(std::string_view s)
{
    std::string out;
    out.reserve(s.size());
    for (std::size_t i = 0; i < s.size(); ++i) {
        if (s[i] == '+') {
            out += ' ';
        } else if (s[i] == '%' && i + 2 < s.size() && hex_digit(s[i + 1]) >= 0 && hex_digit(s[i + 2]) >= 0) {
            out += char(hex_digit(s[i + 1]) * 16 + hex_digit(s[i + 2]));
            i += 2;
        } else {
            out += s[i];
        }
    }
    return out;
}

// Every key=value pair of a query string or form body, decoded, in order.
std::vector<std::pair<std::string, std::string>> pairs(std::string_view s)
{
    std::vector<std::pair<std::string, std::string>> out;
    while (!s.empty()) {
        const std::size_t amp = s.find('&');
        const std::string_view pair = s.substr(0, amp);
        if (!pair.empty()) {
            const std::size_t eq = pair.find('=');
            out.emplace_back(url_decode(pair.substr(0, eq)), eq == std::string_view::npos ? "" : url_decode(pair.substr(eq + 1)));
        }
        s = amp == std::string_view::npos ? std::string_view() : s.substr(amp + 1);
    }
    return out;
}

// The decoded value of `key` (the last one if repeated).
std::optional<std::string> lookup(std::string_view query, std::string_view key)
{
    std::optional<std::string> found;
    for (auto& [k, v] : pairs(query))
        if (k == key) found = std::move(v);
    return found;
}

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

    // Routes one request; returns true for /shutdown.
    bool route(const Request& q, Response& r)
    {
        const bool get = q.method == "GET", post = q.method == "POST";
        const std::string_view path = q.path;
        r.content_type = "text/html; charset=utf-8";
        if (get && path == "/") {
            const std::size_t pages = (customers_.size() + PAGE_SIZE - 1) / PAGE_SIZE;
            const auto text = lookup(q.query, "page");
            const std::int64_t page = text ? parse_digits(*text).value_or(0) : 1;
            if (page < 1 || std::size_t(page) > pages) return not_found(r);
            std::lock_guard lock(mutex_);
            r.body = list_page(customers_, std::size_t(page), pages);
            return false;
        }
        if (get && path == "/shutdown") {
            r.content_type = "text/plain";
            r.body = "bye";
            return true;
        }
        if ((get || post) && path.substr(0, 11) == "/customers/") {      // /customers/<id>[/edit]
            const std::string_view rest = path.substr(11);
            const std::size_t slash = rest.find('/');
            const std::string_view tail = slash == std::string_view::npos ? std::string_view() : rest.substr(slash);
            std::lock_guard lock(mutex_);
            Customer* c = find(parse_digits(rest.substr(0, slash)));
            if (c && get && tail == "/edit") {
                r.body = edit_page(c->id, c->v, lookup(q.query, "saved") == "1", 0);
                return false;
            }
            if (c && post && slash == std::string_view::npos) {
                Values v;
                for (auto& [key, value] : pairs(q.body)) {
                    if (key == "name") v.name = std::move(value);
                    else if (key == "email") v.email = std::move(value);
                    else if (key == "phone") v.phone = std::move(value);
                    else if (key == "credit_limit") v.credit_limit = std::move(value);
                    else if (key == "notes") v.notes = std::move(value);
                    else if (key == "active") v.active = true;
                }
                if (const unsigned errors = validate(v)) {
                    r.status = 422;
                    r.body = edit_page(c->id, v, false, errors);
                    return false;
                }
                v.credit_limit = std::to_string(std::stol(v.credit_limit));   // "007" is stored as 7
                c->v = std::move(v);
                r.status = 303;
                r.content_type.clear();
                r.headers.emplace_back("Location", "/customers/" + std::to_string(c->id) + "/edit?saved=1");
                return false;
            }
        }
        return not_found(r);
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

    static bool not_found(Response& r)
    {
        r.status = 404;
        r.content_type = "text/plain";
        r.body = "Not Found";
        return false;
    }
};

} // namespace

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: biz-web port customers.json\n";
        return 2;
    }
    try {
        App app(load_customers(argv[2]));
        serve(static_cast<unsigned short>(std::atoi(argv[1])), [&](const Request& q, Response& r) { return app.route(q, r); });
    } catch (const std::exception& e) {
        std::cerr << "biz-web: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
