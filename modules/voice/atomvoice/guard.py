"""After a wake: does what it heard sound like something said TO the assistant? (stdlib only, so tests run anywhere.)
The wake is cheap and sometimes wrong: a near-homophone in a conversation, the TV, a name the recognizer wrote
down mangled. The spotter fires, the STT writes whatever followed, and this decides whether it's worth waking the
brain. Unsure means silence: a missed call costs one repeat, an answer to somebody else's talk costs trust.

    garbage        no words, only fillers, noise, a script it doesn't speak ("Όριο τρίγ")      -> ignored
    someone else   "Hey Marco, can you pass the salt"                                          -> ignored
    its name       said first in the transcript, however the recognizer spelled it            -> answered
    a request      a question, a command or a wish, in English, Spanish or Portuguese       -> answered
    anything else  a story, a remark, a long stretch of talk                                    -> ignored

Once a conversation is going (a follow-up, the hotkey) only the first two rules apply: they meant it. The same for
the trained "hey Jarvis" model, which rarely fires on anything else."""
import difflib
import re
import unicodedata
from collections import namedtuple

from . import text

Verdict = namedtuple("Verdict", "answer why")

LEAD = 3                    # (words before its name that still count as calling it: "Okay, hey, Neutrino")

_FILLERS = set("uh um umm uhm er erm ah aha eh ehm oh hm hmm mm mmm mhm huh ha ay ai ui pff tsk".split())
_HAILS = set("hey hi hello yo oye oiga hola ola ei ey oi".split())     # (a greeting: "Hey Marco" is for Marco)
_CROWD = set("guys everyone everybody folks chicos chicas todos gente pessoal malta".split())

# How a request opens, accents dropped: a question word or "can you" (English, Spanish, Portuguese), or a verb in
# its command form. Examples of the shape, not every verb there is.
_ASK = set("what whats when where who whom whose which why how is are do does did can could would will should "
           "que cual cuales quien como cuando donde cuanto puedes podrias puede podes pode podias consegues "
           "quanto qual quais quem onde quando".split())
_DO = set("open close play pause stop resume mute unmute turn switch set show tell find search look check run start "
          "launch restart kill make create write read remind add remove delete send call take give bring lower raise "
          "increase decrease lock activate deactivate enable disable ask say explain list translate calculate count "
          "put move press click scroll minimize maximize fullscreen focus go wait hold undo fix help install update "
          "dim brighten darken skip next previous cancel choose pick select accept queue join leave exit quit type "
          "change swap repeat replay verify save clear reset download hide get comment "
          "abre abrir abra cierra cerrar pon poner reproduce pausa para parar deten silencia quita sube baja busca "
          "buscar muestra muestrame dime dame enciende apaga activa desactiva ejecuta inicia reinicia lanza haz "
          "crea escribe lee recuerdame anade borra envia llama cambia explica traduce calcula mueve mover pulsa "
          "presiona clica minimiza maximiza enfoca espera ayuda arregla instala actualiza oscurece aclara cancela "
          "trae elige acepta sal repite guarda limpia descarga oculta "
          "fecha fechar poe toca reproduz tira baixa procura pesquisa mostra diz liga desliga ativa "
          "desativa executa lanca faz cria escreve lembra adiciona envia muda traduz move mover carrega clica "
          "minimiza maximiza espera ajuda corrige instala atualiza escurece clareia cancela aumenta diminui volta "
          "traz escolhe aceita sai repete guarda limpa esconde".split())
_SOFT = set("please por favor porfa so and then now ok okay well actually just also instead entonces pues ahora "
            "vale bueno entao agora pronto tambem tambien".split()) | text._GREETING | _FILLERS
_CALL = (_SOFT - {"o", "ao"}) | {"yeah", "yep", "wait"}  # ("a" = STT for "hey"; "o"/"el"/"the" stay noun articles)
_WISH = re.compile(r"^(i (need|want|would like|d like)|id like|quiero|necesito|quisiera|me gustaria|preciso|quero|"
                   r"gostava|gostaria)\b")
