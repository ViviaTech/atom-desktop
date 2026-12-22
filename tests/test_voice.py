"""modules/voice: the manifest, the launcher's choices, and the text between the model and the voice (stdlib only:
the audio parts need the module's own venv and are checked by hand)."""
import importlib.machinery
import importlib.util
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VOICE = ROOT / "modules/voice"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(VOICE))

from atom import modules  # noqa: E402
import tempfile  # noqa: E402

from atomvoice import lexicon, norm, text  # noqa: E402

loader = importlib.machinery.SourceFileLoader("atom_voice_cli", str(VOICE / "bin/atom-voice"))
spec = importlib.util.spec_from_loader("atom_voice_cli", loader)
cli = importlib.util.module_from_spec(spec)
loader.exec_module(cli)


class Manifest(unittest.TestCase):
    def test_discovered_off_by_default(self):
        mod = modules.get("voice")
        self.assertIsNotNone(mod)
        self.assertIs(mod["default_enabled"], False)          # it listens to a mic and needs an API key: opt in
        self.assertEqual(mod["systemd"], ["atom-plasma-voice.service"])
        self.assertTrue(any(p.endswith("atom-plasma-voice.service") for p in mod["systemd_paths"]))

    def test_its_options_are_on_its_page_in_atom_settings(self):
        """Nothing of it is a look (its options change what it does), and each is under a heading."""
        mod = modules.get("voice")
        self.assertGreaterEqual(len(mod["schema"]), 16)
        for o in mod["schema"]:
            self.assertFalse(o["look"], o["key"])
            self.assertTrue(o["section"] and o["desc"], o["key"])
            if o["type"] == "choice":
                self.assertIn(o["default"], [x["value"] for x in o["options"]], o["key"])

    def test_models_are_pinned(self):
        spec = json.loads((VOICE / "models.json").read_text())
        for name in ("wake", "oww_mel", "oww_emb", "vad", "turn", "stt", "speaker", "kokoro", "supertonic"):
            self.assertRegex(spec[name]["sha256"], r"^[0-9a-f]{64}$", name)
            self.assertTrue(spec[name]["url"].startswith("https://"), name)
            self.assertNotIn("/main/", spec[name]["url"], name)          # a fixed revision, not a branch

    def test_requirements_pinned(self):
        for line in (VOICE / "requirements.txt").read_text().splitlines():
            if line.strip() and not line.startswith("#"):
                self.assertRegex(line, r"^[a-z0-9_-]+==[0-9.]+$")


class Launcher(unittest.TestCase):
    def test_tts_model_follows_language(self):
        self.assertEqual(cli.tts_model({"voice": "kokoro:bm_george", "language": "en"}), "kokoro")
        self.assertEqual(cli.tts_model({"voice": "kokoro:bm_george", "language": "pt"}), "supertonic")
        self.assertEqual(cli.tts_model({"voice": "supertonic:5", "language": "en"}), "supertonic")
        self.assertEqual(cli.needed_models({"voice": "kokoro:af_heart", "language": "en"}),
                         ["wake", "vad", "turn", "stt", "speaker", "kokoro"])

    def test_unit_runs_the_launcher(self):
        unit = (VOICE / "systemd/atom-plasma-voice.service").read_text()
        self.assertIn("modules/voice/bin/atom-voice run", unit)
        self.assertIn("%h/.local/bin", unit)                  # where `claude` lives, for the jobs


class Speech(unittest.TestCase):
    def test_sentences_come_out_as_they_end(self):
        s = text.Splitter()
        out = s.feed("Sure. The shell crashed a minute ago")
        self.assertEqual(out, ["Sure."])
        out = s.feed(", so I restarted it. Everything looks fine")
        self.assertEqual(out, ["The shell crashed a minute ago, so I restarted it."])
        self.assertEqual(s.flush(), ["Everything looks fine"])

    def test_first_piece_may_break_at_a_comma(self):
        s = text.Splitter()
        out = s.feed("Your GPU is at sixty one degrees and barely working, ")
        self.assertEqual(out, ["Your GPU is at sixty one degrees and barely working,"])

    def test_markdown_never_reaches_the_voice(self):
        self.assertEqual(text.speakable("**Done.** See `~/.config/x` or https://example.com"),
                         "Done. See /.config/x or a link")
        self.assertEqual(text.speakable("It takes ~5 minutes, job #3"), "It takes ~5 minutes, job #3")
        self.assertEqual(text.speakable("- first\n- second"), "first second")
        self.assertEqual(text.speakable("```\nrm -rf /\n```\nok"), "ok")

    def test_yes_and_no(self):
        for yes in ("yes", "Yeah, go ahead.", "sure", "do it", "okay", "Sim, pode.", "Sí, dale", "Podes, sim.", "Adelante"):
            self.assertTrue(text.is_yes(yes), yes)
        for no in ("no", "nope", "yes, wait, no", "don't", "hmm", "", "what?", "não", "maybe later"):
            self.assertFalse(text.is_yes(no), no)

    def test_explicit_abort_only(self):
        for abort in ("stop", "Stop.", "please abort", "cancel that", "never mind", "forget it",
                      "no, stop please", "para", "cancela eso", "olvídalo", "pára com isso", "esquece isso"):
            self.assertTrue(text.is_abort(abort), abort)
        for keep in ("no, search this", "now search this", "normal YouTube", "stop the video",
                     "stop Spotify", "cancel my alarm", "no", "stop and open Spotify", "thank you, that will be all"):
            self.assertFalse(text.is_abort(keep), keep)

    def test_stop_word_is_the_name_then_abort(self):
        for full, heard, named in [("Neutrino, abort.", "abort.", True), ("Neutrino abort", "abort", True),
                                   ("Hey Neutrino, abort, abort!", "abort, abort!", True),
                                   ("Neutrina aborta", "aborta", True), ("New Trino, abort now.", "abort now.", True),
                                   ("ok so Neutrino abort", "ok so Neutrino abort", False),
                                   ("no wait. Neutrino, abort", "no wait. Neutrino, abort", False)]:
            self.assertTrue(text.is_dismiss(full, heard, "Neutrino", named), full)
        for full, heard, named in [("abort", "abort", False),                       # (no name: the plain abort)
                                   ("Neutrino, abort the update", "abort the update", True),
                                   ("Neutrino, stop", "stop", True), ("Neutrino, aboard the train", "aboard the train", True),
                                   ("tell Neutrino we abort tomorrow", "tell Neutrino we abort tomorrow", False),
                                   ("", "", True)]:
            self.assertFalse(text.is_dismiss(full, heard, "Neutrino", named), full)

    def test_abort_redirect_and_self_echo(self):
        for redir in (
            "stop everything and activate TV focus mode",
            "cancel that, open YouTube instead",
            "forget what you're doing and open Spotify",
            "Get ready, kinda revamp everything we are doing right now. Just focus on my commands right now. Activate TV focus mode first. Don't do anything else.",
            "stop and open Spotify",
            "cancela eso y abre YouTube",
            "esquece isso e liga a televisão",
        ):
            self.assertTrue(text.is_abort_redirect(redir), redir)
        for keep in ("stop", "cancel", "open YouTube", "also dim the lights", "no, search this",
                     "stop the video and play music", "launch the volleyball game on TV"):
            self.assertFalse(text.is_abort_redirect(keep), keep)

        # Real self-echo leaks over Bluetooth A2DP from 2026-12-08 logs
        recent = [
            ("Sure, let me check my volleyball notes.", "speech"),
            ("Opening it now. I'll be taking the mouse and keyboard.", "speech"),
            ("Checking that now.", "filler"),
            ("Just a second.", "filler"),
            ("One sec.", "filler"),
            ("Let me see what's slowing it down.", "speech"),
        ]
        for echo in ("Sure.", "Opening it now.", "Checking that now.", "Just a second.", "One sec.",
                     "Let me see what's that."):
            self.assertTrue(text.is_self_echo(echo, recent, is_barge=True, name="Neutrino"), echo)
        # Never drop real user replies to questions, aborts, or wake calls
        q_recent = [("Are you sure?", "speech"), ("Do you want the first one or the second one?", "speech"),
                    ("Sure, Sonnet or Opus for that?", "speech")]
        for real in ("Sure.", "The second one.", "Sonnet", "stop", "Hey Neutrino, open YouTube",
                     "Opening YouTube on the TV please"):
            self.assertFalse(text.is_self_echo(real, q_recent, is_barge=False, name="Neutrino"), real)

    def test_wake_phrase_stripped(self):
        self.assertEqual(text.strip_wake("Hey Jarvis, what's the GPU temperature?"), "what's the GPU temperature?")
        self.assertEqual(text.strip_wake("Jarvis"), "")
        self.assertEqual(text.strip_wake("hey jarvis"), "")
        self.assertEqual(text.strip_wake("Restart the shell"), "Restart the shell")
        self.assertEqual(text.strip_wake("Hey Friday, play music", name="Friday"), "play music")



class WakeCut(unittest.TestCase):
    """After a wake, the words spoken before it fired are the wake phrase (the recognizer's token times say which);
    a name-like word timed just after it goes too."""

    TOKENS = [" He", "y", " Ja", "r", "vi", "s", ",", " ", "act", "i", "va", "te", " the", " T", "V", " fo", "cu", "s"]
    TIMES = [0.96, 0.96, 1.36, 1.44, 1.52, 1.60, 1.68, 1.76, 1.76, 1.84, 1.92, 2.00, 2.08, 2.16, 2.32, 2.56, 2.64, 2.72]

    def test_words_before_the_wake_are_dropped(self):
        self.assertEqual(text.words_after(self.TOKENS, self.TIMES, 1.7), "activate the TV focus")
        self.assertEqual(text.words_after(self.TOKENS, self.TIMES, 0.0), "Hey Jarvis, activate the TV focus")

    def test_a_late_wake_word_goes_too(self):
        tokens = [" A", " Jar", "vis", " run", " c", "ustom", " command"]
        times = [0.98, 1.04, 1.12, 1.6, 1.92, 2.0, 2.24]
        self.assertEqual(text.words_after(tokens, times, 0.94), "run custom command")
        self.assertEqual(text.words_after([" Paris", " weather"], [2.0, 2.3], 0.94), "Paris weather")  # (later)
        for w in ("Hearvis", "Javiers", "Arvis", "hey"):
            self.assertTrue(text.wakeish(w), w)
        for w in ("activate", "run", "mute", "what"):
            self.assertFalse(text.wakeish(w), w)


class Subagents(unittest.TestCase):
    """Lookups and running one command are always Haiku at medium effort; real jobs run the model asked for."""

    def setUp(self):
        from atomvoice import jobs, tools
        self.jobs, self.tools = jobs, tools

    def cmd(self, **job):
        base = {"title": "run command 477", "task": "find and run 477", "size": "quick", "act": True,
                "model": "opus", "effort": "max"}
        cmd = self.jobs.command("claude", base | job)
        flag = lambda f: cmd[cmd.index(f) + 1] if f in cmd else None  # noqa: E731
        return cmd, flag

    def test_quick_is_always_haiku_medium(self):
        cmd, flag = self.cmd()
        self.assertEqual((flag("--model"), flag("--effort"), flag("--permission-mode")), ("haiku", "medium", "auto"))
        self.assertIn("~/.local/bin", flag("--append-system-prompt"))           # (where a lookup looks first)
        self.assertEqual(self.cmd(act=False)[1]("--permission-mode"), "plan")

    def test_jobs_run_the_model_asked_for(self):
        _, flag = self.cmd(size="job", model="opus", effort="high")
        self.assertEqual((flag("--model"), flag("--effort")), ("opus", "high"))
        _, flag = self.cmd(size="job", model="fable", effort="auto")
        self.assertEqual((flag("--model"), flag("--effort")), ("fable", None))  # (auto: Claude Code decides)
        self.assertEqual(self.cmd(size="job", model="gpt")[1]("--model"), "sonnet")
        self.assertNotIn("~/.local/bin", self.cmd(size="job")[1]("--append-system-prompt"))

    def test_job_lifecycle(self):
        """A job from start to its spoken outcome, with a stand-in `claude` (the agent's state file lists jobs)."""
        import threading
        from unittest import mock
        from atomvoice import config
        with tempfile.TemporaryDirectory() as d:
            out, fake = Path(d) / "out.json", Path(d) / "claude"
            out.write_text(json.dumps({"result": "Found it.\nSPOKEN: 477 executed.", "session_id": "s1",
                                       "is_error": False}))
            fake.write_text(f"#!/bin/sh\nsleep 0.3\ncat '{out}'\n")
            fake.chmod(0o755)
            done = threading.Event()
            with mock.patch.object(config, "STATE", Path(d)), mock.patch.object(self.jobs.shutil, "which",
                                                                                 return_value=str(fake)):
                js = self.jobs.Jobs(lambda job: done.set())
                job = js.start("run command 477", "find and run 477", size="quick", act=True, model="opus")
                self.assertEqual(js.summary(), [{"id": "1", "title": "run command 477", "size": "quick",
                                                 "model": "haiku", "act": True, "status": "running"}])
                self.assertTrue(done.wait(10))
            self.assertEqual((job["status"], job["spoken"], job["session"]), ("done", "477 executed.", "s1"))
            self.assertEqual(js.summary()[0]["status"], "done")
            self.assertIn("quick haiku, act", js.listing())
            self.assertEqual(len(list((Path(d) / "jobs").glob("1-*.json"))), 1)

    def test_tool_schemas(self):
        from atomvoice import claude_code
        defs = {t["name"]: t for t in self.tools.definitions(False)}
        delegate = defs["delegate"]["input_schema"]
        self.assertEqual(set(delegate["required"]), {"title", "task", "size", "act", "model", "effort"})
        self.assertEqual(delegate["properties"]["model"]["enum"], ["haiku", "sonnet", "opus", "fable"])
        self.assertNotIn("user_asked", json.dumps([defs, claude_code.tool_list()]))    # (the model can't say yes)


