// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
//
// Third-party variant: wxWidgets 3.3.4 (wxWindows Library Licence) - core for the window, net for
// HTTP - the same code on every OS.
//   - The "Customers" window (800x600): a virtual wxListCtrl (one column, as in ui-list) on the
//     left; on the right a two-column wxFlexGridSizer with a wxStaticText for the id, four
//     wxTextCtrls, a multi-line wxTextCtrl for the notes, a wxCheckBox and a Save button. Texts go
//     in with SetValue/SetLabel and come back with GetValue/GetLabel (wxWidgets turns the notes'
//     "\n" into the platform's line breaks and back). A list item is replaced in the list's
//     strings and redrawn with RefreshItem; it is read back through the control (GetItemText).
//     Painted = the first wxEVT_PAINT of the list's row window, then the events ready after it are
//     handled too (on Windows the controls are child windows with paint messages of their own).
//   - Customer A: wxWebRequest, the toolkit's HTTP client (WinHTTP on Windows, NSURLSession on
//     macOS; proxy disabled); each request waits in a nested wxGUIEventLoop for its state event.
//   - Customer B: hand-written HTTP/1.1 over a wxSocketClient (the toolkit's TCP socket, used in
//     blocking mode), one request per connection with "Connection: close".
// JSON: the json task's parser (with integer-preserving numbers), the validation rules and the PUT
// body writer are the standard-library version's code. The save step is what the Save button would
// run, called directly (as a test driver would).
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with the event loop running, then closes as usual.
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

#include <wx/evtloop.h>
#include <wx/listctrl.h>
#include <wx/mstream.h>
#include <wx/socket.h>
#include <wx/stopwatch.h>
#include <wx/webrequest.h>
#include <wx/wx.h>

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

// ------------------------------------------------------------------ HTTP

struct HttpResult {
    int status = 0;
    std::string body;
};

wxString ws(const std::string& s) { return wxString::FromUTF8(s.data(), s.size()); }
std::string str(const wxString& s) { return s.utf8_string(); }

// Customer A: wxWidgets' HTTP client.
class ApiClient {
public:
    explicit ApiClient(unsigned short port) : base_("http://127.0.0.1:" + std::to_string(port))
    {
        session_.SetProxy(wxWebProxy::Disable());
    }

    HttpResult request(const char* method, const std::string& path, const std::string* payload)
    {
        wxEvtHandler handler;
        wxGUIEventLoop loop;
        HttpResult r;
        std::string error;
        handler.Bind(wxEVT_WEBREQUEST_STATE, [&](wxWebRequestEvent& e) {
            switch (e.GetState()) {
            case wxWebRequest::State_Completed:
            case wxWebRequest::State_Failed:
            case wxWebRequest::State_Cancelled:
            case wxWebRequest::State_Unauthorized:
                if (const wxWebResponse& res = e.GetResponse(); res.IsOk()) {
                    r.status = res.GetStatus();
                    if (wxInputStream* in = res.GetStream()) {
                        char buf[16384];
                        while (in->Read(buf, sizeof buf).LastRead() > 0) r.body.append(buf, in->LastRead());
                    }
                }
                error = str(e.GetErrorDescription());
                loop.Exit();
                break;
            default: break;
            }
        });
        wxWebRequest req = session_.CreateRequest(&handler, ws(base_ + path));
        req.SetMethod(method);
        if (payload) req.SetData(ws(*payload), "application/json");
        req.Start();
        loop.Run();
        if (r.status == 0) throw std::runtime_error("wxWebRequest failed: " + error);
        return r;
    }

private:
    std::string base_;
    wxWebSession session_ = wxWebSession::New();
};

constexpr const char* kGet = "GET";
constexpr const char* kPut = "PUT";

