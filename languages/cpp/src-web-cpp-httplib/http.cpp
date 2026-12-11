// Task: http - minimal HTTP/1.1 server.
//
// Third-party variant: cpp-httplib 0.70.0 (MIT, header-only). httplib::Server parses the requests,
// routes the three paths, decodes the query string (req.get_param_value), writes the status line
// and headers (Content-Length included) and closes the connection after each response, since the
// driver sends "Connection: close". Handlers run on httplib's default thread pool; nothing is
// shared between them. Unrouted paths get httplib's 404, whose body the error handler sets to
// "Not Found". /shutdown answers "bye" and calls Server::stop(), so listen() returns and the
// process exits with code 0.
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <string>

#include "httplib.h"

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

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: http port\n";
        return 1;
    }
    httplib::Server svr;
    svr.Get("/", [](const httplib::Request&, httplib::Response& res) { res.set_content("Hello, World!", "text/plain"); });
    svr.Get("/json", [](const httplib::Request& req, httplib::Response& res) {
        const long n = req.has_param("n") ? std::strtol(req.get_param_value("n").c_str(), nullptr, 10) : 0;
        res.set_content(json_body(n > 0 ? n : 0), "application/json");
    });
    svr.Get("/shutdown", [&](const httplib::Request&, httplib::Response& res) {
        res.set_content("bye", "text/plain");
        svr.stop();                                     // listen() returns once this response is sent
    });
    svr.set_error_handler([](const httplib::Request&, httplib::Response& res) {
        if (res.body.empty()) res.set_content("Not Found", "text/plain");
        return httplib::Server::HandlerResponse::Handled;
    });
    if (!svr.listen("127.0.0.1", std::atoi(argv[1]))) {
        std::cerr << "cannot listen on 127.0.0.1:" << argv[1] << '\n';
        return 1;
    }
    return 0;
}