_CONTINUE = re.compile(
    r"^(?:(?:ok|okay|oh|ah|uh|um|so|and|well|wait|actually|hey|yeah|yep|vale|bueno|entonces|entao|pronto|olha)\s+)*"
    r"(?:also\b|one more\b|another\b|instead\b|do it\b|do that\b|go ahead\b|go back\b|"
    r"(?:let'?s\s+)?(?:try|do|start)\s+(?:that\s+|it\s+|this\s+)?(?:again|over)\b|"
    r"(?:let'?s\s+)?(?:start\s+|do\s+it\s+|do\s+that\s+)?from\s+the\s+(?:start|beginning|top)\b|"
    r"(?:tenta\w*\s+|intenta\w*\s+|prueba\s+)?(?:de\s+novo|de\s+nuevo)\b|"
    r"next one\b|previous one\b|second one\b|first one\b|third one\b|that one\b|not that one\b|"
    r"(?:it'?s\s+|that'?s\s+)?(?:too\s+(?:loud|quiet|bright|dark|fast|slow|big|small)|"
    r"still\s+(?:muted|paused|loading|frozen|stuck|playing|on|off|dark|quiet|loud)|"
    r"(?:on\s+the\s+)?wrong\s+(?:screen|monitor|display|tv|window|video|tab|one))|"
    r"(?:a\s+(?:bit|little)\s+)?(?:louder|quieter|softer|brighter|darker|higher|lower|bigger|smaller)\b|"
    r"(?:that\s+|it\s+)?(?:didn'?t|did\s+not)\s+work\b|nothing\s+happened\b|not\s+working\b|"
    r"(?:you|you'?re|it|that|your\s+\w+)\s+(?:got\s+cut|cut\s+(?:off|out)|stopped(?:\s+talking)?|froze)\b|"
    r"keep\s+going\b|continue\b|finish\s+(?:that|saying)\b|say\s+that\s+again\b|"
    r"(?:i\s+)?(?:didn'?t|couldn'?t|can'?t)\s+hear\b|"
    r"that'?s\s+(?:all|everything|it)\b|goodbye\b|good\s*night\b|bye\b|"
    r"never\s*mind\b|forget it\b|thank you\b|thanks\b|"
    r"tambien\b|tambem\b|otra vez\b|outra vez\b|mas una\b|mais uma\b|en realidad\b|na verdade\b|"
    r"mas\s+(?:alto|bajo|fuerte|suave)|mais\s+(?:alto|baixo|forte|suave)|"
    r"no\s+funciono\b|nao\s+funcionou\b|te\s+cortaste\b|se\s+corto\b|cortou\b|continua\b|sigue\b|"
    r"eso\s+es\s+todo\b|e\s+tudo\b|"
    r"hazlo\b|ponlo\b|faz isso\b|mete\b|gracias\b|obrigad[oa]\b)"
)


def _words(s):
    return re.findall(r"[^\W_]+(?:['’-][^\W_]+)*", s)


def _garbage(heard):
    """Why `heard` can't be speech meant for it (None when it can be)."""
    words = _words(heard)
    if not words:
        return "no words"
    letters = [c for c in heard if c.isalpha()]
    if letters and sum("LATIN" in unicodedata.name(c, "") for c in letters) < 0.7 * len(letters):
        return "not a language it speaks"                  # (the STT wrote Greek or Chinese for Portuguese)
    low = [text._bare(w) for w in words]
    if all(w in _FILLERS for w in low):
        return "only fillers"
    if len(low) >= 3 and len(set(low)) == 1:
        return "the same word over and over"
    if not any(w.isdigit() or re.search(r"[aeiouy]", w) for w in low):
        return "no real word"
    return None


def _someone_else(heard, name):
    """Who a greeting at the start of `heard` is for ("Hey Marco, ..."), when that isn't the assistant."""
    words = heard.split()
    if len(words) < 2 or text._bare(words[0]) not in _HAILS:
        return None
    who = words[1].strip(",.!?¿¡")
    if text._bare(who) in _CROWD:
        return who
    if not who[:1].isupper():                              # ("Hey, can you ..." has nobody in it)
        return None
    if text.name_span(" ".join(words[1:3]), name) or \
            difflib.SequenceMatcher(None, text._bare(who), text._bare(name)).ratio() >= 0.5:
        return None                                        # (its own name, however the STT bent it)
    return who