// Customer B: one request with "Connection: close" on a new wxSocketClient to 127.0.0.1:port; reads
// the status line, the headers up to the empty line, then Content-Length bytes (or up to the close).
HttpResult raw_request(unsigned short port, std::string_view method, const std::string& path, const std::string* payload)
{
    wxIPV4address addr;
    addr.Hostname("127.0.0.1");
    addr.Service(port);
    wxSocketClient s(wxSOCKET_BLOCK);
    s.SetTimeout(5);
    if (!s.Connect(addr, true)) throw std::runtime_error("cannot connect to the records server");
    std::string req = std::string(method) + " " + path + " HTTP/1.1\r\nHost: 127.0.0.1:" + std::to_string(port) + "\r\n";
    if (payload) req += "Content-Type: application/json\r\nContent-Length: " + std::to_string(payload->size()) + "\r\n";
    req += "Connection: close\r\n\r\n";
    if (payload) req += *payload;
    s.SetFlags(wxSOCKET_BLOCK | wxSOCKET_WAITALL);
    s.Write(req.data(), wxUint32(req.size()));
    if (s.Error() || s.LastCount() != req.size()) throw std::runtime_error("send failed");
    s.SetFlags(wxSOCKET_BLOCK);

    std::string in;
    std::size_t head_end = std::string::npos, content_length = std::string::npos;
    char buf[16384];
    for (;;) {
        s.Read(buf, sizeof buf);
        const std::size_t n = s.LastCount();
        in.append(buf, n);
        if (head_end == std::string::npos && (head_end = in.find("\r\n\r\n")) != std::string::npos) {
            for (std::size_t line = in.find("\r\n") + 2; line < head_end; line = in.find("\r\n", line) + 2) {
                std::string name;
                std::size_t k = line;
                for (; in[k] != ':' && in[k] != '\r'; ++k) name += char(in[k] >= 'A' && in[k] <= 'Z' ? in[k] | 0x20 : in[k]);
                if (in[k] == ':' && name == "content-length") content_length = std::strtoul(in.c_str() + k + 1, nullptr, 10);
            }
        }
        if (n == 0) break;                                      // closed, error or timeout
        if (head_end != std::string::npos && content_length != std::string::npos && in.size() - head_end - 4 >= content_length)
            break;
    }
    HttpResult r;
    if (head_end == std::string::npos || std::sscanf(in.c_str(), "HTTP/%*d.%*d %d", &r.status) != 1)
        throw std::runtime_error("bad HTTP response");
    r.body = in.substr(head_end + 4, content_length);
    return r;
}

// ------------------------------------------------------------------ the window

// A virtual list over the customer items.
class ItemList : public wxListCtrl {
public:
    ItemList(wxWindow* parent, std::vector<wxString> items)
        : wxListCtrl(parent, wxID_ANY, wxDefaultPosition, wxSize(300, -1),
                     wxLC_REPORT | wxLC_VIRTUAL | wxLC_NO_HEADER | wxLC_SINGLE_SEL),
          items_(std::move(items))
    {
        AppendColumn("", wxLIST_FORMAT_LEFT, 280);
        SetItemCount(long(items_.size()));
    }

    void set(long row, const wxString& text)
    {
        items_[std::size_t(row)] = text;
        RefreshItem(row);
    }

protected:
    wxString OnGetItemText(long item, long) const override { return items_[std::size_t(item)]; }

private:
    std::vector<wxString> items_;
};

// The "Customers" window (800x600): the list on the left, the form on the right.
class Form {
public:
    Form(wxGUIEventLoop& loop, const std::vector<std::string>& items) : loop_(loop)
    {
        frame_ = new wxFrame(nullptr, wxID_ANY, "Customers", wxDefaultPosition, wxSize(800, 600));
        auto* panel = new wxPanel(frame_);
        auto* row = new wxBoxSizer(wxHORIZONTAL);
        std::vector<wxString> list;
        list.reserve(items.size());
        for (const std::string& item : items) list.push_back(ws(item));
        list_ = new ItemList(panel, std::move(list));
        row->Add(list_, 0, wxEXPAND | wxALL, 6);

        auto* form = new wxFlexGridSizer(2, 6, 8);
        form->AddGrowableCol(1, 1);
        form->AddGrowableRow(5, 1);
        auto add = [&](const char* label, wxWindow* field) {
            form->Add(new wxStaticText(panel, wxID_ANY, label), 0, wxALIGN_CENTER_VERTICAL);
            form->Add(field, 1, wxEXPAND);
        };
        id_ = new wxStaticText(panel, wxID_ANY, "");
        name_ = new wxTextCtrl(panel, wxID_ANY);
        email_ = new wxTextCtrl(panel, wxID_ANY);
        phone_ = new wxTextCtrl(panel, wxID_ANY);
        credit_ = new wxTextCtrl(panel, wxID_ANY);
        notes_ = new wxTextCtrl(panel, wxID_ANY, "", wxDefaultPosition, wxDefaultSize, wxTE_MULTILINE);
        active_ = new wxCheckBox(panel, wxID_ANY, "Active");
        add("Id", id_);
        add("Name", name_);
        add("Email", email_);
        add("Phone", phone_);
        add("Credit limit", credit_);
        add("Notes", notes_);
        add("", active_);
        add("", new wxButton(panel, wxID_ANY, "Save"));
        row->Add(form, 1, wxEXPAND | wxALL, 6);
        panel->SetSizer(row);

        list_->GetMainWindowOfCompositeControl()->Bind(wxEVT_PAINT, [this](wxPaintEvent& e) { painted_ = true; e.Skip(); });
        frame_->Show();
        while (!painted_) loop_.Dispatch();
        refresh();
    }

