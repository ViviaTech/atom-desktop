"""Did the user ask for this? The answer comes from what was heard, never from the model. (stdlib only, so tests run
anywhere.)

A few actions are worth a question first: they restart the desktop, darken the screens, close a window or send a
subagent off to change things. When the words heard in this exchange plainly ask for one, it just happens; otherwise
the agent asks out loud and waits for a clear yes. "Plainly" is strict on purpose: a command that opens a clause
("okay, can you restart the shell"), in English, Spanish or Portuguese. A mention, a question about it, an "if" or a
"don't" isn't one, and being wrong that way costs one spoken yes."""
import re
import threading

from . import guard, text

_CLAUSE = re.compile(r"[.,;:!?¿¡…]+|\b(?:and|then|but|y|e|luego|despues|pero|depois)\b")
_IF = re.compile(r"\b(?:if|unless|si|se|caso|whenever)\b")
# Words that may come before the command and still leave it a command ("so could you please just ...")
_LEAD = guard._SOFT | guard._CALL | set(
    "can could would will you should we i im id ill me want wanna need to like lets let us go ahead try said told "
    "must have gotta do shall may "
    "puedes podrias quiero que necesito quisiera me gustaria tienes debes vamos a "
    "quieres "
    "pode podes podias poderias consegues quero queres preciso gostava gostaria de tens deves tu".split())
_BACK = re.compile(r"^(?:no|nope|nah|dont|do not|never|stop|cancel|wait|hold on|forget|espera|cancela|olvida\w*|"
                   r"dejalo|nao|esquece|deixa)\b")

_DET = r"(?:the|my|this|that|your|whole|entire|el|la|los|las|mi|tu|o|a|os|as|meu|minha|do|da|de|del|kde|atom|plasma)"
_AGAIN = r"(?: (?:now|please|again|for me|por favor|ahora|ya|agora|ja|outra vez|otra vez))*$"
_RESTART = r"(?:restart|reload|relaunch|reboot|reset|reinici\w+|relanz\w+|recarg\w+|relanc\w+|recarreg\w+)"
_SHELL = (r"(?:shell|plasma ?shell|plasma|desktop|task ?bar|bar|panel|atom|escritorio|barra|"
          r"(?:ambiente|area) de trabalho|painel)\b(?! (?:pc|computer|app|entry|background))")
_ON = (r"(?:turn on|switch on|turn|switch|activate|enable|start|enter|go|put|use|set|engage|open|launch|bring up|"
       r"activ\w+|enciend\w+|pon\w*|inici\w+|entra\w*|usa\w*|cambi\w+|pas[ae]\w*|"
       r"ativ\w+|lig(?:a|ar|ue)|poe|por|mete\w*|coloca\w*|muda\w*)")
_TV_FOCUS = (r"(?:tv focus(?:ed)?|tv mode|focus(?:ed)?(?: mode)?(?: on| in| for)?(?: the| my)? tv|"
             r"modo (?:de )?(?:foco |enfoque |focus )?(?:(?:en|de|no|na|da|do) )?(?:la |el |a |o )?tv(?: focus)?|"
             r"(?:foco|enfoque)(?: de| en| na| no| da| do)?(?: la| el| a)? tv)")
_ONLY_TV = r"(?:only|just|solo|so|apenas|somente)(?: (?:the|my|la|mi|el|a|o|minha|on|en|na))* tv(?: (?:on|lit|encendida|prendida|ligada|acesa))?"
_REST = (r"(?:all |todas |todos |todo |toda )?(?:the |my |las |los |mis |os |as |o |a |el |la )?"
         r"(?:other|rest|otras|otros|demas|resto|outras|outros|restantes)(?: of the| de las| de los| dos| das)? "
         r"(?:screens?|monitors?|displays?|pantallas?|monitor\w*|ecras?|telas?)")