# a stand-in for `claude -p` in stream-json mode, scripted by what the user says
FAKE_CLAUDE = r'''#!/usr/bin/env python3
import json, sys, time
def out(o):
    o.setdefault("parent_tool_use_id", None)
    sys.stdout.write(json.dumps(o) + "\n"); sys.stdout.flush()
def text(t):
    for part in (t[:3], t[3:]):
        out({"type": "stream_event", "event": {"type": "content_block_delta",
                                               "delta": {"type": "text_delta", "text": part}}})
    out({"type": "stream_event", "event": {"type": "content_block_stop"}})
def result():
    out({"type": "result", "subtype": "success", "is_error": False, "duration_ms": 5, "usage": {}})
def tool_call(name, args):
    out({"type": "control_request", "request_id": "r1", "request": {"subtype": "mcp_message", "server_name": "jarvis",
         "message": {"jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": {"name": name, "arguments": args}}}})
    while True:
        m = json.loads(sys.stdin.readline())
        if m["type"] == "control_response":
            return m["response"]["response"]["mcp_response"]["result"]
while True:
    line = sys.stdin.readline()
    if not line:
        break
    m = json.loads(line)
    if m["type"] != "user":
        continue
    said = m["message"]["content"]
    out({"type": "system", "subtype": "init"})
    out({"type": "user", "message": {"role": "user", "content": said}})
    if "capital" in said:
        text("Canberra.")
    elif "477" in said:
        out({"type": "stream_event", "event": {"type": "content_block_start",
                                               "content_block": {"type": "tool_use", "name": "Agent"}}})
        out({"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Agent",
                                                           "input": {"run_in_background": True, "model": "haiku"}}]}})
        out({"type": "system", "subtype": "task_started", "task_id": "t1"})
        text("It's searching in the background now.")        # (filler: never spoken)
        result()
        time.sleep(0.4)
        out({"type": "assistant", "parent_tool_use_id": "x", "message": {"content": [{"type": "text", "text": "sub"}]}})
        out({"type": "system", "subtype": "task_notification", "task_id": "t1"})
        out({"type": "system", "subtype": "init"})
        text("Couldn't find command 477.")
    elif "bye" in said:
        r = tool_call("end_conversation", {})
        text("Sure." if not r.get("isError") else "Tool failed.")
    elif "crackling" in said:
        out({"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash", "input": {
            "command": "t3 thread start ~/.t3/scratch - --wait --json", "run_in_background": True}}]}})
        out({"type": "system", "subtype": "task_started", "task_id": "t2"})
        text("I've started a thread in T3 Code.")             # (filler: never spoken)
    elif "goodnight" in said:
        text("Night.")
        out({"type": "assistant", "message": {"content": [{"type": "tool_use",
                                                           "name": "mcp__jarvis__end_conversation", "input": {}}]}})
        tool_call("end_conversation", {})
        text("Goodnight, sleep well.")                       # (said once already: never spoken)
    elif "open youtube slowly" in said:
        # Simulates a multi-step desktop action that speaks a cue while continuing to work; listens on stdin
        # for either a mid-turn steered request or an explicit interrupt control_request.
        import select
        text("Opening YouTube now.")
        deadline = time.monotonic() + 0.6
        steered = None
        aborted = False
        while time.monotonic() < deadline:
            r, _, _ = select.select([sys.stdin], [], [], 0.05)
            if r:
                extra = sys.stdin.readline()
                if not extra:
                    break
                em = json.loads(extra)
                if em.get("type") == "control_request" and (em.get("request") or {}).get("subtype") == "interrupt":
                    aborted = True
                    out({"type": "control_response", "response": {"subtype": "success",
                                                                  "request_id": em.get("request_id"), "response": {}}})
                    break
                if em.get("type") == "user":
                    steered = em["message"]["content"]
                    break
        if aborted:
            out({"type": "result", "subtype": "interrupted", "is_error": False, "duration_ms": 5, "usage": {}})
            continue
        if steered is not None:
            if "no replay" not in steered:
                out({"type": "user", "message": {"role": "user", "content": steered}})
            else:
                time.sleep(0.2)
            if "cut off after saying" in steered:
                text("YouTube is open and searching now.")
            else:
                text("Done both.")
        else:
            text("YouTube is open.")
    result()
'''


class ClaudeCodeBrain(unittest.TestCase):
    """The brain as a Claude Code session: its command line, and whole turns against a scripted stand-in."""

    def setUp(self):
        import queue
        import threading
        from unittest import mock
        from atomvoice import claude_code, config
        self.cc, self.queue, self.threading = claude_code, queue, threading
        self.dir = tempfile.TemporaryDirectory()
        d = Path(self.dir.name)
        fake = d / "claude"
        fake.write_text(FAKE_CLAUDE)
        fake.chmod(0o755)
        for p in (mock.patch.object(config, "CONF", d), mock.patch.object(claude_code, "claude_path",
                                                                          return_value=str(fake))):
            p.start()
            self.addCleanup(p.stop)

        class Mouth:
            spoken = []

        class Agent:
            cfg = config.load() | {"name": "Jarvis", "language": "en", "brain": "haiku", "web_search": True,
                                   "confirm": True}
            want_end = False
            inbox = queue.Queue()
            mouth = Mouth()

            def speak(self, text, cancel):
                self.mouth.spoken.append(text)

            def timer(self, seconds, label):
                pass
        self.agent = Agent()
        self.brain = claude_code.CodeBrain(self.agent)
        self.addCleanup(self.brain.close)
        self.addCleanup(self.dir.cleanup)

    def flag(self, cmd, f):
        return cmd[cmd.index(f) + 1]

    def test_command(self):
        cmd = self.brain.command()
        self.assertEqual((self.flag(cmd, "--model"), self.flag(cmd, "--effort"), self.flag(cmd, "--permission-mode"),
                          self.flag(cmd, "--permission-prompts")), ("haiku", "medium", "auto", "none"))
        self.assertEqual(json.loads(self.flag(cmd, "--mcp-config"))["mcpServers"]["jarvis"],
                         {"type": "sdk", "name": "jarvis", "alwaysLoad": True})
        self.assertEqual(self.flag(cmd, "--allowedTools"), "mcp__jarvis__*")
        rules = self.flag(cmd, "--append-system-prompt")
        self.assertIn("you are Jarvis", rules)
        self.assertIn("When you can't tell, English.", rules)
        self.assertNotIn("{name}", rules)
        self.assertNotIn("<!--", rules)                       # (persona.md's comment for the user)
        names = {t["name"] for t in self.cc.tool_list()}
        self.assertEqual(names, {"check_system", "desktop_action", "look_at_screen", "window_control",
                                 "open_app_or_url", "youtube_search", "desktop_input", "device_control",
                                 "set_timer", "remember", "end_conversation", "ignore_utterance"})
        # Default brain (when unset) is Sonnet, not Haiku
        self.agent.cfg = {k: v for k, v in self.agent.cfg.items() if k != "brain"}
        self.assertEqual(self.flag(self.brain.command(), "--model"), "sonnet")

    def test_t3_jobs(self):
        """With T3 Code, jobs become T3 threads (rules, and permission to run `t3 thread`); without it, subagents."""
        from unittest import mock
        with mock.patch.object(self.cc, "t3_command", return_value="/opt/t3/bin/t3"):
            cmd = self.brain.command()
            rules = self.flag(cmd, "--append-system-prompt")
            self.assertIn("/opt/t3/bin/t3 thread start", rules)
            self.assertIn("claude-sonnet", rules)
            self.assertIn("Bash(/opt/t3/bin/t3 thread:*)", cmd)
            self.assertNotIn("{t3", rules)
            self.agent.cfg = self.agent.cfg | {"t3_jobs": False}
            off = self.brain.command()
        self.agent.cfg = self.agent.cfg | {"t3_jobs": True}
        with mock.patch.object(self.cc, "t3_command", return_value=None):
            missing = self.brain.command()
        for cmd in (off, missing):
            rules = self.flag(cmd, "--append-system-prompt")
            self.assertNotIn("thread start", rules)
            self.assertIn("a background subagent with that model", rules)
            self.assertNotIn("<!--", rules)
            self.assertFalse(any(a.startswith("Bash(") for a in cmd))

    def test_t3_job_started(self):
        """Starting a T3 Code thread in the background: one brief job cue, and nothing else that turn."""
        self.brain.respond("Fix the crackling, use Opus.", self.threading.Event())
        self.assertEqual(len(self.agent.mouth.spoken), 1)
        self.assertIn(self.agent.mouth.spoken[0], self.cc._FILLER_JOB["en"])
        self.assertTrue(self.brain.working())

    def test_answer(self):
        out = self.brain.respond("What's the capital of Australia?", self.threading.Event())
        self.assertEqual((self.agent.mouth.spoken, out["end"]), (["Canberra."], False))

    def test_background_subagent(self):
        """A brief wait cue when the subagent starts, its filler unsaid, and the outcome when Claude Code speaks up."""
        self.brain.respond("Run custom command 477.", self.threading.Event())
        self.assertEqual(len(self.agent.mouth.spoken), 1)
        self.assertIn(self.agent.mouth.spoken[0], self.cc._FILLER_WAIT["en"])
        self.assertEqual(self.agent.inbox.get(timeout=10), ("brain",))
        started = []
        out = self.brain.background_turn(self.threading.Event(), lambda: started.append(1))
        self.assertEqual((out["spoke"], started), (True, [1]))
        self.assertEqual(self.agent.mouth.spoken[-1], "Couldn't find command 477.")
        self.assertFalse(self.brain.working())

    def test_soft_interrupt_steers_without_aborting_and_explicit_abort_interrupts(self):
        """Talking over an in-flight turn silences TTS and steers without calling s.interrupt();
        only an explicit hard_cancel aborts the backend turn."""
        speech_cancel = self.threading.Event()
        hard_cancel = self.threading.Event()
        done = self.threading.Event()
        res = {}

        def run_turn():
            res["out"] = self.brain.respond("open youtube slowly", speech_cancel, hard_cancel)
            done.set()

        th = self.threading.Thread(target=run_turn, daemon=True)
        th.start()
        # Wait until the mid-task cue has been spoken and the turn is active
        for _ in range(100):
            if self.agent.mouth.spoken and self.brain.is_busy():
                break
            import time as _t
            _t.sleep(0.02)
        self.assertEqual(self.agent.mouth.spoken, ["Opening YouTube now."])
        # Soft barge-in: silence TTS, record cut_off, then steer with a new request (do NOT set hard_cancel)
        speech_cancel.set()
        self.brain.note_cut_off(" ".join(self.agent.mouth.spoken))
        self.assertTrue(self.brain.steer("now search Lima Zunesha"))
        self.assertTrue(done.wait(5))
        self.assertFalse(hard_cancel.is_set())
        self.assertEqual(self.agent.mouth.spoken[-1], "YouTube is open and searching now.")

        # Explicit hard_cancel DOES abort the running turn cleanly
        self.agent.mouth.spoken.clear()
        speech2 = self.threading.Event()
        hard2 = self.threading.Event()
        done2 = self.threading.Event()

        def run_turn2():
            self.brain.respond("open youtube slowly", speech2, hard2)
            done2.set()

        th2 = self.threading.Thread(target=run_turn2, daemon=True)
        th2.start()
        for _ in range(100):
            if self.agent.mouth.spoken and self.brain.is_busy():
                break
            import time as _t
            _t.sleep(0.02)
        speech2.set()
        hard2.set()
        self.assertTrue(done2.wait(5))
        self.assertEqual(self.agent.mouth.spoken, ["Opening YouTube now."])

    def test_steered_queued_command_without_user_replay_never_hangs(self):
        """Claude Code consumes mid-turn stdin messages as internal queued_command attachments without
        always replaying a separate type=='user' event; _speak_turns must exit cleanly once assistant
        activity and result arrive."""
        speech_cancel = self.threading.Event()
        hard_cancel = self.threading.Event()
        done = self.threading.Event()

        def run_turn():
            self.brain.respond("open youtube slowly", speech_cancel, hard_cancel)
            done.set()

        th = self.threading.Thread(target=run_turn, daemon=True)
        th.start()
        for _ in range(100):
            if self.agent.mouth.spoken and self.brain.is_busy():
                break
            import time as _t
            _t.sleep(0.02)
        self.assertTrue(self.brain.steer("no replay follow-up"))
        self.assertTrue(done.wait(5), "turn hung waiting on un-replayed steered queued_command")
        self.assertEqual(self.agent.mouth.spoken[-1], "Done both.")

    def test_voice_tools(self):
        out = self.brain.respond("Thanks, bye.", self.threading.Event())
        self.assertEqual((self.agent.mouth.spoken, out["end"]), (["Sure."], True))
        bad = self.brain._tool("desktop_action", {"action": "pause media"})
        self.assertTrue(bad["isError"])
        self.assertIn("media_play_pause", bad["content"][0]["text"])

    def test_risky_actions_need_the_users_words(self):
        """What was heard decides (an old `user_asked` from the model changes nothing); otherwise a spoken yes."""
        from unittest import mock
        from atomvoice import desktop, tools
        done, asked = [], []
        self.agent.last_assistant = ""

        def confirm(question, cancel):
            asked.append(question)
            return self.agent.yes
        self.agent.confirm = confirm

        def act(heard, name="desktop_action", yes=False, **args):
            done.clear(), asked.clear()
            self.agent.yes = yes
            if heard is None:
                self.brain.exchange.nobody()
            else:
                self.brain.exchange.start(heard)
            return self.brain._tool(name, args or {"action": "restart_shell", "user_asked": True})["content"][0]["text"]
        fakes = {k: (v[0], lambda k=k: done.append(k) or "ok", v[2]) for k, v in tools.ACTIONS.items()}
        turn = {"out_loud": lambda: None, "speech_cancel": self.threading.Event()}
        window = {"id": "w1", "app": "org.kde.konsole", "title": "~ : zsh"}
        with mock.patch.object(tools, "ACTIONS", fakes), mock.patch.object(self.brain, "_active", turn), \
                mock.patch.object(desktop, "find_window", lambda *a: window), \
                mock.patch.object(desktop, "window_control", lambda action, window_id: done.append(window_id) or "ok"):
            act("Restart the shell, please.")
            self.assertEqual((done, asked), (["restart_shell"], []))
            self.assertIn("nothing was done", act("Why is the shell slow?"))
            self.assertEqual((done, asked), ([], ["Shall I restart the desktop shell?"]))
            self.brain._tool("desktop_action", {"action": "restart_shell"})       # (once: a no stands)
            self.assertEqual((done, len(asked)), ([], 1))
            act("Why is the shell slow?", yes=True)
            self.assertEqual((done, len(asked)), (["restart_shell"], 1))
            act(None)                                                              # (a background job's own turn)
            self.assertEqual((done, len(asked)), ([], 1))
            act("Pause the music", action="media_play_pause")
            self.assertEqual((done, asked), (["media_play_pause"], []))
            act("Close the terminal", "window_control", action="close", match="konsole")
            self.assertEqual((done, asked), (["w1"], []))
            act("Open YouTube", "window_control", action="close", match="konsole")
            self.assertEqual((done, asked), ([], ["Shall I close konsole?"]))
            self.agent.heard_language = "pt"
            act("Abre o YouTube", action="tv_focus_on")
            self.assertEqual((done, asked), ([], ["Ligo o modo TV?"]))
            self.agent.cfg["confirm"] = False                                      # (the user turned questions off)
            act(None)
            self.assertEqual((done, asked), (["restart_shell"], []))
            self.agent.cfg["confirm"] = True
            with mock.patch.object(self.brain, "_active", None):                   # (a subagent, nobody talking)
                self.assertIn("nothing was done", act(None, yes=True))
                self.assertEqual((done, asked), ([], []))

    def test_what_was_heard_comes_from_the_turns(self):
        self.brain.respond("What's the capital of Australia?", self.threading.Event())
        self.assertEqual(self.brain.exchange.heard, ["What's the capital of Australia?"])
        self.agent.last_assistant = "Canberra. Shall I turn on TV focus?"
        self.brain.respond("Yes, and the capital of Peru.", self.threading.Event())
        self.assertTrue(self.brain.exchange.asked_action("tv_focus_on"))
        self.agent.last_assistant = "Canberra."
        self.brain.respond("What's the capital of Peru?", self.threading.Event())
        self.assertFalse(self.brain.exchange.asked_action("tv_focus_on"))
        self.assertEqual(len(self.brain.exchange.heard), 1)

    def test_nothing_after_ending(self):
        """Once it has spoken and ended the conversation, a second goodbye in the same turn stays unsaid."""
        out = self.brain.respond("That's me, goodnight.", self.threading.Event())
        self.assertEqual((self.agent.mouth.spoken, out["end"]), (["Night."], True))


