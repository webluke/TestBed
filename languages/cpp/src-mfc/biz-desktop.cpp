// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
//
// Toolkit: MFC (Microsoft Foundation Classes), Microsoft's C++ class library over Win32. GUI
// tier 2 (see ui-window.cpp for the code-only CWinApp/CFrameWnd set-up, the static MFC link and
// the console-subsystem entry point). Windows only.
//
//   - A CFrameWnd "Customers" (800x600 inner size) holds the MFC control classes: a CListBox
//     (bulk-filled with InitStorage + AddString while SetRedraw(FALSE) is in effect, as in ui-list),
//     a CStatic for the id, four single-line CEdits (ES_AUTOHSCROLL), a check box CButton, a
//     multi-line CEdit for the notes and a Save CButton. Texts go in with SetWindowText and come
//     back with GetWindowText (UTF-8 <-> UTF-16 with CA2W/CW2A and CP_UTF8); the multi-line edit
//     uses "\r\n", converted on the way in and out. A list item is updated with DeleteString +
//     InsertString at its index.
//   - The scenario runs in CWinApp::InitInstance, like ui-window: show, UpdateWindow, pump the
//     queued child paints with PeekMessage + AfxPumpMessage, then the scripted edits; the Save
//     button's handler is what the scripted save calls directly (as a test driver would).
//
// HTTP and JSON are the Win32 row's (biz-desktop.cpp): customer A goes through WinHTTP (the
// platform SDK's HTTP client API, no proxy), customer B through hand-written HTTP/1.1 over Winsock;
// the json task's parser reads the records and the PUT body is written by hand in the contract's
// field order with canonical escaping. The libraries come in with #pragma comment(lib), because
// the mfc build line names none.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with Run()'s message loop running, then closes as usual.
#define UNICODE                                     // MFC's Unicode build (uafxcw.lib)
#define _UNICODE
#define _WIN32_WINNT 0x0A00                         // Windows 10 API level (MFC wizard: targetver.h)
#define VC_EXTRALEAN                                // leave out rarely used Windows headers
#include <afxwin.h>                                 // MFC core and standard components
#include <winsock2.h>                               // after afxwin.h: VC_EXTRALEAN keeps winsock.h out
#include <ws2tcpip.h>
#include <winhttp.h>
#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "winhttp.lib")

#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <initializer_list>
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

using socket_t = SOCKET;
inline void close_socket(socket_t s) { closesocket(s); }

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

// ------------------------------------------------------------------ WinHTTP (as in biz-desktop.cpp)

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


constexpr const wchar_t* kGet = L"GET";
constexpr const wchar_t* kPut = L"PUT";

// ------------------------------------------------------------------ the MFC window

constexpr UINT kListId = 1001, kSaveId = 1002, kActiveId = 1003;
constexpr UINT_PTR kHoldTimer = 1;                  // BENCH_HOLD_MS, screenshots only

// The "Customers" window (800x600 inner size): the list on the left, the form on the right.
class CustomersFrame : public CFrameWnd {
public:
    CListBox list;
    CStatic id_label;
    CEdit name, email, phone, credit, notes;
    CButton active, save;
    std::function<void()> on_save;                  // what the Save button runs

    void fill_list(const std::vector<std::string>& items)
    {
        list.SetRedraw(FALSE);                      // bulk load: no redraw until the end
        list.InitStorage(int(items.size()), UINT(items.size() * 64));
        for (const std::string& item : items) list.AddString(wide(item));
        list.SetRedraw(TRUE);
    }

