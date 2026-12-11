// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
//
// GUI: the C++ standard library has no GUI, so this is GUI tier 3, the operating system's own API,
// as in ui-window.cpp and ui-list.cpp. A Form class per OS has the same small interface (fill the
// list, select a row, set and read the six values, replace a list item, hold, close):
//   - Windows (Win32): a LISTBOX (bulk-filled with LB_INITSTORAGE + LB_ADDSTRING while WM_SETREDRAW
//     is off), a STATIC for the id, four single-line EDITs (ES_AUTOHSCROLL, so long names are not cut
//     off), an auto check box, a multi-line EDIT for the notes and a Save button. Texts go in with
//     SetWindowTextW and come back with GetWindowTextW (UTF-8 <-> UTF-16); the multi-line edit uses
//     "\r\n", converted on the way in and out. A list item is updated by delete + insert at its index.
//   - macOS (AppKit through the Objective-C runtime's C API, as ui-list.cpp): an NSTableView with a
//     data source class built at run time, NSTextFields, an NSButton check box and an NSTextView.
//   - Linux: not supported. Xlib has no list control (see ui-list.cpp and lang.json).
// The save step is what the Save button would run, called directly (as a test driver would).
//
// HTTP: the C++ standard library has no HTTP client, so customer A goes through the platform SDK's
// HTTP client API - WinHTTP on Windows (no proxy), NSURLSession on macOS (an ephemeral session
// without proxies; the completion handler is a block, which Apple clang compiles in C++, signalling
// a dispatch semaphore) - and customer B through hand-written HTTP/1.1 over OS sockets. JSON: the
// json task's parser (with integer-preserving numbers); the PUT body is written by hand in the
// contract's field order with canonical escaping.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with the toolkit's event loop running, then closes as usual.
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <system_error>
#include <utility>
#include <variant>
#include <vector>

#if defined(_WIN32) || defined(__APPLE__)

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  define NOMINMAX
#  define UNICODE
#  include <winsock2.h>
#  include <ws2tcpip.h>
#  include <windows.h>
#  include <winhttp.h>
using socket_t = SOCKET;
inline void close_socket(socket_t s) { closesocket(s); }
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <sys/socket.h>
#  include <unistd.h>
using socket_t = int;
constexpr socket_t INVALID_SOCKET = -1;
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

// ------------------------------------------------------------------ records

// The six editable values as the widgets hold them (credit_limit as text).
struct Values {
    std::string name, email, phone, credit_limit, notes;
    bool active = false;
};

struct Customer {
    std::int64_t id = 0;
    Values v;
};

Customer read_customer(const Value& obj)
{
    const auto id = as_int(obj["id"]), limit = as_int(obj["credit_limit"]);
    const std::string *name = as_string(obj["name"]), *email = as_string(obj["email"]), *phone = as_string(obj["phone"]),
                      *notes = as_string(obj["notes"]);
    const bool* active = obj["active"] ? obj["active"]->as<bool>() : nullptr;
    if (!id || !limit || !name || !email || !phone || !notes || !active) throw std::runtime_error("bad customer record");
    return {*id, {*name, *email, *phone, std::to_string(*limit), *notes, *active}};
}

// The failing fields, comma-separated ("" if the values are valid); the rules are biz-web's.
std::string validate(const Values& v)
{
    std::string errors;
    auto fail = [&](const char* field) { errors.append(errors.empty() ? "" : ",").append(field); };
    std::size_t cps = 0;                                        // code points = non-continuation bytes
    for (char c : v.name) cps += (static_cast<unsigned char>(c) & 0xC0) != 0x80;
    if (cps < 1 || cps > 100) fail("name");
    const std::size_t at = v.email.find('@');                  // one '@', a '.' after it, not first or last
    const bool one_at = at != std::string::npos && v.email.find('@', at + 1) == std::string::npos;
    const bool dot = one_at && v.email.size() > at + 3 && v.email.substr(at + 2, v.email.size() - at - 3).find('.') != std::string::npos;
    if (!one_at || at < 1 || !dot) fail("email");
    const std::string& c = v.credit_limit;                      // 1-7 ASCII digits, at most 1000000
    bool digits = !c.empty() && c.size() <= 7;
    for (char ch : c) digits = digits && ch >= '0' && ch <= '9';
    if (!digits || std::stol(c) > 1000000) fail("credit_limit");
    return errors;
}

