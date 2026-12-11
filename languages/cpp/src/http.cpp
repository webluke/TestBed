// Task: http - minimal HTTP/1.1 server on raw TCP sockets.
//
// The C++ standard library has no networking (the Networking TS never made it into the
// standard), so this uses the operating system's socket API instead - not the C++ standard
// library: Winsock2 on Windows (linked with ws2_32) and BSD/POSIX sockets on Linux and macOS.
// A small RAII Socket class closes every handle automatically and hides the platform details.
//
// Design: one thread, one blocking accept() loop. For each connection: read until the end of
// the request headers ("\r\n\r\n"), route on the request-line path, send headers + body with a
// single send() (so Nagle's algorithm cannot delay a second small packet), then close.
// Connections that send nothing (the harness's readiness probe) are simply closed.
// /shutdown answers "bye" and ends the loop, so the process exits with code 0.
#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <string>
#include <string_view>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  ifndef NOMINMAX                   // keep <windows.h> from defining min/max macros
#    define NOMINMAX
#  endif
#  include <winsock2.h>
#  include <ws2tcpip.h>
using native_socket = SOCKET;
constexpr native_socket invalid_socket = INVALID_SOCKET;
#else
#  include <arpa/inet.h>
#  include <csignal>
#  include <netinet/in.h>
#  include <sys/socket.h>
#  include <sys/time.h>
#  include <unistd.h>
using native_socket = int;
constexpr native_socket invalid_socket = -1;
#endif

// Owns one socket handle; closes it in the destructor. Move-only.
class Socket {
public:
    explicit Socket(native_socket s = invalid_socket) : s_(s) {}
    Socket(Socket&& o) noexcept : s_(o.s_) { o.s_ = invalid_socket; }
    Socket(const Socket&) = delete;
    Socket& operator=(const Socket&) = delete;
    ~Socket()
    {
        if (s_ == invalid_socket) return;
#ifdef _WIN32
        shutdown(s_, SD_SEND);      // send FIN after any pending response data
        closesocket(s_);
#else
        shutdown(s_, SHUT_WR);
        close(s_);
#endif
    }
    native_socket get() const { return s_; }
    explicit operator bool() const { return s_ != invalid_socket; }

    void set_receive_timeout(int seconds)
    {
#ifdef _WIN32
        DWORD ms = static_cast<DWORD>(seconds) * 1000;
        setsockopt(s_, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&ms), sizeof ms);
#else
        timeval tv{seconds, 0};
        setsockopt(s_, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
#endif
    }

    void send_all(std::string_view data)
    {
        while (!data.empty()) {
            const int n = ::send(s_, data.data(), static_cast<int>(data.size()), 0);
            if (n <= 0) return;
            data.remove_prefix(static_cast<std::size_t>(n));
        }
    }

private:
    native_socket s_;
};

// {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]}
static std::string json_body(long k)
{
    std::int64_t sum = 0;
    for (long i = 0; i < k; ++i) sum += static_cast<std::int64_t>(i) * i;
    std::string body = "{\"n\":" + std::to_string(k) + ",\"sum\":" + std::to_string(sum) + ",\"items\":[";
    body.reserve(body.size() + static_cast<std::size_t>(k) * 24 + 2);
    for (long i = 0; i < k; ++i) {
        if (i) body += ',';
        body += "{\"id\":" + std::to_string(i) + ",\"sq\":" + std::to_string(static_cast<std::int64_t>(i) * i) + '}';
    }
    body += "]}";
    return body;
}

// Value of parameter "n" in a query string such as "n=10&x=y"; 0 if absent.
static long query_n(std::string_view query)
{
    while (!query.empty()) {
        const std::size_t amp = query.find('&');
        const std::string_view param = query.substr(0, amp);
        if (param.starts_with("n=")) return std::strtol(std::string(param.substr(2)).c_str(), nullptr, 10);
        if (amp == std::string_view::npos) break;
        query.remove_prefix(amp + 1);
    }
    return 0;
}

static void respond(Socket& client, int status, std::string_view type, std::string_view body)
{
    std::string msg = "HTTP/1.1 " + std::to_string(status) + (status == 200 ? " OK" : " Not Found") +
                      "\r\nContent-Type: " + std::string(type) +
                      "\r\nContent-Length: " + std::to_string(body.size()) +
                      "\r\nConnection: close\r\n\r\n";
    msg += body;
    client.send_all(msg);
}

// Serves one connection. Returns true when the server should shut down.
static bool handle(Socket& client)
{
    std::string request;
    char buf[4096];
    while (request.find("\r\n\r\n") == std::string::npos && request.size() < 65536) {
        const int n = recv(client.get(), buf, sizeof buf, 0);
        if (n <= 0) break;                          // closed (readiness probe), error or timeout
        request.append(buf, static_cast<std::size_t>(n));
    }

    // Request line: METHOD SP target SP version
    const std::string_view req(request);
    const std::size_t sp1 = req.find(' ');
    if (sp1 == std::string_view::npos) return false;
    const std::size_t sp2 = req.find_first_of(" \r\n", sp1 + 1);
    const std::string_view target = req.substr(sp1 + 1, sp2 == std::string_view::npos ? std::string_view::npos : sp2 - sp1 - 1);
    const std::size_t q = target.find('?');
    const std::string_view path = target.substr(0, q);
    const std::string_view query = q == std::string_view::npos ? std::string_view{} : target.substr(q + 1);

    if (path == "/") {
        respond(client, 200, "text/plain", "Hello, World!");
    } else if (path == "/json") {
        respond(client, 200, "application/json", json_body(std::max(0L, query_n(query))));
    } else if (path == "/shutdown") {
        respond(client, 200, "text/plain", "bye");
        return true;
    } else {
        respond(client, 404, "text/plain", "Not Found");
    }
    return false;
}

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: http port\n";
        return 1;
    }
#ifdef _WIN32
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        std::cerr << "WSAStartup failed\n";
        return 1;
    }
#else
    std::signal(SIGPIPE, SIG_IGN);                  // an early client disconnect must not kill us
#endif
    {
        Socket server(socket(AF_INET, SOCK_STREAM, IPPROTO_TCP));
        if (!server) {
            std::cerr << "socket() failed\n";
            return 1;
        }
#ifndef _WIN32
        int yes = 1;                                // allow an immediate restart on the same port
        setsockopt(server.get(), SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
#endif
        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_port = htons(static_cast<unsigned short>(std::atoi(argv[1])));
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);   // 127.0.0.1
        if (bind(server.get(), reinterpret_cast<sockaddr*>(&addr), sizeof addr) != 0 ||
            listen(server.get(), SOMAXCONN) != 0) {
            std::cerr << "cannot listen on 127.0.0.1:" << argv[1] << '\n';
            return 1;
        }

        for (bool done = false; !done;) {
            Socket client(accept(server.get(), nullptr, nullptr));
            if (!client) continue;
            client.set_receive_timeout(5);          // a silent client must not block the loop forever
            done = handle(client);
        }                                           // each client socket closes here (RAII)
    }
#ifdef _WIN32
    WSACleanup();
#endif
    return 0;
}
