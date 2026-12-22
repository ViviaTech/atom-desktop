"""The brain as a Claude Code session: `claude -p` kept running in stream-json mode, so the assistant has Claude
Code's whole harness (its tools, subagents, CLAUDE.md and memory, hooks, permission rules) and runs on the user's
own Claude Code sign-in.

    the rules   modules/voice/jarvis.md (how it talks and works), the user's persona.md and its notes, added to
                Claude Code's system prompt (--append-system-prompt)
    its tools   Claude Code's own, plus the voice tools (mcp__jarvis__*: desktop controls, status, the screen,
                timers, notes, ending the conversation), served from this process over Claude Code's control
                protocol (an "sdk" MCP server: its JSON-RPC arrives as control requests on stdout)
    subagents   Claude Code's Agent tool, in the background; when one ends Claude Code starts a turn by itself, and
                what it says is spoken (the agent's "brain" inbox item)
    big jobs    with T3 Code installed (setting t3_jobs), T3 Code threads the user can watch and continue there, each
                able to run agents on other harnesses: `t3 thread start ... --wait` as a background Bash command,
                whose end starts a turn the same way

A session lives while the conversation does. After a few quiet minutes with no subagent still running it closes,
and the next wake word starts a fresh one (while the user is still talking, so it's ready when they're done).
"""
import json
import logging
import os
import queue
import random
import re
import shutil
import signal
import subprocess
import threading
import time
from pathlib import Path

from . import config, consent, tools
from .text import Splitter

log = logging.getLogger("atomvoice.claude")

RULES = config.MODULE / "jarvis.md"
LANGUAGES = {"en": "English", "pt": "European Portuguese", "es": "Spanish"}
SERVER = "jarvis"
EFFORT = "medium"
STALE_S = 6 * 60                       # quiet time before a conversation's session closes
TERMINAL = {"completed", "failed", "stopped", "killed"}
TURN_LIMIT_S = 15 * 60
BLOATED = 150_000                      # a conversation this big isn't kept around for long
SLOW_S = 3.5                           # a tool starting this long into a silent turn: say "One moment." first
BASH_TIMEOUT_MS = 30_000               # a foreground Bash call with no timeout of its own stops blocking after this
QUICK_TOOLS = {f"mcp__{SERVER}__{t}" for t in (
    "desktop_action", "window_control", "desktop_input", "device_control",
    "set_timer", "remember", "end_conversation", "ignore_utterance",
)}
WARM_NOTE = (
    "Warm-listen (no wake word): the user may be talking to someone else in the room, on voice chat/Discord, "
    "or thinking aloud. If this is NOT addressed to you or continuing your conversation, call ignore_utterance "
    "immediately with NO spoken text before or after it; otherwise answer normally."
)
_FILLER_WAIT = {
    "en": (
        "Give me a sec.",
        "Hang on.",
        "One sec.",
        "Checking that now.",
        "Let me take a look.",
        "Working on it.",
        "Just a second.",
        "Bear with me.",
    ),
    "es": (
        "Un segundo.",
        "Dame un momento.",
        "Lo miro ahora.",
        "Enseguida.",
        "Ahora mismo.",
        "Déjame ver.",
    ),
    "pt": (
        "Um segundo.",
        "Já vejo isso.",
        "Só um instante.",
        "Deixa-me ver.",
        "Estou a tratar.",
        "Espera só um segundo.",
    ),
}
_FILLER_JOB = {
    "en": (
        "On it.",
        "Got it, I'm on it.",
        "Starting on that now.",
        "Consider it handled.",
        "Right away.",
        "Getting that going.",
    ),
    "es": (
        "En ello.",
        "Marchando.",
        "Me pongo con eso.",
        "Ya lo lanzo.",
        "Hecho, ya está en marcha.",
    ),
    "pt": (
        "Já trato disso.",
        "A tratar disso.",
        "Já está a andar.",
        "Deixa comigo.",
        "Já vou lançar isso.",
    ),
}
_FILLER_STEER = {
    "en": ("Got it.", "Heard you.", "Noted.", "On it.", "Sure thing."),
    "es": ("Recibido.", "Vale, oído.", "Anotado.", "En ello."),
    "pt": ("Recebido.", "Certo, já trato.", "Anotado.", "Já vou a isso."),
}
# in front of every turn: concise rules the model keeps top-of-mind
REMINDER = ("voice: reply out loud in the user's language, warm, concise and varied (no repetitive stock lines, no paths "
            "or offers); do desktop/window/browser/media/device multi-step tasks yourself with mcp__jarvis__* tools "
            "(skip AGENTS.md for desktop use, verify every step; run delayed/wait steps in the background so you stay "
            "free); only call end_conversation when they explicitly wrap up; heavy coding/debugging/research jobs = "
            "ask Sonnet or Opus unless named, then {jobs}")
T3_HOME = Path(os.environ.get("T3CODE_HOME") or config.HOME / ".t3")
T3_MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2", "claude-haiku-5-5"]   # (if T3's can't be read)


def claude_path():
    return shutil.which("claude") or next((str(p) for p in [config.HOME / ".local/bin/claude"] if p.exists()), None)


def t3_command():
    """How to run T3 Code's CLI: "t3" when it's on PATH, else its full path; None without T3 Code."""
    if shutil.which("t3"):
        return "t3"
    return next((str(p) for p in [T3_HOME / "bin/t3"] if p.exists()), None)