    // Selects the customer's item and fills the form from its record.
    void fill(const Customer& c)
    {
        list.SetCurSel(int(c.id - 1));
        id_label.SetWindowText(wide(std::to_string(c.id)));
        name.SetWindowText(wide(c.v.name));
        email.SetWindowText(wide(c.v.email));
        phone.SetWindowText(wide(c.v.phone));
        credit.SetWindowText(wide(c.v.credit_limit));
        active.SetCheck(c.v.active ? BST_CHECKED : BST_UNCHECKED);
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
                active.SetCheck(*on ? BST_CHECKED : BST_UNCHECKED);
                continue;
            }
            const std::string* s = m.value.as<std::string>();
            if (!s) throw std::runtime_error("edit value is not a string");
            if (m.key == "name") name.SetWindowText(wide(*s));
            else if (m.key == "email") email.SetWindowText(wide(*s));
            else if (m.key == "phone") phone.SetWindowText(wide(*s));
            else if (m.key == "credit_limit") credit.SetWindowText(wide(*s));
            else if (m.key == "notes") set_notes(*s);
            else throw std::runtime_error("unknown edit field " + m.key);
        }
    }

    // The six values as the widgets hold them ("\r\n" in the notes becomes "\n" again).
    Values read() const
    {
        Values v{text(name), text(email), text(phone), text(credit), text(notes), active.GetCheck() == BST_CHECKED};
        std::string lf;
        for (std::size_t i = 0; i < v.notes.size(); ++i)
            if (!(v.notes[i] == '\r' && i + 1 < v.notes.size() && v.notes[i + 1] == '\n')) lf += v.notes[i];
        v.notes = std::move(lf);
        return v;
    }

    // A list box has no "set item text": delete the item and insert the new text at its index.
    void set_item(std::int64_t id, const std::string& item)
    {
        list.DeleteString(UINT(id - 1));
        list.InsertString(int(id - 1), wide(item));
        list.SetCurSel(int(id - 1));
    }

    std::string item(std::int64_t row) const
    {
        CString s;
        list.GetText(int(row), s);
        return utf8(s);
    }

    static std::string text(const CWnd& wnd)
    {
        CString s;
        wnd.GetWindowText(s);
        return utf8(s);
    }

    static CString wide(std::string_view s) { return CString(CA2W(std::string(s).c_str(), CP_UTF8)); }
    static std::string utf8(const CString& s) { return std::string(CW2A(s, CP_UTF8)); }

protected:
    BOOL PreCreateWindow(CREATESTRUCT& cs) override
    {
        if (!CFrameWnd::PreCreateWindow(cs)) return FALSE;
        cs.dwExStyle &= ~WS_EX_CLIENTEDGE;          // CFrameWnd adds it for views; there is no view
        return TRUE;
    }

    afx_msg int OnCreate(LPCREATESTRUCT cs)
    {
        if (CFrameWnd::OnCreate(cs) == -1) return -1;
        CFont* font = CFont::FromHandle(static_cast<HFONT>(::GetStockObject(DEFAULT_GUI_FONT)));
        auto edit = [&](CEdit& e, DWORD style, CRect r) {
            return e.CreateEx(WS_EX_CLIENTEDGE, L"EDIT", L"", style | WS_CHILD | WS_VISIBLE | WS_TABSTOP, r, this, 0) != FALSE;
        };
        bool ok = list.CreateEx(WS_EX_CLIENTEDGE, L"LISTBOX", L"", WS_CHILD | WS_VISIBLE | WS_VSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT,
                                CRect(10, 10, 310, 590), this, kListId) != FALSE;
        const wchar_t* captions[] = {L"Id", L"Name", L"Email", L"Phone", L"Credit limit", L"Notes"};
        for (int i = 0; i < 6; ++i) {
            auto* caption = new CStatic;            // owned by the frame's lifetime; freed with the window (see PostNcDestroy)
            ok = ok && caption->Create(captions[i], WS_CHILD | WS_VISIBLE, CRect(330, 14 + i * 36, 430, 34 + i * 36), this);
            caption->SetFont(font, FALSE);
            captions_.push_back(caption);
        }
        ok = ok && id_label.Create(L"", WS_CHILD | WS_VISIBLE, CRect(440, 14, 640, 34), this);
        ok = ok && edit(name, ES_AUTOHSCROLL, CRect(440, 46, 780, 70));
        ok = ok && edit(email, ES_AUTOHSCROLL, CRect(440, 82, 780, 106));
        ok = ok && edit(phone, ES_AUTOHSCROLL, CRect(440, 118, 780, 142));
        ok = ok && edit(credit, ES_AUTOHSCROLL, CRect(440, 154, 780, 178));
        ok = ok && edit(notes, WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, CRect(440, 190, 780, 390));
        ok = ok && active.Create(L"Active", WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_AUTOCHECKBOX, CRect(440, 400, 640, 424), this, kActiveId);
        ok = ok && save.Create(L"Save", WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_PUSHBUTTON, CRect(440, 440, 540, 472), this, kSaveId);
        if (!ok) return -1;
        for (CWnd* w : std::initializer_list<CWnd*>{&list, &id_label, &name, &email, &phone, &credit, &notes, &active, &save})
            w->SetFont(font, FALSE);
        return 0;
    }

    afx_msg void OnSave()
    {
        if (on_save) on_save();
    }

    // BENCH_HOLD_MS (screenshots only): the hold timer has fired; close as usual.
    afx_msg void OnTimer(UINT_PTR id)
    {
        if (id != kHoldTimer) return CFrameWnd::OnTimer(id);
        KillTimer(id);
        DestroyWindow();
    }

    void PostNcDestroy() override
    {
        for (CStatic* c : captions_) delete c;
        CFrameWnd::PostNcDestroy();                 // deletes this
    }

    DECLARE_MESSAGE_MAP()

