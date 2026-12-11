// Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//
// The C++ standard library has no networking, so the sockets come from the operating system, as in
// the http task: Winsock 2 on Windows (ws2_32), BSD sockets on Linux and macOS. Everything else is
// standard C++: std::thread, std::mutex, std::condition_variable, std::shared_ptr.
//
// Design: the classic thread-per-connection server. Each client has a reader thread that splits
// what arrives into lines and runs the commands, and a writer thread that drains the client's
// outbox (a std::string guarded by the client's mutex, so it is unbounded: a slow reader never
// loses a message and never blocks a sender). A MSG line is formatted once and appended to every
// member's outbox under the room's mutex, so each receiver sees each sender's messages in the
// order they were sent, exactly once; JOIN adds the client and queues its OK under that same lock,
// so no message can arrive before the OK and every message queued after it is delivered.
// The writer sends everything queued in one send() call, which batches the fan-out.
//
// Both threads are detached and hold a std::shared_ptr to their Client; the socket is closed by
// ~Client once neither needs it, so no thread can ever use a closed (or reused) socket handle.
// QUIT queues BYE; once the writer has sent it, it shuts the connection down. SHUTDOWN waits for
// its own BYE to go out, then shuts down every connection (which ends every blocked recv), wakes
// the accept loop with a connection to itself, waits until all threads have finished and returns 0.
#include <atomic>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <vector>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
using socket_t = SOCKET;
constexpr int SHUT_BOTH = SD_BOTH;
constexpr int SEND_FLAGS = 0;
inline void close_socket(socket_t s) { closesocket(s); }
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <signal.h>
#  include <sys/socket.h>
#  include <unistd.h>
using socket_t = int;
constexpr socket_t INVALID_SOCKET = -1;
constexpr int SHUT_BOTH = SHUT_RDWR;
#  ifdef MSG_NOSIGNAL
constexpr int SEND_FLAGS = MSG_NOSIGNAL;               // Linux: no SIGPIPE on a closed peer
#  else
constexpr int SEND_FLAGS = 0;                          // macOS: SIGPIPE is ignored in main
#  endif
inline void close_socket(socket_t s) { close(s); }
#endif

namespace {

struct Room;

struct Client {
    explicit Client(socket_t s) : sock(s) {}
    ~Client() { close_socket(sock); }
    Client(const Client&) = delete;
    Client& operator=(const Client&) = delete;

    const socket_t sock;
    std::mutex m;                    // guards out, closing, writer_done
    std::condition_variable cv;
    std::string out;                 // queued, not yet sent
    bool closing = false;            // no more output after out: shut down once it is sent
    bool writer_done = false;
    Room* room = nullptr;            // used by the reader thread only
    std::string name;

    void queue(std::string_view text)
    {
        {
            std::lock_guard lock(m);
            out.append(text);
        }
        cv.notify_one();
    }

    void finish()                    // the reader is done: send what is queued, then shut down
    {
        {
            std::lock_guard lock(m);
            closing = true;
        }
        cv.notify_one();
    }
};

struct Room {
    explicit Room(std::string n) : name(std::move(n)) {}
    const std::string name;
    std::mutex m;                    // guards members and the order of queued messages
    std::vector<std::shared_ptr<Client>> members;
};

std::mutex g_mutex;                  // guards rooms, clients, threads
std::condition_variable g_cv;        // signalled when a thread ends
std::unordered_map<std::string, std::unique_ptr<Room>> rooms;
std::vector<std::weak_ptr<Client>> clients;
int threads = 0;                     // reader and writer threads still running
std::atomic<bool> stopping{false};
unsigned short port = 0;

void thread_ended()
{
    {
        std::lock_guard lock(g_mutex);
        --threads;
    }
    g_cv.notify_all();
}

// Sends everything queued, then shuts the connection down. Write errors only discard the output.
void writer(std::shared_ptr<Client> c)
{
    std::string batch;
    bool alive = true;
    for (;;) {
        {
            std::unique_lock lock(c->m);
            c->cv.wait(lock, [&] { return !c->out.empty() || c->closing; });
            if (c->out.empty()) break;                         // closing and everything sent
            batch.swap(c->out);
            c->out.clear();
        }
        for (std::size_t sent = 0; alive && sent < batch.size();) {
            const int n = send(c->sock, batch.data() + sent, int(batch.size() - sent), SEND_FLAGS);
            if (n <= 0) alive = false;                         // gone away: ignore further writes
            else sent += std::size_t(n);
        }
    }
    shutdown(c->sock, SHUT_BOTH);
    {
        std::lock_guard lock(c->m);
        c->writer_done = true;
    }
    c->cv.notify_all();
    thread_ended();
}

// 1..32 characters of A-Z a-z 0-9 _ -
bool valid_name(std::string_view s)
{
    if (s.empty() || s.size() > 32) return false;
    for (char ch : s)
        if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '_' || ch == '-'))
            return false;
    return true;
}