def t3_models():
    """The Claude models T3 Code offers now (from its model manifest), as `t3 thread start --model` takes them."""
    try:
        d = json.loads((T3_HOME / "userdata/model-manifest.json").read_text())
        ids = [m for m in d["manifest"]["currentModels"]["claudeAgent"] if isinstance(m, str) and m.isascii()]
    except (OSError, ValueError, KeyError, TypeError):
        ids = []
    return ids or T3_MODELS


class Trouble(RuntimeError):
    """A failure, with the few words to say about it."""

    def __init__(self, spoken, detail=""):
        super().__init__(detail or spoken)
        self.spoken = spoken


def trouble_from(text):
    t = (text or "").lower()
    if any(k in t for k in ("/login", "oauth", "not logged in", "authentication", "invalid api key")):
        return Trouble("Claude Code needs you to sign in again.", text)
    if any(k in t for k in ("usage limit", "rate limit", "rate_limit", "429")):
        return Trouble("I've hit the Claude usage limit.", text)
    if any(k in t for k in ("overloaded", "529")):
        return Trouble("Claude is overloaded. Try again in a minute.", text)
    return Trouble("Something went wrong.", text)


# ---------------------------------------------------------------- the voice tools (MCP, served in-process)
def _tool(name, desc, props, required):
    return {"name": name, "description": desc, "_meta": {"anthropic/alwaysLoad": True},   # (never behind tool search)
            "inputSchema": {"type": "object", "properties": props, "required": required,
                            "additionalProperties": False}}


def tool_list():
    risky = [k for k, v in tools.ACTIONS.items() if v[2]]
    return [
        _tool("check_system",
              "Instant read-only look at the machine. Areas: overview (load, memory, failed units, shell, GPU, disk), "
              "desktop (plasmashell and KWin health, Atom's doctor), audio, gpu, network, disk, errors (recent "
              "journal errors and crashes), processes (what's using CPU and memory), updates.",
              {"area": {"type": "string", "enum": list(tools.AREAS)}}, ["area"]),
        _tool("desktop_action",
              "Quick desktop controls: " + "; ".join(f"{k} = {v[0]}" for k, v in tools.ACTIONS.items())
              + f". {', '.join(risky)}: just call it. When the user didn't plainly ask for it, the system asks them for "
              "a spoken yes by itself.",
              {"action": {"type": "string", "enum": list(tools.ACTIONS)}}, ["action"]),
        _tool("look_at_screen",
              "A screenshot of the active monitor, all monitors, or a named monitor ('tv', 'main', 'left', 'laptop'). "
              "Use when they mention something on screen or to verify playback/fullscreen.",
              {"question": {"type": "string", "description": "what to look for"},
               "screen": {"type": "string", "description": "optional monitor: '', 'tv', 'main', 'left', 'laptop', 'all'"}},
              ["question"]),
        _tool("window_control",
              "Inspect or control desktop windows via KWin 6: list (active screens + windows), focus, move (to a named "
              "screen like 'tv', 'main', 'left', 'laptop', '4k', '1440p'), fullscreen, unfullscreen, maximize, "
              "minimize, close (the system asks the user first when they didn't ask for it).",
              {"action": {"type": "string",
                          "enum": ["list", "focus", "move", "fullscreen", "unfullscreen", "maximize", "minimize", "close"]},
               "match": {"type": "string", "description": "substring of app class or window title ('zen', 'youtube')"},
               "window_id": {"type": "string", "description": "exact KWin internalId from list, if known"},
               "screen": {"type": "string", "description": "target screen for move: 'tv', 'main', 'left', 'laptop', etc."}},
              ["action"]),
        _tool("open_app_or_url",
              "Open a URL in Zen browser or launch a desktop app, optionally placing and focusing it on a named screen "
              "('tv', 'main', 'left', 'laptop').",
              {"target": {"type": "string", "description": "URL (https://...) or app name ('zen', 'spotify', 'terminal')"},
               "screen": {"type": "string", "description": "optional target screen ('tv', 'main', 'left', 'laptop')"},
               "new_window": {"type": "boolean", "description": "open URL in a new window instead of a tab"}},
              ["target"]),
        _tool("youtube_search",
              "Search YouTube and return top results with exact title, channel, duration and watch URL so you can "
              "pick the right official video before opening it.",
              {"query": {"type": "string"},
               "limit": {"type": "integer", "description": "number of results (default 6)"}},
              ["query"]),
        _tool("desktop_input",
              "Send fast keyboard keys/shortcuts ('f' for YouTube fullscreen, 'k' or 'space' for play/pause, 'ctrl+w' "
              "to close a tab, 'ctrl+l', 'return') or type text into the focused window. Only browsers, media players, "
              "plain text and office apps take them: anything else (a terminal, an editor) is refused.",
              {"action": {"type": "string", "enum": ["key", "type"]},
               "keys": {"type": "string", "description": "space-separated key steps for action='key', e.g. 'f' or 'ctrl+w'"},
               "text": {"type": "string", "description": "literal text for action='type'"}},
              ["action"]),
        _tool("device_control",
              "Control display brightness (laptop + external DDC monitors), keyboard RGB ('laptop', 'razer', 'all'), "
              "QuadCast mic LED ('off', 'dim', or hex), or Atom room lights.",
              {"target": {"type": "string", "enum": ["brightness", "keyboard_lights", "mic_light", "room"]},
               "action": {"type": "string", "enum": ["status", "on", "off", "set", "dim", "auto"]},
               "value": {"type": "string", "description": "percentage 0..100, 'min'/'max', #RRGGBB color, or scene name"},
               "device": {"type": "string", "description": "optional device: 'all', 'laptop', 'razer', display number, or room label"}},
              ["target", "action"]),
        _tool("set_timer", "Speak a reminder after a delay (\"take the pizza out\" in 20 minutes).",
              {"minutes": {"type": "number"}, "label": {"type": "string"}}, ["minutes", "label"]),
        _tool("remember",
              "Keep a lasting note about the user or this machine (a preference, a name, a fact they asked you to "
              "keep). Notes are part of your instructions in future conversations.",
              {"fact": {"type": "string"}}, ["fact"]),
        _tool("end_conversation",
              "Stop listening for a reply ONLY when the user explicitly signs off (that's all, bye, goodnight, "
              "never mind, stop listening, 'thanks, that's everything', or 'no' to a follow-up). Never call this "
              "merely because a task finished or for a polite bare 'thank you' — keep the conversation open so they "
              "can verify the screen and follow up.", {}, []),
        _tool("ignore_utterance",
              "Silently ignore an utterance caught during quiet warm-listening (tagged [Warm-listen ...]) when it was "
              "NOT addressed to you — e.g. the user talking to someone else in the room, on voice chat/Discord, "
              "thinking aloud, or ambient TV audio. Call this immediately with NO spoken text before or after it. "
              "Never call this for real requests, follow-ups, or when your name was used.",
              {"reason": {"type": "string", "description": "optional 2-5 word log note (e.g. 'talking to roommate')"}},
              []),
    ]


