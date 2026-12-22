"""The voice agent: one loop hears (wake word, then an utterance), one worker thinks and speaks.

    idle        only the wake word model runs (~1-2 ms per 80 ms of sound)
    capture     after its name (trained neural wake model, Meta+Alt+J, follow-up, or yes/no): audio is buffered
                with zero STT CPU burn; when endpoint.py's pause rules say the thought is complete, offline
                Parakeet TDT v3 decodes the whole utterance once (~0.35 s)
    busy        Claude is answering; its wake word interrupts, and so does talking when barge-in is on. While
                background jobs run, it stays quietly on wake-word-only idle so ambient talk never aborts work.

After an answer it listens a few more seconds for a reply (follow-up), so a conversation needs the name once.
The stop word, "<name>, abort", ends it on the spot without a word (dismiss()): the name already silenced the voice,
the transcript is checked before anything else, and the work it started carries on in the background.
Other apps are ducked from the wake until the conversation ends.

The speech-to-text and voice models (about 1.2 GB of RAM together) load when they're first needed and unload
after ten quiet minutes. While they load, what the user says is kept and transcribed as soon as they're ready.
"""
import collections
import ctypes
import gc
import json
import logging
import os
import queue
import socket
import subprocess
import threading
import time

import numpy as np

from . import config
from .audio import (AEC_SOURCE, FRAME, RATE, Ducker, Mic, Speaker, chime, frame_db, loudness, mic_level,
                    pick_source, sink_is_high_latency, source_muted)
from .brain import Brain
from .claude_code import CodeBrain
from .ears import CustomWake, SpeakerID, Spotter, Stt, Turn, Vad, Wake, cosine, custom_wake_path
from .endpoint import VAD_ON, Endpoint
from .guard import judge, request_cue
from .jobs import Jobs
from .mouth import Mouth, Voice, voice_for
from .text import (guess_language, is_abort, is_abort_redirect, is_dismiss, is_self_echo, is_yes, name_span,
                   strip_wake)

log = logging.getLogger("atomvoice")

F = FRAME / RATE                    # seconds per frame (0.08)
FOLLOW_UP_S = 8.0                   # at least 7 s after answering so the user can check the screen and follow up
FOLLOW_UP_QUESTION_S = 12.0         # extra breathing room when the assistant just asked a question
WARM_S = 60.0                       # quiet guarded continuation window after Hot follow-up or job start
WARM_MIN_DB = -36.0                 # voice level floor to trigger a quiet warm-window check
ONSET_S = 6.0                       # after a wake: how long to wait for the first word
MAX_UTTERANCE_S = 40.0
MAX_WARM_UTTERANCE_S = 22.0         # cap warm captures so background room chatter never stalls STT
UNLOAD_AFTER_S = 600.0              # quiet time before the big models are freed
BARGE_VAD = 0.6
BARGE_FRAMES = 4                    # 320 ms of speech over TTS triggers barge-in on wired sinks
BARGE_FRAMES_BT = 6                 # 480 ms on Bluetooth/HDMI sinks where acoustic delay is longer
BARGE_MIN_DB = -38.0                # ignore faint echo / distant room noise during barge-in & STT continuation
BARGE_SETTLE_S = 0.25               # let WebRTC AEC converge at the start of speech playback
BARGE_SETTLE_BT_S = 0.65            # extra settle time on Bluetooth A2DP / HDMI sinks
BARGE_TTS_MAX = 0.42                # CAM++ cosine vs own TTS -> reject barge-in BEFORE cutting playback
BARGE_TTS_BT_MAX = 0.34             # stricter self-echo cap on Bluetooth/HDMI when caller_emb isn't enrolled yet
BARGE_CALLER_MIN_BT = 0.26          # minimum caller cosine to barge in over Bluetooth/HDMI speaker echo
RECENT_TTS_S = 2.8                  # tail window after TTS ends for self-echo filtering
RAMBLE_WORDS = 30                   # this long with no request in it and no name: the brain judges it as warm talk
SPEAKER_WARM_MIN = 0.28             # CAM++ cosine floor for continuing in warm mode without wake word
SPEAKER_HOT_MIN = 0.24              # CAM++ cosine floor in hot follow-up / barge-in (rejects other people)
SPEAKER_TTS_MAX = 0.58              # CAM++ cosine above this vs own TTS voiceprint -> acoustic self-echo
_STOP_ACK = {"en": "Stopped.", "es": "Parado.", "pt": "Parado."}
STATE_LOCK = threading.Lock()       # (state.json is written from several threads)


def _frames(seconds):
    return int(round(seconds / F))