private:
    void set_notes(std::string_view s)              // the multi-line edit wants "\r\n"
    {
        std::string crlf;
        for (char c : s) crlf += c == '\n' ? std::string_view("\r\n") : std::string_view(&c, 1);
        notes.SetWindowText(wide(crlf));
    }

    std::vector<CStatic*> captions_;
};

BEGIN_MESSAGE_MAP(CustomersFrame, CFrameWnd)
    ON_WM_CREATE()
    ON_WM_TIMER()
    ON_BN_CLICKED(kSaveId, &CustomersFrame::OnSave)
END_MESSAGE_MAP()

// Starts and stops Winsock for the raw-socket requests.
struct Sockets {
    Sockets()
    {
        WSADATA wsa;
        if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) throw std::runtime_error("WSAStartup failed");
    }
    ~Sockets() { WSACleanup(); }
};

// ------------------------------------------------------------------ the scenario

class BenchApp : public CWinApp {
public:
    BOOL InitInstance() override
    {
        CWinApp::InitInstance();
        try {
            run();
        } catch (const std::exception& e) {
            std::cerr << "biz-desktop: " << e.what() << '\n';
            status_ = 1;
            if (m_pMainWnd) m_pMainWnd->DestroyWindow();
            return FALSE;                           // MFC exits through ExitInstance
        }
        return TRUE;
    }

    int ExitInstance() override
    {
        sockets_.reset();
        api_.reset();
        const int code = CWinApp::ExitInstance();
        return status_ != 0 ? status_ : code;
    }

private:
    int status_ = 0;
    std::optional<Sockets> sockets_;
    std::optional<ApiClient> api_;

    void run()
    {
        const int argc = __argc;
        wchar_t** argv = __wargv;
        if (argc < 3) throw std::runtime_error("usage: biz-desktop port edits.json");
        const auto port = static_cast<unsigned short>(_wtoi(argv[1]));
        const Value edits = Parser(read_file(std::string(CW2A(argv[2])).c_str())).parse_document();
        const Value *ea = edits["a"], *eb = edits["b"];
        const auto a = ea ? as_int((*ea)["id"]) : std::nullopt, b = eb ? as_int((*eb)["id"]) : std::nullopt;
        if (!a || !b || !(*ea)["invalid"] || !(*ea)["valid"] || !(*eb)["valid"]) throw std::runtime_error("bad edits file");
        sockets_.emplace();
        ApiClient& api = api_.emplace(port);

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

        // 2. The window, shown and painted.
        const CString wnd_class = AfxRegisterWndClass(0, ::LoadCursor(nullptr, IDC_ARROW),
                                                      reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1));
        CRect rect(0, 0, 800, 600);                 // inner size -> outer size
        ::AdjustWindowRectEx(&rect, WS_OVERLAPPEDWINDOW, FALSE, 0);
        rect.MoveToXY(0, 0);
        auto* form = new CustomersFrame;            // deletes itself in PostNcDestroy
        if (!form->Create(wnd_class, L"Customers", WS_OVERLAPPEDWINDOW, rect)) throw std::runtime_error("CFrameWnd::Create failed");
        m_pMainWnd = form;
        form->CenterWindow();
        form->fill_list(items);
        form->on_save = [form, &api] {              // the Save button: save the selected customer with WinHTTP
            const int row = form->list.GetCurSel();
            const Values v = form->read();
            if (row < 0 || !validate(v).empty()) return;
            const std::string body = put_body(row + 1, v);
            api.request(kPut, "/customers/" + std::to_string(row + 1), &body);
        };
        form->ShowWindow(SW_SHOWNORMAL);
        form->UpdateWindow();                       // WM_PAINT of the frame, synchronously
        pump();                                     // WM_PAINT of the children