// {"id":..,"name":..,"email":..,"phone":..,"credit_limit":<int>,"active":..,"notes":..}
std::string put_body(std::int64_t id, const Values& v)
{
    std::string b = "{\"id\":" + std::to_string(id) + ",\"name\":";
    write_string(b, v.name);
    b += ",\"email\":";
    write_string(b, v.email);
    b += ",\"phone\":";
    write_string(b, v.phone);
    b += ",\"credit_limit\":" + std::to_string(std::stol(v.credit_limit));
    b += v.active ? ",\"active\":true,\"notes\":" : ",\"active\":false,\"notes\":";
    write_string(b, v.notes);
    return b + "}";
}

// key=value with \ newline and tab escaped as two characters each.
void print_escaped(std::string_view key, std::string_view value)
{
    std::string line(key);
    line += '=';
    for (char c : value) {
        if (c == '\\') line += "\\\\";
        else if (c == '\n') line += "\\n";
        else if (c == '\t') line += "\\t";
        else line += c;
    }
    std::cout << line << '\n';
}

std::string read_file(const char* path)
{
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error(std::string("cannot open ") + path);
    return {std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
}

// ------------------------------------------------------------------ raw HTTP/1.1 over a TCP socket

struct HttpResult {
    int status = 0;
    std::string body;
};

// One request with "Connection: close" on a new connection to 127.0.0.1:port; reads the status
// line, the headers up to the empty line, then Content-Length bytes (or up to the close).
HttpResult raw_request(unsigned short port, std::string_view method, const std::string& path, const std::string* payload)
{
    const socket_t s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (s == INVALID_SOCKET || connect(s, reinterpret_cast<sockaddr*>(&addr), sizeof addr) != 0)
        throw std::runtime_error("cannot connect to the records server");
    std::string req = std::string(method) + " " + path + " HTTP/1.1\r\nHost: 127.0.0.1:" + std::to_string(port) + "\r\n";
    if (payload) req += "Content-Type: application/json\r\nContent-Length: " + std::to_string(payload->size()) + "\r\n";
    req += "Connection: close\r\n\r\n";
    if (payload) req += *payload;
    for (std::size_t sent = 0; sent < req.size();) {
        const int n = send(s, req.data() + sent, int(req.size() - sent), 0);
        if (n <= 0) throw std::runtime_error("send failed");
        sent += std::size_t(n);
    }

    std::string in;
    char buf[16384];
    std::size_t head_end = std::string::npos, content_length = std::string::npos;
    for (;;) {
        const int n = recv(s, buf, sizeof buf, 0);
        if (n > 0) in.append(buf, std::size_t(n));
        if (head_end == std::string::npos && (head_end = in.find("\r\n\r\n")) != std::string::npos) {
            for (std::size_t line = in.find("\r\n") + 2; line < head_end; line = in.find("\r\n", line) + 2) {
                std::string name;
                std::size_t k = line;
                for (; in[k] != ':' && in[k] != '\r'; ++k) name += char(in[k] >= 'A' && in[k] <= 'Z' ? in[k] | 0x20 : in[k]);
                if (in[k] == ':' && name == "content-length") content_length = std::strtoul(in.c_str() + k + 1, nullptr, 10);
            }
        }
        if (n <= 0) break;                                      // the server closed the connection
        if (head_end != std::string::npos && content_length != std::string::npos && in.size() - head_end - 4 >= content_length)
            break;
    }
    close_socket(s);
    HttpResult r;
    if (head_end == std::string::npos || std::sscanf(in.c_str(), "HTTP/%*d.%*d %d", &r.status) != 1)
        throw std::runtime_error("bad HTTP response");
    r.body = in.substr(head_end + 4, content_length);
    return r;
}

// BENCH_HOLD_MS in milliseconds; 0 when unset or empty.
long hold_ms()
{
    const char* s = std::getenv("BENCH_HOLD_MS");
    return s && *s ? std::strtol(s, nullptr, 10) : 0;
}

}  // namespace

#ifdef _WIN32
// ================================================================== Win32 + WinHTTP
namespace {

std::wstring widen(std::string_view utf8)
{
    const int n = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), int(utf8.size()), nullptr, 0);
    std::wstring w(std::size_t(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.data(), int(utf8.size()), w.data(), n);
    return w;
}

std::string narrow(std::wstring_view w)
{
    const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), nullptr, 0, nullptr, nullptr);
    std::string s(std::size_t(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), s.data(), n, nullptr, nullptr);
    return s;
}