class Agent:
    def __init__(self):
        self.cfg = config.load()
        self.cfg_mtime = config.settings_mtime()
        self.name = str(self.cfg.get("name") or "Jarvis")
        self.speaker = Speaker()
        self.ducker = Ducker()
        self.voice = None               # the big models load on demand (load_heavy) and unload when quiet
        self.stt = None
        self.speaker_id = None          # CAM++ speaker verifier (separates caller from roommates & TTS echo)
        self.caller_emb = None          # active caller's voiceprint (updated on each wake)
        self.tts_emb = None             # Neutrino's own TTS voiceprint (auto-captured on first render)
        self._tts_emb_busy = False
        self.high_latency_sink = sink_is_high_latency()
        self.heavy = threading.Event()  # set while heavy speech models are loaded
        self.loading = False
        self.backlog = None             # capture audio kept while the STT loads
        self.cut_at = None              # stream time of the wake: earlier words are the wake phrase
        self.cut_named = False          # (the spotter woke it, late: the cut goes after the name instead)
        self.last_active = time.monotonic()
        self.mouth = Mouth(self.speaker)
        self.mouth.on_rendered = self._on_tts_rendered
        self.wake = self._make_wake()
        self.vad = Vad()
        self.turn = Turn()
        self.jobs = Jobs(self.on_job_done, self.name)
        self.brain = self._make_brain()
        self.mic = Mic()

        self.lock = threading.RLock()
        self.mode = "idle"              # idle | warm | capture | busy
        self.purpose = None             # capture: "command" | "confirm"
        self.in_conversation = False
        self.warm_until = 0.0           # monotonic deadline for quiet guarded warm continuation
        self.warm_voiced = 0
        self.last_assistant = ""        # last spoken reply (question timeout & warm-window DDSD context)
        self.cancel = threading.Event()       # soft interrupt: silence TTS without aborting running tools
        self.hard_cancel = threading.Event()  # explicit abort: stop Claude Code's active turn/tools
        self.want_end = False
        self.want_ignore = False
        self.quiet_turn = False               # warm-check turn: stay un-ducked & idle until brain speaks/acts
        self._pending_heard = None
        self.confirm_box = None
        self.inbox = queue.Queue()
        self.preroll = collections.deque(maxlen=_frames(2.0))
        self.n = 0                      # frames heard
        self.heard = ""
        self.said = ""
        self.heard_language = self.cfg.get("language") or "en"   # what they last spoke: the answers follow it
        self._reply_lang = None         # pinned per reply so technical loanwords don't flip TTS mid-turn
        self.ep = None                  # capture: the pause rules for this utterance (endpoint.Endpoint)
        self.carry = ""                 # capture: what was heard before a pause that wasn't the end after all
        self.by_name = False            # capture: fallback phone spotter woke it (guard.judge checks those)
        self.from_wake = False          # capture: triggered by a spoken wake word (not barge-in / follow-up)
        self.is_barge = False           # capture: triggered by talking over the agent
        self.is_warm = False            # capture: triggered quietly during the guarded warm continuation window
        self.follow = False             # capture: follow-up window after an answer
        self.wake_fallback_s = 0.8      # words_after fallback window before cut_at when name_span misses
        self.post_wake_voiced = 0       # capture: voiced frames heard AFTER the wake trigger
        self.barge_start = 0            # frame index where barge-in speech first crossed threshold
        self.seen = ""                  # capture: the raw transcript of the segments before a pause that went on
        self.peak_db = -90.0            # capture: loudest mic frame dBFS (for logs)
        self._last_near_log = 0.0       # idle: throttle near-miss wake telemetry
        self._last_barge_ignore_log = 0.0  # busy: throttle pre-barge self-echo / non-caller rejection logs
        self.turn_seq = 0
        self.muted = False
        self.no_key = False
        self.state_out = ""
        self.speech = None              # the speech clip playing now: {t0, hz, env} (the top strip's light follows it)
        self.level = 0.0                # capture: how loud the user is now, 0..1 in tenths (the light ripples with it)
        self.waiting = None             # capture, before the first word: {since, until (epoch s), follow}
        self.shown = (0.0, None)        # (level, waiting) as the state file last said them
        self.speaker.on_clip = self._on_clip
        config.RUNTIME.mkdir(parents=True, exist_ok=True)

    # ---------------------------------------------------------------- the hearing loop (main thread)
    def run(self):
        threading.Thread(target=self._worker, name="worker", daemon=True).start()
        threading.Thread(target=self._control, name="control", daemon=True).start()
        self._check_key()
        if os.environ.get("ATOM_VOICE_FIRST_RUN") == "1":
            self.inbox.put(("announce", f"Hello, I'm {self.name}. Say hey {self.name} whenever you need me."))
        last_check = 0.0
        while True:
            if not self.mic.alive:
                if not self._open_mic():
                    time.sleep(5)
                    continue
            frame = self.mic.read()
            now = time.monotonic()
            if now - last_check > 2:
                last_check = now
                try:                            # housekeeping: a bug here must not take the agent down
                    self._maybe_reload()
                    self._maybe_unload(now)
                    self.brain.tidy(self.in_conversation)
                    self._write_state()
                except Exception:
                    log.exception("housekeeping failed")
            if frame is None:
                continue
            self.n += 1
            self.preroll.append(frame)
            with self.lock:
                mode = self.mode
            if mode == "capture":
                self._capture_frame(frame)
            else:
                self._watch_frame(frame, mode)

    def _open_mic(self):
        try:
            src = pick_source(str(self.cfg.get("mic") or ""))
        except Exception as e:
            log.warning("can't list sources: %s", e)
            return False
        if not src:
            self._set_state(mic="none (the default input is a Bluetooth headset or missing)")
            return False
        try:
            self.mic.start(src)
            self.muted = source_muted(src)
            if self.muted:
                log.warning("the microphone %s is muted: I can't hear the wake word until it's unmuted", src)
            return True
        except Exception as e:
            log.warning("can't open %s: %s", src, e)
            return False

    def _watch_frame(self, frame, mode):
        """idle, warm or busy: the wake word, warm guarded continuation, and barge-in while speaking."""
        score = self.wake.score(frame)
        if score >= self.wake.threshold:
            if mode == "busy" and self.speaker.speaking() and self._saying_name():
                return                                  # (it heard itself say its own name)
            log.info("wake word (%.2f, mic %.1f dBFS)", score, frame_db(frame))
            self.wake.reset()
            self.wake_up(by_name=not getattr(self.wake, "is_neural", False), from_wake=True)
            return
        raw = getattr(self.wake, "last_raw", 0.0)
        if mode in ("idle", "warm") and getattr(self.wake, "is_neural", False) and 0.25 <= raw < self.wake.threshold:
            now = time.monotonic()
            if now - self._last_near_log > 3.0:
                self._last_near_log = now
                log.info("wake near-miss (%.2f < %.2f, mic %.1f dBFS)", raw, self.wake.threshold, frame_db(frame))
        if mode == "warm":
            if time.monotonic() >= self.warm_until:
                self.warm_voiced = 0
                self.end_conversation(quiet=True)
                return
            if self.vad.prob(frame) >= VAD_ON and frame_db(frame) >= WARM_MIN_DB:
                self.warm_voiced += 1
                if self.warm_voiced >= 2:
                    self.warm_voiced = 0
                    self.begin_capture("command", ONSET_S, preroll=True, preroll_s=0.80, barge=True, warm=True)
            else:
                self.warm_voiced = 0
            return
        settle_s = BARGE_SETTLE_BT_S if getattr(self, "high_latency_sink", False) else BARGE_SETTLE_S
        need_frames = BARGE_FRAMES_BT if getattr(self, "high_latency_sink", False) else BARGE_FRAMES
        if mode == "busy" and self.cfg.get("barge_in") and self.speaker.speaking() \
                and time.monotonic() - self.speaker.speech_since >= settle_s:
            db = frame_db(frame)
            if self.vad.prob(frame) >= BARGE_VAD and db >= BARGE_MIN_DB:
                if self.barge == 0:
                    self.barge_start = self.n
                self.barge += 1
                if self.barge >= need_frames:           # sustained user speech over TTS
                    if not self._barge_is_caller(need_frames, db):
                        self.barge = 0
                        return
                    preroll_s = min(1.6, max(1.12, (self.n - self.barge_start + 1) * F + 0.72))
                    self.barge = 0
                    log.info("barge-in (mic %.1f dBFS, preroll %.2fs)", db, preroll_s)
                    self.interrupt()                    # soft interrupt: silence TTS, keep backend tools running
                    self.begin_capture("command", ONSET_S, preroll=True, preroll_s=preroll_s, barge=True)
            else:
                self.barge = 0
        else:
            self.barge = 0

    barge = 0

    def _barge_is_caller(self, need_frames, db):
        """Verify with CAM++ (~11 ms) BEFORE calling interrupt() so Bluetooth/HDMI self-echo and room chatter
        never cut off Neutrino mid-sentence. Fails open when SpeakerID isn't loaded."""
        sid = getattr(self, "speaker_id", None)
        pre = getattr(self, "preroll", None)
        if sid is None or not pre:
            return True
        tts_emb = getattr(self, "tts_emb", None)
        lock_on = self.cfg.get("speaker_lock", True)
        caller_emb = getattr(self, "caller_emb", None) if lock_on else None
        if tts_emb is None and caller_emb is None:
            return True
        high_lat = bool(getattr(self, "high_latency_sink", False))
        frames = list(pre)[-max(need_frames + 2, 8):]
        clip = np.concatenate(frames)
        try:
            emb = sid.embed(clip, RATE)
        except Exception as e:
            log.debug("pre-barge speaker embed failed: %s", e)
            return True
        if emb is None:
            if high_lat:
                self._log_barge_ignored("no clean voice", None, None, db)
                return False
            return True
        tts_sim = cosine(emb, tts_emb) if tts_emb is not None else None
        caller_sim = cosine(emb, caller_emb) if caller_emb is not None else None
        if tts_sim is not None and tts_sim >= BARGE_TTS_MAX and (
                caller_sim is None or caller_sim < tts_sim + 0.08):
            self._log_barge_ignored("self-echo", tts_sim, caller_sim, db)
            return False
        if high_lat:
            if caller_sim is not None:
                if caller_sim < BARGE_CALLER_MIN_BT:
                    self._log_barge_ignored("non-caller/BT echo", tts_sim, caller_sim, db)
                    return False
                if tts_sim is not None and tts_sim >= caller_sim:
                    self._log_barge_ignored("BT self-echo", tts_sim, caller_sim, db)
                    return False
            elif tts_sim is not None and tts_sim >= BARGE_TTS_BT_MAX:
                self._log_barge_ignored("BT self-echo", tts_sim, caller_sim, db)
                return False
        return True

    def _log_barge_ignored(self, why, tts_sim, caller_sim, db):
        now = time.monotonic()
        if now - getattr(self, "_last_barge_ignore_log", 0.0) < 3.0:
            return
        self._last_barge_ignore_log = now
        ts = "-" if tts_sim is None else f"{tts_sim:.2f}"
        cs = "-" if caller_sim is None else f"{caller_sim:.2f}"
        log.info("barge-in ignored (%s, tts=%s caller=%s, mic %.1f dBFS)", why, ts, cs, db)

    def _make_wake(self):
        """Trained neural model for Jarvis or any custom name trained via `atom-voice train-wake`;
        falls back to the phone keyword spotter only for untrained custom names."""
        sensitivity = float(self.cfg.get("wake_threshold") or 0.5)
        if self.name.strip().lower() == "jarvis":
            return Wake(sensitivity)
        custom = custom_wake_path(self.name)
        if custom.is_file() and config.model_path("oww_mel").is_file() and config.model_path("oww_emb").is_file():
            return CustomWake(custom, threshold=sensitivity)
        log.info("no trained neural wake model at %s (run `atom-voice train-wake` for better accuracy)", custom)
        return Spotter(self.name, sensitivity)

    def _saying_name(self):
        """True while what it's saying (its last two sentences) has its own name in it."""
        said = " ".join(self.mouth.spoken[-2:]).lower()
        return self.name.lower() in said

    def wake_up(self, by_name=False, from_wake=False):
        """The wake word, Meta+Alt+J or `atom-voice wake`: stop whatever it's doing and listen.
        Neural wake models (Wake / CustomWake) fire ~0.25-0.4s after the name, so continuous speech
        ("Neutrino, deactivate TV focus mode") has already started its first verb before the trigger:
        keep 1.44s preroll with `named=True` so STT cuts cleanly right after the wake name without
        clipping the opening verb, while keeping `by_name=False` so guard never drops valid requests.
        The fallback phone spotter fires ~0.7s late (`preroll_s=2.0, by_name=True`). Hotkey/CLI wake
        has no spoken wake phrase (`preroll_s=0.32, named=False`)."""
        self.load_heavy()
        threading.Thread(target=self.brain.warm, name="warm", daemon=True).start()
        self.interrupt()
        self.quiet_turn = False
        self._pending_heard = None
        if self.cfg.get("duck", True):
            threading.Thread(target=self.ducker.duck, daemon=True).start()
        if self.cfg.get("chimes", True):
            chime(self.speaker, "listen")
        self.in_conversation = True
        if from_wake and not getattr(self.wake, "is_neural", False) and by_name:
            self.begin_capture("command", ONSET_S, preroll=True, cut=True, preroll_s=2.0, named=True,
                               by_name=True, from_wake=True, wake_fallback_s=0.8)
        elif from_wake:
            self.begin_capture("command", ONSET_S, preroll=True, skip=_frames(0.16), cut=True,
                               preroll_s=1.44, named=True, by_name=False, from_wake=True, wake_fallback_s=0.25)
        else:
            self.begin_capture("command", ONSET_S, preroll=True, skip=_frames(0.16), cut=True,
                               preroll_s=0.32, named=False, by_name=False)

    def new_cancel(self):
        """A fresh cancel flag for the next answer or announcement (an old one stays set, so a stale answer
        still finishing in the background can never speak)."""
        speech, _ = self.new_turn_cancels()
        return speech

    def new_turn_cancels(self):
        """Fresh (speech_cancel, hard_cancel) flags for a new turn."""
        with self.lock:
            self.cancel = threading.Event()
            self.hard_cancel = threading.Event()
            return self.cancel, self.hard_cancel

    def interrupt(self):
        """Soft interrupt: silence TTS and take over listening without aborting in-flight backend tools."""
        self.cancel.set()
        mouth = getattr(self, "mouth", None)
        if mouth is not None and mouth.busy() and mouth.spoken:
            if hasattr(self, "brain") and hasattr(self.brain, "note_cut_off"):
                self.brain.note_cut_off(" ".join(mouth.spoken))
        if mouth is not None:
            mouth.stop()
        box = self.confirm_box
        if box:
            box.put("")

    def dismiss(self, heard=""):
        """The stop word ("Neutrino, abort"): stop talking and listening at once, without a word or a chime.
        Unlike "stop" (hard_interrupt: aborts the brain's turn and its tools), nothing it is working on is
        cancelled: subagents, T3 Code threads and a running turn carry on, a turn's reply is just never spoken,
        and the conversation ends (only the wake word opens it again). A finished background job still reports."""
        log.info("stop word (%r): not listening any more; work in the background carries on", heard)
        with self.lock:
            self.turn_seq += 1                  # (a request queued before it never starts)
            self.quiet_turn = False
            self._pending_heard = None
            self.heard = ""
            self.carry = ""
        self.interrupt()                        # (the voice stops, a waiting yes/no gets an empty answer)
        self.end_conversation(quiet=True)

    def hard_interrupt(self):
        """Explicit abort: silence TTS and abort Claude Code's active turn/tools."""
        self.hard_cancel.set()
        self.interrupt()

    # ---------------------------------------------------------------- the big models: load on demand, free when quiet
    def load_heavy(self):
        """Start loading the STT, speaker verifier and voice in the background (no-op when loaded or loading)."""
        with self.lock:
            self.last_active = time.monotonic()
            if self.heavy.is_set() or self.loading:
                return
            self.loading = True
        threading.Thread(target=self._load_heavy, name="loader", daemon=True).start()

    def _load_heavy(self):
        t = time.monotonic()
        cfg = self.cfg
        out = {}

        def stt():
            out["stt"] = Stt(language="auto", hotwords=[self.name])   # (Parakeet-v3 EN/ES/PT + hotwords)

        def spk():
            try:
                out["speaker_id"] = SpeakerID()
            except FileNotFoundError:
                log.info("speaker model not installed yet (run `atom-voice setup` to enable voice lock)")
            except Exception as e:
                log.warning("speaker verifier unavailable: %s", e)

        try:
            th = threading.Thread(target=stt, daemon=True)
            th_spk = threading.Thread(target=spk, daemon=True)
            th.start()                                   # (load side by side: ~2 s instead of ~4)
            th_spk.start()
            voice = Voice(cfg.get("voice"), cfg.get("language") or "en")
            th.join()
            th_spk.join()
            if "stt" not in out:
                raise RuntimeError("the speech-to-text model didn't load")
            with self.lock:
                self.stt = out["stt"]
                self.speaker_id = out.get("speaker_id")
                self.voice = voice
                self.mouth.voice = voice
                self.tts_emb = None
                self.heavy.set()
            log.info("speech models loaded in %.1fs", time.monotonic() - t)
        except Exception as e:
            log.exception("can't load the speech models: %s", e)
        finally:
            with self.lock:
                self.loading = False

    def _on_tts_rendered(self, samples, rate, tag):
        """Capture Neutrino's own TTS voiceprint once per session so Bluetooth/TV speaker echo can be rejected."""
        if self.tts_emb is not None or self._tts_emb_busy or self.speaker_id is None:
            return
        if len(samples) < int(rate * 0.45):
            return
        self._tts_emb_busy = True
        sid = self.speaker_id
        clip = np.asarray(samples, np.float32).copy()

        def compute():
            try:
                emb = sid.embed(clip, rate)
                if emb is not None:
                    self.tts_emb = emb
                    log.debug("captured TTS voiceprint for self-echo rejection")
            except Exception as e:
                log.debug("TTS voiceprint capture failed: %s", e)
            finally:
                self._tts_emb_busy = False

        threading.Thread(target=compute, name="tts-emb", daemon=True).start()

    def _maybe_unload(self, now):
        with self.lock:
            if self.mode != "idle" or self.in_conversation or self.mouth.busy() or not self.inbox.empty():
                self.last_active = now
                return
            if not self.heavy.is_set() or self.loading or now - self.last_active < UNLOAD_AFTER_S:
                return
            self.heavy.clear()
            self.stt = None
            self.voice = None
            self.speaker_id = None
            self.tts_emb = None
            self.caller_emb = None
            self.mouth.voice = None
        gc.collect()
        try:
            ctypes.CDLL("libc.so.6").malloc_trim(0)      # (hand the freed arenas back to the system)
        except OSError:
            pass
        log.info("speech models unloaded after %d quiet minutes", UNLOAD_AFTER_S // 60)

    def _stt_ready(self):
        """Under the lock: True once the STT is streaming this capture (feeding it any audio kept meanwhile)."""
        if self.backlog is None:
            return True
        if self.stt is None:
            return False
        self.stt.begin(np.concatenate(self.backlog))
        self.backlog = None
        return True

    # ---------------------------------------------------------------- capturing an utterance
    def begin_capture(self, purpose, onset_s, preroll=False, skip=0, cut=False, carry="", preroll_s=0.64,
                      named=False, by_name=False, follow=False, barge=False, from_wake=False, wake_fallback_s=0.8,
                      warm=False):
        """Listen for an utterance. preroll = start with the last `preroll_s` (the words may have begun already);
        cut = after a wake: words that began before this moment are the wake phrase, so they're dropped (named:
        everything up to the name is);
        carry = the request so far, when the user went on talking after it seemed to end (they're mid-word);
        follow = a follow-up after an answer (the state file says how long it waits for a first word);
        barge = triggered mid-speech while the agent was talking (keep VAD warm and mark speech started);
        warm = triggered quietly inside the 60 s guarded continuation window (no top-strip flicker until accepted)."""
        self.load_heavy()
        with self.lock:
            if purpose == "command":
                self.turn_seq += 1              # (any earlier queued utterance cannot clobber this capture)
            self.barge = 0
            self.warm_voiced = 0
            self.carry = carry
            self.by_name = by_name
            self.from_wake = bool(from_wake)
            self.is_barge = bool(barge and not warm)
            self.is_warm = bool(warm)
            self.quiet_turn = False
            self._pending_heard = None
            self.follow = bool(follow)
            self.wake_fallback_s = float(wake_fallback_s)
            self.post_wake_voiced = 0
            self.seen = ""
            self.peak_db = -90.0
            if not carry and not barge:
                self.vad.reset()
            pre_frames = list(self.preroll)[-_frames(preroll_s):] if preroll and self.preroll else []
            pre = np.concatenate(pre_frames) if pre_frames else np.zeros(int(RATE * 0.4), np.float32)
            lead = np.concatenate([np.zeros(int(RATE * 0.3), np.float32), pre])   # (the STT drops words without it)
            self.cut_at = len(lead) / RATE if cut and preroll else None
            self.cut_named = bool(named and self.cut_at)
            self.backlog = [lead]
            self._stt_ready()
            self.utt = [pre]
            self.purpose = purpose
            self.started = bool(carry or barge)
            self.ep = Endpoint(self.cfg.get("pause")) if self.started else None
            if barge and pre_frames:
                self.peak_db = max(frame_db(f) for f in pre_frames[-BARGE_FRAMES:])
            self.voiced = 0
            self.last_voice = self.n
            self.cap_start = self.n
            self.deadline = self.n + _frames(onset_s)
            self.skip_until = self.n + skip
            self.end_rule = None
            self.final = None                   # (full, text): the transcript, already decoded once
            if named and preroll and not carry and not barge:
                tail = list(self.preroll)[-_frames(0.56):]
                if sum(self.vad.prob(f) >= VAD_ON for f in tail) >= 2:
                    self.started = True
                    self.ep = Endpoint(self.cfg.get("pause"))
            now = time.time()
            self.level = 0.0
            self.waiting = None if self.started else {"since": round(now, 2), "until": round(now + onset_s, 2),
                                                      "follow": follow}
            self.mode = "capture"
        self._set_state()

    def _capture_frame(self, frame):
        with self.lock:
            if self.mode == "capture":
                self._capture_step(frame)
            shown = (self.level, self.waiting)
        if shown != self.shown:                  # (the light ripples with the voice: tell it as the level changes)
            self._set_state()

    def _capture_step(self, frame):
        if self.backlog is not None:
            self.backlog.append(frame)
            ready = self._stt_ready()
        else:
            self.stt.feed(frame)
            ready = True
        self.utt.append(frame)
        p = self.vad.prob(frame)
        if self.n < self.skip_until:
            p = 0.0
        if p >= VAD_ON:
            self.peak_db = max(self.peak_db, frame_db(frame))
            self.post_wake_voiced += 1
        self.level = round(mic_level(frame) * min(1.0, p / VAD_ON), 1)   # (speech only, not keys or a fan)
        if not self.started:
            self.voiced = self.voiced + 1 if p >= VAD_ON else 0
            if self.voiced >= 2:
                self.started = True
                self.waiting = None
                self.last_voice = self.n
                self.ep = Endpoint(self.cfg.get("pause"))
            elif self.n >= self.deadline:
                self.end_rule = "no speech"
                self._end_capture()
            return
        ep = self.ep
        if ep.voice(p):
            self.last_voice = self.n
            return
        max_s = MAX_WARM_UTTERANCE_S if getattr(self, "is_warm", False) else MAX_UTTERANCE_S
        long = (self.n - self.cap_start) * F > max_s
        if ep.wants_score():                     # (Smart Turn's verdict, again every 0.4 s while the pause grows)
            ep.scored(self.turn.done_prob(np.concatenate(self.utt)))
        rule = ep.done() or ("max length" if long else None)
        if rule is None:
            return
        if not ready:
            return                               # (the STT is still loading: the audio waits in the backlog)
        if self.purpose == "command" and rule != "max length" and not self._decode_or_continue(rule):
            return
        self.end_rule = rule
        self._end_capture()

    def _decode_or_continue(self, rule):
        """Under the lock, decode once at the pause boundary. Returns False to keep listening when:
        (a) only the wake phrase (or empty noise before the deadline) was heard so far,
        (b) the transcript ends on a dangling word ('open the', 'y', 'para'), or
        (c) the user already started speaking again during Parakeet's decode (~0.4 s).
        Otherwise saves `(full, text)` in `self.final` and returns True to end capture."""
        full = self.stt.finish()
        text = (self.stt.text_after(self.cut_at, self.name, self.cut_named, fallback_s=self.wake_fallback_s)
                if full and self.cut_at else full)
        clean = strip_wake(text, self.name)
        if self.from_wake and not self.carry and self.cut_at and self.post_wake_voiced < 2:
            # Zero speech after the wake trigger: leftover tokens before `cut_at - 0.1` are a mangled wake phrase.
            _, times = getattr(self.stt, "last", ([], []))
            if not any(ts >= self.cut_at - 0.1 for ts in times):
                clean = ""
        if not self.carry and not clean and not getattr(self, "is_warm", False) and self.n < self.deadline:
            was_barge_empty = self.is_barge
            if self.from_wake:
                log.info("wake-only pause (%r): waiting for the request", full)
            else:
                log.info("empty pause (%r): still listening", full)
            if was_barge_empty and getattr(getattr(self, "brain", None), "is_busy", lambda: False)():
                # False/empty barge-in while a turn is still actively running -> let _end_capture unmute it now.
                self.final = (full, "")
                return True
            self.started = False
            self.voiced = 0
            self.ep = None
            self.cut_at = None
            self.cut_named = False
            self.from_wake = False
            self.is_barge = False
            self.peak_db = -90.0
            self.utt = []
            if getattr(self, "vad", None) is not None and hasattr(self.vad, "reset"):
                self.vad.reset()
            self.stt.begin(np.zeros(int(RATE * 0.2), np.float32))
            if was_barge_empty and getattr(self, "in_conversation", False) and self.cfg.get("follow_up", True):
                # A false/empty barge-in during an active conversation keeps a full follow-up window (with fuse
                # and warm step-down on timeout) instead of dropping straight to idle.
                self.follow = True
                self.deadline = max(self.deadline, self.n + _frames(FOLLOW_UP_S))
            elif self.follow:
                # A transient noise blip mid-follow-up must not starve the remaining thinking window.
                self.deadline = max(self.deadline, self.n + _frames(min(FOLLOW_UP_S, 5.0)))
            rem = max(0.5, (self.deadline - self.n) * F)
            now = time.time()
            self.waiting = {"since": round(now, 2), "until": round(now + rem, 2), "follow": self.follow}
            return False
        if self.ep.needs_words(rule) and self.ep.words(clean):
            log.info("heard so far: %r (it ends mid-sentence: listening on)", text)
            self.seen = f"{self.seen} {full}".strip()
            self.carry = f"{self.carry} {clean}".strip()
            self.cut_at = None
            self.cut_named = False
            self.from_wake = False
            self.stt.begin(np.zeros(int(RATE * 0.2), np.float32))
            return False
        # Zero-latency continuation check: if the user resumed speaking while Parakeet was decoding, keep capturing
        # seamlessly without dropping those queued frames.
        queued = self.mic.drain_list() if getattr(self, "mic", None) and hasattr(self.mic, "drain_list") else []
        if queued:
            self.n += len(queued)
            self.preroll.extend(queued)
            voiced_q = 0
            q_probs = []
            for qf in queued:
                qp = self.vad.prob(qf)
                qdb = frame_db(qf)
                q_probs.append(qp)
                if qp >= VAD_ON and qdb >= BARGE_MIN_DB:
                    voiced_q += 1
                    self.peak_db = max(self.peak_db, qdb)
            max_s = MAX_WARM_UTTERANCE_S if getattr(self, "is_warm", False) else MAX_UTTERANCE_S
            if voiced_q >= 2 and (self.n - self.cap_start) * F < max_s:
                log.info("heard so far: %r (resumed during STT decode: listening on)", text)
                self.seen = f"{self.seen} {full}".strip()
                self.carry = f"{self.carry} {clean}".strip()
                self.cut_at = None
                self.cut_named = False
                self.from_wake = False
                self.ep.voice(1.0)
                for qp in q_probs:
                    if qp >= VAD_ON:
                        self.ep.voice(qp)
                self.last_voice = self.n
                self.utt.extend(queued)
                self.stt.begin(np.concatenate([np.zeros(int(RATE * 0.2), np.float32), *queued]))
                return False
        self.final = (full, text)
        return True

    def _update_caller_emb(self, emb, explicit_wake):
        """Track the active caller's voiceprint; explicit wake-word calls switch lock cleanly to a new speaker
        (so a roommate can summon Neutrino by name), while follow-ups refine the same caller via EMA."""
        if emb is None:
            return
        cur = getattr(self, "caller_emb", None)
        if cur is None:
            self.caller_emb = emb
            return
        sim = cosine(emb, cur)
        if explicit_wake and sim < 0.42:
            self.caller_emb = emb
            log.info("caller voiceprint switched on wake word (prev sim=%.2f)", sim)
            return
        if sim >= 0.42:
            alpha = 0.25 if explicit_wake else 0.15
            mixed = (1.0 - alpha) * cur + alpha * emb
            norm = float(np.linalg.norm(mixed))
            if norm > 1e-6:
                self.caller_emb = (mixed / norm).astype(np.float32)

    def _recover_after_ignore(self, was_warm, was_follow, was_barge):
        """After dropping self-echo, empty noise, or another person's chatter, keep the active turn or
        conversation alive instead of slamming the session shut."""
        if getattr(self.brain, "unmute_active", lambda: False)():
            self._set_state()
            return
        if was_warm:
            self._resume_warm()
            return
        if (was_follow or was_barge) and self.in_conversation and self.cfg.get("follow_up", True):
            self._enter_warm(quiet=True)
            return
        self.end_conversation()

    def _end_capture(self):
        with self.lock:
            if self.final:
                full, text = self.final
            elif self.end_rule == "no speech":
                full, text = "", ""
                if self.stt:
                    self.stt._buf = None
            else:
                full = self.stt.finish() if self._stt_ready() else ""
                text = (self.stt.text_after(self.cut_at, self.name, self.cut_named, fallback_s=self.wake_fallback_s)
                        if full and self.cut_at else full)
            self.final = None
            self.backlog = None
            purpose, self.purpose = self.purpose, None
            by_name, seen = self.by_name, self.seen
            was_wake = self.from_wake
            was_barge = self.is_barge
            was_warm = getattr(self, "is_warm", False)
            was_follow = self.follow
            end_rule = self.end_rule
            utt_audio = np.concatenate(self.utt) if self.utt else np.zeros(0, np.float32)
            self.from_wake = False
            self.is_barge = False
            self.is_warm = False
            self.follow = False
            self.level = 0.0
            self.mode = "busy"
        heard = strip_wake(text, self.name)
        log.info("heard: %r%s", text, f" (with the wake phrase: {full!r})" if full != text else "")
        carry, self.carry = self.carry, ""
        if carry:
            heard = f"{carry} {heard}".strip() if heard else carry   # (a cough after the pause: the request stands)
        self._log_turn(purpose, heard, carry)
        # The stop word ("Neutrino, abort") before anything else: no guard, no echo check, no brain
        if is_dismiss(f"{seen} {full}".strip() or text, heard, self.name, named=was_wake):
            self.dismiss(heard)
            return
        if purpose == "confirm":
            self.heard = heard
            box = self.confirm_box
            if box:
                box.put(heard)
            return
        # Hot follow-up timed out cleanly -> step down into quiet 60 s Warm continuation (no chime, un-ducked)
        if was_follow and end_rule == "no speech" and not heard:
            if self.in_conversation and self.cfg.get("follow_up", True):
                self._enter_warm(quiet=True)
            else:
                self.end_conversation()
            return
        if not heard or len(heard) < 2:
            self._recover_after_ignore(was_warm, was_follow, was_barge)
            return
        # 1) Text self-echo check (catches Bluetooth/TV speaker echo of Neutrino's own voice before steering!)
        recently_spoke = (time.monotonic() - getattr(self.speaker, "last_speech_end", 0.0)) <= RECENT_TTS_S
        if purpose == "command" and (was_barge or recently_spoke):
            recent_tts = self.mouth.recent_texts(12.0) if hasattr(self.mouth, "recent_texts") else []
            if is_self_echo(heard, recent_tts, is_barge=was_barge, name=self.name):
                log.info("self-echo ignored (text): %r", heard)
                self.heard = ""
                self._recover_after_ignore(was_warm, was_follow, was_barge)
                return
        # 2) Neural speaker verification (CAM++): acoustic self-echo rejection + caller vs roommate separation
        utt_emb = None
        sid = getattr(self, "speaker_id", None)
        if purpose == "command" and sid is not None and self.cfg.get("speaker_lock", True) \
                and len(utt_audio) >= int(RATE * 0.45):
            try:
                utt_emb = sid.embed(utt_audio[-RATE * 10:], RATE)
            except Exception as e:
                log.debug("speaker embed failed: %s", e)
        full_transcript = f"{seen} {full}".strip()
        called_by_name = bool(name_span(full_transcript or heard, self.name))
        if utt_emb is not None and not called_by_name and not is_abort(heard) and not is_abort_redirect(heard):
            tts_emb = getattr(self, "tts_emb", None)
            caller_emb = getattr(self, "caller_emb", None)
            if (was_barge or recently_spoke) and tts_emb is not None:
                tts_sim = cosine(utt_emb, tts_emb)
                caller_sim = cosine(utt_emb, caller_emb) if caller_emb is not None else 0.0
                if tts_sim >= SPEAKER_TTS_MAX and caller_sim < 0.40:
                    log.info("self-echo ignored (voiceprint tts=%.2f caller=%.2f): %r", tts_sim, caller_sim, heard)
                    self.heard = ""
                    self._recover_after_ignore(was_warm, was_follow, was_barge)
                    return
            if not was_wake and (was_warm or was_follow or was_barge) and caller_emb is not None:
                sim = cosine(utt_emb, caller_emb)
                min_sim = SPEAKER_WARM_MIN if was_warm else SPEAKER_HOT_MIN
                if sim < min_sim:
                    kind = "warm" if was_warm else "follow" if was_follow else "barge"
                    log.info("other speaker ignored (sim=%.2f < %.2f, %s): %r", sim, min_sim, kind, heard)
                    self.heard = ""
                    self._recover_after_ignore(was_warm, was_follow, was_barge)
                    return
        # 3) Context-aware guard (DDSD: drops garbage, speech to someone else, and warm-window side talk)
        if purpose == "command" and self.cfg.get("guard", True):
            verdict = judge(full_transcript, heard, self.name, by_name,
                            warm=was_warm, last_assistant=getattr(self, "last_assistant", ""))
            if not verdict.answer:                  # (noise, a story, talk to somebody else: it stays quiet)
                log.info("not for me (%s): %r", verdict.why, heard)
                self.heard = ""
                self._recover_after_ignore(was_warm, was_follow, was_barge)
                return
        # Accepted utterance: update caller voiceprint. For quiet warm-window checks (no wake word), keep audio
        # un-ducked and Horizon idle until the brain commits to speaking or acting (Option C semantic DDSD).
        if utt_emb is not None and self.cfg.get("speaker_lock", True):
            self._update_caller_emb(utt_emb, explicit_wake=(was_wake or called_by_name))
        abort = is_abort(heard)
        abort_redir = is_abort_redirect(heard)
        warm_check = bool(was_warm and not was_wake and not called_by_name and not abort and not abort_redir)
        if purpose == "command" and not warm_check and not called_by_name and not abort and not abort_redir \
                and len(heard.split()) >= RAMBLE_WORDS and not request_cue(heard):
            # A long stretch of talk that never asks for anything, after a wake or in the follow-up: likely the
            # room talking among itself (a 38 s chat after a stray wake was once answered). The brain gets the
            # warm-listen note and ignores it unless it plainly continues the conversation.
            log.info("long talk with no request in it (%d words): the brain judges it as warm", len(heard.split()))
            warm_check = True
        if was_warm and not warm_check and self.cfg.get("duck", True):
            threading.Thread(target=self.ducker.duck, daemon=True).start()
        prev_lang = self.heard_language
        if warm_check:
            self._pending_heard = heard
        else:
            self.heard = heard
            self._pending_heard = None
        self.heard_language = guess_language(heard, prev_lang)
        if abort and getattr(self.brain, "is_busy", lambda: False)():
            log.info("explicit abort (%r): stopping active turn", heard)
            self.hard_interrupt()
            self.inbox.put(("stopped",))
            self._set_state()
            return
        if abort_redir and getattr(self.brain, "is_busy", lambda: False)():
            log.info("explicit abort+redirect (%r): cancelling active turn for new request", heard)
            self.hard_interrupt()
            with self.lock:
                self.quiet_turn = False
                self.turn_seq += 1
                seq = self.turn_seq
            self.inbox.put(("utterance", heard, None, seq, False, None))
            self._set_state()
            return
        steer_fn = getattr(self.brain, "steer", None)
        if steer_fn is not None:
            try:
                steered = steer_fn(heard, warm=warm_check)
            except TypeError:
                steered = steer_fn(heard)
            if steered:
                with self.lock:
                    if not warm_check:
                        self.quiet_turn = False
                self._set_state()
                return
        with self.lock:
            self.quiet_turn = warm_check
            self.turn_seq += 1
            seq = self.turn_seq
        self.inbox.put(("utterance", heard, None, seq, warm_check, prev_lang if warm_check else None))
        self._set_state()

    def _log_turn(self, purpose, heard, carry):
        """One line per utterance: which rule ended it, pause, Smart Turn, STT time and mic peak."""
        ep, self.ep = self.ep, None
        rule = self.end_rule or "stopped"
        stt_dt = getattr(self.stt, "last_dt", 0.0) if self.stt else 0.0
        if ep is None:
            log.info("turn (%s): ended by %s; request %d words, %.1fs audio, stt %.2fs, peak %.1f dBFS",
                     purpose, rule, len(heard.split()), len(self.utt) * F, stt_dt, self.peak_db)
            return
        score = "-" if ep.score is None else f"{ep.score:.2f}"
        log.info("turn (%s, %s pauses): ended by %s after a %.2fs pause; smart turn %s (all %s)%s; pauses talked "
                 "through: %d; request %d words, %d chars, %.1fs audio, stt %.2fs, peak %.1f dBFS%s",
                 purpose, ep.name, rule, ep.pause, score, ep.scores,
                 ", ends on a dangling word" if ep.dangling else "", ep.resumes,
                 len(heard.split()), len(heard), len(self.utt) * F, stt_dt, self.peak_db,
                 f"; joined to the {len(carry.split())} words before a pause" if carry else "")

    def _activate_turn(self):
        """Promote a quiet warm-check turn into a live visible turn once the brain commits to speaking or acting."""
        with self.lock:
            if not getattr(self, "quiet_turn", False):
                return
            self.quiet_turn = False
            if getattr(self, "_pending_heard", None) is not None:
                self.heard = self._pending_heard
                self._pending_heard = None
        if self.cfg.get("duck", True):
            threading.Thread(target=self.ducker.duck, daemon=True).start()
        self._set_state()

    def _enter_warm(self, quiet=True):
        """Stage 2 continuation: restore audio volume & dim the top strip, but stay quietly ready for
        WARM_S seconds so the caller can continue without saying the wake word (guarded by CAM++ + DDSD)."""
        with self.lock:
            self.mode = "warm"
            self.purpose = None
            self.barge = 0
            self.warm_voiced = 0
            self.is_warm = False
            self.quiet_turn = False
            self._pending_heard = None
            self.level = 0.0
            self.warm_until = time.monotonic() + WARM_S
            self.in_conversation = True
        self.wake.reset()
        self.vad.reset()
        threading.Thread(target=lambda: (self.speaker.wait(5), self.ducker.restore()), daemon=True).start()
        self._set_state()
        log.info("warm continuation window open (%.0fs)", WARM_S)

    def _resume_warm(self):
        """Return quietly to the remaining warm window after ignoring room chatter."""
        with self.lock:
            self.quiet_turn = False
            self._pending_heard = None
            alive = self.in_conversation and self.cfg.get("follow_up", True) and time.monotonic() < self.warm_until
            if alive:
                self.mode = "warm"
                self.purpose = None
                self.is_warm = False
                self.warm_voiced = 0
                self.level = 0.0
        if alive:
            self._set_state()
        else:
            self.end_conversation(quiet=True)

    def end_conversation(self, quiet=False):
        with self.lock:
            self.mode = "idle"
            self.purpose = None
            self.barge = 0
            self.warm_voiced = 0
            self.is_warm = False
            self.quiet_turn = False
            self._pending_heard = None
            self.level = 0.0
            self.warm_until = 0.0
            was = self.in_conversation
            self.in_conversation = False
        self.wake.reset()
        waiting = self.brain.working()           # ("one moment": more is coming)
        if was and not quiet and not waiting and self.cfg.get("chimes", True):
            chime(self.speaker, "done")
        threading.Thread(target=lambda: (self.speaker.wait(5), self.ducker.restore()), daemon=True).start()
        self._set_state()

    # ---------------------------------------------------------------- thinking and speaking (worker thread)
    def speak(self, text, cancel, tag="speech"):
        if cancel.is_set():
            return
        if not self.heavy.is_set():
            self.load_heavy()                    # (an announcement after a quiet spell: the mouth waits for it)
        self.said = text
        if self._reply_lang is None:
            self._reply_lang = guess_language(text, self.heard_language)
        try:
            self.mouth.say(text, self._reply_lang, tag=tag)   # (pinned per turn: loanwords never flip accents)
        except TypeError:
            self.mouth.say(text, self._reply_lang)

    def _worker(self):
        while True:
            item = self.inbox.get()
            kind = item[0]
            with self.lock:
                capturing = self.mode == "capture"
            if kind in ("announce", "job", "brain") and capturing:
                time.sleep(0.5)                 # (the user is talking: hold the news)
                self.inbox.put(item)
                continue
            try:
                if kind == "utterance":
                    self._answer(
                        item[1], item[2],
                        item[3] if len(item) > 3 else None,
                        warm=bool(item[4]) if len(item) > 4 else False,
                        prev_lang=item[5] if len(item) > 5 else None,
                    )
                elif kind == "stopped":
                    self._ack_stopped()
                elif kind == "announce":
                    self._announce(item[1])
                elif kind == "job":
                    self._job_done(item[1])
                elif kind == "brain":
                    self._brain_turn()
            except Exception as e:
                log.exception("worker: %s", e)
                self._trouble(e)

    def _ack_stopped(self):
        with self.lock:
            if self.mode == "capture":
                return
            cancel, _ = self.new_turn_cancels()
            self.quiet_turn = False
            self._pending_heard = None
            self.mode = "busy"
        self.mouth.spoken = []
        self._reply_lang = None
        self._set_state()
        lang = self.heard_language or self.cfg.get("language") or "en"
        ack = _STOP_ACK.get(lang, _STOP_ACK["en"])
        self.speak(ack, cancel)
        self.mouth.wait()
        if cancel.is_set():
            return
        self.last_assistant = ack
        self.mouth.spoken = []
        # After "stop" the next words are mostly for the room ("you still talk to it like..."), not a new request:
        # the guarded warm window, where a real request (a command, a question, its name) still gets through.
        if self.in_conversation and self.cfg.get("follow_up", True):
            self._enter_warm(quiet=True)
        else:
            self.end_conversation()

    def _answer(self, text, reply, seq=None, warm=False, prev_lang=None):
        with self.lock:
            if seq is not None and seq != self.turn_seq:
                return                          # (they went on talking: the longer request comes next)
            if self.mode == "capture":
                return                          # (never clobber an active capture)
            cancel, hard_cancel = self.new_turn_cancels()
            self.quiet_turn = bool(warm)
            if not warm:
                self._pending_heard = None
            self.mode = "busy"
        self.mouth.spoken = []
        self._reply_lang = None
        self._set_state()
        if self.no_key:
            self._check_key()
        if self.no_key:
            if warm:
                with self.lock:
                    self.quiet_turn = False
                    self._pending_heard = None
                if prev_lang is not None:
                    self.heard_language = prev_lang
                self._resume_warm()
                return
            self.speak(self.brain.missing, cancel)
            out = {"end": True}
        else:
            try:
                try:
                    out = self.brain.respond(
                        text, cancel, hard_cancel,
                        warm=warm,
                        before_speaking=self._activate_turn if warm else None,
                    )
                except TypeError:
                    out = self.brain.respond(text, cancel, hard_cancel)
            except Exception as e:
                if warm and getattr(self, "quiet_turn", False):
                    log.warning("quiet warm-check failed (staying silent): %s", e)
                    if prev_lang is not None:
                        self.heard_language = prev_lang
                    self._resume_warm()
                    return
                raise
        if not (cancel.is_set() or hard_cancel.is_set()):
            self.mouth.wait()
        spoken_text = " ".join(self.mouth.spoken).strip()
        if reply:
            reply.put(spoken_text)
        if cancel.is_set() or hard_cancel.is_set():
            if spoken_text and hasattr(self.brain, "note_cut_off"):
                self.brain.note_cut_off(spoken_text)
            return                              # (interrupted: the hearing loop has taken over)
        if out.get("ignored"):
            log.info("warm utterance ignored silently: %r", text)
            if prev_lang is not None:
                self.heard_language = prev_lang
            self._resume_warm()
            return
        if getattr(self, "quiet_turn", False):
            self._activate_turn()
        self._after_speaking(out.get("end"), cancel)

    def _after_speaking(self, end, cancel=None):
        if cancel is not None and cancel.is_set():
            return
        mouth = getattr(self, "mouth", None)
        if mouth is not None and getattr(mouth, "spoken", None):
            self.last_assistant = " ".join(mouth.spoken).strip()
            mouth.spoken = []                   # (reply finished cleanly: never falsely marked cut off later)
        if end or not self.cfg.get("follow_up", True) or not self.in_conversation:
            self.end_conversation()
            return
        if self.brain.working():
            # Background work is running: stay quietly ready in guarded Warm mode (CAM++ + DDSD) so the caller
            # can layer another command dynamically while ambient room chatter is ignored.
            self._enter_warm(quiet=True)
            return
        if getattr(self.brain, "pending_output", lambda: False)() or (hasattr(self, "inbox") and not self.inbox.empty()):
            return                              # (another turn is already ready: don't steal the mic)
        time.sleep(0.15)                        # (the tail of its own voice)
        with self.lock:
            if (cancel is not None and cancel.is_set()) or self.mode != "busy" or not self.in_conversation:
                return
            if getattr(self.brain, "pending_output", lambda: False)() or (hasattr(self, "inbox") and not self.inbox.empty()):
                return
        last_txt = getattr(self, "last_assistant", "") or ""
        hot_s = FOLLOW_UP_QUESTION_S if ("?" in last_txt or "¿" in last_txt) else FOLLOW_UP_S
        if getattr(self.mic, "source", None) == AEC_SOURCE:
            # With WebRTC AEC active, keep a short preroll so speech starting right at the tail of TTS isn't eaten.
            self.begin_capture("command", hot_s, preroll=True, preroll_s=0.40, skip=_frames(0.08), follow=True)
        else:
            self.mic.drain()
            self.begin_capture("command", hot_s, follow=True)

    def _announce(self, text):
        cancel, _ = self.new_turn_cancels()
        with self.lock:
            idle = self.mode in ("idle", "warm")
            self.quiet_turn = False
            self._pending_heard = None
            self.mode = "busy"
        if idle and self.cfg.get("duck", True):
            self.ducker.duck()
        self.mouth.spoken = []
        self._reply_lang = None
        self.speak(text, cancel)
        self.mouth.wait()
        self.mouth.spoken = []
        if idle:
            self.end_conversation(quiet=True)
        else:
            with self.lock:
                self.mode = "busy"

    def _brain_turn(self):
        """Claude Code spoke up by itself (a background subagent finished): say it, then listen for a reply."""
        cancel, hard_cancel = self.new_turn_cancels()
        self.mouth.spoken = []
        self._reply_lang = None
        with self.lock:
            was_idle = self.mode in ("idle", "warm")

        def before_speaking():
            with self.lock:
                self.quiet_turn = False
                self._pending_heard = None
                self.mode = "busy"
            if was_idle and self.cfg.get("duck", True):
                self.ducker.duck()
            self.in_conversation = True          # (so a reply needs no wake word)
            self._set_state()
        out = self.brain.background_turn(cancel, before_speaking, hard_cancel)
        if not out.get("spoke"):
            return
        if not (cancel.is_set() or hard_cancel.is_set()):
            self.mouth.wait()
        if cancel.is_set() or hard_cancel.is_set():
            spoken_text = " ".join(self.mouth.spoken).strip()
            if spoken_text and hasattr(self.brain, "note_cut_off"):
                self.brain.note_cut_off(spoken_text)
            return
        self._after_speaking(out.get("end"), cancel)

    def _job_done(self, job):
        """A subagent finished: the brain tells the user the outcome in a few words (a quick lookup was announced
        with a short cue, so it comes back without a chime or a notification)."""
        quick = job.get("size") == "quick"
        if not quick:
            subprocess.run(["notify-send", "-a", "Voice Agent", "-i", "audio-input-microphone",
                            f"Claude Code: {job['title']} ({job['status']})",
                            job["spoken"] + "\n\nFull result: ~/.local/state/rice/voice/jobs/"],
                           capture_output=True, timeout=5, check=False)
        cancel, hard_cancel = self.new_turn_cancels()
        with self.lock:
            was_idle = self.mode in ("idle", "warm")
            self.quiet_turn = False
            self._pending_heard = None
            self.mode = "busy"
        self._set_state()
        if was_idle and self.cfg.get("duck", True):
            self.ducker.duck()
        if not quick and self.cfg.get("chimes", True):
            chime(self.speaker, "job")
        self.mouth.spoken = []
        self.in_conversation = True              # (so a reply needs no wake word)
        out = {"end": False}
        try:
            if self.no_key:
                raise RuntimeError("no API key")
            self.brain.spoken_this_turn = False
            out = self.brain.job_finished(job, cancel, hard_cancel)
        except Exception as e:
            log.warning("the brain couldn't report job %s: %s", job["id"], e)
        if not self.brain.spoken_this_turn and not (cancel.is_set() or hard_cancel.is_set()):
            self.speak(job["spoken"], cancel)    # (the subagent's own SPOKEN line)
        if not (cancel.is_set() or hard_cancel.is_set()):
            self.mouth.wait()
        if cancel.is_set() or hard_cancel.is_set():
            spoken_text = " ".join(self.mouth.spoken).strip()
            if spoken_text and hasattr(self.brain, "note_cut_off"):
                self.brain.note_cut_off(spoken_text)
            return
        self._after_speaking(out.get("end"), cancel)

    def _trouble(self, e):
        import anthropic
        msg = getattr(e, "spoken", None) or "Something went wrong."
        if isinstance(e, anthropic.AuthenticationError):
            msg = "My API key was refused."
            self.no_key = True
        elif isinstance(e, anthropic.RateLimitError):
            msg = "Rate limited. Try again in a minute."
        elif isinstance(e, anthropic.APIConnectionError):
            msg = "I can't reach Anthropic."
        elif isinstance(e, anthropic.APIStatusError) and "credit balance" in str(e).lower():
            msg = "The API account is out of credits."
        cancel = self.new_cancel()
        if self.cfg.get("chimes", True):
            chime(self.speaker, "error")
        self.mouth.spoken = []
        self.speak(msg, cancel)
        self.mouth.wait()
        self.end_conversation(quiet=True)

    def _make_brain(self):
        """Claude Code (its harness, on the user's sign-in) unless the settings ask for the API or it's missing."""
        if self.cfg.get("engine", "claude_code") == "claude_code":
            brain = CodeBrain(self)
            if brain.available():
                return brain
            log.warning("Claude Code isn't installed: using the Claude API")
        return Brain(self)

    def _check_key(self):
        if self.brain.engine == "claude_code":
            self.no_key = not self.brain.available()
            return
        try:
            key = config.api_key()
        except Exception as e:
            log.warning("%s", e)
            key = None
        profile = (config.HOME / ".config/anthropic/credentials").is_dir()
        self.no_key = not (key or os.environ.get("ANTHROPIC_API_KEY") or profile)
        if self.no_key:
            log.warning("no Anthropic credentials: run `atom-voice key` (or `ant auth login`)")
        elif self.brain.client is None or key:
            self.brain.client = None             # (reconnects with the key on the next answer)

    # ---------------------------------------------------------------- confirmations, timers, jobs
    def confirm(self, question, cancel):
        """Ask out loud and wait for a spoken answer; True only for a clear yes (none while they're saying something
        else: what they say goes to the brain, not to this question)."""
        with self.lock:
            if self.mode == "capture":
                return False
        self.speak(question, cancel)
        self.mouth.wait()
        if cancel.is_set():
            return False
        box = queue.Queue()
        self.confirm_box = box
        time.sleep(0.15)
        self.mic.drain()
        self.begin_capture("confirm", 6.0)
        try:
            answer = box.get(timeout=25)
        except queue.Empty:
            answer = ""
        self.confirm_box = None
        with self.lock:
            self.mode = "busy"
        ok = is_yes(answer) and not cancel.is_set()
        log.info("confirm %r -> %r: %s", question, answer, ok)
        return ok

    def timer(self, seconds, label):
        t = threading.Timer(seconds, lambda: self.inbox.put(("announce", f"Reminder: {label}.")))
        t.daemon = True
        t.start()

    def on_job_done(self, job):
        self.inbox.put(("job", job))

    # ---------------------------------------------------------------- settings, state, control socket
    def _maybe_reload(self):
        m = config.settings_mtime()
        if m == self.cfg_mtime:
            return
        self.cfg_mtime = m
        old, self.cfg = self.cfg, config.load()
        if (old.get("voice"), old.get("language")) != (self.cfg.get("voice"), self.cfg.get("language")):
            engine, _ = voice_for(self.cfg.get("voice"), self.cfg.get("language") or "en")
            if not (config.model_path(engine) / ".ok").exists():
                log.info("the new voice needs the %s model: restarting to download it", engine)
                os._exit(75)                     # (systemd restarts the unit; the launcher downloads it)
            threading.Thread(target=self._swap_voice, daemon=True).start()
        name = str(self.cfg.get("name") or "Jarvis")
        if (name, self.cfg.get("wake_threshold")) != (self.name, old.get("wake_threshold")):
            has_custom = custom_wake_path(name).is_file() and config.model_path("oww_mel").is_file() and config.model_path("oww_emb").is_file()
            if name.strip().lower() != "jarvis" and not has_custom and not (config.model_path("kws") / ".ok").exists():
                log.info("the name %r needs the keyword spotter's model: restarting to download it", name)
                os._exit(75)
            self.name = name
            self.jobs.name = name
            self.wake = self._make_wake()
            log.info("now answering to %r (%s)", name, type(self.wake).__name__)
        if old.get("engine") != self.cfg.get("engine"):
            brain, self.brain = self.brain, self._make_brain()
            threading.Thread(target=brain.close, daemon=True).start()
            self._check_key()
        elif old != self.cfg:
            self.brain.reset()                   # (the next conversation picks the changes up)
        if old != self.cfg:
            log.info("settings reloaded")

    def _swap_voice(self):
        if not self.heavy.is_set():
            return                               # (the next load picks the new voice up)
        v = Voice(self.cfg.get("voice"), self.cfg.get("language") or "en")
        with self.lock:
            if self.heavy.is_set():
                self.voice = v
                self.mouth.voice = v
                self.tts_emb = None

    def _on_clip(self, tag, samples, rate):
        """The speaker started a clip, or ran dry: say so in the state file at once (it said "speaking" only at
        the next 2 s housekeeping), with the speech's loudness so the top strip's light can follow the voice."""
        self.speech = ({"t0": round(time.time(), 3), "hz": 20, "env": loudness(samples, rate, 20)}
                       if tag in ("speech", "filler") else None)
        self._set_state()

    def _set_state(self, **extra):
        with self.lock:
            mode = self.mode
            warm_cap = mode == "capture" and getattr(self, "is_warm", False)
            quiet_turn = mode == "busy" and getattr(self, "quiet_turn", False)
        working = bool(getattr(self.brain, "working", lambda: False)()
                       or (hasattr(self, "jobs") and self.jobs.running()))
        active_turn = bool(getattr(self.brain, "is_busy", lambda: False)()) and not quiet_turn
        if mode == "capture" and not warm_cap:
            state = "listening"
        elif (mode == "busy" and not quiet_turn) or active_turn:
            state = "speaking" if self.speaker.busy() else "thinking"
        elif working:
            state = "working"
        elif mode == "warm" or warm_cap or quiet_turn:
            state = "warm"
        else:
            state = "idle"
        doc = {"state": state, "working": working,
               "mic": self.mic.source or extra.get("mic", "none"), "muted": self.muted,
               "no_key": self.no_key, "engine": self.brain.engine, "wake": type(self.wake).__name__,
               "models": "loaded" if self.heavy.is_set() else "loading" if self.loading else "unloaded",
               "heard": self.heard, "said": self.said, "jobs": self.jobs.summary(),
               "speech": self.speech if state == "speaking" else None,
               "level": self.level if state in ("listening", "warm") else 0.0,
               "waiting": self.waiting if state == "listening" else None,
               "ts": time.time()}
        self.shown = (self.level, self.waiting)
        text = json.dumps(doc)
        with STATE_LOCK:
            if text != self.state_out:
                self.state_out = text
                tmp = config.RUNTIME / "state.json.tmp"
                try:
                    tmp.write_text(text)
                    tmp.replace(config.RUNTIME / "state.json")
                except OSError as e:                     # (the bar's status only: never worth stopping for)
                    log.warning("can't write state.json: %s", e)
        return doc

    def _write_state(self):
        try:
            if self.mic.source:
                self.muted = source_muted(self.mic.source)
            self.high_latency_sink = sink_is_high_latency()
        except Exception:
            pass
        self._set_state()

    def _control(self):
        path = config.RUNTIME / "control.sock"
        path.unlink(missing_ok=True)
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(str(path))
        os.chmod(path, 0o600)
        srv.listen(4)
        while True:
            conn, _ = srv.accept()
            threading.Thread(target=self._serve, args=(conn,), daemon=True).start()

    def _serve(self, conn):
        with conn:
            try:
                data = b""
                while not data.endswith(b"\n"):
                    chunk = conn.recv(65536)
                    if not chunk:
                        break
                    data += chunk
                req = json.loads(data or b"{}")
                cmd = req.get("cmd")
                if cmd == "wake":
                    self.wake_up()
                    out = {"ok": True}
                elif cmd == "stop":
                    self.hard_interrupt()
                    self.end_conversation(quiet=True)
                    out = {"ok": True}
                elif cmd == "say":
                    self.inbox.put(("announce", str(req.get("text", ""))))
                    out = {"ok": True}
                elif cmd == "ask":
                    reply = queue.Queue()
                    self.in_conversation = True
                    self.inbox.put(("utterance", str(req.get("text", "")), reply))
                    out = {"said": reply.get(timeout=110)}
                elif cmd == "reload_wake":
                    with self.lock:
                        self.wake = self._make_wake()
                    out = {"ok": True, "neural": getattr(self.wake, "is_neural", False),
                           "wake": type(self.wake).__name__}
                elif cmd == "status":
                    out = self._set_state()
                else:
                    out = {"error": f"unknown command {cmd!r}"}
            except Exception as e:
                out = {"error": str(e)}
            conn.sendall((json.dumps(out) + "\n").encode())
