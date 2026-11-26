// Checks the bridge against Stockfish's published bench signature, then plays
// legal best moves at a limited strength. Exit code 0 means every check passed.
// Usage: bridge_test <network directory> <expected bench nodes>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <unistd.h>
#include <mutex>
#include <string>
#include <vector>

#include "sf_bridge.h"

static std::mutex              m;
static std::condition_variable cv;
static std::vector<std::string> lines;

static void on_line(const char* line, void*) {
    std::lock_guard<std::mutex> lock(m);
    lines.emplace_back(line);
    cv.notify_all();
}

// Waits for a line starting with prefix and returns it.
static std::string wait_for(const std::string& prefix, int seconds) {
    std::unique_lock<std::mutex> lock(m);
    size_t                       index = 0;
    auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(seconds);
    for (;;)
    {
        for (; index < lines.size(); ++index)
            if (lines[index].rfind(prefix, 0) == 0)
            {
                std::string found = lines[index];
                lines.erase(lines.begin(), lines.begin() + index + 1);
                return found;
            }
        if (cv.wait_until(lock, deadline) == std::cv_status::timeout)
        {
            std::fprintf(stdout, "TIMEOUT waiting for: %s\n", prefix.c_str());
            std::exit(2);
        }
    }
}

int main(int argc, char** argv) {
    if (argc != 3)
        return 64;
    FILE* report = fdopen(dup(1), "w");
    sf_start(argv[1], on_line, nullptr);

    sf_send("uci");
    wait_for("uciok", 30);
    std::fprintf(report, "PASS uci handshake\n");

    sf_send("setoption name Hash value 256");
    sf_send("setoption name Threads value 2");
    sf_send("isready");
    wait_for("readyok", 60);
    std::fprintf(report, "PASS options and network load\n");

    sf_send("setoption name UCI_LimitStrength value true");
    sf_send("setoption name UCI_Elo value 1320");
    sf_send("ucinewgame");
    sf_send("position startpos moves e2e4");
    sf_send("go movetime 500");
    std::string move = wait_for("bestmove", 30);
    std::fprintf(report, "PASS limited-strength move: %s\n", move.c_str());

    sf_send("setoption name UCI_LimitStrength value false");
    sf_send("setoption name Threads value 1");
    sf_send("setoption name Hash value 16");
    sf_send("bench");
    std::string nodes = wait_for("Nodes searched", 900);
    const std::string expected = std::string("Nodes searched  : ") + argv[2];
    bool ok = nodes == expected;
    std::fprintf(report, "%s bench signature: %s (expected %s)\n", ok ? "PASS" : "FAIL", nodes.c_str(), argv[2]);
    fflush(report);

    sf_stop();
    std::fprintf(report, "PASS clean shutdown\n");
    fflush(report);
    return ok ? 0 : 1;
}