    ~Form() { frame_->Destroy(); }

    Form(const Form&) = delete;
    Form& operator=(const Form&) = delete;

    void select(std::int64_t row)
    {
        list_->SetItemState(long(row), wxLIST_STATE_SELECTED | wxLIST_STATE_FOCUSED, wxLIST_STATE_SELECTED | wxLIST_STATE_FOCUSED);
        list_->EnsureVisible(long(row));
    }

    // Selects the customer's item and fills the form from its record.
    void fill(const Customer& c)
    {
        select(c.id - 1);
        id_->SetLabel(std::to_string(c.id));
        name_->SetValue(ws(c.v.name));
        email_->SetValue(ws(c.v.email));
        phone_->SetValue(ws(c.v.phone));
        credit_->SetValue(ws(c.v.credit_limit));
        active_->SetValue(c.v.active);
        notes_->SetValue(ws(c.v.notes));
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
                active_->SetValue(*on);
                continue;
            }
            const std::string* s = m.value.as<std::string>();
            if (!s) throw std::runtime_error("edit value is not a string");
            if (m.key == "name") name_->SetValue(ws(*s));
            else if (m.key == "email") email_->SetValue(ws(*s));
            else if (m.key == "phone") phone_->SetValue(ws(*s));
            else if (m.key == "credit_limit") credit_->SetValue(ws(*s));
            else if (m.key == "notes") notes_->SetValue(ws(*s));
            else throw std::runtime_error("unknown edit field " + m.key);
        }
    }

    // The six values as the widgets hold them.
    Values read() const
    {
        return {str(name_->GetValue()), str(email_->GetValue()), str(phone_->GetValue()), str(credit_->GetValue()),
                str(notes_->GetValue()), active_->GetValue()};
    }

    void set_item(std::int64_t id, const std::string& text)
    {
        list_->set(long(id - 1), ws(text));
        select(id - 1);
    }

    std::string item(std::int64_t row) const { return str(list_->GetItemText(long(row))); }
    long count() const { return list_->GetItemCount(); }
    std::string title() const { return str(frame_->GetTitle()); }
    std::string id_text() const { return str(id_->GetLabel()); }

    void refresh() const
    {
        while (loop_.DispatchTimeout(0) > 0) { }     // what is ready now
    }

    void hold(long ms) const
    {
        const wxStopWatch clock;
        while (clock.Time() < ms) loop_.DispatchTimeout(50);
    }

private:
    wxGUIEventLoop& loop_;
    wxFrame* frame_ = nullptr;
    ItemList* list_ = nullptr;
    wxStaticText* id_ = nullptr;
    wxTextCtrl *name_ = nullptr, *email_ = nullptr, *phone_ = nullptr, *credit_ = nullptr, *notes_ = nullptr;
    wxCheckBox* active_ = nullptr;
    bool painted_ = false;
};

// BENCH_HOLD_MS in milliseconds; 0 when unset or empty.
long hold_ms()
{
    const char* s = std::getenv("BENCH_HOLD_MS");
    return s && *s ? std::strtol(s, nullptr, 10) : 0;
}

char** g_argv = nullptr;

}  // namespace

// ------------------------------------------------------------------ the scenario

namespace {

int run()
{
    char** argv = g_argv;
    try {
        wxGUIEventLoop loop;
        wxEventLoopActivator activate(&loop);
        const auto port = static_cast<unsigned short>(std::atoi(argv[1]));
        const Value edits = Parser(read_file(argv[2])).parse_document();
        const Value *ea = edits["a"], *eb = edits["b"];
        const auto a = ea ? as_int((*ea)["id"]) : std::nullopt, b = eb ? as_int((*eb)["id"]) : std::nullopt;
        if (!a || !b || !(*ea)["invalid"] || !(*ea)["valid"] || !(*eb)["valid"]) throw std::runtime_error("bad edits file");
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
        Form form(loop, items);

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

// wxApp's own main loop runs (on macOS it also finishes launching the Cocoa application); the task
// runs once from it, driving its own nested wxGUIEventLoop, and its result ends the main loop.
class App : public wxApp {
public:
    bool OnInit() override                    // the task's arguments are not wx options
    {
        CallAfter([this] { GetMainLoop()->Exit(run()); });
        return true;
    }
};

}  // namespace

wxIMPLEMENT_APP_NO_MAIN(App);

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: biz-desktop port edits.json\n";
        return 2;
    }
    g_argv = argv;
    int wx_argc = 1;
    return wxEntry(wx_argc, argv);
}
