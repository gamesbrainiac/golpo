//! The implementation of golpo_speech.h over TinyASR (change follow-the-audio, D1). The header is the contract; this file adds
//! only what stands behind it: no fault crosses the border, nothing is printed, one call at a time, a limit on waiting sound.
#![deny(unsafe_op_in_unsafe_fn)]

use std::ffi::{CStr, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::{Arc, Mutex, MutexGuard, Once, TryLockError};

use tinyasr::{DEFAULT_BEAM, Models, SAMPLE_RATE, Transcription};

const API_VERSION: i32 = 1;
const OK: i32 = 0;
const WORDS: i32 = 1;
const E_ARGUMENT: i32 = -1;
const E_MISSING: i32 = -2;
const E_DATA: i32 = -3;
const E_LANGUAGE: i32 = -4;
const E_BUSY: i32 = -5;
const E_FULL: i32 = -6;
const E_INTERNAL: i32 = -7;

const MAX_WAITING: usize = 300 * SAMPLE_RATE as usize;
const MAX_THREADS: u32 = 8;

/// `golpo_speech`. A recording holds a second `Arc`, so closing first is harmless.
pub struct Speech(Mutex<Arc<Models>>);

/// `golpo_speech_recording`.
pub struct Recording(Mutex<State>);

struct State {
    // Borrows from `_models`. Fields are dropped in this order: the borrower first.
    run: Transcription<'static>,
    _models: Arc<Models>,
    text: Vec<u8>,
    words: Vec<CWord>,
    waiting: usize,
    finished: bool,
}

/// `golpo_speech_word`.
#[repr(C)]
pub struct CWord {
    text: *const c_char,
    text_length: u32,
    is_final: u32,
    start_ms: i64,
    end_ms: i64,
}

// SAFETY: the pointers of `words` lead into `text` of the same state, which moves with it and is used under its lock.
unsafe impl Send for State {}

// What the rules of the header promise about threads; the compiler proves it here.
const _: () = {
    const fn shared<T: Send + Sync>() {}
    shared::<Models>();
    shared::<Speech>();
    shared::<Recording>();
};

/// Runs `body`; a fault in it becomes a code. The message of a fault is dropped: it could hold a word of the book.
fn guarded(body: impl FnOnce() -> Result<i32, i32>) -> i32 {
    static SILENT: Once = Once::new();
    catch_unwind(AssertUnwindSafe(|| {
        // This library has its own copy of Rust's standard library, so the hook is for its faults alone.
        SILENT.call_once(|| std::panic::set_hook(Box::new(|_| {})));
        body().unwrap_or_else(|code| code)
    }))
    .unwrap_or(E_INTERNAL)
}

/// The object behind a lock: busy when another call is in it, a fault when one has failed in it.
fn enter<T>(lock: &Mutex<T>) -> Result<MutexGuard<'_, T>, i32> {
    lock.try_lock().map_err(|e| match e {
        TryLockError::WouldBlock => E_BUSY,
        TryLockError::Poisoned(_) => E_INTERNAL,
    })
}

/// # Safety: `p` is null or a zero-ended string that lives as long as the result is used.
unsafe fn text<'a>(p: *const c_char) -> Result<&'a str, i32> {
    if p.is_null() {
        return Err(E_ARGUMENT);
    }
    // SAFETY: not null, and the caller promises the rest.
    unsafe { CStr::from_ptr(p) }.to_str().map_err(|_| E_ARGUMENT)
}

fn milliseconds(seconds: f32) -> i64 {
    (f64::from(seconds) * 1000.0).round() as i64
}

#[unsafe(no_mangle)]
pub extern "C" fn golpo_speech_api_version() -> i32 {
    API_VERSION
}