# ---------------------------------------------------------------- one running `claude -p`
class Session:
    def __init__(self, cmd, on_turn, on_tool, on_permission=None):
        self.on_turn = on_turn            # Claude Code began a turn nobody was waiting for (a subagent ended)
        self.on_tool = on_tool            # (name, args) -> MCP tools/call result
        self.on_permission = on_permission   # (tool, input) -> None to allow, else why not (with prompts "host")
        self.events = queue.Queue()
        self.lock = threading.Lock()
        self.wlock = threading.Lock()
        self.consume = threading.Lock()   # one reader of the turns at a time
        self.busy = False                 # someone is reading the turns
        self.posted = False               # on_turn was called and not yet answered
        self.in_turn = False
        self.tasks = set()                # background subagents still running
        self.last = time.monotonic()
        self.context = 0                  # tokens in the last request: how big the conversation is
        self.n = 0
        self.err = []
        # A foreground Bash call without its own timeout gives up after BASH_TIMEOUT_MS (Claude Code moves it to the
        # background), not Claude Code's 2 min: a hung command (`read -t 2 </dev/zero` in zsh never returns) once
        # kept it deaf to "did you hear me?" for two minutes. Background jobs set their own timeout, so they're free.
        env = dict(os.environ, BASH_DEFAULT_TIMEOUT_MS=str(BASH_TIMEOUT_MS))
        self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                     text=True, bufsize=1, cwd=str(config.HOME), start_new_session=True, env=env)
        threading.Thread(target=self._read, name="claude-out", daemon=True).start()
        threading.Thread(target=self._errors, name="claude-err", daemon=True).start()

    def alive(self):
        return self.proc.poll() is None

    def stale(self):
        with self.lock:
            idle = not (self.busy or self.in_turn or self.tasks)
            bloated = self.context > BLOATED
        return idle and (time.monotonic() - self.last > STALE_S or (bloated and time.monotonic() - self.last > 90))

    def _write(self, obj):
        try:
            with self.wlock:
                self.proc.stdin.write(json.dumps(obj) + "\n")
                self.proc.stdin.flush()
        except (OSError, ValueError) as e:
            raise Trouble("Something went wrong.", f"Claude Code's input is closed: {e}") from e

    def send(self, text):
        self.last = time.monotonic()
        self._write({"type": "user", "message": {"role": "user", "content": text}, "parent_tool_use_id": None})

    def interrupt(self):
        self.n += 1
        try:
            self._write({"type": "control_request", "request_id": f"stop_{self.n}",
                         "request": {"subtype": "interrupt"}})
        except Trouble:
            pass

    def close(self):
        try:
            with self.wlock:
                self.proc.stdin.close()
            self.proc.wait(3)
        except (OSError, ValueError, subprocess.TimeoutExpired):
            try:
                os.killpg(self.proc.pid, signal.SIGTERM)
                self.proc.wait(5)
            except (OSError, subprocess.TimeoutExpired):
                os.killpg(self.proc.pid, signal.SIGKILL)

    # -------- reading
    def _errors(self):
        for line in self.proc.stderr:
            line = line.rstrip()
            if line:
                self.err = (self.err + [line])[-20:]
                log.debug("claude: %s", line)
        self.proc.stderr.close()

    def _read(self):
        for line in self.proc.stdout:
            try:
                m = json.loads(line)
            except ValueError:
                continue
            t = m.get("type")
            if t == "control_request":
                threading.Thread(target=self._control, args=(m,), daemon=True).start()
                continue
            if t == "control_response":
                r = m.get("response") or {}
                if r.get("subtype") == "error":
                    log.debug("control request %s: %s", r.get("request_id"), r.get("error"))
                continue
            if t == "system":
                self._track(m)
            if m.get("parent_tool_use_id") or t not in ("system", "stream_event", "assistant", "user", "result"):
                continue                  # (a subagent's own stream, keep-alives, rate limit notes)
            post = False
            with self.lock:
                if t == "system" and m.get("subtype") == "init":
                    self.in_turn = True
                    if not self.busy and not self.posted:
                        self.posted = post = True
                elif t == "result":
                    self.in_turn = False
                    self.last = time.monotonic()     # (quiet time counts from the last turn, not the last request)
                self.events.put(m)
            if post:
                self.on_turn()
        self.proc.stdout.close()
        self.events.put({"type": "eof"})
        log.info("Claude Code exited (%s)%s", self.proc.wait(), f": {self.err[-1]}" if self.err else "")

    def _track(self, m):
        sub, tid = m.get("subtype"), m.get("task_id")
        if not tid:
            return
        with self.lock:
            if sub == "task_started":
                self.tasks.add(tid)
            elif sub == "task_notification" or (sub == "task_updated" and
                                                 (m.get("patch") or {}).get("status") in TERMINAL):
                self.tasks.discard(tid)

    def claim(self):
        """Start reading the turns (the caller holds `consume`)."""
        with self.lock:
            self.busy = True
            self.posted = False

    def release(self):
        """Done reading: if another turn already began, someone must still read it."""
        with self.lock:
            self.busy = False
            more = self.in_turn or not self.events.empty()
            post = more and not self.posted
            self.posted = self.posted or post
        if post:
            self.on_turn()

    def pending(self):
        with self.lock:
            return self.in_turn or not self.events.empty()

    # -------- the voice tools
    def _control(self, m):
        req, rid = m.get("request") or {}, m.get("request_id")
        try:
            if req.get("subtype") == "can_use_tool" and self.on_permission:
                why = self.on_permission(req.get("tool_name"), req.get("input") or {})
                reply = {"behavior": "allow", "updatedInput": req.get("input") or {}} if why is None else \
                    {"behavior": "deny", "message": why}
            elif req.get("subtype") == "mcp_message" and req.get("server_name") == SERVER:
                reply = {"mcp_response": self._mcp(req.get("message") or {})}
            else:
                raise ValueError(f"unsupported request {req.get('subtype')}")
            out = {"type": "control_response", "response": {"subtype": "success", "request_id": rid,
                                                            "response": reply}}
        except Exception as e:
            out = {"type": "control_response", "response": {"subtype": "error", "request_id": rid, "error": str(e)}}
        try:
            self._write(out)
        except Trouble:
            pass

    def _mcp(self, msg):
        mid, method = msg.get("id"), msg.get("method")
        if mid is None:
            return {"jsonrpc": "2.0", "result": {}}          # (a notification: only acknowledged)
        if method == "initialize":
            result = {"protocolVersion": (msg.get("params") or {}).get("protocolVersion", "2025-06-18"),
                      "capabilities": {"tools": {}}, "serverInfo": {"name": SERVER, "version": "1.0"}}
        elif method == "tools/list":
            result = {"tools": tool_list()}
        elif method == "tools/call":
            p = msg.get("params") or {}
            result = self.on_tool(p.get("name"), p.get("arguments") or {})
        elif method == "ping":
            result = {}
        else:
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"no method {method}"}}
        return {"jsonrpc": "2.0", "id": mid, "result": result}