# How each action is asked for: patterns for a clause's words once what may come before a command is off
_ASKED = {
    "restart_shell": [rf"{_RESTART}(?: {_DET})* {_SHELL}"],
    "tv_focus_on": [
        rf"{_ON}(?: (?:it|me|us|the|my|to|in|into|on|el|la|en|a|al|o|no|na|em|para))* {_TV_FOCUS}\b",
        rf"(?:the |el |o )?{_TV_FOCUS}(?: mode)?(?: on)?{_AGAIN}",
        rf"(?:(?:leave|keep|light|{_ON}|dej\w+|deix\w+)(?: on)? )?{_ONLY_TV}{_AGAIN}",
        rf"(?:turn|switch|shut) off {_REST}\b", rf"(?:turn|switch|shut) {_REST} off\b",
        rf"(?:darken|black out|apag\w+|oscurec\w+|deslig\w+|escurec\w+) {_REST}\b"],
}
_SHELL_IT = rf"{_RESTART}(?: (?:it|that|this|lo|la|eso|isso|ela|ele))?{_AGAIN}"     # ("My desktop froze. Restart it.")
_CLOSE = (r"(?:close|shut|quit|exit|kill|dismiss|get rid of|cierr\w+|cerrar\w*|fech\w+|feche|encerr\w+|mata\w*|"
          r"sal de|sai d[aeo])\b")
_THIS = re.compile(rf"^{_CLOSE}(?: (?:down|it|this|that|them|one|these|those|all|everything|the|my|el|la|los|las|esta?|"
                   r"est[eoa]s?|ess[eoa]s?|es[eo]|o|a|os|as|todo|todos|todas|tudo|isso|isto|"
                   rf"windows?|tabs?|apps?|ventanas?|janelas?|pestanas?|aplicac\w+))*{_AGAIN}")
_MEANS = {"browser": "zen firefox chrome chromium brave", "navegador": "zen firefox chrome chromium brave",
          "terminal": "konsole alacritty kitty ghostty", "consola": "konsole alacritty kitty ghostty",
          "files": "dolphin", "archivos": "dolphin", "ficheiros": "dolphin", "vscode": "code"}
_DULL = set("the and for with from this that run running start make please into about their para con los las una uno "
            "por que com dos das uma new window app".split())

QUESTIONS = {
    "restart_shell": {"en": "Shall I restart the desktop shell?", "es": "¿Reinicio el escritorio?",
                      "pt": "Reinicio o ambiente de trabalho?"},
    "tv_focus_on": {"en": "Shall I turn on TV focus mode?", "es": "¿Activo el modo TV?", "pt": "Ligo o modo TV?"},
    "close": {"en": "Shall I close {what}?", "es": "¿Cierro {what}?", "pt": "Fecho {what}?"},
    "job": {"en": "Shall I {what}?", "es": "¿Lo hago? {what}.", "pt": "Faço isto? {what}."},
}


def question(kind, lang="en", what=""):
    """The short spoken question before `kind`, in the language they last spoke."""
    forms = QUESTIONS[kind]
    return forms.get(lang, forms["en"]).format(what=what)


def _fold(said):
    """`said` in lower case without accents or apostrophes, every way to say TV as "tv" (punctuation stays)."""
    s = text._fold((said or "").lower())
    s = re.sub(r"['’]s\b|['’]", "", s)
    s = re.sub(r"\bt v\b|\btele(?:vision|visor|visao)?\b", "tv", s)
    return re.sub(r"[-_]", " ", s)


def _clauses(said):
    """The clauses of `said` as (its words, the command in it: those words without what may come before one). A
    sentence with an "if" in it has no commands."""
    out = []
    said = re.sub(r"\bt\. ?v\b\.?", "tv", (said or "").strip(), flags=re.I)
    for sentence in re.split(r"(?<=[.!?;])\s+", said):
        iffy = _IF.search(re.sub(r"\bsí|^\W*si,", " ", sentence.lower()))     # ("Sí, reinicia ..." has no "if")
        for part in _CLAUSE.split(_fold(sentence)):
            words = re.findall(r"\w+", part)
            i = 0
            while i < len(words) and words[i] in _LEAD:
                i += 1
            if words:
                out.append((" ".join(words), "" if iffy else " ".join(words[i:])))
    return out