// The platform SDK's HTTP client API (customer A): WinHTTP, without a proxy.
class ApiClient {
public:
    explicit ApiClient(unsigned short port)
    {
        session_ = WinHttpOpen(L"biz-desktop", WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
        connect_ = session_ ? WinHttpConnect(session_, L"127.0.0.1", port, 0) : nullptr;
        if (!connect_) throw std::runtime_error("WinHttpConnect failed");
    }
    ~ApiClient()
    {
        WinHttpCloseHandle(connect_);
        WinHttpCloseHandle(session_);
    }
    ApiClient(const ApiClient&) = delete;
    ApiClient& operator=(const ApiClient&) = delete;

    HttpResult request(const wchar_t* method, const std::string& path, const std::string* payload)
    {
        const HINTERNET req = WinHttpOpenRequest(connect_, method, widen(path).c_str(), nullptr, WINHTTP_NO_REFERER,
                                                 WINHTTP_DEFAULT_ACCEPT_TYPES, 0);
        if (!req) throw std::runtime_error("WinHttpOpenRequest failed");
        const BOOL ok = payload ? WinHttpSendRequest(req, L"Content-Type: application/json\r\n", DWORD(-1L),
                                                     const_cast<char*>(payload->data()), DWORD(payload->size()), DWORD(payload->size()), 0)
                                : WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0);
        if (!ok || !WinHttpReceiveResponse(req, nullptr)) {
            WinHttpCloseHandle(req);
            throw std::runtime_error("WinHTTP request failed");
        }
        HttpResult r;
        DWORD status = 0, size = sizeof status;
        WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &status,
                            &size, WINHTTP_NO_HEADER_INDEX);
        r.status = int(status);
        char buf[65536];
        DWORD got = 0;
        while (WinHttpReadData(req, buf, sizeof buf, &got) && got > 0) r.body.append(buf, got);
        WinHttpCloseHandle(req);
        return r;
    }

private:
    HINTERNET session_ = nullptr, connect_ = nullptr;
};

// The "Customers" window (800x600 inner size): the list on the left, the form on the right.
class Form {
public:
    explicit Form(const std::vector<std::string>& items)
    {
        const HINSTANCE inst = GetModuleHandleW(nullptr);
        WNDCLASSW wc{};
        wc.lpfnWndProc = proc;
        wc.hInstance = inst;
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1);
        wc.lpszClassName = L"BenchCustomers";
        if (!RegisterClassW(&wc)) throw std::runtime_error("RegisterClass failed");
        RECT r{0, 0, 800, 600};
        AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
        win_ = CreateWindowExW(0, L"BenchCustomers", L"Customers", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                               r.right - r.left, r.bottom - r.top, nullptr, nullptr, inst, nullptr);
        if (!win_) throw std::runtime_error("CreateWindow failed");
        list_ = child(L"LISTBOX", WS_BORDER | WS_VSCROLL | LBS_NOTIFY, 10, 10, 300, 580);
        const wchar_t* labels[] = {L"Id", L"Name", L"Email", L"Phone", L"Credit limit", L"Notes"};
        for (int i = 0; i < 6; ++i) SetWindowTextW(child(L"STATIC", 0, 330, 14 + i * 36, 100, 20), labels[i]);
        const DWORD edit = WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL;
        id_ = child(L"STATIC", 0, 440, 14, 200, 20);
        name_ = child(L"EDIT", edit, 440, 46, 340, 24);
        email_ = child(L"EDIT", edit, 440, 82, 340, 24);
        phone_ = child(L"EDIT", edit, 440, 118, 340, 24);
        credit_ = child(L"EDIT", edit, 440, 154, 340, 24);
        notes_ = child(L"EDIT", WS_BORDER | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 440, 190, 340, 200);
        active_ = child(L"BUTTON", WS_TABSTOP | BS_AUTOCHECKBOX, 440, 400, 200, 24);
        SetWindowTextW(active_, L"Active");
        SetWindowTextW(child(L"BUTTON", WS_TABSTOP | BS_PUSHBUTTON, 440, 440, 100, 32), L"Save");

        SendMessageW(list_, WM_SETREDRAW, FALSE, 0);              // bulk load: no redraw until the end
        SendMessageW(list_, LB_INITSTORAGE, items.size(), LPARAM(items.size() * 64));
        for (const std::string& item : items) SendMessageW(list_, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(widen(item).c_str()));
        SendMessageW(list_, WM_SETREDRAW, TRUE, 0);

        ShowWindow(win_, SW_SHOWNORMAL);
        UpdateWindow(win_);
        RedrawWindow(win_, nullptr, nullptr, RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
        refresh();
        if (!painted) throw std::runtime_error("the window was not painted");
    }

    ~Form()
    {
        DestroyWindow(win_);
        refresh();
        UnregisterClassW(L"BenchCustomers", GetModuleHandleW(nullptr));
    }

