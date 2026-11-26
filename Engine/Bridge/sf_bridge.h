// Runs Stockfish inside the app process, because iOS apps cannot spawn a
// separate engine process. Lines go in and come out through the UCI protocol.
#ifndef SF_BRIDGE_H
#define SF_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

// Receives one line of engine output, on the engine's output thread.
typedef void (*sf_line_callback)(const char* line, void* context);

// Starts the engine once. networkDirectory holds the two .nnue files.
void sf_start(const char* networkDirectory, sf_line_callback callback, void* context);

// Sends one UCI command, such as "isready" or "go movetime 1000".
void sf_send(const char* command);

// Sends "quit" and waits for the engine thread to finish.
void sf_stop(void);

#ifdef __cplusplus
}
#endif

#endif