/// # Safety: see golpo_speech.h; the same holds for every function below.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_open(recogniser: *const c_char, voice_detector: *const c_char, threads: u32, out: *mut *mut Speech) -> i32 {
    guarded(|| {
        // SAFETY: the contract of the header.
        let out = unsafe { out.as_mut() }.ok_or(E_ARGUMENT)?;
        *out = std::ptr::null_mut();
        // SAFETY: as above.
        let (recogniser, voice) = unsafe { (text(recogniser)?, text(voice_detector)?) };
        // TinyASR says "cannot open" and "not a model" in words only; the listener's remedy differs, so look first.
        for path in [recogniser, voice] {
            let file = std::fs::File::open(path).map_err(|_| E_MISSING)?;
            if !file.metadata().is_ok_and(|m| m.is_file()) {
                return Err(E_MISSING);
            }
        }
        let mut models = Models::load_file(recogniser, voice).map_err(|_| E_DATA)?;
        models.set_threads(threads.clamp(1, MAX_THREADS) as usize);
        *out = Box::into_raw(Box::new(Speech(Mutex::new(Arc::new(models)))));
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_set_threads(speech: *mut Speech, threads: u32) -> i32 {
    guarded(|| {
        // SAFETY: null, or from golpo_speech_open and not closed.
        let mut models = enter(&unsafe { speech.as_ref() }.ok_or(E_ARGUMENT)?.0)?;
        // None while a recording shares the models: TinyASR forbids the change then.
        Arc::get_mut(&mut models).ok_or(E_BUSY)?.set_threads(threads.clamp(1, MAX_THREADS) as usize);
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_close(speech: *mut Speech) -> i32 {
    guarded(|| {
        if !speech.is_null() {
            // SAFETY: from Box::into_raw in golpo_speech_open, and this is the last call.
            drop(unsafe { Box::from_raw(speech) });
        }
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_start(speech: *const Speech, language: *const c_char, out: *mut *mut Recording) -> i32 {
    guarded(|| {
        // SAFETY: the contract of the header.
        let out = unsafe { out.as_mut() }.ok_or(E_ARGUMENT)?;
        *out = std::ptr::null_mut();
        // SAFETY: as above.
        let (speech, language) = unsafe { (speech.as_ref().ok_or(E_ARGUMENT)?, text(language)?) };
        let models = Arc::clone(&*enter(&speech.0)?);
        // SAFETY: `State` keeps the `Arc` for longer than the borrow, an `Arc` does not move what it holds, and nobody gets
        // `&mut Models` while a second `Arc` exists (`Arc::get_mut` above).
        let lasting: &'static Models = unsafe { &*Arc::as_ptr(&models) };
        let run = Transcription::new(lasting, language, DEFAULT_BEAM).map_err(|_| E_LANGUAGE)?;
        let state = State { run, _models: models, text: Vec::new(), words: Vec::new(), waiting: 0, finished: false };
        *out = Box::into_raw(Box::new(Recording(Mutex::new(state))));
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_push(recording: *mut Recording, samples: *const f32, count: usize) -> i32 {
    guarded(|| {
        // SAFETY: null, or from golpo_speech_start and not ended.
        let mut state = enter(&unsafe { recording.as_ref() }.ok_or(E_ARGUMENT)?.0)?;
        if state.finished || (samples.is_null() && count > 0) {
            return Err(E_ARGUMENT);
        }
        if count > MAX_WAITING - state.waiting {
            return Err(E_FULL);
        }
        if count > 0 {
            // SAFETY: not null, and the caller promises `count` samples; `count` is small, so the size cannot overflow.
            let sound = unsafe { std::slice::from_raw_parts(samples, count) };
            // A decoder can give a value a little outside, and a broken one anything.
            let sound: Vec<f32> = sound.iter().map(|&v| if v.is_finite() { v.clamp(-1.0, 1.0) } else { 0.0 }).collect();
            state.run.push(&sound);
            state.waiting += count;
        }
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_finish(recording: *mut Recording) -> i32 {
    guarded(|| {
        // SAFETY: null, or from golpo_speech_start and not ended.
        let mut state = enter(&unsafe { recording.as_ref() }.ok_or(E_ARGUMENT)?.0)?;
        state.run.finish();
        state.finished = true;
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_next(recording: *mut Recording, words: *mut *const CWord, count: *mut usize) -> i32 {
    guarded(|| {
        // SAFETY: the contract of the header.
        let (words, count) = unsafe { (words.as_mut().ok_or(E_ARGUMENT)?, count.as_mut().ok_or(E_ARGUMENT)?) };
        (*words, *count) = (std::ptr::null(), 0);
        // SAFETY: null, or from golpo_speech_start and not ended.
        let mut state = enter(&unsafe { recording.as_ref() }.ok_or(E_ARGUMENT)?.0)?;
        let state = &mut *state;
        state.words.clear();
        state.text.clear();
        let Some(piece) = state.run.next() else {
            // All that could be decoded is: what is left is less than one piece.
            state.waiting = 0;
            return Ok(OK);
        };
        for w in &piece {
            state.text.extend_from_slice(w.text.as_bytes());
        }
        // `text` does not grow any more, so the places in it stay.
        let mut at = state.text.as_ptr();
        for w in &piece {
            state.words.push(CWord { text: at.cast(), text_length: w.text.len() as u32, is_final: 1, start_ms: milliseconds(w.start), end_ms: milliseconds(w.end) });
            // SAFETY: the lengths add up to the length of `text`.
            at = unsafe { at.add(w.text.len()) };
        }
        (*words, *count) = (state.words.as_ptr(), state.words.len());
        Ok(WORDS)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_position(recording: *const Recording, milliseconds_out: *mut i64) -> i32 {
    guarded(|| {
        // SAFETY: the contract of the header.
        let (recording, out) = unsafe { (recording.as_ref().ok_or(E_ARGUMENT)?, milliseconds_out.as_mut().ok_or(E_ARGUMENT)?) };
        *out = milliseconds(enter(&recording.0)?.run.position());
        Ok(OK)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn golpo_speech_end(recording: *mut Recording) -> i32 {
    guarded(|| {
        if !recording.is_null() {
            // SAFETY: from Box::into_raw in golpo_speech_start, and this is the last call.
            drop(unsafe { Box::from_raw(recording) });
        }
        Ok(OK)
    })
}