    Form(const Form&) = delete;
    Form& operator=(const Form&) = delete;

    void select(std::int64_t row) { SendMessageW(list_, LB_SETCURSEL, WPARAM(row), 0); }

    // Selects the customer's item and fills the form from its record.
    void fill(const Customer& c)
    {
        select(c.id - 1);
        set(id_, std::to_string(c.id));
        set(name_, c.v.name);
        set(email_, c.v.email);
        set(phone_, c.v.phone);
        set(credit_, c.v.credit_limit);
        set_active(c.v.active);
        set_notes(c.v.notes);
    }

    // Types the values of an edits object into their widgets, in the file's order.
    void apply(const Value& edits)
    {
        const Object* fields = edits.as<Object>();
        if (!fields) throw std::runtime_error("bad edits file");
        for (const Member& m : *fields) {
            if (m.key == "active") {
                const bool* on = m.value.as<bool>();
                if (!on) throw std::runtime_error("active is not a boolean");
                set_active(*on);
                continue;
            }
            const std::string* s = m.value.as<std::string>();
            if (!s) throw std::runtime_error("edit value is not a string");
            if (m.key == "name") set(name_, *s);
            else if (m.key == "email") set(email_, *s);
            else if (m.key == "phone") set(phone_, *s);
            else if (m.key == "credit_limit") set(credit_, *s);
            else if (m.key == "notes") set_notes(*s);
            else throw std::runtime_error("unknown edit field " + m.key);
        }
    }

    // The six values as the widgets hold them ("\r\n" in the notes becomes "\n" again).
    Values read() const
    {
        Values v{text(name_), text(email_), text(phone_), text(credit_), text(notes_), false};
        std::string notes;
        for (std::size_t i = 0; i < v.notes.size(); ++i)
            if (!(v.notes[i] == '\r' && i + 1 < v.notes.size() && v.notes[i + 1] == '\n')) notes += v.notes[i];
        v.notes = std::move(notes);
        v.active = SendMessageW(active_, BM_GETCHECK, 0, 0) == BST_CHECKED;
        return v;
    }

    // A list box has no "set item text": delete the item and insert the new text at its index.
    void set_item(std::int64_t id, const std::string& text)
    {
        SendMessageW(list_, LB_DELETESTRING, WPARAM(id - 1), 0);
        SendMessageW(list_, LB_INSERTSTRING, WPARAM(id - 1), reinterpret_cast<LPARAM>(widen(text).c_str()));
        select(id - 1);
    }

    std::string item(std::int64_t row) const
    {
        const LRESULT n = SendMessageW(list_, LB_GETTEXTLEN, WPARAM(row), 0);
        if (n == LB_ERR) return {};
        std::wstring w(std::size_t(n) + 1, L'\0');
        w.resize(std::size_t(SendMessageW(list_, LB_GETTEXT, WPARAM(row), reinterpret_cast<LPARAM>(w.data()))));
        return narrow(w);
    }

    long count() const { return long(SendMessageW(list_, LB_GETCOUNT, 0, 0)); }
    std::string title() const { return text(win_); }
    std::string id_text() const { return text(id_); }

    static void refresh()                                        // handles every queued message
    {
        MSG m;
        while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
    }

    // For screenshots only: the message loop runs until a thread timer fires (other components may
    // own thread timers too, so its id is matched).
    void hold(long ms) const
    {
        const UINT_PTR timer = SetTimer(nullptr, 0, UINT(ms), nullptr);
        MSG m;
        while (GetMessageW(&m, nullptr, 0, 0) > 0 && !(m.message == WM_TIMER && m.hwnd == nullptr && m.wParam == timer)) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
        KillTimer(nullptr, timer);
    }

private:
    static inline bool painted = false;
    HWND win_ = nullptr, list_ = nullptr, id_ = nullptr, name_ = nullptr, email_ = nullptr, phone_ = nullptr,
         credit_ = nullptr, notes_ = nullptr, active_ = nullptr;

    static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
    {
        if (msg == WM_PAINT) painted = true;                     // DefWindowProc paints the background
        return DefWindowProcW(hwnd, msg, wp, lp);
    }

    HWND child(const wchar_t* cls, DWORD style, int x, int y, int w, int h)
    {
        const HWND c = CreateWindowExW(0, cls, L"", style | WS_CHILD | WS_VISIBLE, x, y, w, h, win_, nullptr,
                                       GetModuleHandleW(nullptr), nullptr);
        if (!c) throw std::runtime_error("CreateWindow failed");
        SendMessageW(c, WM_SETFONT, reinterpret_cast<WPARAM>(GetStockObject(DEFAULT_GUI_FONT)), FALSE);
        return c;
    }