class Exchange:
    """What was heard since the user last started something: their request, what they added while it was being worked
    on, and what a short answer to the agent's question ("Opus", "yes") belongs to. And what they said to a yes or
    no question about it."""

    def __init__(self):
        self.lock = threading.Lock()
        self.heard = []
        self.answers = {}

    def start(self, said, reply=""):
        """The user said something new. `reply` = the agent's last words, when they were heard to the end."""
        asked = re.search(r"[^.!?¿]*\?\s*$", reply)          # (what it ended on)
        before = []
        if asked and len(guard._words(said)) <= 12 and not text._NO.search(said):
            before = self.heard + ([asked.group()] if text.is_yes(said) else [])   # ("Shall I close Zen?" "Yes.")
        self.heard, self.answers = before + [said], {}

    def add(self, said):
        """They added this while it was working."""
        self.heard, self.answers = self.heard + [said], {}

    def nobody(self):
        """A turn nobody spoke for: a background job ended."""
        self.heard, self.answers = [], {}

    # ---- did they ask for it?
    def _asks(self, wanted):
        """Is there a command `wanted(command, the clauses after it, all of them)` likes, with no "no, wait" later?"""
        clauses = [c for said in self.heard for c in _clauses(said)]
        for i in range(len(clauses) - 1, -1, -1):
            words, command = clauses[i]
            if command and wanted(command, clauses[i + 1:], clauses):
                return True
            if _BACK.match(words):
                return False
        return False

    def asked_action(self, action):
        """Did they ask for this risky desktop action?"""
        def wanted(command, _after, clauses):
            if any(re.match(p, command) for p in _ASKED[action]):
                return action != "tv_focus_on" or not re.search(rf"{_TV_FOCUS}.* off\b", command)
            return action == "restart_shell" and bool(re.match(_SHELL_IT, command)) and \
                any(re.search(rf"\b{_SHELL}", c[0]) for c in clauses)
        return self._asks(wanted)

    def asked_close(self, app, title):
        """Did they ask to close this window: by its app or a word of its title, or just "close it"?"""
        names = set(re.findall(r"\w{3,}", _fold(f"{app.replace('.', ' ')} {title}"))) - _DULL
        names |= {word for word, apps in _MEANS.items() if names & set(apps.split())}

        def wanted(command, after, _clauses):
            if not re.match(_CLOSE, command):
                return False
            named = command.split()
            for words, _ in after:                          # ("close Spotify and Discord")
                if words.split()[0] in guard._DO:
                    break
                named += words.split()
            return bool(_THIS.match(command) or names & set(named))
        return self._asks(wanted)

    def asked_job(self, title):
        """Did they ask for this piece of work? Its title is in their own words: at least half of them were heard, in
        a request."""
        def same(w, h):
            return w == h or (len(w) > 4 and h.startswith(w[:-2]))
        title = re.findall(r"\w+", _fold(title))
        words = {w for w in title if (len(w) > 2 or w.isdigit()) and w not in _DULL}
        clauses = [c for said in self.heard for c in _clauses(said)]
        heard = {w for c in clauses for w in c[0].split()}
        found = sum(any(same(w, h) for h in heard) for w in words)
        if not found or found * 2 < len(words) or text.is_abort(self.heard[-1]) or _BACK.match(clauses[-1][0]):
            return False
        return any(guard.request_cue(said) for said in self.heard) or \
            any(same(title[0], c[1].split(" ")[0]) for c in clauses)      # ("clean ...": a verb guard doesn't know)

    def ask(self, key, confirm):
        """The user's answer to `confirm()`, asked once per `key` and exchange (one question at a time)."""
        with self.lock:
            if key not in self.answers:
                self.answers[key] = bool(confirm())
            return self.answers[key]