class WakeName(unittest.TestCase):
    """Any name but Jarvis wakes it on its own through the keyword spotter: its spellings, word pieces, and the
    name cut from the transcript however the recognizer wrote it."""

    def test_name_cut_with_or_without_hey(self):
        for said in ("Neutrino, what time is it?", "Hey Neutrino what time is it?", "Okay, Neutrino, what time is it?",
                     "New Trino, what time is it?", "Neutrina, what time is it?"):
            self.assertEqual(text.strip_wake(said, "Neutrino"), "what time is it?", said)
        self.assertEqual(text.strip_wake("Neutrino", "Neutrino"), "")
        for kept in ("Nutrition facts, please.", "New tab please.", "Open the browser."):
            self.assertEqual(text.strip_wake(kept, "Neutrino"), kept)

    def test_pronunciations(self):
        lex = {"NEUTRINO": "N UW0 T R IY1 N OW0", "SKY": "S K AY1", "NET": "N EH1 T", "MISTER": "M IH1 S T ER0",
               "ROBOT": "R OW1 B AA2 T", "A": "EY1", "B": "B IY1"}
        lines = text.keyword_lines("Neutrino", lex)
        self.assertEqual(lines[0], "N UW0 T R IY1 N OW0 @NEUTRINO")
        self.assertIn("N UW1 T R IY1 N OW0 @NEUTRINO", lines)          # (leaned on)
        self.assertIn("N Y UW0 T R IY1 N OW0 @NEUTRINO", lines)        # (British "nyoo")
        self.assertEqual(text.pronounce("skynet", lex), "S K AY1 N EH1 T")   # (built from words it's made of)
        self.assertIsNone(text.pronounce("ab", lex))                     # (never from single letters)
        self.assertEqual(text.keyword_lines("Mister Robot", lex)[0], "M IH1 S T ER0 R OW1 B AA2 T @MISTER_ROBOT")
        self.assertEqual(text.keyword_lines("Zxq", lex), [])
        self.assertLessEqual(len(text.keyword_lines("Neutrino Neutrino Neutrino", lex)), 8 + 3)  # (+ its readings)

    def test_spanish_and_portuguese_ways_to_say_it(self):
        """The spotter's phones are English: the name's Spanish and Portuguese readings are added as its English
        ear hears them (measured: "neu" = OW, a tapped r after t = D or a dental TH R, the first syllable leaned),
        after the English lines, which stay as they were."""
        lex = {"NEUTRINO": "N UW0 T R IY1 N OW0"}
        self.assertEqual(text.spelled_readings("Neutrino", "es"),
                         ["N OW1 D IY1 N OW0", "N OW1 TH R IY1 N OW0", "N OW1 T R IY1 N OW0"])
        lines = text.keyword_lines("Neutrino", lex)
        self.assertEqual(lines[:4], ["N UW0 T R IY1 N OW0 @NEUTRINO", "N UW1 T R IY1 N OW0 @NEUTRINO",
                                     "N Y UW0 T R IY1 N OW0 @NEUTRINO", "N Y UW1 T R IY1 N OW0 @NEUTRINO"])
        self.assertIn("N AH0 T R IY1 N OW0 @NEUTRINO", lines)          # (run on after "Olá": n'trino)
        for spanish in ("N OW1 D IY1 N OW0", "N OW1 TH R IY1 N OW0", "N OW1 T R IY1 N OW0"):
            self.assertIn(f"{spanish} @NEUTRINO", lines)
        self.assertEqual(len(lines), len(set(lines)))                   # (Portuguese says it alike: no repeats)
        # spelling rules: stress by accent or ending, digraphs, Portuguese nasals and sibilants
        self.assertEqual(text.spelled_readings("Ramón", "es")[0], "R AA1 M OW1 N")
        self.assertEqual(text.spelled_readings("Clara", "es")[:2], ["K L AA1 D AA0", "K L AA1 R AA0"])
        self.assertEqual(text.spelled_readings("Guillermo", "es")[0], "G IY1 Y EH1 R M OW0")
        self.assertEqual(text.spelled_readings("Quique", "es"), ["K IY1 K EH0"])
        self.assertEqual(text.spelled_readings("João", "pt"), ["ZH OW1 AW1 N"])
        self.assertEqual(text.spelled_readings("Luísa", "pt"), ["L W IY1 Z AH0"])
        self.assertEqual(text.spelled_readings("Zxq", "es"), [])
        # a name the English dictionary lacks still gets its spoken readings, labelled without accents
        self.assertEqual(text.keyword_lines("Ramón", {}), ["R AA1 M OW1 N @RAMON", "R AH1 M AO1 N @RAMON"])

    def test_spanish_and_portuguese_greetings_and_spellings(self):
        for said, rest in (("Oye Neutrino, pon música.", "pon música."),
                           ("Hola Nutrino qué hora es", "qué hora es"),
                           ("O la neutrino, ¿qué tiempo hace hoy", "¿qué tiempo hace hoy"),   # (Hola as two words)
                           ("O i neutrino por música", "por música"),
                           ("Neutríno, ¿qué hora es?", "¿qué hora es?"),
                           ("Ó Neutrino, como está o tempo?", "como está o tempo?"),
                           ("Olá Netrino, abre o navegador.", "abre o navegador.")):
            self.assertEqual(text.strip_wake(said, "Neutrino"), rest, said)
        for kept in ("Oye, pon música.", "Hola, ¿qué tal?", "O nosso treino começa às oito.",
                     "Nosotros no tiramos nada."):
            self.assertEqual(text.strip_wake(kept, "Neutrino"), kept)
        self.assertEqual(text.strip_wake("Oye Jarvis, pon música"), "pon música")
        self.assertEqual(text.strip_wake("Ramon, qué hora es", "Ramón"), "qué hora es")
        # the spotter woke it late: the cut goes after the name, however it was spelled
        tokens = [" Ho", "la", " Neu", "trí", "no", ",", " qué", " ho", "ra", " es"]
        times = [0.2, 0.3, 0.5, 0.6, 0.7, 0.8, 1.0, 1.1, 1.2, 1.3]
        self.assertEqual(text.words_after(tokens, times, 1.4, "Neutrino", named=True), "qué hora es")

    def test_launcher_fetches_the_spotter_only_for_other_names(self):
        self.assertNotIn("kws", cli.needed_models({"name": "Jarvis", "voice": "supertonic:5"}))
        other = cli.needed_models({"name": "Neutrino", "voice": "supertonic:5"})
        self.assertIn("kws", other)
        self.assertIn("oww_mel", other)
        self.assertIn("oww_emb", other)
        spec = json.loads((VOICE / "models.json").read_text())["kws"]
        self.assertEqual(len(spec["sha256"]), 64)


class WakeVariants(unittest.TestCase):
    """name_span: phonetic en/es/pt matching + small Neutrino variants table, shared by strip_wake and words_after."""

    def test_name_span_positives_per_language(self):
        cases = (
            # English
            ("Neutrino, open YouTube", (0, 1)),
            ("Hey New Trino", (1, 3)),
            ("Hey New Trino, open YouTube", (1, 3)),
            ("Noo trino, pause the music", (0, 2)),
            ("New tree no, check weather", (0, 3)),
            ("Hey new tree know, open it", (1, 4)),
            ("Knew trino, stop", (0, 2)),
            ("Now trino, help me", (0, 2)),
            # Spanish
            ("Neutrino, puedes abrir YouTube", (0, 1)),
            ("Hola Nutrino, qué hora es", (1, 2)),
            ("Oye Neutrinito, pon música", (1, 2)),
            ("Hola Neotrino, abre el navegador", (1, 2)),
            ("Oye no treno, qué tiempo hace", (1, 3)),
            ("Hola no drino, para", (1, 3)),
            # Portuguese
            ("Han o trino, can you please ano YouTube", (0, 3)),
            ("Olá Netrino, abre o navegador.", (1, 2)),
            ("Ó Neutrinu, como está o tempo?", (1, 2)),
            ("Oi Neutrininho, liga a luz", (1, 2)),
            ("Neutrinho, abre o YouTube", (0, 1)),
            ("Não trino, abre o navegador", (0, 2)),
            ("On the trino, abre o YouTube", (0, 3)),
            # Overlap and earliest-match rules
            ("Neutrino, o tempo hoje", (0, 1)),
            ("Neutrino, what is a neutrino?", (0, 1)),
            # Consciously accepted ES/PT near-homophone (STT outputs "No trino" for Neutrino)
            ("No trino, open YouTube", (0, 2)),
        )
        for transcript, expected in cases:
            self.assertEqual(text.name_span(transcript, "Neutrino"), expected, transcript)

    def test_name_span_any_name_and_jarvis(self):
        for transcript, name, expected in (
            ("Hey Jarvis, status", "Jarvis", (1, 2)),
            ("J.A.R.V.I.S., status", "Jarvis", (0, 1)),
            ("Hey Travis, play music", "Jarvis", (1, 2)),
            ("Service, restart the shell", "Jarvis", (0, 1)),
            ("Hearvis, stop", "Jarvis", (0, 1)),
            ("Jarbis, stop", "Jarvis", (0, 1)),
            ("Jarvisito, stop", "Jarvis", (0, 1)),
            ("Hey Klara, lights off", "Clara", (1, 2)),
            ("Clarinha, abre a janela", "Clara", (0, 1)),
            ("Oye Clarita, pon música", "Clara", (1, 2)),
            ("Ramoncito, qué hora es", "Ramón", (0, 1)),
            ("Ramonzinho, que horas são", "Ramón", (0, 1)),
            ("Hey Fri day, play music", "Friday", (1, 3)),
            ("Sofia, what time is it", "Sophia", (0, 1)),
            ("Oye Kike, para", "Quique", (1, 2)),
            ("Hey Miss ter Robot, status", "Mister Robot", (1, 4)),
        ):
            self.assertEqual(text.name_span(transcript, name), expected, f"{transcript!r} ({name})")

    def test_name_span_negatives(self):
        for transcript in (
            "Nutrition facts, please.",
            "New tab please.",
            "Open the browser.",
            "neutral",
            "Newton",
            "No, Dino, I don't think so",
            "Nosotros no tiramos nada.",
            "O nosso treino começa às oito.",
            "No treino de hoje corri muito.",
            "O neutro fica no meio.",
            "What is a neutron star?",
            "A new train is arriving soon.",
            "A new tree in the park.",
            "La nutrición es muy importante.",
            "A nutrição é muito importante.",
            "Όριο τρίγ",
            "",
            "   ",
        ):
            self.assertIsNone(text.name_span(transcript, "Neutrino"), transcript)

    def test_strip_wake_and_words_after_real_transcripts(self):
        self.assertEqual(text.strip_wake("Han o trino, can you please ano YouTube", "Neutrino"),
                         "can you please ano YouTube")
        self.assertEqual(text.strip_wake("Hey New Trino", "Neutrino"), "")
        self.assertEqual(text.strip_wake("Hey New Trino, open YouTube", "Neutrino"), "open YouTube")
        self.assertEqual(text.strip_wake("Neutrino, puedes abrir YouTube", "Neutrino"), "puedes abrir YouTube")
        self.assertEqual(text.strip_wake("Neutrino, o tempo hoje", "Neutrino"), "o tempo hoje")
        self.assertEqual(text.strip_wake("What is a neutrino?", "Neutrino"), "What is a neutrino?")
        self.assertEqual(text.strip_wake("Hey Travis, play music", "Jarvis"), "play music")
        self.assertEqual(text.strip_wake("Service, restart the shell", "Jarvis"), "restart the shell")
        self.assertEqual(text.strip_wake("Service, restart the shell", "Neutrino"), "Service, restart the shell")
        # words_after(named=True): 3-word split and a 2-word split straddling t
        tokens = [" Han", " o", " trino", ",", " can", " you", " open", " YouTube"]
        times = [0.2, 0.4, 0.6, 0.7, 1.0, 1.1, 1.3, 1.5]
        self.assertEqual(text.words_after(tokens, times, 1.2, "Neutrino", named=True), "can you open YouTube")
        tokens2 = [" Hey", " New", " Trino", " what", " time"]
        times2 = [0.2, 0.4, 0.7, 0.9, 1.1]
        self.assertEqual(text.words_after(tokens2, times2, 0.5, "Neutrino", named=True), "what time")

    def test_variants_table_and_tapped_flap_line(self):
        self.assertEqual(set(text.NEUTRINO_VARIANTS), {"en", "es", "pt"})
        total = sum(len(v) for v in text.NEUTRINO_VARIANTS.values())
        self.assertGreater(total, 0)
        self.assertLess(total, 25)
        for lang, variants in text.NEUTRINO_VARIANTS.items():
            self.assertTrue(variants, lang)
            for v in variants:
                self.assertEqual(text.name_span(v, "Neutrino"), (0, len(v.split())), f"{lang}: {v}")
        lines = text.keyword_lines("Neutrino", {"NEUTRINO": "N UW0 T R IY1 N OW0"})
        self.assertIn("N UW1 D IY1 N OW0 @NEUTRINO", lines)