        // 3. Customer A over the HTTP client API: the invalid edit must fail, the valid one is saved.
        form->fill(customers[std::size_t(*a - 1)]);
        form->apply(*(*ea)["invalid"]);
        const std::string a_errors = validate(form->read());
        if (a_errors.empty()) throw std::runtime_error("customer A: the invalid edit passed validation");
        form->apply(*(*ea)["valid"]);
        Values v = form->read();
        if (!validate(v).empty()) throw std::runtime_error("customer A: the valid edit was rejected");
        const std::string a_body = put_body(*a, v);
        const int a_status = api.request(kPut, "/customers/" + std::to_string(*a), &a_body).status;
        form->set_item(*a, std::to_string(*a) + " " + v.name);

        // 4. Customer B over hand-written HTTP/1.1 on raw sockets.
        const std::string b_path = "/customers/" + std::to_string(*b);
        form->list.SetCurSel(int(*b - 1));
        const HttpResult b_record = raw_request(port, "GET", b_path, nullptr);
        if (b_record.status != 200) throw std::runtime_error("GET customer B failed");
        form->fill(read_customer(Parser(b_record.body).parse_document()));
        form->apply(*(*eb)["valid"]);
        v = form->read();
        if (!validate(v).empty()) throw std::runtime_error("customer B: the valid edit was rejected");
        const std::string b_body = put_body(*b, v);
        const int b_status = raw_request(port, "PUT", b_path, &b_body).status;
        form->set_item(*b, std::to_string(*b) + " " + v.name);
        pump();

        // 5. Read everything back from the widgets.
        v = form->read();
        print_escaped("window", CustomersFrame::text(*form));
        std::cout << "customers=" << form->list.GetCount() << "\na.id=" << *a << "\na.errors=" << a_errors
                  << "\na.status=" << a_status << "\nb.id=" << *b << "\nb.status=" << b_status << '\n';
        print_escaped("list.a", form->item(*a - 1));
        print_escaped("list.b", form->item(*b - 1));
        print_escaped("form.id", CustomersFrame::text(form->id_label));
        print_escaped("form.name", v.name);
        print_escaped("form.email", v.email);
        print_escaped("form.phone", v.phone);
        print_escaped("form.credit_limit", v.credit_limit);
        std::cout << "form.active=" << (v.active ? "true" : "false") << '\n';
        print_escaped("form.notes", v.notes);
        std::cout.flush();

        // 6. Close: DestroyWindow posts WM_QUIT, so Run() returns at once; with BENCH_HOLD_MS
        // (screenshots only) the frame's timer closes it after that long instead.
        if (const long ms = hold_ms(); ms > 0) {
            form->SetTimer(kHoldTimer, static_cast<UINT>(ms), nullptr);
            return;
        }
        form->DestroyWindow();
    }

    static void pump()                              // handles every queued message
    {
        MSG msg;
        while (::PeekMessage(&msg, nullptr, 0, 0, PM_NOREMOVE))
            if (!AfxPumpMessage()) break;
    }
};

BenchApp the_app;                                   // MFC's one global application object

}  // namespace
