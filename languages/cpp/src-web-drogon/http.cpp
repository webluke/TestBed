// Task: http - minimal HTTP/1.1 server.
//
// Third-party variant: Drogon 1.9.14 (MIT; with trantor 1.5.29 and jsoncpp 1.9.8, all static).
// Drogon parses the requests, routes the three paths (registerHandler with the Get constraint),
// decodes the query string (req->getParameter), writes the status line and headers
// (Content-Length included) and closes the connection after each response, since the driver sends
// "Connection: close". It runs one event loop per I/O thread (setThreadNum(0): one per CPU);
// nothing is shared between the handlers. Drogon routes paths case-insensitively, answers HEAD
// with the GET handler and falls back to serving files from the working directory, so the setup
// below narrows it to the contract: a pre-routing advice answers HEAD, a trailing "/" and
// upper-case letters with 404, no file type may be served (setFileTypes({})), and the default
// handler and the custom error handler (405 for another method, 403 from the file router) answer
// the spec's 404. /shutdown answers "bye" and calls app().quit(), so run() returns and the
// process exits with code 0.
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <string>

#include <drogon/drogon.h>

using namespace drogon;
using Callback = std::function<void(const HttpResponsePtr&)>;

namespace {

HttpResponsePtr text(HttpStatusCode code, const std::string& body)
{
    auto res = HttpResponse::newHttpResponse(code, CT_CUSTOM);
    res->setContentTypeString("text/plain");
    res->setBody(body);
    return res;
}

HttpResponsePtr not_found()
{
    return text(k404NotFound, "Not Found");
}

// {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]}
std::string json_body(long k)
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

// Exact paths only: no HEAD, no trailing "/", no upper-case letters (Drogon matches paths
// case-insensitively; every path of the contract is lower-case).
bool exact(const HttpRequestPtr& req)
{
    const std::string& p = req->path();
    if (req->isHead() || (p.size() > 1 && p.back() == '/')) return false;
    for (char c : p)
        if (c >= 'A' && c <= 'Z') return false;
    return true;
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: http port\n";
        return 1;
    }
    app().registerHandler("/", [](const HttpRequestPtr&, Callback&& cb) { cb(text(k200OK, "Hello, World!")); }, {Get});
    app().registerHandler("/json", [](const HttpRequestPtr& req, Callback&& cb) {
        const std::string n = req->getParameter("n");
        const long k = n.empty() ? 0 : std::strtol(n.c_str(), nullptr, 10);
        auto res = HttpResponse::newHttpResponse(k200OK, CT_CUSTOM);
        res->setContentTypeString("application/json");
        res->setBody(json_body(k > 0 ? k : 0));
        cb(res);
    }, {Get});
    app().registerHandler("/shutdown", [](const HttpRequestPtr&, Callback&& cb) {
        cb(text(k200OK, "bye"));                        // written to the socket here, in the I/O thread
        app().quit();
    }, {Get});
    app().registerPreRoutingAdvice([](const HttpRequestPtr& req, AdviceCallback&& stop, AdviceChainCallback&& next) {
        exact(req) ? next() : stop(not_found());
    });
    app().setFileTypes({});
    app().setDefaultHandler([](const HttpRequestPtr&, Callback&& cb) { cb(not_found()); });
    app().setCustomErrorHandler([](HttpStatusCode code, const HttpRequestPtr&) {
        return code == k403Forbidden || code == k404NotFound || code == k405MethodNotAllowed ? not_found() : text(code, "");
    });
    app().setLogLevel(trantor::Logger::kWarn).setThreadNum(0).addListener("127.0.0.1", std::atoi(argv[1])).run();
    return 0;
}