class Pauses(unittest.TestCase):
    """endpoint.py: when a spoken request is over. Frames are 80 ms; `run_turn` feeds speech probabilities, answers
    every Smart Turn question with `score` and the transcript check with `words`, and returns (rule, pause, ep)
    when the turn ends."""

    def run_turn(self, probs, score, pause="patient", words="what's the weather"):
        from atomvoice.endpoint import Endpoint
        ep = Endpoint(pause)
        for p in probs:
            if ep.voice(p):
                continue
            if ep.wants_score():
                ep.scored(score(ep.pause) if callable(score) else score)
            rule = ep.done()
            if rule and ep.needs_words(rule) and ep.words(words):
                continue                                 # (as the agent: the transcript ends mid-sentence)
            if rule:
                return rule, round(ep.pause, 2), ep
        return None, None, ep

    def speech(self, s):
        return [0.9] * round(s / 0.08)

    def quiet(self, s):
        return [0.05] * round(s / 0.08)

    def test_patient_is_the_default(self):
        man = json.loads((VOICE / "module.json").read_text())
        opt = next(o for o in man["config"] if o["key"] == "pause")
        self.assertEqual(opt["default"], "patient")
        self.assertEqual([o["value"] for o in opt["options"]], ["patient", "normal", "snappy"])
        from atomvoice import endpoint
        self.assertEqual(set(endpoint.PAUSES), {"patient", "normal", "snappy"})
        self.assertIs(endpoint.preset("nonsense"), endpoint.PAUSES["patient"])

    def test_limits(self):
        # unfinished: 3.2 s; unsure: 2.24 s; finished: ~1.0 s for short speech, ~1.5 s for longer multi-clause speech
        rule, pause, _ = self.run_turn(self.speech(1) + self.quiet(5), 0.05)
        self.assertEqual((rule, pause), ("unfinished", 3.2))
        rule, pause, _ = self.run_turn(self.speech(1) + self.quiet(5), 0.3)
        self.assertEqual((rule, pause), ("unsure", 2.24))
        rule, pause, _ = self.run_turn(self.speech(1) + self.quiet(5), 0.9)
        self.assertEqual(rule, "finished")
        self.assertGreaterEqual(pause, 1.0)
        self.assertLess(pause, 1.2)
        # Longer multi-clause command gets extra breathing room so mid-command breaths don't cut it short
        rule_long, pause_long, _ = self.run_turn(self.speech(4) + self.quiet(5), 0.99)
        self.assertEqual(rule_long, "finished")
        self.assertGreaterEqual(pause_long, 1.5)
        self.assertLess(pause_long, 1.7)
        rule, _, _ = self.run_turn(self.speech(1) + self.quiet(5), 0.55)   # (0.55 is only "unsure" when patient)
        self.assertEqual(rule, "unsure")

    def test_presets_are_ordered(self):
        out = {}
        for name in ("snappy", "normal", "patient"):
            out[name] = [self.run_turn(self.speech(1) + self.quiet(5), s, name)[1] for s in (0.05, 0.3, 0.9)]
        self.assertLess(out["snappy"], out["normal"])
        self.assertLess(out["normal"], out["patient"])

    def test_rescored_as_the_pause_grows(self):
        # unsure at first, sure later: the later verdict ends it, without waiting the whole unsure limit
        rule, pause, ep = self.run_turn(self.speech(1) + self.quiet(5), lambda t: 0.3 if t < 1.0 else 0.95)
        self.assertEqual(rule, "finished")
        self.assertLess(pause, 1.8)
        self.assertGreater(len(ep.scores), 2)

    def test_dangling_word_waits_longest(self):
        rule, pause, ep = self.run_turn(self.speech(1) + self.quiet(5), 0.97, words="can you open the")
        self.assertEqual((rule, pause), ("unfinished", 3.2))
        self.assertTrue(ep.dangling)
        from atomvoice.endpoint import sounds_unfinished
        for done in ("turn off the lights.", "what's it for?", "por qué", "", "liga o ecrã"):
            self.assertFalse(sounds_unfinished(done), done)
        for open_ in ("open the", "and, um,", "quero ver a", "pon la"):
            self.assertTrue(sounds_unfinished(open_), open_)

    def test_resumed_word_resets_the_pause(self):
        # a soft word (0.4: under the "on" line, over the "off" line) after 1.5 s of thought counts as talking
        probs = self.speech(1) + self.quiet(1.5) + [0.4, 0.4, 0.4] + self.speech(0.5) + self.quiet(5)
        rule, pause, ep = self.run_turn(probs, 0.3)
        self.assertEqual((rule, pause), ("unsure", 2.24))      # measured from the resumed word, not the first stop
        self.assertEqual(ep.resumes, 1)
        # a lone soft blip in a pause is not a word
        rule, pause, ep = self.run_turn(self.speech(1) + self.quiet(1) + [0.4] + self.quiet(5), 0.3)
        self.assertEqual((rule, pause, ep.resumes), ("unsure", 2.24, 0))
        # and once talking, a softer frame doesn't start a pause
        rule, pause, _ = self.run_turn(self.speech(1) + [0.4] * 5 + self.quiet(5), 0.3)
        self.assertEqual(pause, 2.24)


class Numbers(unittest.TestCase):
    """Kokoro's lexicon has no digits and Supertonic garbles them in Portuguese: every number becomes words."""

    def test_language(self):
        """Each sentence is spoken in its own language; one too short to tell keeps the language last heard."""
        g = text.guess_language
        self.assertEqual(g("¿Puedes entender español?"), "es")
        self.assertEqual(g("No puedo encontrar ese comando."), "es")
        self.assertEqual(g("Não consigo encontrar esse comando."), "pt")
        self.assertEqual(g("Abre o Zen na televisão"), "pt")
        self.assertEqual(g("Done, it's paused.", "es"), "en")
        self.assertEqual(g("Canberra.", "es"), "es")

    def test_kokoro_hands_other_languages_to_supertonic(self):
        from unittest import mock
        from atomvoice import mouth
        v = object.__new__(mouth.Voice)
        v.engine, v.language, v.spec, v.threads = "kokoro", "en", "kokoro:bm_george", 1
        v.foreign = mock.Mock()
        v.foreign.render.return_value = ([0.0], 44100)
        self.assertEqual(v.render("Hola, ya está.", "es"), ([0.0], 44100))
        v.foreign.render.assert_called_once_with("Hola, ya está.", "es")

    def test_paths(self):
        """A file path is said as the file's name: a whole path read aloud is noise."""
        n = lambda t: norm.normalize(t, "en")  # noqa: E731
        self.assertEqual(n("It's in /tmp/claude-1000/x/scratchpad/headphones-poem.txt, and it rhymes."),
                         "It's in headphones poem, and it rhymes.")
        self.assertEqual(n("It's in ~/.config/plasma-rice."), "It's in plasma rice.")
        self.assertEqual(n("Tabs/spaces, and/or."), "Tabs spaces, and or.")

    def test_english(self):
        n = lambda t: norm.normalize(t, "en")  # noqa: E731
        self.assertEqual(n("Your GPU is at 61°C, fan at 45%."),
                         "Your GPU is at sixty one degrees, fan at forty five percent.")
        self.assertEqual(n("It took 2.5 GB at 14:30, ~5-10 minutes."),
                         "It took two point five gigabytes at fourteen thirty, about five to ten minutes.")
        self.assertEqual(n("RTX 4060 at 2560x1440, in 2026, 1,234 files"),
                         "RTX forty sixty at twenty five sixty by fourteen forty, in twenty twenty six, "
                         "one thousand two hundred and thirty four files")
        self.assertEqual(n("Plasma 6.8.1 costs €12.50, job #3, -5°, 1 GB, 22nd"),
                         "Plasma six point eight point one costs twelve euros fifty, job number three, minus five "
                         "degrees, one gigabyte, twenty second")
        self.assertEqual(n("on 2026-12-05 at 9:05"), "on December fifth, twenty twenty six at nine oh five")

    def test_portuguese_and_spanish(self):
        self.assertEqual(norm.normalize("A placa está a 61 graus, 45%, 2,5 GB, custou 1.234,50 € às 14:30.", "pt"),
                         "A placa está a sessenta e um graus, quarenta e cinco por cento, dois vírgula cinco "
                         "gigabytes, custou mil duzentos e trinta e quatro euros e cinquenta às catorze e trinta.")
        self.assertEqual(norm.normalize("101 itens, 1100, 2000000, 2026", "pt"),
                         "cento e um itens, mil e cem, dois milhões, dois mil e vinte e seis")
        self.assertEqual(norm.normalize("Hace 21°C, cuesta 1 € y 31 GB, 125 euros", "es"),
                         "Hace veintiún grados, cuesta un euro y treinta y un gigabytes, ciento veinticinco euros")


class Pronunciation(unittest.TestCase):
    """Kokoro skips words its lexicon lacks; lexicon.py builds them from words it has."""

    LEX = {"jar": "ʤ ˈ ɑ ː", "git": "ɡ ˈ ɪ t", "hub": "h ˈ ʌ b", "app": "ˈ a p", "what": "w ˌ ɒ t",
           "that": "ð ˈ a t", "box": "b ˈ ɒ k s", "update": "ˈ ʌ p d A t", "see": "s ˈ i ː", "the": "ð ə",
           "g": "ʤ ˈ i ː", "p": "p ˈ i ː", "u": "j ˈ u ː"}

    def make(self, d):
        main = Path(d) / "lex.txt"
        main.write_text("".join(f"{w} {ph}\n" for w, ph in self.LEX.items()))
        return lexicon.Lexicon(main, Path(d) / "extra.txt")

    def test_missing_words_are_built(self):
        with tempfile.TemporaryDirectory() as d:
            lx = self.make(d)
            self.assertEqual(lx.compose("apps")[0], "ˈ a p s")
            self.assertEqual(lx.compose("boxes")[0], "b ˈ ɒ k s ɪ z")
            self.assertEqual(lx.compose("what's"), ("w ˌ ɒ t s", "what is"))
            self.assertEqual(lx.compose("that'll")[0], "ð ˈ a t ᵊ l")
            self.assertEqual(lx.compose("updated")[0], "ˈ ʌ p d A t ɪ d")
            self.assertEqual(lx.compose("GPU"), ("ʤ ˌ i ː p ˌ i ː j ˈ u ː", "G P U"))
            self.assertEqual(lx.compose("github"), ("ɡ ˈ ɪ t h ˌ ʌ b", None))       # (a name: git + hub)
            self.assertEqual(lx.compose("githubs")[0], "ɡ ˈ ɪ t h ˌ ʌ b z")
            self.assertTrue(lx.compose("vivia")[0].startswith("v ˈ ɪ"))          # (a guess, never silence)

    def test_names_are_written_before_the_voice_loads(self):
        with tempfile.TemporaryDirectory() as d:
            lx = self.make(d)
            lx.write_names()
            self.assertIn("jarvis ʤ ˈ ɑ ː v ɪ s", (Path(d) / "extra.txt").read_text().splitlines())
            self.assertIn("jarvis", lx.loaded)

    def test_new_words_are_saved_once(self):
        with tempfile.TemporaryDirectory() as d:
            lx = self.make(d)
            self.assertEqual(lx.prepare("What's the GPU, apps?"), "what is the G P U, app?")
            self.assertTrue(lx.save())
            self.assertFalse(lx.save())
            lx.reloaded()
            self.assertEqual(lx.prepare("What's the GPU, apps?"), "What's the GPU, apps?")
            saved = (Path(d) / "extra.txt").read_text().splitlines()
            self.assertEqual(sorted(saved), ["apps ˈ a p s", "gpu ʤ ˌ i ː p ˌ i ː j ˈ u ː", "what's w ˌ ɒ t s"])


class TvFocusTools(unittest.TestCase):
    """Jarvis runs tv-focus status/on/off (fixed commands, no options); `on` darkens screens, so it asks first.
    The command is mocked: these tests never touch the displays."""

    def setUp(self):
        from atomvoice import tools
        self.tools = tools

    def test_actions_and_confirmation(self):
        acts = self.tools.ACTIONS
        self.assertFalse(acts["tv_focus_status"][2])
        self.assertTrue(acts["tv_focus_on"][2])             # screens go dark: spoken yes first
        self.assertFalse(acts["tv_focus_off"][2])           # the way back never waits on a question
        self.assertNotIn("tv_focus_toggle", acts)
        enum = next(t for t in self.tools.definitions(False) if t["name"] == "desktop_action")
        self.assertTrue({"tv_focus_status", "tv_focus_on", "tv_focus_off"} <= set(
            enum["input_schema"]["properties"]["action"]["enum"]))

    def test_fixed_command_lines(self):
        from unittest import mock
        out = json.dumps({"on": False, "available": False, "tv": None, "others": []})
        for action, cmd in (("tv_focus_status", "status"), ("tv_focus_on", "on"), ("tv_focus_off", "off")):
            with mock.patch.object(self.tools.subprocess, "run",
                                   return_value=mock.Mock(returncode=0, stdout=out, stderr="")) as run:
                self.tools.ACTIONS[action][1]()
            self.assertEqual(run.call_args.args[0], [str(self.tools.TV_FOCUS), cmd])

    def test_failure_is_reported(self):
        from unittest import mock
        with mock.patch.object(self.tools.subprocess, "run", return_value=mock.Mock(
                returncode=2, stdout="", stderr="no connected TV detected (use --tv <connector|id>)\n")):
            self.assertIn("no connected TV detected", self.tools.ACTIONS["tv_focus_on"][1]())

    def test_summaries(self):
        s = self.tools._tv_focus_summary
        tv = {"label": "Xiaomi TV", "connector": "HDMI-A-1", "enabled": True}
        on = s({"on": True, "available": True, "tv": tv, "others": [], "windows_saved": 3})
        self.assertIn("ON", on)
        self.assertIn("laptop", on)
        self.assertIn("tv_focus_off", on)
        off = s({"on": False, "available": True, "tv": tv,
                 "others": [{"label": "4K", "enabled": True}, {"label": "laptop", "enabled": False}]})
        self.assertIn("ready", off)
        self.assertIn("4K", off)
        self.assertNotIn("laptop", off)
        self.assertIn("no TV is connected", s({"on": False, "available": False, "tv": None, "others": []}))