void leave_room(const std::shared_ptr<Client>& c)
{
    if (!c->room) return;
    std::lock_guard lock(c->room->m);
    auto& v = c->room->members;
    for (auto& member : v)
        if (member == c) {
            member = std::move(v.back());                     // the order of members does not matter
            v.pop_back();
            break;
        }
    c->room = nullptr;
}

// SHUTDOWN: after this client's BYE has gone out, end every connection and the accept loop.
void shutdown_server(const std::shared_ptr<Client>& self)
{
    self->finish();
    {
        std::unique_lock lock(self->m);
        self->cv.wait(lock, [&] { return self->writer_done; });
    }
    stopping = true;
    {
        std::lock_guard lock(g_mutex);
        for (auto& weak : clients)
            if (auto c = weak.lock()) shutdown(c->sock, SHUT_BOTH);   // ends a blocked recv
    }
    socket_t wake = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);       // ends the blocked accept
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    connect(wake, reinterpret_cast<sockaddr*>(&addr), sizeof addr);
    close_socket(wake);
}

enum class Next { Continue, Close, Shutdown };

// Runs one line (without its line end).
Next command(const std::shared_ptr<Client>& c, std::string_view line)
{
    if (line.substr(0, 4) == "MSG " && c->room) {
        std::string msg;
        msg.reserve(c->room->name.size() + c->name.size() + line.size());
        msg.append(c->room->name).append(" ").append(c->name).append(": ").append(line.substr(4)).append("\n");
        std::lock_guard lock(c->room->m);
        for (const auto& member : c->room->members) member->queue(msg);
        return Next::Continue;
    }
    if (line.substr(0, 5) == "JOIN " && !c->room) {
        const std::string_view args = line.substr(5);
        const std::size_t sp = args.find(' ');
        if (sp == std::string_view::npos || !valid_name(args.substr(0, sp)) || !valid_name(args.substr(sp + 1))) {
            c->queue("ERR\n");
            return Next::Continue;
        }
        Room* room;
        {
            std::lock_guard lock(g_mutex);
            auto& slot = rooms[std::string(args.substr(0, sp))];
            if (!slot) slot = std::make_unique<Room>(std::string(args.substr(0, sp)));
            room = slot.get();
        }
        c->name = args.substr(sp + 1);
        c->room = room;
        std::lock_guard lock(room->m);
        room->members.push_back(c);
        c->queue("OK\n");
        return Next::Continue;
    }
    if (line == "QUIT") {
        leave_room(c);
        c->queue("BYE\n");
        return Next::Close;
    }
    if (line == "SHUTDOWN") {
        c->queue("BYE\n");
        return Next::Shutdown;
    }
    c->queue("ERR\n");
    return Next::Continue;
}

// Reads lines (ending in "\n" or "\r\n", in any segmentation) and runs them until QUIT, SHUTDOWN
// or the end of the connection.
void reader(std::shared_ptr<Client> c)
{
    std::string in;
    char buf[16384];
    Next next = Next::Continue;
    while (next == Next::Continue) {
        const int n = recv(c->sock, buf, sizeof buf, 0);
        if (n <= 0) break;                                      // disconnected (or shut down)
        in.append(buf, std::size_t(n));
        std::size_t start = 0;
        for (std::size_t nl; next == Next::Continue && (nl = in.find('\n', start)) != std::string::npos; start = nl + 1) {
            std::string_view line(in.data() + start, nl - start);
            if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
            next = command(c, line);
        }
        in.erase(0, start);
    }
    leave_room(c);
    if (next == Next::Shutdown) shutdown_server(c);
    else c->finish();
    thread_ended();
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: chat-server port\n";
        return 2;
    }
#ifdef _WIN32
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        std::cerr << "chat-server: WSAStartup failed\n";
        return 1;
    }
#else
    signal(SIGPIPE, SIG_IGN);
#endif
    port = static_cast<unsigned short>(std::atoi(argv[1]));
    const socket_t listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (listener == INVALID_SOCKET || bind(listener, reinterpret_cast<sockaddr*>(&addr), sizeof addr) != 0 ||
        listen(listener, 512) != 0) {
        std::cerr << "chat-server: cannot listen on port " << port << '\n';
        return 1;
    }

    for (;;) {
        const socket_t s = accept(listener, nullptr, nullptr);
        if (stopping) {
            if (s != INVALID_SOCKET) close_socket(s);
            break;
        }
        if (s == INVALID_SOCKET) continue;
        auto c = std::make_shared<Client>(s);
        {
            std::lock_guard lock(g_mutex);
            clients.push_back(c);
            threads += 2;
        }
        std::thread(reader, c).detach();
        std::thread(writer, c).detach();
    }

    // SHUTDOWN: every connection has been shut down; wait for the threads to finish.
    {
        std::unique_lock lock(g_mutex);
        g_cv.wait(lock, [] { return threads == 0; });
    }
    close_socket(listener);
#ifdef _WIN32
    WSACleanup();
#endif
    return 0;
}