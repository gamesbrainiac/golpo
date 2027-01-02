/* Golpo's own small door to the speech recogniser (change follow-the-audio, D1). Implemented in shim/lib.rs over TinyASR.
 *
 *   open speech data -> start a recording -> push sound, take words, ... -> finish, take the last words -> end -> close
 *
 * Rules:
 * - Every function returns a GOLPO_SPEECH_* code, unless it says otherwise; a null pointer where one is needed gives
 *   GOLPO_SPEECH_E_ARGUMENT. Nothing is printed, and no message comes back: a code never names a file or a word.
 * - A fault inside the recogniser (a Rust panic) never crosses this border: it becomes GOLPO_SPEECH_E_INTERNAL. After that only
 *   golpo_speech_end and golpo_speech_close may follow for the same objects.
 * - The calls work on the thread that makes them and can take about a second: never the thread of the screen. Objects may move
 *   from thread to thread; two calls at once on one object give GOLPO_SPEECH_E_BUSY. `end` and `close` must be the last call.
 * - To stop, do not ask for more words and call golpo_speech_end: what was not decoded yet is dropped.
 * - The caller has checked size and hash of the speech data before (D2): this is a reader of a file format in native code. */
#ifndef GOLPO_SPEECH_H
#define GOLPO_SPEECH_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define GOLPO_SPEECH_API_VERSION 1

#define GOLPO_SPEECH_OK 0
#define GOLPO_SPEECH_WORDS 1        /* golpo_speech_next: there are words; ask again */
#define GOLPO_SPEECH_E_ARGUMENT -1  /* a null pointer, text that is not UTF-8, sound after finish */
#define GOLPO_SPEECH_E_MISSING -2   /* a file of the speech data cannot be read */
#define GOLPO_SPEECH_E_DATA -3      /* a file is not speech data that this version reads */
#define GOLPO_SPEECH_E_LANGUAGE -4  /* the speech data does not have this language */
#define GOLPO_SPEECH_E_BUSY -5      /* in use: by another call, or (threads) by a recording that has not ended */
#define GOLPO_SPEECH_E_FULL -6      /* too much sound waits: take words with golpo_speech_next first */
#define GOLPO_SPEECH_E_INTERNAL -7  /* a fault in the recogniser */

/* The most samples that may wait between two calls of golpo_speech_next: 5 minutes. About 30 seconds at a time is usual. */
#define GOLPO_SPEECH_MAX_WAITING 4800000

typedef struct golpo_speech golpo_speech;
typedef struct golpo_speech_recording golpo_speech_recording;

typedef struct golpo_speech_word {
  const char *text;     /* UTF-8, with its punctuation, not ended by a zero */
  uint32_t text_length; /* in bytes */
  uint32_t is_final;    /* 1: this word will not change. Always 1 in this version: a recording gives only such words. */
  int64_t start_ms;     /* from the first sample that was pushed */
  int64_t end_ms;
} golpo_speech_word;

/* GOLPO_SPEECH_API_VERSION of the library. */
int32_t golpo_speech_api_version(void);

/* Opens unpacked speech data: the recogniser (.tzf) and the voice detector (.onnx), paths in UTF-8. `threads`: how many work
 * at the same time, 1 to 8 (others are brought into that range); the calling thread is one of them. */
int32_t golpo_speech_open(const char *recogniser, const char *voice_detector, uint32_t threads, golpo_speech **out);
/* Another number of threads, between two recordings. */
int32_t golpo_speech_set_threads(golpo_speech *speech, uint32_t threads);
/* Recordings that have not ended yet stay usable. Null: nothing happens. */
int32_t golpo_speech_close(golpo_speech *speech);

/* Begins a recording in ONE language, a code such as "en". */
int32_t golpo_speech_start(const golpo_speech *speech, const char *language, golpo_speech_recording **out);
/* Adds `count` samples: 16 kHz, one channel, -1 to 1 (others are brought into that range). Copied; decodes nothing. */
int32_t golpo_speech_push(golpo_speech_recording *recording, const float *samples, size_t count);
/* No more sound comes: after this golpo_speech_next gives the rest. */
int32_t golpo_speech_finish(golpo_speech_recording *recording);
/* Decodes one piece, at most about 20 seconds of sound. GOLPO_SPEECH_WORDS: `*words` has `*count` words (it can be 0), which live
 * until the next call for this recording. GOLPO_SPEECH_OK: more sound is needed, or after finish: the end. */
int32_t golpo_speech_next(golpo_speech_recording *recording, const golpo_speech_word **words, size_t *count);
/* Up to where the sound is decoded. */
int32_t golpo_speech_position(const golpo_speech_recording *recording, int64_t *milliseconds);
/* Ends the recording, finished or not. Null: nothing happens. */
int32_t golpo_speech_end(golpo_speech_recording *recording);

#ifdef __cplusplus
}
#endif
#endif