class ReworkInvariants(unittest.TestCase):
    """Regression coverage for the voice rework: screen resolution, SentencePiece hotwords,
    localized fillers, background-work follow-up isolation, and per-turn language pinning."""

    def test_resolve_screen_multilingual_aliases(self):
        from atomvoice import desktop
        screens = [
            {"name": "DP-1", "label": "4K", "model": "ASUS VG27UQ1A", "is_tv": False, "is_laptop": False, "roles": ["left"]},
            {"name": "DP-3", "label": "1440p", "model": "ASUS VG27AQA1A", "is_tv": False, "is_laptop": False, "roles": ["main"]},
            {"name": "eDP-2", "label": "Laptop", "model": "Laptop", "is_tv": False, "is_laptop": True, "roles": ["laptop", "right"]},
            {"name": "HDMI-A-1", "label": "4K TV", "model": "Xiaomi Mi TV", "is_tv": True, "is_laptop": False, "roles": ["tv"]},
        ]
        for query, want in (("tv", "HDMI-A-1"), ("tele", "HDMI-A-1"), ("main", "DP-3"), ("principal", "DP-3"),
                            ("left", "DP-1"), ("esquerda", "DP-1"), ("laptop", "eDP-2"), ("4k", "DP-1"),
                            ("1440p", "DP-3"), ("HDMI-A-1", "HDMI-A-1")):
            got = desktop.resolve_screen(screens, query)
            self.assertEqual(got["name"] if got else None, want, query)

    def test_sentencepiece_hotword_encoding(self):
        # stdlib-only check without requiring onnxruntime
        import types
        with tempfile.TemporaryDirectory() as d:
            tok = Path(d) / "tokens.txt"
            tok.write_text("\n".join(["▁Ne 1", "ut 2", "rin 3", "o 4", "▁Ze 5", "n 6", "▁YouTube 7"]) + "\n",
                           encoding="utf-8")
            fake_np = types.SimpleNamespace()
            fake_ort = types.SimpleNamespace()
            saved = {k: sys.modules.get(k) for k in ("numpy", "onnxruntime", "atomvoice.ears")}
            try:
                sys.modules.setdefault("numpy", fake_np)
                sys.modules.setdefault("onnxruntime", fake_ort)
                from atomvoice import ears
                lines = ears.encode_hotwords(["Neutrino", "Zen", "YouTube", "MissingWord"], tok)
            finally:
                for k, v in saved.items():
                    if v is None:
                        sys.modules.pop(k, None)
                    else:
                        sys.modules[k] = v
            self.assertEqual(lines, ["▁Ne ut rin o", "▁Ze n", "▁YouTube"])

    def test_localized_fillers_and_subagent_end_guard(self):
        from atomvoice import claude_code

        class FakeAgent:
            cfg = {"language": "en"}
            heard_language = "es"
            want_end = False

        brain = claude_code.CodeBrain(FakeAgent())
        es_wait_1 = brain._filler("wait")
        es_wait_2 = brain._filler("wait")
        self.assertIn(es_wait_1, claude_code._FILLER_WAIT["es"])
        self.assertIn(es_wait_2, claude_code._FILLER_WAIT["es"])
        self.assertNotEqual(es_wait_1, es_wait_2)            # (never repeats the exact same cue back-to-back)
        self.assertIn(brain._filler("job"), claude_code._FILLER_JOB["es"])
        brain.agent.heard_language = "pt"
        self.assertIn(brain._filler("wait"), claude_code._FILLER_WAIT["pt"])
        self.assertIn(brain._filler("job"), claude_code._FILLER_JOB["pt"])
        # end_conversation tool description must only end on explicit user dismissal
        end_tool = next(t for t in claude_code.tool_list() if t["name"] == "end_conversation")
        self.assertNotIn("needs no reply", end_tool["description"].lower())
        # Background subagent must not end the active user conversation
        brain.session = type("S", (), {"tasks": {"sub1"}, "busy": False})()
        msg = brain._run_tool("end_conversation", {})
        self.assertIn("ignored", msg)
        self.assertFalse(brain.agent.want_end)

    def test_no_followup_during_background_work_and_pinned_reply_language(self):
        import threading
        import types
        # Stub audio/onnx dependencies so agent.py imports cleanly in stdlib test env
        saved = {k: sys.modules.get(k) for k in ("sounddevice", "onnxruntime", "anthropic", "atomvoice.agent")}
        try:
            sys.modules.setdefault("sounddevice", types.SimpleNamespace())
            sys.modules.setdefault("onnxruntime", types.SimpleNamespace())
            sys.modules.setdefault("anthropic", types.SimpleNamespace())
            from atomvoice import agent as agent_mod
            ag = object.__new__(agent_mod.Agent)
            ag.cfg = {"follow_up": True, "language": "en"}
            ag.in_conversation = True
            ag.brain = type("B", (), {"working": lambda self: True})()
            warmed = []
            captured = []
            ag._enter_warm = lambda quiet=True: warmed.append(quiet)
            ag.begin_capture = lambda *a, **kw: captured.append((a, kw))
            ag._after_speaking(False)
            # While background work runs, stay quietly in guarded Warm mode (no un-gated Hot capture)
            self.assertEqual(warmed, [True])
            self.assertEqual(captured, [])

            # Per-turn reply language stays pinned across sentences even with short English loanwords
            ag.heavy = threading.Event()
            ag.heavy.set()
            ag.heard_language = "es"
            ag._reply_lang = None
            spoken_langs = []
            ag.mouth = type("M", (), {"say": lambda self, txt, lang=None: spoken_langs.append((txt, lang))})()
            cancel = threading.Event()
            ag.speak("Modo TV Focus apagado, ya están todas las pantallas encendidas.", cancel)
            ag.speak("Zen browser is ready.", cancel)
            self.assertEqual([lang for _, lang in spoken_langs], ["es", "es"])

            # Neural wake keeps 1.44s preroll + named=True so continuous speech never clips the opening verb,
            # while hotkey wake uses a short 0.32s preroll without name cutting.
            ag.load_heavy = lambda: None
            ag.interrupt = lambda: None
            ag.cfg = {"duck": False, "chimes": False}
            ag.brain = type("B", (), {"warm": lambda self: None})()
            ag.wake = type("W", (), {"is_neural": True})()
            calls = []
            ag.begin_capture = lambda *a, **kw: calls.append(kw)
            ag.wake_up(by_name=False, from_wake=True)
            ag.wake_up()
            ag.wake = type("S", (), {"is_neural": False})()
            ag.wake_up(by_name=True, from_wake=True)
            self.assertEqual((calls[0]["preroll_s"], calls[0]["named"], calls[0]["by_name"]), (1.44, True, False))
            self.assertEqual((calls[1]["preroll_s"], calls[1]["named"], calls[1]["by_name"]), (0.32, False, False))
            self.assertEqual((calls[2]["preroll_s"], calls[2]["named"], calls[2]["by_name"]), (2.0, True, True))
            self.assertGreaterEqual(agent_mod.FOLLOW_UP_S, 7.0)
        finally:
            for k, v in saved.items():
                if v is None:
                    sys.modules.pop(k, None)
                else:
                    sys.modules[k] = v

    def test_barge_in_reset_preroll_wake_misfire_and_stt_continuation(self):
        """Regression tests for: barge counter reset + onset preroll + started=True, wake-only misfire
        suppression ('Yeah, no.' with 0 post-wake voiced frames), STT-decode continuation, and _after_speaking
        cancel safety."""
        import collections
        import queue
        import threading
        import time
        import types
        import numpy as np
        saved = {k: sys.modules.get(k) for k in ("sounddevice", "onnxruntime", "anthropic", "atomvoice.agent")}
        try:
            sys.modules.setdefault("sounddevice", types.SimpleNamespace())
            sys.modules.setdefault("onnxruntime", types.SimpleNamespace())
            sys.modules.setdefault("anthropic", types.SimpleNamespace())
            from atomvoice import agent as agent_mod
            from atomvoice.endpoint import Endpoint

            # 1) Barge-in resets counter, ignores chimes/settle/quiet noise, starts with >=1.12s preroll & started=True
            ag = object.__new__(agent_mod.Agent)
            ag.cfg = {"barge_in": True, "pause": "patient"}
            ag.name = "Neutrino"
            ag.lock = threading.RLock()
            ag.n = 100
            ag.barge = 0
            ag.barge_start = 0
            ag.wake = type("W", (), {"score": lambda self, f: 0.0, "threshold": 0.5, "is_neural": True, "last_raw": 0.0})()
            ag.vad = type("V", (), {"prob": lambda self, f: 0.9, "reset": lambda self: resets.append(1)})()
            resets = []
            loud = np.full(1280, 0.25, np.float32)       # ~ -12 dBFS
            quiet = np.full(1280, 0.001, np.float32)     # ~ -60 dBFS
            ag.speaker = type("Sp", (), {"speaking": lambda self: self._sp, "speech_since": time.monotonic() - 1.0,
                                         "_sp": False})()
            triggered = []
            ag.interrupt = lambda: triggered.append("soft")
            ag.begin_capture = lambda *a, **kw: triggered.append(kw)
            # Chime / non-speech never triggers
            for _ in range(6):
                ag._watch_frame(loud, "busy")
            self.assertEqual(triggered, [])
            # Faint echo under BARGE_MIN_DB never triggers
            ag.speaker._sp = True
            for _ in range(6):
                ag._watch_frame(quiet, "busy")
            self.assertEqual(triggered, [])
            # 4 loud frames trigger once AND reset self.barge to 0 so 1 subsequent frame cannot false-trigger
            for _ in range(4):
                ag.n += 1
                ag._watch_frame(loud, "busy")
            self.assertEqual(len(triggered), 2)
            self.assertEqual(ag.barge, 0)
            self.assertTrue(triggered[1]["barge"])
            self.assertGreaterEqual(triggered[1]["preroll_s"], 1.12)
            # One single frame after reset must NOT trigger again
            ag.n += 1
            ag._watch_frame(loud, "busy")
            self.assertEqual(len(triggered), 2)

            # 2) Wake-only misfire suppression: mangled wake ('Yeah, no.') with 0 post-wake speech keeps waiting
            ag2 = object.__new__(agent_mod.Agent)
            ag2.name = "Neutrino"
            ag2.cfg = {"pause": "patient"}
            ag2.carry = ""
            ag2.seen = ""
            ag2.cut_at = 1.74
            ag2.cut_named = True
            ag2.from_wake = True
            ag2.is_barge = False
            ag2.follow = False
            ag2.wake_fallback_s = 0.25
            ag2.post_wake_voiced = 0
            ag2.n = 10
            ag2.deadline = 80
            ag2.cap_start = 0
            ag2.ep = Endpoint("patient")
            ag2.utt = []
            ag2.preroll = collections.deque(maxlen=25)
            ag2.mic = type("M", (), {"drain_list": lambda self: []})()
            begins = []
            ag2.stt = type("S", (), {
                "last": ([" Yeah,", " no."], [0.6, 1.1]),
                "finish": lambda self: "Yeah, no.",
                "text_after": lambda self, t, name, named, fallback_s=0.8: "no.",
                "begin": lambda self, audio: begins.append(len(audio)),
            })()
            self.assertFalse(ag2._decode_or_continue("finished"))
            self.assertFalse(ag2.started)
            self.assertEqual(len(begins), 1)

            # 3) Zero-latency STT-decode continuation: user resumes during STT decode -> keep capturing with carry
            ag3 = object.__new__(agent_mod.Agent)
            ag3.name = "Neutrino"
            ag3.cfg = {"pause": "patient"}
            ag3.carry = ""
            ag3.seen = ""
            ag3.cut_at = None
            ag3.cut_named = False
            ag3.from_wake = False
            ag3.is_barge = False
            ag3.follow = False
            ag3.wake_fallback_s = 0.25
            ag3.post_wake_voiced = 20
            ag3.n = 100
            ag3.deadline = 50
            ag3.cap_start = 0
            ag3.peak_db = -12.0
            ag3.ep = Endpoint("patient")
            ag3.ep.speaking = False
            ag3.ep.score = 0.99
            ag3.utt = []
            ag3.preroll = collections.deque(maxlen=25)
            ag3.vad = type("V", (), {"prob": lambda self, f: 0.9})()
            ag3.mic = type("M", (), {"drain_list": lambda self: [loud, loud, loud]})()
            reseeded = []
            ag3.stt = type("S", (), {
                "last": ([], []),
                "finish": lambda self: "skip to five minutes and thirty-four seconds.",
                "begin": lambda self, audio: reseeded.append(len(audio)),
            })()
            self.assertFalse(ag3._decode_or_continue("finished"))
            self.assertEqual(ag3.carry, "skip to five minutes and thirty-four seconds.")
            self.assertTrue(ag3.ep.speaking)
            self.assertEqual(len(reseeded), 1)

            # 4) _after_speaking respects cancel & pending inbox items (no race clobber)
            ag4 = object.__new__(agent_mod.Agent)
            ag4.cfg = {"follow_up": True}
            ag4.in_conversation = True
            ag4.mode = "busy"
            ag4.lock = threading.RLock()
            ag4.inbox = queue.Queue()
            ag4.brain = type("B", (), {"working": lambda self: False, "pending_output": lambda self: False})()
            ag4.mic = type("M", (), {"source": "atom_voice_mic", "drain": lambda self: None})()
            cap = []
            ag4.begin_capture = lambda *a, **kw: cap.append((a, kw))
            ag4.end_conversation = lambda quiet=False: cap.append(("end", quiet))
            cancelled = threading.Event()
            cancelled.set()
            ag4._after_speaking(False, cancelled)
            self.assertEqual(cap, [])
            ag4.inbox.put(("brain",))
            ag4._after_speaking(False, threading.Event())
            self.assertEqual(cap, [])

            # 5) False cut_off bug fix: interrupt() only notes cut_off when mouth is actively busy
            ag5 = object.__new__(agent_mod.Agent)
            ag5.cancel = threading.Event()
            ag5.confirm_box = None
            noted = []
            ag5.brain = type("B", (), {"note_cut_off": lambda self, s: noted.append(s)})()
            ag5.mouth = type("M", (), {"spoken": ["Done."], "busy": lambda self: self._b,
                                       "stop": lambda self: None, "_b": False})()
            ag5.interrupt()
            self.assertEqual(noted, [])
            ag5.mouth._b = True
            ag5.interrupt()
            self.assertEqual(noted, ["Done."])

            # 6) High-latency (Bluetooth/HDMI) sink requires firmer settle & 6 frames for barge-in
            ag6 = object.__new__(agent_mod.Agent)
            ag6.cfg = {"barge_in": True, "pause": "patient"}
            ag6.name = "Neutrino"
            ag6.lock = threading.RLock()
            ag6.n = 100
            ag6.barge = 0
            ag6.barge_start = 0
            ag6.high_latency_sink = True
            ag6.wake = type("W", (), {"score": lambda self, f: 0.0, "threshold": 0.5, "is_neural": True, "last_raw": 0.0})()
            ag6.vad = type("V", (), {"prob": lambda self, f: 0.9})()
            ag6.speaker = type("Sp", (), {"speaking": lambda self: True,
                                          "speech_since": time.monotonic() - 0.35})()
            bt_trig = []
            ag6.interrupt = lambda: bt_trig.append("soft")
            ag6.begin_capture = lambda *a, **kw: bt_trig.append(kw)
            for _ in range(6):
                ag6.n += 1
                ag6._watch_frame(loud, "busy")
            self.assertEqual(bt_trig, [])  # 0.35s < BARGE_SETTLE_BT_S (0.65s)
            ag6.speaker.speech_since = time.monotonic() - 1.0
            for _ in range(4):
                ag6.n += 1
                ag6._watch_frame(loud, "busy")
            self.assertEqual(bt_trig, [])  # 4 < BARGE_FRAMES_BT (6)
            for _ in range(2):
                ag6.n += 1
                ag6._watch_frame(loud, "busy")
            self.assertEqual(len(bt_trig), 2)

            # 7) Self-echo, roommate speaker lock, wake-word caller switch, and abort+redirect
            RATE = agent_mod.RATE

            def make_end_agent():
                a = object.__new__(agent_mod.Agent)
                a.cfg = {"guard": True, "follow_up": True, "speaker_lock": True, "duck": False, "chimes": False}
                a.name = "Neutrino"
                a.lock = threading.RLock()
                a.inbox = queue.Queue()
                a.turn_seq = 0
                a.mode = "capture"
                a.purpose = "command"
                a.by_name = False
                a.seen = ""
                a.carry = ""
                a.from_wake = False
                a.is_barge = False
                a.is_warm = False
                a.follow = False
                a.end_rule = "finished"
                a.final = None
                a.backlog = None
                a.ep = None
                a.stt = None
                a.peak_db = -12.0
                a.in_conversation = True
                a.warm_until = time.monotonic() + 60.0
                a.last_assistant = "TV focus is on."
                a.heard = ""
                a.heard_language = "en"
                a.utt = [np.full(RATE, 0.2, np.float32)]
                a.speaker = type("Sp", (), {"last_speech_end": time.monotonic() - 0.5, "busy": lambda self: False})()
                a.mouth = type("M", (), {"recent_texts": lambda self, age=12.0: [("Opening it now.", "speech")]})()
                a.ducker = type("D", (), {"duck": lambda self: None, "restore": lambda self: None})()
                a.wake = type("W", (), {"reset": lambda self: None})()
                a.vad = type("V", (), {"reset": lambda self: None})()
                a.caller_emb = np.array([1.0, 0.0, 0.0], np.float32)
                a.tts_emb = np.array([0.0, 0.0, 1.0], np.float32)
                a.speaker_id = type("SID", (), {"embed": lambda self, x, r=RATE: self._v,
                                                "_v": np.array([1.0, 0.0, 0.0], np.float32)})()
                a.events = []
                a.brain = type("B", (), {
                    "is_busy": lambda self: False,
                    "unmute_active": lambda self: a.events.append("unmute") or False,
                    "steer": lambda self, s: a.events.append(("steer", s)) or False,
                })()
                a._set_state = lambda **kw: None
                a._enter_warm = lambda quiet=True: a.events.append(("enter_warm", quiet))
                a._resume_warm = lambda: a.events.append("resume_warm")
                a.end_conversation = lambda quiet=False: a.events.append(("end", quiet))
                a.hard_interrupt = lambda: a.events.append("hard_interrupt")
                return a

            # 7a) Text self-echo on barge-in -> dropped, never steered or enqueued
            a = make_end_agent()
            a.is_barge = True
            a.final = ("Opening it now.", "Opening it now.")
            a._end_capture()
            self.assertTrue(a.inbox.empty())
            self.assertIn(("enter_warm", True), a.events)

            # 7b) Roommate speaking in warm mode (cosine=0.0 < SPEAKER_WARM_MIN) -> silently stays warm
            a = make_end_agent()
            a.is_warm = True
            a.speaker.last_speech_end = 0.0
            a.speaker_id._v = np.array([0.0, 1.0, 0.0], np.float32)   # roommate voice
            a.final = ("open YouTube", "open YouTube")
            a._end_capture()
            self.assertTrue(a.inbox.empty())
            self.assertIn("resume_warm", a.events)

            # 7c) Roommate explicitly calling by wake word -> switches caller_emb and answers!
            a = make_end_agent()
            a.from_wake = True
            a.speaker.last_speech_end = 0.0
            a.speaker_id._v = np.array([0.0, 1.0, 0.0], np.float32)   # roommate voice
            a.final = ("Hey Neutrino, open YouTube", "open YouTube")
            a._end_capture()
            self.assertFalse(a.inbox.empty())
            self.assertEqual(a.inbox.get()[1], "open YouTube")
            self.assertAlmostEqual(float(a.caller_emb[1]), 1.0, places=3)

            # 7d) Explicit abort+redirect while busy -> hard_interrupt + fresh utterance (not steer!)
            a = make_end_agent()
            a.speaker.last_speech_end = 0.0
            a.brain.is_busy = lambda: True
            a.final = ("Stop everything and activate TV focus mode", "Stop everything and activate TV focus mode")
            a._end_capture()
            self.assertIn("hard_interrupt", a.events)
            self.assertFalse(any(isinstance(e, tuple) and e[0] == "steer" for e in a.events))
            self.assertEqual(a.inbox.get()[1], "Stop everything and activate TV focus mode")
        finally:
            for k, v in saved.items():
                if v is None:
                    sys.modules.pop(k, None)
                else:
                    sys.modules[k] = v

    def test_desktop_steam_uri_and_tv_game_hint(self):
        from unittest import mock
        from atomvoice import desktop
        screens = [
            {"name": "DP-3", "x": 0, "y": 0, "width": 2560, "height": 1440, "scale": 1},
            {"name": "HDMI-A-1", "x": 2560, "y": 0, "width": 3840, "height": 2160, "scale": 1},
        ]
        labels = {
            "DP-3": {"label": "1440p", "name": "Monitor", "is_tv": False},
            "HDMI-A-1": {"label": "4K TV", "name": "Xiaomi TV", "is_tv": True},
        }
        fake_move = {"ok": True, "error": "", "window": {"id": "{1}", "app": "steam_app_5037200",
                                                         "title": "volleyball", "screen": "HDMI-A-1",
                                                         "fullscreen": True, "maximized": False, "minimized": False}}
        with mock.patch.object(desktop, "_kwin", side_effect=[{"screens": screens, "windows": []}, fake_move]), \
                mock.patch.object(desktop, "_display_labels", return_value=labels), \
                mock.patch.object(desktop, "_primary_screen", return_value="DP-3"):
            out = json.loads(desktop.window_control("move", match="steam_app_5037200", screen="tv"))
        self.assertTrue(out["ok"])
        self.assertIn("tv_focus_on", out.get("hint", ""))

        launched = []
        with mock.patch.object(desktop, "_kwin", return_value={"screens": screens, "windows": []}), \
                mock.patch.object(desktop, "_display_labels", return_value=labels), \
                mock.patch.object(desktop, "_primary_screen", return_value="DP-3"), \
                mock.patch.object(desktop.shutil, "which", side_effect=lambda x: f"/usr/bin/{x}"), \
                mock.patch.object(desktop.subprocess, "Popen", side_effect=lambda cmd, **kw: launched.append(cmd)), \
                mock.patch.object(desktop.time, "sleep", return_value=None), \
                mock.patch.object(desktop.time, "monotonic", side_effect=[0.0, 10.0]):
            res = json.loads(desktop.open_app_or_url("steam://rungameid/5037200"))
        self.assertTrue(res["ok"])
        self.assertEqual(launched[0][:5], ["systemd-run", "--user", "--scope", "--quiet", "--"])
        self.assertEqual(launched[0][-2:], ["/usr/bin/steam", "steam://rungameid/5037200"])