def _cue(heard):
    """What makes `heard` look like a request, or None: a question mark, a question word, a command verb, a wish,
    opening any of its sentences ("Okay, let's try that again. Turn off the TV"), or "can you" anywhere in it
    ("So for now can you turn off the TV please")."""
    if "?" in heard or "¿" in heard:
        return "a question"
    asks = True                                    # (later sentences: a command or a wish, not "Ah, que ...")
    for part in re.split(r"(?<=[.!;])\s+", heard.strip()):
        cue = _opens_request(part, asks)
        if cue:
            return cue
        if any(w not in _SOFT for w in map(text._bare, _words(part))):
            asks = False                           # ("Hmm. What time is it": a filler isn't the first sentence)
    if _POLITE.search(text._fold(heard.lower()).replace("’", "'")):
        return "a request"
    return None


_POLITE = re.compile(r"\b(?:can|could|would|will)\s+you\b|\b(?:puedes|podrias|podes|podias|consegues)\b")


def _opens_request(heard, asks=True):
    """_cue for one sentence: does it open with a question word (when `asks`), a command verb or a wish?"""
    raw = heard.split()
    words = [text._bare(x.split("-")[0]) for x in raw]                          # ("mostra-me" = mostra)
    i = 0
    while i < len(words) and (not words[i] or words[i] in _SOFT):
        i += 1                                             # ("Hey, please open ..." / "ok, so ...")
    starts = [i]
    if i + 1 < len(words) and raw[i].endswith(","):
        starts.append(i + 1)                               # (what's left of a name the STT bent: "Jerry, can you ...")
    for s in starts:
        rest = words[s:]
        if _WISH.match(" ".join(rest[:4])):
            return "a wish"
        if rest and ((asks and rest[0] in _ASK) or rest[0] in _DO):
            return "a question or command"
    return None


def request_cue(heard):
    """True when `heard` asks for something anywhere in it: a request or a conversation continuation."""
    return bool(_cue(heard) or _continuation_cue(heard))


def _continuation_cue(heard):
    """True for clear conversational follow-ups in a warm window ('also ...', 'one more thing', 'try again',
    'the second one', 'do that', 'thanks')."""
    folded = text._fold((heard or "").lower().replace("ç", "c").replace("’", "'"))
    cleaned = re.sub(r"[^a-z0-9']+", " ", folded).strip()
    return bool(cleaned and _CONTINUE.match(cleaned))


def _called(words, span):
    """True when the name at `span` in `words` is a call: nothing before it but a greeting or filler."""
    lead = [text._bare(w) for w in words[:span[0]]]
    return span[0] <= LEAD and all(not w or w in _CALL for w in lead)


def judge(transcript, heard, name, by_name=True, warm=False, last_assistant=""):
    """Should `heard` (the request, the wake phrase already cut from it) be answered? `transcript` = everything the
    STT wrote (the name included). by_name = the keyword spotter woke it (not the hotkey, the trained model or a
    conversation going). warm = quiet post-follow-up continuation window: requires a name call, request/question,
    continuation cue, or a short direct answer to an assistant question.
    -> Verdict(answer, why): `why` is a few words for the log."""
    heard = (heard or "").strip()
    why = _garbage(heard)
    if why:
        return Verdict(False, f"garbage: {why}")
    who = _someone_else(heard, name)
    if who:
        return Verdict(False, f"said to {who}")
    if warm:
        words = (transcript or heard).split()
        span = text.name_span(transcript or heard, name)
        if span and _called(words, span):
            return Verdict(True, "it was called by name")
        cue = _cue(heard)
        if cue:
            return Verdict(True, cue)
        if _continuation_cue(heard) or text.is_abort(heard) or text.is_abort_redirect(heard):
            return Verdict(True, "a conversation continuation")
        if ("?" in (last_assistant or "") or "¿" in (last_assistant or "")) and len(_words(heard)) <= 12:
            return Verdict(True, "an answer to its question")
        return Verdict(False, "its name was only mentioned" if span else "side talk in warm window")
    if not by_name:
        return Verdict(True, "a conversation was going")
    words = (transcript or "").split()
    span = text.name_span(transcript or "", name)
    if span and _called(words, span):
        return Verdict(True, "it was called by name")
    cue = _cue(heard)
    if cue:
        return Verdict(True, cue)
    return Verdict(False, "its name was only mentioned" if span else "nothing in it asks for anything")