# ---------------------------------------------------------------- the brain
class CodeBrain:
    engine = "claude_code"
    missing = "I need Claude Code, signed in."
    permissions = ("auto", "none")       # --permission-mode, --permission-prompts (tests: "default", "host")

    def __init__(self, agent):
        self.agent = agent                # speak(), cfg, timer(), want_end, mouth, inbox
        self.session = None
        self.slock = threading.Lock()
        self._turn_lock = threading.Lock()
        self._active = None               # active foreground/background turn state for soft-interrupt & steering
        self.cut_off = ""
        self.last_said = ""
        self._last_filler = ""
        self.spoken_this_turn = False
        self.acted_this_turn = False
        self.exchange = consent.Exchange()   # what was really heard: decides what needs a yes first

    # -------- the session
    def available(self):
        return bool(claude_path())

    def command(self):
        cfg = self.agent.cfg
        name = str(cfg.get("name") or "Jarvis")
        model = cfg.get("brain") if cfg.get("brain") in ("haiku", "sonnet", "opus") else "sonnet"
        t3 = self.t3()
        cmd = [claude_path() or "claude", "-p", "--input-format", "stream-json", "--output-format", "stream-json",
               "--verbose", "--include-partial-messages", "--replay-user-messages",
               "--model", model, "--effort", EFFORT,
               "--permission-mode", self.permissions[0], "--permission-prompts", self.permissions[1],
               "--mcp-config",
               json.dumps({"mcpServers": {SERVER: {"type": "sdk", "name": SERVER, "alwaysLoad": True}}}),
               "--allowedTools", f"mcp__{SERVER}__*"] + ([f"Bash({t3} thread:*)"] if t3 else []) + [
               "--disallowedTools", "AskUserQuestion", "EnterPlanMode", "ExitPlanMode"]
        if not cfg.get("web_search", True):
            cmd += ["WebSearch", "WebFetch"]
        return cmd + ["--name", name, "--append-system-prompt", self.rules()]

    def t3(self):
        """The t3 command when big jobs run as T3 Code threads (the setting, and T3 Code installed), else None."""
        return t3_command() if self.agent.cfg.get("t3_jobs", True) else None

    def rules(self):
        cfg = self.agent.cfg
        name = str(cfg.get("name") or "Jarvis")
        t3 = self.t3()
        text = RULES.read_text()
        drop = "subagent" if t3 else "t3"                # (jarvis.md has both ways of running jobs: keep one)
        text = re.sub(rf"<!-- jobs:{drop} -->.*?(?=<!-- (?:jobs:\w+|end jobs) -->)", "", text, flags=re.S)
        text = re.sub(r"<!-- (?:jobs:\w+|end jobs) -->\n?", "", text)
        text = (text.replace("{t3}", t3 or "t3").replace("{t3_models}", ", ".join(t3_models()))
                .replace("{name}", name).replace("{language}", LANGUAGES.get(cfg.get("language"), "English")))
        parts = [text.strip(),
                 re.sub(r"<!--.*?-->", "", config.persona_text(name), flags=re.S).strip()]
        notes = config.memory_text().strip()
        if notes:
            parts.append("## Your notes (from remember)\n" + notes[-8000:])
        return "\n\n".join(parts)

    def warm(self):
        """Have a session starting (at the wake word: it's ready by the time the user has finished talking)."""
        try:
            self._session()
        except Exception as e:
            log.warning("can't start Claude Code: %s", e)

    def _session(self):
        with self.slock:
            s = self.session
            if s and s.alive() and not s.stale():
                return s
            if s:
                threading.Thread(target=s.close, daemon=True).start()
            if not self.available():
                raise Trouble(self.missing, "the claude command isn't installed")
            self.session = Session(self.command(), self._unprompted, self._tool, self.permission)
            self.cut_off = ""
            log.info("new conversation (Claude Code, %s)", self.agent.cfg.get("brain") or "sonnet")
            return self.session

    def reset(self):
        """Settings changed: the next conversation starts a fresh session (a running one finishes its work)."""
        with self.slock:
            s = self.session
            if s and not (s.tasks or s.busy or s.in_turn):
                self.session = None
                threading.Thread(target=s.close, daemon=True).start()

    def tidy(self, in_conversation):
        """Housekeeping: close a session that's gone quiet (a subagent still running keeps it open)."""
        with self.slock:
            s = self.session
            if s and not in_conversation and (s.stale() or not s.alive()):
                self.session = None
                threading.Thread(target=s.close, daemon=True).start()
                log.info("Claude Code session closed after a quiet spell (%d tokens)", s.context)

    def working(self):
        """True while a subagent runs (an answer is still coming)."""
        s = self.session
        return bool(s and s.alive() and s.tasks)

    def is_busy(self):
        """True while a foreground/background turn is actively running in `_speak_turns`."""
        with self._turn_lock:
            return self._active is not None

    def pending_output(self):
        """True when Claude Code already started or queued another turn on stdout."""
        s = self.session
        return bool(s and s.alive() and s.pending())

    def note_cut_off(self, spoken):
        """Remember what was spoken before the user talked over it (even when cut off during `mouth.wait()`)."""
        text = (spoken or "").strip()
        if text:
            self.cut_off = text[-300:]

    def unmute_active(self):
        """Unmute an active turn that was silenced by a false/empty barge-in so it finishes speaking."""
        with self._turn_lock:
            act = self._active
            if not act or act["hard_cancel"].is_set():
                return False
            act["speech_cancel"].clear()
            return True

    def _format_user_msg(self, said, note=""):
        head = (time.strftime("[%a %d %b, %H:%M") + "; "
                + REMINDER.format(jobs="a T3 Code thread" if self.t3() else "a background subagent") + "]")
        if self.cut_off:
            head += f" [You were cut off after saying: \"{self.cut_off}\"]"
            self.cut_off = ""
        if note:
            head += f" [{note}]"
        return f"{head}\n{said}"

    def steer(self, said, warm=False):
        """Send a new user request into an actively running turn without aborting ongoing tools.
        Returns True if delivered to the live turn, False if no turn is active."""
        with self._turn_lock:
            act = self._active
            if not act or act["hard_cancel"].is_set() or not act["session"].alive():
                return False
            note = (
                "Added while your previous request was still running (warm-listen, no wake word): if this was NOT "
                "addressed to you (e.g. talking to someone else or thinking aloud), call ignore_utterance silently "
                "and keep your current work going; otherwise handle this too without aborting earlier work."
                if warm else
                "Added while your previous request was still running: keep the earlier work going (do not abort it) "
                "and handle this too — run delayed or parallel steps in the background if needed."
            )
            msg = self._format_user_msg(said, note)
            entry = {"text": msg, "ts": time.monotonic(), "seen_activity": False, "acked": False, "warm": bool(warm)}
            act["pending_msgs"].append(entry)
            self.exchange.add(said)
            act["reset_quiet"] = True
            self.agent.want_end = False
            self.agent.want_ignore = False
            self.agent._reply_lang = None
            act["speech_cancel"].clear()
            s = act["session"]
        try:
            s.send(msg)
        except Trouble:
            with self._turn_lock:
                if act is self._active and entry in act["pending_msgs"]:
                    act["pending_msgs"].remove(entry)
            return False
        log.info("steered active turn with follow-up request (%d chars%s)", len(said), ", warm" if warm else "")
        return True

    def close(self):
        with self.slock:
            s, self.session = self.session, None
        if s:
            s.close()

    # -------- turns
    def respond(self, said, cancel, hard_cancel=None, warm=False, before_speaking=None):
        """Answer `said` out loud. `cancel` silences speech; only `hard_cancel` aborts Claude Code (`s.interrupt()`).
        `warm=True` tags the utterance for semantic DDSD (`ignore_utterance`) and delays `before_speaking()` until
        Claude commits to speaking or running a non-ignore tool.
        Returns {"end": bool, "ignored": bool}."""
        if hard_cancel is None:
            hard_cancel = cancel
        s = self._session()
        if not s.consume.acquire(timeout=20):
            raise Trouble("Something went wrong.", "the last turn never ended")
        s.claim()
        spoke = False
        try:
            self.agent.want_end = False
            self.agent.want_ignore = False
            self.exchange.start(said, "" if self.cut_off else getattr(self.agent, "last_assistant", ""))
            text = self._format_user_msg(said, WARM_NOTE if warm else "")
            s.send(text)
            spoke = self._speak_turns(s, cancel, hard_cancel, text, on_action=before_speaking)
        finally:
            self._done(s, hard_cancel)
        want_ignore = bool(getattr(self.agent, "want_ignore", False))
        ignored = bool(want_ignore or (warm and not spoke and not self.acted_this_turn and not self.agent.want_end))
        return {"end": self.agent.want_end, "ignored": ignored}

    def background_turn(self, cancel, before_speaking, hard_cancel=None):
        """Claude Code started a turn by itself (a subagent ended): say what it says. Returns {"spoke", "end"}."""
        if hard_cancel is None:
            hard_cancel = cancel
        s = self.session
        if not s or not s.consume.acquire(timeout=20):
            return {"spoke": False}
        s.claim()
        try:
            if not s.pending():
                return {"spoke": False}
            self.agent.want_end = False
            self.agent.want_ignore = False
            self.exchange.nobody()
            spoke = self._speak_turns(s, cancel, hard_cancel, None, before_speaking)
        finally:
            self._done(s, hard_cancel)
        return {"spoke": spoke, "end": self.agent.want_end}

    def _done(self, s, hard_cancel):
        with self._turn_lock:
            if self._active and self._active["session"] is s:
                self._active = None
        if hard_cancel.is_set() and s.alive():
            self.note_cut_off(" ".join(self.agent.mouth.spoken))
            s.interrupt()
            threading.Thread(target=self._drain, args=(s,), daemon=True).start()   # (keeps `consume` until done)
            return
        s.release()
        s.consume.release()

    def _drain(self, s):
        """After an explicit abort: let the cut-off turn end unheard."""
        try:
            end = time.monotonic() + 20
            while time.monotonic() < end:
                try:
                    m = s.events.get(timeout=0.2)
                except queue.Empty:
                    if not s.pending():
                        break
                    continue
                if m["type"] == "eof" or (m["type"] == "result" and not s.pending()):
                    break
        finally:
            s.release()
            s.consume.release()

    def _speak_turns(self, s, speech_cancel, hard_cancel, mine, before_speaking=None, on_action=None):
        """Speak what Claude Code says until it's done: past our own message (`mine`), any mid-turn steered
        messages, and every turn begun by then. Soft speech interruption (`speech_cancel`) mutes TTS without
        aborting in-flight tools; only `hard_cancel` exits early to interrupt Claude Code.
        Returns True if anything was said."""
        split = Splitter()
        seen = mine is None
        quiet = False                    # a background task or ignore_utterance: the rest of it stays unsaid
        spoke = False
        activated = False
        self.spoken_this_turn = False
        self.acted_this_turn = False
        ignore_tool = f"mcp__{SERVER}__ignore_utterance"
        start = time.monotonic()
        end = start + TURN_LIMIT_S
        act = {"session": s, "speech_cancel": speech_cancel, "hard_cancel": hard_cancel,
               "pending_msgs": [], "reset_quiet": False}
        with self._turn_lock:
            self._active = act

        def activate():
            nonlocal activated
            if activated or quiet or getattr(self.agent, "want_ignore", False):
                return
            activated = True
            self.acted_this_turn = True
            if on_action:
                on_action()

        def out_loud():
            nonlocal spoke
            activate()
            if not spoke and before_speaking:
                before_speaking()
            spoke = True
        act["out_loud"] = out_loud           # (a tool's yes or no question is spoken too: _allowed)

        def say(text, tag="speech"):
            if quiet or getattr(self.agent, "want_ignore", False) or speech_cancel.is_set() \
                    or hard_cancel.is_set() or not text.strip():
                return
            out_loud()
            self._say(text, speech_cancel, tag=tag)

        def mark_steer_activity(now, spoke_text=False):
            with self._turn_lock:
                for p in act["pending_msgs"]:
                    if now - p["ts"] >= 0.15:
                        p["seen_activity"] = True
                        if spoke_text:
                            p["acked"] = True

        last_result_at = 0.0
        while not hard_cancel.is_set():
            now = time.monotonic()
            need_steer_ack = False
            with self._turn_lock:
                if act["reset_quiet"]:
                    act["reset_quiet"] = False
                    quiet = False
                for p in act["pending_msgs"]:
                    if not p["acked"] and not p["seen_activity"] and not p.get("warm") and now - p["ts"] >= 2.5:
                        p["acked"] = True
                        need_steer_ack = True
                if last_result_at and not s.pending() and seen:
                    act["pending_msgs"] = [
                        p for p in act["pending_msgs"]
                        if not p["seen_activity"] and now - p["ts"] < 2.5
                    ]
                    if not act["pending_msgs"]:
                        self._active = None
                        return spoke
            if need_steer_ack:
                say(self._filler("steer"), tag="filler")
            if now > end:
                raise Trouble("That took too long.", "a turn ran past its limit")
            try:
                m = s.events.get(timeout=0.1)
            except queue.Empty:
                continue
            t = m["type"]
            now = time.monotonic()
            if t == "eof":
                raise trouble_from("\n".join(s.err[-5:]) or "Claude Code exited")
            if t == "user":
                last_result_at = 0.0
                txt = _text(m)
                if not seen and txt == mine:
                    seen = True
                else:
                    with self._turn_lock:
                        hit = next((p for p in act["pending_msgs"] if p["text"] == txt), None)
                        if hit is not None:
                            act["pending_msgs"].remove(hit)
                            quiet = False
                            self.spoken_this_turn = False
                            start = now
                            end = start + TURN_LIMIT_S
            elif t == "stream_event":
                last_result_at = 0.0
                e = m.get("event") or {}
                d = e.get("delta") or {}
                if e.get("type") == "content_block_delta" and d.get("type") == "text_delta":
                    chunk = d.get("text", "")
                    if chunk:
                        mark_steer_activity(now, spoke_text=True)
                    for sentence in split.feed(chunk):
                        say(sentence)
                elif e.get("type") == "content_block_start" and seen:
                    block = e.get("content_block") or {}
                    if block.get("type") == "tool_use":
                        mark_steer_activity(now)
                        tname = block.get("name") or ""
                        if tname == ignore_tool:
                            quiet = True
                        else:
                            activate()
                            slow = tname in ("Agent", "Task") or (
                                now - start > SLOW_S and tname not in QUICK_TOOLS)
                            if not self.spoken_this_turn and slow:
                                say(self._filler("wait"), tag="filler")
                elif e.get("type") in ("content_block_stop", "message_stop"):
                    for sentence in split.flush():
                        say(sentence)
            elif t == "assistant":
                last_result_at = 0.0
                mark_steer_activity(now)
                u = (m.get("message") or {}).get("usage") or {}
                if u:            # (per request; the turn's `result` adds up every request, which says nothing here)
                    s.context = sum(int(u.get(k) or 0) for k in
                                    ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
                for b in (m.get("message") or {}).get("content") or []:
                    if b.get("type") == "tool_use":
                        args = b.get("input") or {}
                        tname = b.get("name") or ""
                        log.info("tool %s %s", tname, json.dumps(args)[:200])
                        if tname == ignore_tool:
                            quiet = True
                        else:
                            activate()
                        if args.get("run_in_background") and not self.spoken_this_turn:
                            say(self._filler("job" if " thread " in str(args.get("command")) else "wait"), tag="filler")
                        if args.get("run_in_background") or (tname == f"mcp__{SERVER}__end_conversation" and spoke):
                            quiet = True     # (after "Canberra." + end_conversation, no second "Canberra.")
            elif t == "result":
                for sentence in split.flush():
                    say(sentence)
                quiet = False
                last_result_at = now
                u = m.get("usage") or {}
                log.info("turn: %.1fs, %s in (%s cached), %s out%s", (m.get("duration_ms") or 0) / 1000,
                         u.get("input_tokens"), u.get("cache_read_input_tokens"), u.get("output_tokens"),
                         f", error: {m.get('result')!r}" if m.get("is_error") else "")
                if m.get("is_error") and seen and not spoke and not speech_cancel.is_set():
                    raise trouble_from(str(m.get("result") or m.get("subtype")))
                with self._turn_lock:
                    # Steered messages consumed as in-turn queued_command attachments show assistant activity
                    # without always replaying a separate type=='user' event; prune them so turns never hang.
                    act["pending_msgs"] = [p for p in act["pending_msgs"] if not p["seen_activity"]]
                    done = seen and not act["pending_msgs"] and not s.pending()
                    if done:
                        self._active = None
                if done:
                    return spoke
        return spoke

    def _filler(self, kind):
        lang = getattr(self.agent, "heard_language", None) or self.agent.cfg.get("language") or "en"
        table = _FILLER_JOB if kind == "job" else _FILLER_STEER if kind == "steer" else _FILLER_WAIT
        choices = table.get(lang, table["en"])
        pool = [c for c in choices if c != self._last_filler] or list(choices)
        picked = random.choice(pool)
        self._last_filler = picked
        return picked

    def _say(self, text, cancel, tag="speech"):
        same = text.strip(" .!").lower() == self.last_said.strip(" .!").lower()
        if same and self.spoken_this_turn:
            return                                   # (no "One moment. One moment.")
        self.spoken_this_turn = True
        self.last_said = text
        try:
            self.agent.speak(text, cancel, tag=tag)
        except TypeError:
            self.agent.speak(text, cancel)

    def permission(self, tool, args):
        """A permission prompt (only with permissions[1] == "host"): None allows it, else the reason it's refused."""
        return "Nobody is at the keyboard to approve this."

    # -------- the voice tools
    def _allowed(self, key, asked, kind, what=""):
        """True when the user asked for this, or says yes to it now. The question needs a turn to be asked in: a
        subagent working on its own, with nobody talking, gets no yes."""
        if asked(self.exchange) or not self.agent.cfg.get("confirm", True):
            return True
        with self._turn_lock:
            act = self._active
        if not act:
            log.info("%s: not asked for, and no turn to ask in", key)
            return False
        ask = consent.question(kind, getattr(self.agent, "heard_language", "en"), what)

        def confirm():
            act["out_loud"]()
            return self.agent.confirm(ask, act["speech_cancel"])
        return self.exchange.ask(key, confirm)

    def _unprompted(self):
        self.agent.inbox.put(("brain",))

    def _tool(self, name, a):
        log.info("tool %s %s", name, json.dumps(a)[:200])
        try:
            content = self._run_tool(name, a)
            if isinstance(content, str):
                content = [{"type": "text", "text": content}]
            return {"content": content}
        except Exception as e:
            log.warning("tool %s failed: %s", name, e)
            return {"content": [{"type": "text", "text": f"failed: {e}"}], "isError": True}

    def _run_tool(self, name, a):
        ag = self.agent
        if name == "check_system":
            return tools.check_system(str(a.get("area")))
        if name == "desktop_action":
            action = str(a.get("action"))
            if action not in tools.ACTIONS:
                raise ValueError(f"unknown action {action!r}; use one of these names exactly: "
                                 f"{', '.join(tools.ACTIONS)}")
            _, fn, risky = tools.ACTIONS[action]
            if risky and not self._allowed(action, lambda heard: heard.asked_action(action), action):
                return tools.NO
            return fn()
        if name == "look_at_screen":
            return [{"type": "image", "data": tools.look_at_screen(str(a.get("screen") or "")), "mimeType": "image/jpeg"},
                    {"type": "text", "text": f"The user's screen. Look for: {a.get('question', '')}"}]
        if name == "window_control" and a.get("action") == "close":
            return tools.close_window(self._allowed, str(a.get("match") or ""), str(a.get("window_id") or ""))
        if name == "window_control":
            from . import desktop
            return desktop.window_control(str(a.get("action") or ""), str(a.get("match") or ""),
                                          str(a.get("window_id") or ""), str(a.get("screen") or ""))
        if name == "open_app_or_url":
            from . import desktop
            return desktop.open_app_or_url(str(a.get("target") or ""), str(a.get("screen") or ""),
                                           bool(a.get("new_window")))
        if name == "youtube_search":
            from . import desktop
            return desktop.youtube_search(str(a.get("query") or ""), int(a.get("limit") or 6))
        if name == "desktop_input":
            from . import desktop
            return desktop.desktop_input(str(a.get("action") or ""), str(a.get("keys") or ""),
                                         str(a.get("text") or ""))
        if name == "device_control":
            from . import desktop
            return desktop.device_control(str(a.get("target") or ""), str(a.get("action") or ""),
                                          str(a.get("value") or ""), str(a.get("device") or ""))
        if name == "set_timer":
            minutes = float(a.get("minutes") or 0)
            if not 0 < minutes <= 24 * 60:
                raise ValueError("minutes must be between 0 and 1440")
            ag.timer(minutes * 60, str(a.get("label") or "time's up"))
            return f"timer set for {minutes:g} minutes"
        if name == "remember":
            fact = str(a.get("fact") or "").strip()
            if not fact:
                raise ValueError("fact is empty")
            config.remember(fact)
            return "saved"
        if name == "end_conversation":
            if self.session and self.session.tasks and not self.session.busy:
                return "ignored: background subagent cannot end the main conversation"
            ag.want_end = True
            return "ok: say nothing more"
        if name == "ignore_utterance":
            if self.session and self.session.tasks and not self.session.busy:
                return "ignored: background subagent cannot ignore user utterances"
            reason = str(a.get("reason") or "").strip()
            log.info("utterance ignored by brain%s", f" ({reason})" if reason else "")
            ag.want_ignore = True
            # (a turn that ends with no text makes Claude Code ask for "a user-visible response": one more request,
            # ~3 s, and a stray "¿Sí?" in the conversation. A lone "…" ends it; nothing after ignore is spoken.)
            return "ok: ignored. End your turn now with exactly … and nothing else (it is never spoken)."
        raise ValueError(f"unknown tool {name}")


def _text(m):
    c = (m.get("message") or {}).get("content")
    if isinstance(c, str):
        return c
    return "".join(b.get("text", "") for b in c or [] if isinstance(b, dict))