class RoomProtocol(unittest.TestCase):
    """The voice room control speaks the same protocol as qml/Atom/RoomLight.qml (modules/README.md)."""

    def test_requests(self):
        from atomvoice import desktop
        lamp, hub = {"kind": "lamp"}, {"kind": "hub"}
        for driver, action, value, want in (
                (lamp, "off", "", ("/set", {"power": "off"})),
                (lamp, "set", "40%", ("/set", {"bright": 40})),
                (lamp, "set", "#ff0000", ("/set", {"hsv": [0, 100]})),
                (lamp, "set", "cozy", ("/set", {"scene": "cozy"})),
                (hub, "on", "", ("/api/strip", {"on": True})),
                (hub, "dim", "", ("/api/strip", {"bright": 20, "on": True})),
                (hub, "set", "cozy", None)):
            self.assertEqual(desktop._room_requests(driver, action, value), want, (driver, action, value))


class OptionCSemanticIgnore(unittest.TestCase):
    """Option C: semantic `ignore_utterance` DDSD during the quiet Warm window — zero audio ducking, zero Horizon
    flicker, zero TTS leakage on self-talk/roommate talk, while real follow-ups activate smoothly."""

    def test_code_brain_ignore_utterance_stays_completely_silent(self):
        import queue
        import threading
        from atomvoice import claude_code

        class FakeSession:
            def __init__(self):
                self.consume = threading.Lock()
                self.events = queue.Queue()
                self.tasks = set()
                self.busy = False
                self.err = []
                self.sent = []
                self.context = 0

            def alive(self):
                return True

            def stale(self):
                return False

            def claim(self):
                self.busy = True

            def release(self):
                self.busy = False

            def pending(self):
                return not self.events.empty()

            def send(self, text):
                self.sent.append(text)
                self.events.put({"type": "user", "message": {"content": text}})
                self.events.put({"type": "stream_event", "event": {
                    "type": "content_block_start",
                    "content_block": {"type": "tool_use", "name": "mcp__jarvis__ignore_utterance"},
                }})
                self.events.put({"type": "assistant", "message": {"content": [
                    {"type": "tool_use", "name": "mcp__jarvis__ignore_utterance",
                     "input": {"reason": "talking to roommate"}}
                ]}})
                # Simulate MCP tool execution + a chatty trailing text block after tool_result
                brain._run_tool("ignore_utterance", {"reason": "talking to roommate"})
                self.events.put({"type": "stream_event", "event": {
                    "type": "content_block_delta",
                    "delta": {"type": "text_delta", "text": "Okay, staying silent."},
                }})
                self.events.put({"type": "stream_event", "event": {"type": "message_stop"}})
                self.events.put({"type": "result", "usage": {}})

        spoken = []
        activated = []

        class FakeAgent:
            cfg = {"language": "en", "brain": "sonnet"}
            heard_language = "en"
            want_end = False
            want_ignore = False
            mouth = type("M", (), {"spoken": []})()

            def speak(self, text, cancel, tag="speech"):
                spoken.append((text, tag))

        brain = claude_code.CodeBrain(FakeAgent())
        brain.session = FakeSession()
        cancel = threading.Event()
        out = brain.respond("Can you pass me the controller?", cancel, cancel,
                            warm=True, before_speaking=lambda: activated.append(True))
        self.assertEqual(out, {"end": False, "ignored": True})
        self.assertEqual(spoken, [])
        self.assertEqual(activated, [])
        self.assertIn("Warm-listen", brain.session.sent[0])
        self.assertIn("mcp__jarvis__ignore_utterance", claude_code.QUICK_TOOLS)

        # Background subagent cannot ignore user utterances
        brain.agent.want_ignore = False
        brain.session.tasks = {"sub1"}
        brain.session.busy = False
        msg = brain._run_tool("ignore_utterance", {"reason": "sub"})
        self.assertIn("ignored", msg)
        self.assertFalse(brain.agent.want_ignore)

    def test_code_brain_warm_real_tool_activates_and_speaks(self):
        import queue
        import threading
        from atomvoice import claude_code

        class FakeSession:
            def __init__(self):
                self.consume = threading.Lock()
                self.events = queue.Queue()
                self.tasks = set()
                self.busy = False
                self.err = []
                self.context = 0

            def alive(self):
                return True

            def stale(self):
                return False

            def claim(self):
                self.busy = True

            def release(self):
                self.busy = False

            def pending(self):
                return not self.events.empty()

            def send(self, text):
                self.events.put({"type": "user", "message": {"content": text}})
                self.events.put({"type": "stream_event", "event": {
                    "type": "content_block_start",
                    "content_block": {"type": "tool_use", "name": "mcp__jarvis__desktop_action"},
                }})
                self.events.put({"type": "stream_event", "event": {
                    "type": "content_block_delta",
                    "delta": {"type": "text_delta", "text": "Done, turned it down."},
                }})
                self.events.put({"type": "stream_event", "event": {"type": "message_stop"}})
                self.events.put({"type": "result", "usage": {}})

        spoken = []
        activated = []

        class FakeAgent:
            cfg = {"language": "en", "brain": "sonnet"}
            heard_language = "en"
            want_end = False
            want_ignore = False
            mouth = type("M", (), {"spoken": []})()

            def speak(self, text, cancel, tag="speech"):
                spoken.append(text)

        brain = claude_code.CodeBrain(FakeAgent())
        brain.session = FakeSession()
        cancel = threading.Event()
        out = brain.respond("A bit quieter", cancel, cancel,
                            warm=True, before_speaking=lambda: activated.append(True))
        self.assertEqual(out, {"end": False, "ignored": False})
        self.assertEqual(len(activated), 1)
        self.assertEqual(spoken, ["Done, turned it down."])

    def test_api_brain_ignore_utterance_rolls_back_history(self):
        import threading
        import types
        from atomvoice import brain as brain_mod

        class FakeStream:
            def __init__(self, final_msg):
                self._msg = final_msg

            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

            def __iter__(self):
                return iter([])

            def get_final_message(self):
                return self._msg

        calls = []

        def fake_stream(**kw):
            calls.append(kw)
            block = types.SimpleNamespace(type="tool_use", id="tu_1", name="ignore_utterance",
                                          input={"reason": "discord call"})
            usage = types.SimpleNamespace(input_tokens=10, cache_read_input_tokens=10, output_tokens=5)
            return FakeStream(types.SimpleNamespace(content=[block], usage=usage, stop_reason="tool_use"))

        spoken = []
        activated = []

        class FakeAgent:
            cfg = {"language": "en", "brain": "sonnet", "web_search": False}
            heard_language = "en"
            want_end = False
            want_ignore = False
            jobs = type("J", (), {"running": lambda self: []})()
            mouth = type("M", (), {"spoken": []})()

            def speak(self, text, cancel, tag="speech"):
                spoken.append(text)

        b = brain_mod.Brain(FakeAgent())
        b.client = types.SimpleNamespace(messages=types.SimpleNamespace(stream=fake_stream))
        b.system = [{"type": "text", "text": "sys"}]
        b.messages = [{"role": "user", "content": [{"type": "text", "text": "earlier"}]}]
        b.last = brain_mod.time.monotonic()
        cancel = threading.Event()
        out = b.respond("What time are we leaving?", cancel, cancel,
                        warm=True, before_speaking=lambda: activated.append(True))
        self.assertEqual(out, {"end": False, "ignored": True})
        self.assertEqual(len(calls), 1)                 # (no wasted post-tool round-trip)
        self.assertEqual(len(b.messages), 1)            # (overheard exchange cleanly rolled back)
        self.assertEqual(spoken, [])
        self.assertEqual(activated, [])

    def test_agent_quiet_warm_turn_invisible_on_ignore_and_activates_on_reply(self):
        import queue
        import threading
        import time
        import types
        import numpy as np

        saved = {k: sys.modules.get(k) for k in ("sounddevice", "onnxruntime", "anthropic", "atomvoice.agent")}
        try:
            sys.modules.setdefault("sounddevice", types.SimpleNamespace())
            sys.modules.setdefault("onnxruntime", types.SimpleNamespace())
            sys.modules.setdefault("anthropic", types.SimpleNamespace())
            from atomvoice import agent as agent_mod

            def make_agent(respond_fn):
                a = object.__new__(agent_mod.Agent)
                a.lock = threading.RLock()
                a.cfg = {"follow_up": True, "guard": True, "speaker_lock": True, "duck": True,
                         "chimes": False, "language": "en"}
                a.name = "Neutrino"
                a.mode = "capture"
                a.purpose = "command"
                a.by_name = False
                a.seen = ""
                a.carry = ""
                a.from_wake = False
                a.is_barge = False
                a.is_warm = True
                a.follow = False
                a.quiet_turn = False
                a._pending_heard = None
                a.end_rule = "pause"
                a.ep = None
                a.stt = None
                a.backlog = None
                a.utt = [np.ones(int(16000 * 0.6), np.float32) * 0.1]
                a.peak_db = -20.0
                a.heard = "previous command"
                a.said = "Previous answer."
                a.heard_language = "en"
                a._reply_lang = None
                a.last_assistant = "Previous answer."
                a.in_conversation = True
                a.warm_until = time.monotonic() + 50.0
                a.warm_voiced = 0
                a.barge = 0
                a.no_key = False
                a.turn_seq = 0
                a.cancel = threading.Event()
                a.hard_cancel = threading.Event()
                a.want_end = False
                a.want_ignore = False
                a.inbox = queue.Queue()
                a.ducks = []
                a.states = []
                a.after_calls = []
                a.ducker = type("D", (), {
                    "duck": lambda self: a.ducks.append("duck"),
                    "restore": lambda self: a.ducks.append("restore"),
                })()
                a.speaker = type("S", (), {"last_speech_end": 0.0, "busy": lambda self: False,
                                           "wait": lambda self, t=5: None})()
                a.mouth = type("M", (), {"spoken": [], "recent_texts": lambda self, s=12.0: [],
                                         "wait": lambda self: None})()
                a.speaker_id = type("SID", (), {"embed": lambda self, x, r=16000: np.array([1.0, 0.0], np.float32)})()
                a.caller_emb = np.array([1.0, 0.0], np.float32)
                a.tts_emb = None
                a.brain = type("B", (), {
                    "is_busy": lambda self: False,
                    "steer": lambda self, s, warm=False: False,
                    "respond": lambda self, text, cancel, hard_cancel, warm=False, before_speaking=None:
                        respond_fn(text, warm, before_speaking),
                })()
                a._set_state = lambda **kw: a.states.append(
                    "idle" if (a.mode == "warm" or (a.mode == "capture" and a.is_warm)
                               or (a.mode == "busy" and a.quiet_turn)) else a.mode
                )
                a._after_speaking = lambda end, cancel=None: a.after_calls.append(end)
                a.final = ("Can you pass me the controller?", "Can you pass me the controller?")
                return a

            # 1) Brain calls ignore_utterance -> zero ducking, state stays idle, mode returns to warm,
            #    heard/language/last_assistant untouched, _after_speaking never called.
            a = make_agent(lambda text, warm, cb: {"end": False, "ignored": True})
            a._end_capture()
            item = a.inbox.get_nowait()
            self.assertTrue(item[4])                       # warm_check=True
            self.assertTrue(a.quiet_turn)
            self.assertEqual(a.ducks, [])
            self.assertEqual(a.states[-1], "idle")
            a._answer(item[1], item[2], item[3], warm=item[4], prev_lang=item[5])
            self.assertEqual(a.mode, "warm")
            self.assertFalse(a.quiet_turn)
            self.assertEqual(a.ducks, [])
            self.assertEqual(set(a.states), {"idle"})
            self.assertEqual(a.heard, "previous command")
            self.assertEqual(a.last_assistant, "Previous answer.")
            self.assertEqual(a.after_calls, [])

            # 2) Brain commits to answering (calls before_speaking) -> activates turn, ducks, updates heard,
            #    transitions state out of idle, and opens Hot follow-up via _after_speaking.
            def real_reply(text, warm, cb):
                self.assertTrue(warm)
                cb()
                return {"end": False, "ignored": False}

            a2 = make_agent(real_reply)
            a2.final = ("A bit quieter", "A bit quieter")
            a2._end_capture()
            item2 = a2.inbox.get_nowait()
            a2._answer(item2[1], item2[2], item2[3], warm=item2[4], prev_lang=item2[5])
            time.sleep(0.05)                               # let daemon duck thread run
            self.assertFalse(a2.quiet_turn)
            self.assertEqual(a2.heard, "A bit quieter")
            self.assertIn("duck", a2.ducks)
            self.assertIn("busy", a2.states)
            self.assertEqual(a2.after_calls, [False])

            # 3) Transient API error during unactivated quiet warm-check stays silent & resumes warm.
            def boom(text, warm, cb):
                raise RuntimeError("transient network hiccup")

            a3 = make_agent(boom)
            a3._end_capture()
            item3 = a3.inbox.get_nowait()
            a3._answer(item3[1], item3[2], item3[3], warm=item3[4], prev_lang=item3[5])
            self.assertEqual(a3.mode, "warm")
            self.assertEqual(a3.ducks, [])
            self.assertEqual(set(a3.states), {"idle"})
        finally:
            for k, v in saved.items():
                if v is None:
                    sys.modules.pop(k, None)
                else:
                    sys.modules[k] = v


    def test_horizon_state_stays_active_for_working_and_warm(self):
        """Horizon must never vanish to 'idle' while background work runs ('working') or during the
        quiet 60 s continuation window ('warm', including silent Option C checks with zero flicker)."""
        import threading
        import types
        saved = {k: sys.modules.get(k) for k in ("sounddevice", "onnxruntime", "anthropic", "atomvoice.agent")}
        try:
            sys.modules.setdefault("sounddevice", types.SimpleNamespace())
            sys.modules.setdefault("onnxruntime", types.SimpleNamespace())
            sys.modules.setdefault("anthropic", types.SimpleNamespace())
            from atomvoice import agent as agent_mod, config
            with tempfile.TemporaryDirectory() as d:
                old_rt = config.RUNTIME
                config.RUNTIME = Path(d)
                try:
                    a = object.__new__(agent_mod.Agent)
                    a.lock = threading.RLock()
                    a.mode = "idle"
                    a.is_warm = False
                    a.quiet_turn = False
                    a.muted = False
                    a.no_key = False
                    a.heard = ""
                    a.said = ""
                    a.speech = None
                    a.level = 0.0
                    a.waiting = None
                    a.state_out = ""
                    a.shown = (0.0, None)
                    a.heavy = threading.Event()
                    a.loading = False
                    a.mic = type("Mic", (), {"source": "atom_voice_mic"})()
                    a.wake = type("W", (), {})()
                    a.speaker = type("Sp", (), {"busy": lambda self: False})()
                    a.jobs = type("J", (), {"running": lambda self: [], "summary": lambda self: []})()
                    a._working = False
                    a._busy = False
                    a.brain = type("B", (), {
                        "engine": "claude_code",
                        "working": lambda self: a._working,
                        "is_busy": lambda self: a._busy,
                    })()

                    self.assertEqual(a._set_state()["state"], "idle")

                    # Background job running while idle or warm -> 'working' (never drops to 'idle')
                    a._working = True
                    self.assertEqual(a._set_state()["state"], "working")
                    a.mode = "warm"
                    self.assertEqual(a._set_state()["state"], "working")

                    # Active quiet warm window with no background job -> 'warm' (steady during warm_cap & quiet_turn)
                    a._working = False
                    a.mode = "warm"
                    self.assertEqual(a._set_state()["state"], "warm")
                    a.mode = "capture"
                    a.is_warm = True
                    a.level = 0.7
                    st = a._set_state()
                    self.assertEqual(st["state"], "warm")
                    self.assertEqual(st["level"], 0.7)          # subtle warm voice feedback on Horizon
                    a.mode = "busy"
                    a.is_warm = False
                    a.quiet_turn = True
                    a.level = 0.0
                    st = a._set_state()
                    self.assertEqual(st["state"], "warm")
                    self.assertEqual(st["level"], 0.0)

                    # Foreground turn active (not quiet_turn) -> 'thinking' even if mode drifted
                    a.quiet_turn = False
                    a._busy = True
                    a.mode = "warm"
                    self.assertEqual(a._set_state()["state"], "thinking")
                finally:
                    config.RUNTIME = old_rt
        finally:
            for k, v in saved.items():
                if v is None:
                    sys.modules.pop(k, None)
                else:
                    sys.modules[k] = v

    def test_pre_barge_speaker_gate_and_empty_barge_recovery(self):
        """Regression test for the Bluetooth self-echo cut-off + empty-barge shutdown bugs:
        (1) CAM++ gate blocks own TTS echo and non-caller speech on Bluetooth BEFORE calling interrupt(),
            while allowing the real caller to barge in.
        (2) An empty pause after barge-in promotes to a full follow-up (with fuse + warm step-down on
            timeout) instead of wiping is_barge and slamming the conversation to idle, and immediately
            unmutes if the brain is still busy."""
        import collections
        import threading
        import time
        import types
        import numpy as np

        saved = {k: sys.modules.get(k) for k in ("sounddevice", "onnxruntime", "anthropic", "atomvoice.agent",
                                                 "atomvoice.ears")}
        try:
            sys.modules.setdefault("sounddevice", types.SimpleNamespace())
            sys.modules.setdefault("onnxruntime", types.SimpleNamespace())
            sys.modules.setdefault("anthropic", types.SimpleNamespace())
            from atomvoice import agent as agent_mod, ears
            from atomvoice.endpoint import Endpoint

            # 0) Edge silence trimming strips long preroll/pause silence without hurting active speech
            sr = ears.RATE
            tone = np.full(int(sr * 0.6), 0.25, np.float32)
            padded = np.concatenate([np.zeros(sr, np.float32), tone, np.zeros(int(sr * 1.2), np.float32)])
            trimmed = ears._trim_silence(padded, sr, 0.40)
            self.assertLess(len(trimmed), len(padded) * 0.5)
            self.assertGreaterEqual(len(trimmed), len(tone))

            # 1) Pre-barge CAM++ gate on Bluetooth sink
            loud = np.full(1280, 0.25, np.float32)
            caller_v = np.array([1.0, 0.0, 0.0], np.float32)
            tts_v = np.array([0.0, 1.0, 0.0], np.float32)
            friend_v = np.array([0.0, 0.0, 1.0], np.float32)

            ag = object.__new__(agent_mod.Agent)
            ag.cfg = {"barge_in": True, "pause": "patient", "speaker_lock": True}
            ag.name = "Neutrino"
            ag.lock = threading.RLock()
            ag.n = 100
            ag.barge = 0
            ag.barge_start = 0
            ag._last_barge_ignore_log = 0.0
            ag.high_latency_sink = True
            ag.preroll = collections.deque([loud] * 10, maxlen=25)
            ag.wake = type("W", (), {"score": lambda self, f: 0.0, "threshold": 0.5, "is_neural": True, "last_raw": 0.0})()
            ag.vad = type("V", (), {"prob": lambda self, f: 0.9})()
            ag.speaker = type("Sp", (), {"speaking": lambda self: True,
                                         "speech_since": time.monotonic() - 1.5})()
            ag.caller_emb = caller_v
            ag.tts_emb = tts_v
            ag.speaker_id = type("SID", (), {"embed": lambda self, x, r=sr: self._v, "_v": tts_v})()
            trig = []
            ag.interrupt = lambda: trig.append("interrupt")
            ag.begin_capture = lambda *a, **kw: trig.append("capture")

            # Own TTS echo over Bluetooth -> blocked BEFORE interrupt()
            for _ in range(6):
                ag.n += 1
                ag._watch_frame(loud, "busy")
            self.assertEqual(trig, [])
            self.assertEqual(ag.barge, 0)

            # Roommate/friend talking over Bluetooth -> blocked BEFORE interrupt()
            ag.speaker_id._v = friend_v
            for _ in range(6):
                ag.n += 1
                ag._watch_frame(loud, "busy")
            self.assertEqual(trig, [])

            # Real caller talking over Bluetooth -> interrupts immediately
            ag.speaker_id._v = caller_v
            for _ in range(6):
                ag.n += 1
                ag._watch_frame(loud, "busy")
            self.assertEqual(trig, ["interrupt", "capture"])

            # 2) Empty pause after barge-in promotes to follow=True with full FOLLOW_UP_S deadline
            ag2 = object.__new__(agent_mod.Agent)
            ag2.name = "Neutrino"
            ag2.cfg = {"pause": "patient", "follow_up": True}
            ag2.in_conversation = True
            ag2.carry = ""
            ag2.seen = ""
            ag2.cut_at = None
            ag2.cut_named = False
            ag2.from_wake = False
            ag2.is_barge = True
            ag2.follow = False
            ag2.wake_fallback_s = 0.25
            ag2.post_wake_voiced = 0
            ag2.n = 20
            ag2.deadline = 75
            ag2.cap_start = 0
            ag2.ep = Endpoint("patient")
            ag2.utt = []
            ag2.preroll = collections.deque(maxlen=25)
            vad_resets = []
            ag2.vad = type("V", (), {"reset": lambda self: vad_resets.append(1)})()
            ag2.mic = type("M", (), {"drain_list": lambda self: []})()
            ag2.brain = type("B", (), {"is_busy": lambda self: False})()
            ag2.stt = type("S", (), {"last": ([], []), "finish": lambda self: "", "begin": lambda self, a: None})()

            self.assertFalse(ag2._decode_or_continue("finished"))
            self.assertTrue(ag2.follow)
            self.assertFalse(ag2.is_barge)
            self.assertTrue(ag2.waiting["follow"])
            self.assertGreaterEqual(ag2.deadline, ag2.n + agent_mod._frames(agent_mod.FOLLOW_UP_S))
            self.assertEqual(len(vad_resets), 1)

            # 3) Empty pause after barge-in while brain is still busy -> ends capture immediately to unmute
            ag2.is_barge = True
            ag2.follow = False
            ag2.brain = type("B", (), {"is_busy": lambda self: True})()
            self.assertTrue(ag2._decode_or_continue("finished"))
            self.assertEqual(ag2.final, ("", ""))
        finally:
            for k, v in saved.items():
                if v is None:
                    sys.modules.pop(k, None)
                else:
                    sys.modules[k] = v