    static void set(HWND h, std::string_view utf8) { SetWindowTextW(h, widen(utf8).c_str()); }

    static std::string text(HWND h)
    {
        std::wstring w(std::size_t(GetWindowTextLengthW(h)) + 1, L'\0');
        w.resize(std::size_t(GetWindowTextW(h, w.data(), int(w.size()))));
        return narrow(w);
    }

    void set_active(bool on) { SendMessageW(active_, BM_SETCHECK, on ? BST_CHECKED : BST_UNCHECKED, 0); }

    void set_notes(std::string_view s)                           // the multi-line edit wants "\r\n"
    {
        std::string crlf;
        for (char c : s) crlf += c == '\n' ? std::string_view("\r\n") : std::string_view(&c, 1);
        set(notes_, crlf);
    }
};

// Starts and stops Winsock for the raw-socket requests.
struct Sockets {
    Sockets()
    {
        WSADATA wsa;
        if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) throw std::runtime_error("WSAStartup failed");
    }
    ~Sockets() { WSACleanup(); }
};

constexpr const wchar_t* kGet = L"GET";
constexpr const wchar_t* kPut = L"PUT";

}  // namespace

#else
// ================================================================== AppKit + NSURLSession via the objc runtime
#include <dispatch/dispatch.h>
#include <objc/message.h>
#include <objc/runtime.h>

namespace {

struct Rect { double x, y, width, height; };        // = NSRect (CGFloat is double on 64-bit)
using NSUInteger = unsigned long;
using NSInteger = long;

// [obj selector:args...] with objc_msgSend cast to R(id, SEL, Args...), as arm64 requires.
template <typename R = id, typename... Args>
R send(id obj, const char* selector, Args... args)
{
    return reinterpret_cast<R (*)(id, SEL, Args...)>(objc_msgSend)(obj, sel_registerName(selector), args...);
}

id cls(const char* name) { return reinterpret_cast<id>(objc_getClass(name)); }
id nsstring(std::string_view utf8) { return send(cls("NSString"), "stringWithUTF8String:", std::string(utf8).c_str()); }
std::string text(id nsstr) { return nsstr ? send<const char*>(nsstr, "UTF8String") : ""; }

// The platform SDK's HTTP client API (customer A): an ephemeral NSURLSession without proxies.
class ApiClient {
public:
    explicit ApiClient(unsigned short port) : base_("http://127.0.0.1:" + std::to_string(port))
    {
        const id config = send(cls("NSURLSessionConfiguration"), "ephemeralSessionConfiguration");
        send<void>(config, "setConnectionProxyDictionary:", send(cls("NSDictionary"), "dictionary"));
        session_ = send(cls("NSURLSession"), "sessionWithConfiguration:", config);
        done_ = dispatch_semaphore_create(0);
    }
    ~ApiClient() { send<void>(session_, "invalidateAndCancel"); }
    ApiClient(const ApiClient&) = delete;
    ApiClient& operator=(const ApiClient&) = delete;

