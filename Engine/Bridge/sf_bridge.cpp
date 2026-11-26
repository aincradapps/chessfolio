#include "sf_bridge.h"

#include <pthread.h>

#include <condition_variable>
#include <deque>
#include <cstdio>
#include <iostream>
#include <memory>
#include <mutex>
#include <streambuf>
#include <string>

#include "bitboard.h"
#include "misc.h"
#include "position.h"
#include "tune.h"
#include "uci.h"

namespace {

// std::cin source: blocks until the app sends a command.
class CommandBuffer final: public std::streambuf {
   public:
    void push(std::string line) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            lines_.push_back(std::move(line) + "\n");
        }
        ready_.notify_one();
    }

   protected:
    int_type underflow() override {
        std::unique_lock<std::mutex> lock(mutex_);
        ready_.wait(lock, [this] { return !lines_.empty(); });
        current_ = std::move(lines_.front());
        lines_.pop_front();
        setg(current_.data(), current_.data(), current_.data() + current_.size());
        return traits_type::to_int_type(*gptr());
    }

   private:
    std::mutex              mutex_;
    std::condition_variable ready_;
    std::deque<std::string> lines_;
    std::string             current_;
};

// std::cout and std::cerr sink: delivers whole lines to the app.
class OutputBuffer final: public std::streambuf {
   public:
    void configure(sf_line_callback callback, void* context) {
        callback_ = callback;
        context_  = context;
    }

   protected:
    int_type overflow(int_type ch) override {
        if (traits_type::eq_int_type(ch, traits_type::eof()))
            return traits_type::not_eof(ch);
        std::lock_guard<std::mutex> lock(mutex_);
        const char                  c = traits_type::to_char_type(ch);
        if (c == '\n')
            flush_line();
        else
            line_.push_back(c);
        return ch;
    }

    std::streamsize xsputn(const char* text, std::streamsize count) override {
        std::lock_guard<std::mutex> lock(mutex_);
        for (std::streamsize i = 0; i < count; ++i)
        {
            if (text[i] == '\n')
                flush_line();
            else
                line_.push_back(text[i]);
        }
        return count;
    }

   private:
    void flush_line() {
        if (callback_)
            callback_(line_.c_str(), context_);
        line_.clear();
    }

    std::mutex       mutex_;
    std::string      line_;
    sf_line_callback callback_ = nullptr;
    void*            context_  = nullptr;
};

CommandBuffer commandBuffer;
OutputBuffer  outputBuffer;
OutputBuffer  errorBuffer;
pthread_t     engineThread;
bool          started = false;
std::string   programPath;

void* engine_main(void*) {
    using namespace Stockfish;

    // The directory part of argv[0] is where Stockfish looks for its networks.
    char  program[4096];
    char* argv[] = {program, nullptr};
    std::snprintf(program, sizeof(program), "%s", programPath.c_str());

    Bitboards::init();
    Position::init();
    auto uci = std::make_unique<UCIEngine>(1, argv);
    Tune::init(uci->engine_options());
    uci->loop();
    return nullptr;
}

}  // namespace

extern "C" void sf_start(const char* networkDirectory, sf_line_callback callback, void* context) {
    if (started)
        return;
    started = true;

    outputBuffer.configure(callback, context);
    errorBuffer.configure(callback, context);
    std::cin.rdbuf(&commandBuffer);
    std::cout.rdbuf(&outputBuffer);
    std::cerr.rdbuf(&errorBuffer);

    programPath = std::string(networkDirectory) + "/stockfish";

    // Matches the 8 MB stack that Stockfish gives its search threads on Apple platforms.
    pthread_attr_t attributes;
    pthread_attr_init(&attributes);
    pthread_attr_setstacksize(&attributes, 8 * 1024 * 1024);
    pthread_create(&engineThread, &attributes, engine_main, nullptr);
    pthread_attr_destroy(&attributes);
}

extern "C" void sf_send(const char* command) { commandBuffer.push(command); }

extern "C" void sf_stop(void) {
    if (!started)
        return;
    commandBuffer.push("quit");
    pthread_join(engineThread, nullptr);
    started = false;
}