class Session20261208(unittest.TestCase):
    """The 2026-12-08 13:33 session: a real request turned away as side talk, a stop that kept answering the room,
    a 38 s chat after a stray wake answered, a two-minute hang on one Bash call, and a switched-off LED strip
    reported as a failure on every light command."""

    def _agent(self, final, **kw):
        import queue
        import threading
        import time
        import numpy as np
        from atomvoice import agent as agent_mod
        a = object.__new__(agent_mod.Agent)
        a.lock = threading.RLock()
        a.cfg = {"follow_up": True, "guard": True, "speaker_lock": True, "duck": False, "chimes": False,
                 "language": "en"}
        a.name = "Neutrino"
        a.mode, a.purpose, a.by_name, a.seen, a.carry = "capture", "command", False, "", ""
        a.from_wake, a.is_barge, a.is_warm, a.follow = False, False, False, False
        a.quiet_turn, a._pending_heard, a.end_rule, a.ep, a.stt, a.backlog = False, None, "pause", None, None, None
        a.utt = [np.ones(int(16000 * 0.6), np.float32) * 0.1]
        a.peak_db = -20.0
        a.heard, a.heard_language, a._reply_lang = "", "en", None
        a.last_assistant = "Done."
        a.in_conversation, a.warm_until, a.warm_voiced, a.barge = True, time.monotonic() + 50.0, 0, 0
        a.no_key, a.turn_seq = False, 0
        a.inbox = queue.Queue()
        a.speaker = type("S", (), {"last_speech_end": 0.0, "busy": lambda self: False,
                                   "wait": lambda self, t=5: None})()
        a.mouth = type("M", (), {"spoken": [], "recent_texts": lambda self, s=12.0: [],
                                 "wait": lambda self: None})()
        a.speaker_id = None
        a.caller_emb = a.tts_emb = None
        a.brain = type("B", (), {"is_busy": lambda self: False, "steer": lambda self, s, warm=False: False})()
        a._set_state = lambda **k: None
        a.final = (final, final)
        for k, v in kw.items():
            setattr(a, k, v)
        return a

    def _modules(self):
        import types
        saved = {k: sys.modules.get(k) for k in ("sounddevice", "onnxruntime", "anthropic", "atomvoice.agent")}
        sys.modules.setdefault("sounddevice", types.SimpleNamespace())
        sys.modules.setdefault("onnxruntime", types.SimpleNamespace())
        sys.modules.setdefault("anthropic", types.SimpleNamespace())

        def restore():
            for k, v in saved.items():
                if v is None:
                    sys.modules.pop(k, None)
                else:
                    sys.modules[k] = v
        self.addCleanup(restore)

    def test_warm_request_after_a_remark_gets_through(self):
        heard = ("Okay, let's try that again because I wanna make a video. "
                 "So for now can you turn off the TV please")
        self._modules()
        a = self._agent(heard, is_warm=True)
        a._end_capture()
        item = a.inbox.get_nowait()
        self.assertEqual(item[1], heard)
        self.assertTrue(item[4])                           # (warm: the brain still has the last word)

    def test_a_long_chat_with_no_request_goes_to_the_brain_as_warm(self):
        chat = ("Foi demasiado fun. Tipo, já não me libertia a fazer uma cena assim, tipo, ah boeto, isto foi tipo. "
                "Crazy. Primeiro que tudo foi tipo World Revelation para mim, isto foi tipo insane. Não é que "
                "estamos já neste ponto. Se tivéssemos dinheiro tipo aquilo era Easy.")
        self._modules()
        a = self._agent(chat, from_wake=True)
        a._end_capture()
        self.assertTrue(a.inbox.get_nowait()[4])
        ask = ("Okay so I have been thinking about the bar and the islands and the way the clock sits on the right "
               "for a while now and honestly I think it would look better on the left so can you move the clock there")
        b = self._agent(ask, from_wake=True)
        b._end_capture()
        self.assertFalse(b.inbox.get_nowait()[4])          # ("could you" / a request: answered as usual)
        short = self._agent("Tell me a joke", from_wake=True)
        short._end_capture()
        self.assertFalse(short.inbox.get_nowait()[4])

    def test_the_stop_word_ends_the_conversation_silently_and_keeps_the_work(self):
        import threading
        self._modules()
        a = self._agent("Neutrino, abort.", from_wake=True, turn_seq=4)
        a.final = ("Neutrino, abort.", "abort.")
        a.cancel, a.hard_cancel = threading.Event(), threading.Event()
        a.confirm_box = None
        a.mouth.busy, a.mouth.stop = (lambda: False), (lambda: None)
        ended = []
        a.end_conversation = lambda quiet=False: ended.append(quiet)
        a._end_capture()
        self.assertTrue(a.inbox.empty())                   # (nothing for the brain)
        self.assertEqual(ended, [True])                    # (no chime, back to the wake word only)
        self.assertTrue(a.cancel.is_set())                 # (its voice stops)
        self.assertFalse(a.hard_cancel.is_set())           # (the turn and its tools carry on)
        self.assertEqual(a.turn_seq, 5)                    # (a request queued before it never starts)

    def test_stop_listens_on_in_the_guarded_warm_window(self):
        import threading
        self._modules()
        a = self._agent("")
        a.mode = "busy"
        a.cancel, a.hard_cancel = threading.Event(), threading.Event()
        a.new_turn_cancels = lambda: (threading.Event(), threading.Event())
        said, warm, after = [], [], []
        a.speak = lambda t, c, **k: said.append(t)
        a._enter_warm = lambda quiet=True: warm.append(quiet)
        a._after_speaking = lambda *x: after.append(x)
        a._ack_stopped()
        self.assertEqual(said, ["Stopped."])
        self.assertEqual(warm, [True])
        self.assertEqual(after, [])                        # (no hot follow-up that answers the room)
        self.assertEqual(a.last_assistant, "Stopped.")

    def test_brain_bash_calls_stop_blocking_after_30_s(self):
        from atomvoice import claude_code
        seen = {}

        class FakePopen:
            def __init__(self, cmd, **kw):
                seen.update(kw)
                raise OSError("not really")
        saved = claude_code.subprocess.Popen
        claude_code.subprocess.Popen = FakePopen
        try:
            with self.assertRaises(OSError):
                claude_code.Session(["claude"], None, None)
        finally:
            claude_code.subprocess.Popen = saved
        self.assertEqual(seen["env"]["BASH_DEFAULT_TIMEOUT_MS"], "30000")
        self.assertIn("PATH", seen["env"])

    def test_ignore_utterance_ends_the_turn_with_an_unspoken_mark(self):
        from atomvoice import claude_code
        b = object.__new__(claude_code.CodeBrain)
        b.session = None
        b.agent = type("A", (), {"want_ignore": False})()
        msg = b._run_tool("ignore_utterance", {"reason": "room talk"})
        self.assertTrue(b.agent.want_ignore)
        self.assertIn("…", msg)

    def test_rules_say_how_to_wait_and_that_a_misheard_name_is_a_call(self):
        rules = (VOICE / "jarvis.md").read_text()
        self.assertIn("Never `read -t`", rules)
        self.assertIn("Latrina", rules)

    def test_a_light_switched_off_in_its_own_settings_is_skipped(self):
        import http.server
        import threading
        from atomvoice import desktop

        class Hub(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                self.rfile.read(int(self.headers.get("Content-Length") or 0))
                body = json.dumps({"error": "the strip is switched off here (settings: strip)"}).encode()
                self.send_response(400)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), Hub)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        with tempfile.TemporaryDirectory() as d:
            room = Path(d) / "room.json"
            room.write_text(json.dumps({"drivers": [
                {"kind": "hub", "baseUrl": f"http://127.0.0.1:{srv.server_port}", "header": "X-Roomlight"}]}))
            saved = desktop.ROOM_FILE
            desktop.ROOM_FILE = room
            try:
                out = json.loads(desktop._room_control("off", "", ""))
            finally:
                desktop.ROOM_FILE = saved
        self.assertTrue(out["ok"], out)
        self.assertIn("switched off here", out["drivers"][0]["skipped"])