    // One data task; blocks until its completion handler has run.
    HttpResult request(const char* method, const std::string& path, const std::string* payload)
    {
        const id req = send(cls("NSMutableURLRequest"), "requestWithURL:", send(cls("NSURL"), "URLWithString:", nsstring(base_ + path)));
        send<void>(req, "setHTTPMethod:", nsstring(method));
        if (payload) {
            send<void>(req, "setValue:forHTTPHeaderField:", nsstring("application/json"), nsstring("Content-Type"));
            send<void>(req, "setHTTPBody:", send(cls("NSData"), "dataWithBytes:length:", static_cast<const void*>(payload->data()), NSUInteger(payload->size())));
        }
        __block HttpResult result;
        __block bool failed = true;
        dispatch_semaphore_t done = done_;
        void (^handler)(id, id, id) = ^(id data, id response, id error) {
            if (!error) {
                result.status = int(send<NSInteger>(response, "statusCode"));
                result.body.assign(send<const char*>(data, "bytes"), send<NSUInteger>(data, "length"));
                failed = false;
            }
            dispatch_semaphore_signal(done);
        };
        send<void>(send(session_, "dataTaskWithRequest:completionHandler:", req, (id)handler), "resume");
        dispatch_semaphore_wait(done_, DISPATCH_TIME_FOREVER);
        if (failed) throw std::runtime_error("NSURLSession request failed");
        return result;
    }

private:
    std::string base_;
    id session_ = nil;
    dispatch_semaphore_t done_;
};

std::vector<std::string> g_items;                    // what the table's data source serves

NSInteger rows_in_table(id, SEL, id) { return NSInteger(g_items.size()); }

id value_for_row(id, SEL, id, id, NSInteger row)
{
    return row >= 0 && std::size_t(row) < g_items.size() ? nsstring(g_items[std::size_t(row)]) : nil;
}

// The "Customers" window (800x600 content): the table on the left, the form on the right. AppKit
// coordinates start at the bottom left, so y = 600 - top - height.
class Form {
public:
    explicit Form(const std::vector<std::string>& items)
    {
        g_items = items;
        pool_ = send(send(cls("NSAutoreleasePool"), "alloc"), "init");
        app_ = send(cls("NSApplication"), "sharedApplication");
        send<BOOL>(app_, "setActivationPolicy:", NSInteger{0});   // NSApplicationActivationPolicyRegular
        send<void>(app_, "finishLaunching");
        win_ = send(send(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:", Rect{0, 0, 800, 600},
                    NSUInteger{1 | 2 | 4}, NSUInteger{2}, BOOL(NO));
        send<void>(win_, "setTitle:", nsstring("Customers"));
        const id content = send(win_, "contentView");

        Class source_class = objc_allocateClassPair(objc_getClass("NSObject"), "BenchCustomerSource", 0);
        class_addMethod(source_class, sel_registerName("numberOfRowsInTableView:"), reinterpret_cast<IMP>(rows_in_table), "q@:@");
        class_addMethod(source_class, sel_registerName("tableView:objectValueForTableColumn:row:"),
                        reinterpret_cast<IMP>(value_for_row), "@@:@@q");
        if (Protocol* proto = objc_getProtocol("NSTableViewDataSource")) class_addProtocol(source_class, proto);
        objc_registerClassPair(source_class);
        const id source = send(send(reinterpret_cast<id>(source_class), "alloc"), "init");

        const Rect list_frame{10, 10, 300, 580};
        table_ = send(send(cls("NSTableView"), "alloc"), "initWithFrame:", list_frame);
        const id column = send(send(cls("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("item"));
        send<void>(column, "setWidth:", 280.0);
        send<void>(table_, "addTableColumn:", column);
        send<void>(table_, "setHeaderView:", id{nil});
        send<void>(table_, "setDataSource:", source);
        const id scroll = send(send(cls("NSScrollView"), "alloc"), "initWithFrame:", list_frame);
        send<void>(scroll, "setHasVerticalScroller:", BOOL(YES));
        send<void>(scroll, "setDocumentView:", table_);
        send<void>(content, "addSubview:", scroll);

        const char* labels[] = {"Id", "Name", "Email", "Phone", "Credit limit", "Notes"};
        for (int i = 0; i < 6; ++i)
            send<void>(field(content, Rect{330, 600.0 - 14 - i * 36 - 22, 100, 22}, false), "setStringValue:", nsstring(labels[i]));
        id_ = field(content, Rect{440, 600 - 14 - 22, 200, 22}, false);
        name_ = field(content, Rect{440, 600 - 46 - 24, 340, 24}, true);
        email_ = field(content, Rect{440, 600 - 82 - 24, 340, 24}, true);
        phone_ = field(content, Rect{440, 600 - 118 - 24, 340, 24}, true);
        credit_ = field(content, Rect{440, 600 - 154 - 24, 340, 24}, true);
        const id notes_scroll = send(send(cls("NSScrollView"), "alloc"), "initWithFrame:", Rect{440, 600 - 190 - 200, 340, 200});
        notes_ = send(send(cls("NSTextView"), "alloc"), "initWithFrame:", Rect{0, 0, 340, 200});
        send<void>(notes_scroll, "setHasVerticalScroller:", BOOL(YES));
        send<void>(notes_scroll, "setDocumentView:", notes_);
        send<void>(content, "addSubview:", notes_scroll);
        active_ = send(cls("NSButton"), "checkboxWithTitle:target:action:", nsstring("Active"), id{nil}, SEL{nullptr});
        send<void>(active_, "setFrame:", Rect{440, 600 - 400 - 24, 200, 24});
        send<void>(content, "addSubview:", active_);
        const id save = send(cls("NSButton"), "buttonWithTitle:target:action:", nsstring("Save"), id{nil}, SEL{nullptr});
        send<void>(save, "setFrame:", Rect{440, 600 - 440 - 32, 100, 32});
        send<void>(content, "addSubview:", save);

        send<void>(table_, "reloadData");
        send<void>(win_, "center");
        send<void>(win_, "makeKeyAndOrderFront:", id{nil});
        send<void>(app_, "activateIgnoringOtherApps:", BOOL(YES));
        refresh();
    }

    ~Form()
    {
        send<void>(win_, "close");
        send<void>(pool_, "drain");
    }

    Form(const Form&) = delete;
    Form& operator=(const Form&) = delete;

    void select(std::int64_t row)
    {
        send<void>(table_, "selectRowIndexes:byExtendingSelection:", send(cls("NSIndexSet"), "indexSetWithIndex:", NSUInteger(row)), BOOL(NO));
        send<void>(table_, "scrollRowToVisible:", NSInteger(row));
    }

    void fill(const Customer& c)
    {
        select(c.id - 1);
        set(id_, std::to_string(c.id));
        set(name_, c.v.name);
        set(email_, c.v.email);
        set(phone_, c.v.phone);
        set(credit_, c.v.credit_limit);
        set_active(c.v.active);
        send<void>(notes_, "setString:", nsstring(c.v.notes));
    }

    void apply(const Value& edits)
    {
        const Object* fields = edits.as<Object>();
        if (!fields) throw std::runtime_error("bad edits file");
        for (const Member& m : *fields) {
            if (m.key == "active") {
                const bool* on = m.value.as<bool>();
                if (!on) throw std::runtime_error("active is not a boolean");
                set_active(*on);
                continue;
            }
            const std::string* s = m.value.as<std::string>();
            if (!s) throw std::runtime_error("edit value is not a string");
            if (m.key == "name") set(name_, *s);
            else if (m.key == "email") set(email_, *s);
            else if (m.key == "phone") set(phone_, *s);
            else if (m.key == "credit_limit") set(credit_, *s);
            else if (m.key == "notes") send<void>(notes_, "setString:", nsstring(*s));
            else throw std::runtime_error("unknown edit field " + m.key);
        }
    }

    // The six values as the widgets hold them (NSTextView keeps "\n" line breaks as they are).
    Values read() const
    {
        return {text(send(name_, "stringValue")), text(send(email_, "stringValue")), text(send(phone_, "stringValue")),
                text(send(credit_, "stringValue")), text(send(notes_, "string")), send<NSInteger>(active_, "state") == 1};
    }

    void set_item(std::int64_t id, const std::string& item)
    {
        g_items[std::size_t(id - 1)] = item;
        send<void>(table_, "reloadData");
        select(id - 1);
    }

    // Text of a row as the table shows it: the cell it prepares for drawing that row.
    std::string item(std::int64_t row) const
    {
        return text(send(send(table_, "preparedCellAtColumn:row:", NSInteger{0}, NSInteger(row)), "stringValue"));
    }

    long count() const { return long(send<NSInteger>(table_, "numberOfRows")); }
    std::string title() const { return text(send(win_, "title")); }
    std::string id_text() const { return text(send(id_, "stringValue")); }

    void refresh() const                                        // draws now, handles queued events
    {
        send<void>(win_, "display");
        run_events(send(cls("NSDate"), "distantPast"));
    }

    // For screenshots only: keep handling events until the deadline.
    void hold(long ms) const { run_events(send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", ms / 1000.0)); }

private:
    id pool_ = nil, app_ = nil, win_ = nil, table_ = nil, id_ = nil, name_ = nil, email_ = nil, phone_ = nil, credit_ = nil,
       notes_ = nil, active_ = nil;

    static id field(id content, Rect r, bool editable)
    {
        const id f = send(send(cls("NSTextField"), "alloc"), "initWithFrame:", r);
        if (!editable) {
            send<void>(f, "setEditable:", BOOL(NO));
            send<void>(f, "setBezeled:", BOOL(NO));
            send<void>(f, "setDrawsBackground:", BOOL(NO));
        }
        send<void>(content, "addSubview:", f);
        return f;
    }

    static void set(id field, std::string_view utf8) { send<void>(field, "setStringValue:", nsstring(utf8)); }
    void set_active(bool on) { send<void>(active_, "setState:", NSInteger(on ? 1 : 0)); }

    void run_events(id until) const
    {
        const id mode = nsstring("kCFRunLoopDefaultMode");     // = NSDefaultRunLoopMode
        for (;;) {
            if (const id ev = send(app_, "nextEventMatchingMask:untilDate:inMode:dequeue:", ~0ULL, until, mode, BOOL(YES)))
                send<void>(app_, "sendEvent:", ev);
            else if (send<double>(until, "timeIntervalSinceNow") <= 0)
                break;
        }
    }
};

struct Sockets {};                                  // BSD sockets need no start-up

constexpr const char* kGet = "GET";
constexpr const char* kPut = "PUT";

}  // namespace
#endif

// ------------------------------------------------------------------ the scenario

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: biz-desktop port edits.json\n";
        return 2;
    }
    try {
        const auto port = static_cast<unsigned short>(std::atoi(argv[1]));
        const Value edits = Parser(read_file(argv[2])).parse_document();
        const Value *ea = edits["a"], *eb = edits["b"];
        const auto a = ea ? as_int((*ea)["id"]) : std::nullopt, b = eb ? as_int((*eb)["id"]) : std::nullopt;
        if (!a || !b || !(*ea)["invalid"] || !(*ea)["valid"] || !(*eb)["valid"]) throw std::runtime_error("bad edits file");
        Sockets sockets;
        ApiClient api(port);

        // 1. Load with the HTTP client API.
        const HttpResult list = api.request(kGet, "/customers", nullptr);
        if (list.status != 200) throw std::runtime_error("GET /customers failed");
        const Value doc = Parser(list.body).parse_document();
        const Array* records = doc["customers"] ? doc["customers"]->as<Array>() : nullptr;
        if (!records) throw std::runtime_error("bad customers document");
        std::vector<Customer> customers;
        std::vector<std::string> items;
        for (const Value& r : *records) {
            customers.push_back(read_customer(r));
            items.push_back(std::to_string(customers.back().id) + " " + customers.back().v.name);
        }
        if (*a < 1 || std::size_t(*a) > customers.size() || *b < 1 || std::size_t(*b) > customers.size())
            throw std::runtime_error("edit ids out of range");

        // 2. The window.
        Form form(items);

        // 3. Customer A over the HTTP client API: the invalid edit must fail, the valid one is saved.
        form.fill(customers[std::size_t(*a - 1)]);
        form.apply(*(*ea)["invalid"]);
        const std::string a_errors = validate(form.read());
        if (a_errors.empty()) throw std::runtime_error("customer A: the invalid edit passed validation");
        form.apply(*(*ea)["valid"]);
        Values v = form.read();
        if (!validate(v).empty()) throw std::runtime_error("customer A: the valid edit was rejected");
        const std::string a_body = put_body(*a, v);
        const int a_status = api.request(kPut, "/customers/" + std::to_string(*a), &a_body).status;
        form.set_item(*a, std::to_string(*a) + " " + v.name);

        // 4. Customer B over hand-written HTTP/1.1 on raw sockets.
        const std::string b_path = "/customers/" + std::to_string(*b);
        form.select(*b - 1);
        const HttpResult b_record = raw_request(port, "GET", b_path, nullptr);
        if (b_record.status != 200) throw std::runtime_error("GET customer B failed");
        form.fill(read_customer(Parser(b_record.body).parse_document()));
        form.apply(*(*eb)["valid"]);
        v = form.read();
        if (!validate(v).empty()) throw std::runtime_error("customer B: the valid edit was rejected");
        const std::string b_body = put_body(*b, v);
        const int b_status = raw_request(port, "PUT", b_path, &b_body).status;
        form.set_item(*b, std::to_string(*b) + " " + v.name);
        form.refresh();

        // 5. Read everything back from the widgets.
        v = form.read();
        print_escaped("window", form.title());
        std::cout << "customers=" << form.count() << "\na.id=" << *a << "\na.errors=" << a_errors << "\na.status=" << a_status
                  << "\nb.id=" << *b << "\nb.status=" << b_status << '\n';
        print_escaped("list.a", form.item(*a - 1));
        print_escaped("list.b", form.item(*b - 1));
        print_escaped("form.id", form.id_text());
        print_escaped("form.name", v.name);
        print_escaped("form.email", v.email);
        print_escaped("form.phone", v.phone);
        print_escaped("form.credit_limit", v.credit_limit);
        std::cout << "form.active=" << (v.active ? "true" : "false") << '\n';
        print_escaped("form.notes", v.notes);
        std::cout.flush();

        // 6. Close (Form's destructor), after holding the window for screenshots if asked to.
        if (const long ms = hold_ms(); ms > 0) form.hold(ms);
    } catch (const std::exception& e) {
        std::cerr << "biz-desktop: " << e.what() << '\n';
        return 1;
    }
    return 0;
}

#else
// ================================================================== Linux: no list control in Xlib
int main()
{
    std::cerr << "biz-desktop: Xlib has no list control (see ui-list); not supported on this platform\n";
    return 1;
}
#endif