class Typing(unittest.TestCase):
    """desktop_input sends keys only into the apps on the `type_into` list, and looks at the focus as it goes."""

    def setUp(self):
        from unittest import mock
        from atomvoice import config, desktop
        self.desktop = desktop
        self.listed = {o["key"]: o for o in modules.get("voice")["schema"]}["type_into"]["default"]
        self.sent, self.focus = [], []

        def send(req):
            self.sent.append(req.get("keys") or req.get("text"))
            return {"ok": True}
        for p in (mock.patch.object(config, "load", lambda: {"type_into": self.listed}),
                  mock.patch.object(desktop._INPUT, "send", send),
                  mock.patch.object(desktop.time, "sleep"),
                  mock.patch.object(desktop, "_focused",
                                    lambda: self.focus.pop(0) if len(self.focus) > 1 else self.focus[0])):
            p.start()
            self.addCleanup(p.stop)

    def type(self, *windows, **req):
        self.sent.clear()
        self.focus[:] = [{"id": w, "app": w} for w in windows]
        return json.loads(self.desktop.desktop_input(**req))

    def test_only_listed_apps(self):
        for app in ("zen", "firefox", "Google-chrome", "mpv", "org.kde.kwrite", "libreoffice-writer"):
            self.assertTrue(self.type(app, action="key", keys="f")["ok"], app)
        for app in ("org.kde.konsole", "Alacritty", "com.microsoft.VSCode", "org.kde.dolphin", "org.kde.kate",
                    "com.t3tools.T3Code", "jetbrains-idea", "plasmashell", "org.kde.krunner", "discord",
                    "zen.terminal", "notzen", "org.kde.konsole.zen", ""):
            out = self.type(app, action="type", text="rm -rf x")
            self.assertFalse(out["ok"], app)
            self.assertEqual(self.sent, [], app)
            self.assertIn("nothing was sent", out["error"])
            self.assertIn(app or "no app", out["error"])

    def test_the_focus_can_move(self):
        out = self.type("zen", "org.kde.konsole", action="key", keys="ctrl+l return")
        self.assertEqual((out["ok"], self.sent), (False, ["ctrl+l"]))
        self.assertIn("stopped after 1 steps: org.kde.konsole has the focus", out["error"])
        long = "x" * (self.desktop.CHUNK + 5)
        out = self.type("zen", "org.kde.konsole", action="type", text=long)
        self.assertEqual((out["ok"], "".join(self.sent)), (False, long[:self.desktop.CHUNK]))
        out = self.type("zen", "firefox", action="type", text=long)       # (both listed: still not what it began in)
        self.assertEqual((out["ok"], "".join(self.sent)), (False, long[:self.desktop.CHUNK]))
        self.assertTrue(self.type("zen", action="type", text=long)["ok"])
        self.assertEqual("".join(self.sent), long)

    def test_pasted_text_is_checked_too(self):
        from unittest import mock
        with mock.patch.object(self.desktop.shutil, "which", return_value="wl-copy"), \
                mock.patch.object(self.desktop.subprocess, "run") as run:
            self.assertFalse(self.type("org.kde.konsole", action="type", text="olá")["ok"])
            self.assertFalse(run.called)
            self.assertFalse(self.type("zen", "org.kde.konsole", action="type", text="olá")["ok"])
            self.assertEqual(self.sent, [])
            self.assertTrue(self.type("zen", action="type", text="olá")["ok"])
            self.assertEqual(self.sent, ["ctrl+v"])

    def test_the_users_own_list_and_an_unknown_focus(self):
        self.listed = " Org.KDE.Kate , "
        self.assertTrue(self.type("org.kde.kate", action="key", keys="f")["ok"])
        self.assertFalse(self.type("zen", action="key", keys="f")["ok"])
        self.listed = ""
        self.assertFalse(self.type("zen", action="key", keys="f")["ok"])
        self.focus[:] = []                                               # (KWin doesn't answer)
        self.assertFalse(json.loads(self.desktop.desktop_input("key", "f"))["ok"])


class Consent(unittest.TestCase):
    """consent.Exchange: which words, really heard, ask for a risky action."""

    def heard(self, *said, reply=""):
        from atomvoice import consent
        ex = consent.Exchange()
        ex.start(said[0], reply)
        for s in said[1:]:
            ex.add(s)
        return ex

    ASKED = {
        "restart_shell": (
            "Restart the shell.", "Can you please restart the desktop shell?", "My desktop's frozen. Restart it, please.",
            "Okay, so could you just go ahead and restart plasma", "No, restart the shell.", "Restart Atom's shell",
            "I want you to restart the taskbar", "Reinicia el escritorio por favor", "¿Puedes reiniciar la barra?",
            "Sí, reinicia el escritorio.", "Reinicia o ambiente de trabalho.", "Podes reiniciar o painel?"),
        "tv_focus_on": (
            "Turn on TV focus mode and open YouTube on the TV", "TV focus mode, please.", "Activate T.V. focus",
            "turn the TV focus mode on", "Put it in TV focus mode", "Open YouTube, then enable TV focus",
            "turn off the other screens", "Leave only the TV on", "Activa el modo de enfoque de la tele.",
            "Apaga las otras pantallas", "Liga o modo TV", "Ativa o modo foco na TV", "Desliga os outros ecrãs")}
    NOT_ASKED = {
        "restart_shell": (
            "Why did the shell restart?", "How do I restart the shell?", "Don't restart the shell.", "Restart Spotify",
            "What happens if I restart the shell", "If it freezes, restart the shell.", "Restart Discord on the desktop",
            "Restart the shell. No, wait.", "Marco said the shell needs a restart", "Did you restart the shell?",
            "restart the desktop computer", "no reinicies el escritorio", "não reinicies a barra", "yes", ""),
        "tv_focus_on": (
            "Turn off TV focus.", "Is TV focus on?", "turn the TV focus mode off", "Turn on the TV. Focus Zen",
            "Focus Zen on the TV", "play the trailer on the TV", "turn off the screens", "just watch TV",
            "Turn off the other lights", "Don't turn on TV focus", "Desactiva el modo TV", "desliga o modo tv")}

    def test_actions(self):
        for table, want in ((self.ASKED, True), (self.NOT_ASKED, False)):
            for action, lines in table.items():
                for line in lines:
                    self.assertIs(self.heard(line).asked_action(action), want, (action, line))

    def test_closing(self):
        for want, said, app, title in (
                (True, "Close YouTube", "zen", "Trailer - YouTube — Zen Browser"), (True, "close it", "zen", ""),
                (True, "Can you close the browser?", "zen", "x"), (True, "Close Spotify and Discord", "discord", "#dev"),
                (True, "cierra la terminal", "org.kde.konsole", "~ : zsh"), (True, "Fecha o Zen", "zen", "x"),
                (True, "ciérralo por favor", "mpv", "a"), (True, "Fecha isso", "mpv", "a"),
                (False, "Close Spotify", "zen", "Mail"), (False, "Close Spotify and open Zen", "zen", "Mail"),
                (False, "open YouTube", "zen", "YouTube"), (False, "Don't close Zen", "zen", "Mail"),
                (False, "move it to the TV", "zen", "x")):
            self.assertIs(self.heard(said).asked_close(app, title), want, said)

    def test_jobs(self):
        for want, said, title in (
                (True, "Run command 477", "run command 477"), (True, "Arregla el audio que cruje", "arreglar el audio"),
                (True, "Can you fix the audio crackle, it's back", "fix the audio crackle"),
                (False, "what time is it", "update the system"), (False, "the audio is nice today", "fix the audio"),
                (False, "clean up my downloads. No, forget it.", "clean downloads")):
            self.assertIs(self.heard(said).asked_job(title), want, said)

    def test_the_api_brain_asks_too(self):
        import threading
        import types
        from unittest import mock
        asked, started = [], []

        class Agent:
            cfg, heard_language, last_assistant = {"confirm": True}, "en", ""
            mouth = types.SimpleNamespace(spoken=[])
            jobs = types.SimpleNamespace(start=lambda title, task, **k: started.append(title) or {
                "id": 1, "model": "haiku"}, running=lambda: [])

            def confirm(self, question, cancel):
                asked.append(question)
                return False

            def speak(self, text, cancel, tag=""):
                pass
        with mock.patch.dict(sys.modules, {"anthropic": types.SimpleNamespace()}):
            sys.modules.pop("atomvoice.brain", None)
            from atomvoice import brain
            b = brain.Brain(Agent())
            job = {"title": "clean the downloads folder", "task": "x", "size": "quick", "act": True}
            b.exchange.start("Clean up my downloads folder")
            self.assertIn("started #1", b._tool("delegate", job, threading.Event()))
            b.exchange.nobody()                                             # (another job's report)
            self.assertIn("nothing was done", b._tool("delegate", job, threading.Event()))
            self.assertIn("nothing was done", b._tool("desktop_action", {"action": "restart_shell"}, threading.Event()))
            self.assertIn("started #1", b._tool("delegate", job | {"act": False}, threading.Event()))   # (only looks)
        sys.modules.pop("atomvoice.brain", None)
        self.assertEqual(started, ["clean the downloads folder"] * 2)
        self.assertEqual(asked, ["Shall I clean the downloads folder?", "Shall I restart the desktop shell?"])

    def test_answers_belong_to_the_question(self):
        ex = self.heard("fix the audio crackle")
        ex.start("Opus.", "Sure, Sonnet or Opus for that?")
        self.assertTrue(ex.asked_job("fix the audio crackle"))
        ex.start("What time is it?", "It's done.")
        self.assertFalse(ex.asked_job("fix the audio crackle"))
        for said, reply, want in (("Yes.", "It looks stuck. Shall I restart the shell?", True),
                                  ("Sí", "¿Quieres que reinicie el escritorio?", True),
                                  ("No.", "Shall I restart the shell?", False),
                                  ("Yes.", "Shall I restart the shell? Okay, I left it. Anything else?", False)):
            self.assertIs(self.heard(said, reply=reply).asked_action("restart_shell"), want, (said, reply))
        ex = self.heard("Restart the shell")
        ex.start("no", "Are you sure?")
        self.assertFalse(ex.asked_action("restart_shell"))
        self.assertFalse(self.heard("Restart the shell", "no wait, don't").asked_action("restart_shell"))


if __name__ == "__main__":
    unittest.main()
