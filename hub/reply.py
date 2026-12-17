"""
hub/reply.py -- the short reply for the owner: a small language model if one is running, else a template.

The language model runs OFFLINE on your laptop with Ollama (https://ollama.com):
    ollama pull qwen2.5:0.5b        (about 400 MB, once)
Ollama then serves it at http://localhost:11434. Nothing leaves the laptop.

Team 11 (GigaChad) improvements:
  1. Cause-aware, visitor-count-aware deterministic templates with tiered battery alerts
     (<7 days critical, <14 days low) and distinct held-ring vs held-message wording.
  2. Safety guardrails on optional LLM output: length cap, banned hallucination/identity/
     emergency terms, and mandatory deterministic template for `urgent`, `dnd_on`, `dnd_off`,
     and `held` so critical alerts are never delayed or softened.
"""
import os
import re
import time

import requests

LM = os.environ.get("HUB_LM", "qwen2.5:0.5b")
OLLAMA = os.environ.get("OLLAMA_URL", "http://localhost:11434")

TIMEOUT_S = float(os.environ.get("HUB_LM_TIMEOUT", "5"))   # past this, the template answers instead
BACKOFF_S = 60          # after the language model fails or times out, use the template for this long,
_lm_down_until = 0.0    # so one slow model cannot make every later reply wait

CAUSE_PHRASE = {
    "gesture:wave": "waved at the door",
    "gesture:knock": "knocked on the door",
    "gesture:circle": "drew a circle to leave a message",
    "gesture:shake": "shook the doorbell urgently",
    "gesture:tilt": "tilted the doorbell",
    "word:go": 'said "go" to ring the bell',
    "word:on": 'said "on" to leave a message',
    "word:stop": 'said "stop" to cancel',
    "word:off": 'said "off" to cancel',
}

# Words a doorbell with no camera/identity sensor must NEVER hallucinate
BANNED_WORDS = (
    "man", "woman", "child", "stranger", "intruder", "burglar", "thief",
    "police", "911", "ambulance", "package", "parcel", "delivery", "mail",
    "weapon", "gun", "knife", "dangerous", "suspicious", "unlock", "unlocked",
)

PROMPT = (
    "You are a smart doorbell talking to the homeowner. Write ONE short, factual sentence "
    "(at most 20 words) about this event. Event: {action} ({cause_phrase}). "
    "Visitors today: {visitors}. Battery: {battery}. "
    "Do not guess who the visitor is, do not mention packages or emergencies, and do not invent facts."
)


def _format_battery(days_left):
    if days_left is None:
        return "Battery: unknown."
    base = f"Battery: ~{days_left:.0f} days left"
    if days_left < 7:
        return base + " (CRITICAL: charge immediately)."
    if days_left < 14:
        return base + " (low: charge soon)."
    return base + "."


def _template_reply(action, cause, days_left, visitors, key=None):
    k = key or action
    bat = _format_battery(days_left)
    cp = CAUSE_PHRASE.get(cause, "")
    v_txt = f"Visitor #{visitors} today" if visitors > 0 else "No visitors yet"

    if k == "visitor":
        msg = f"{v_txt}: someone {cp or 'is at the door'}."
    elif k == "ring":
        msg = f"Doorbell ring ({v_txt}): visitor {cp or 'asked you to come to the door'}."
    elif k == "message":
        msg = f"Message request ({v_txt}): visitor {cp or 'wants to leave a message'}."
    elif k == "cancel":
        msg = f"Cancelled ({v_txt}): visitor {cp or 'cancelled the request'}; no action needed."
    elif k == "urgent":
        msg = f"URGENT ALERT ({v_txt}): visitor {cp or 'triggered urgent'}! Please check the door now."
    elif k == "dnd_on":
        msg = "Do Not Disturb is ON (rings and messages held; urgent alerts still come through)."
    elif k == "dnd_off":
        msg = "Do Not Disturb is OFF (normal notifications resumed)."
    elif k == "held":
        what = "message request" if action == "message" else "doorbell ring"
        msg = f"Held during Do Not Disturb ({v_txt}): {what} logged for later."
    else:
        msg = f"Doorbell event: {action}."

    return f"{msg} {bat}"


def _passes_guardrails(text):
    if not text or len(text) > 160 or len(text.split()) > 28:
        return False
    low = text.lower()
    for bad in BANNED_WORDS:
        if re.search(rf"\b{re.escape(bad)}\b", low):
            return False
    return True


def make_reply(action, cause, days_left, visitors, key=None):
    """Returns (reply, source, milliseconds). `key` picks the template (defaults to the action)."""
    battery = f"about {days_left:.0f} days left" if days_left is not None else "unknown"
    t0 = time.perf_counter()
    global _lm_down_until
    # Never let an LLM delay or alter urgent or DND-control/held messages
    use_lm = (
        LM.lower() != "none"
        and key not in ("dnd_on", "dnd_off", "held")
        and action != "urgent"
        and time.monotonic() >= _lm_down_until
    )
    if use_lm:
        try:
            r = requests.post(
                f"{OLLAMA}/api/generate",
                timeout=TIMEOUT_S,
                json=dict(
                    model=LM,
                    prompt=PROMPT.format(
                        action=action,
                        cause_phrase=CAUSE_PHRASE.get(cause, cause),
                        visitors=visitors,
                        battery=battery,
                    ),
                    stream=False,
                    options=dict(num_predict=40, temperature=0.2),
                ),
            )
            r.raise_for_status()
            text = r.json().get("response", "").strip().split("\n")[0]
            if _passes_guardrails(text):
                return text, f"language model {LM}", round((time.perf_counter() - t0) * 1000, 1)
        except Exception:
            _lm_down_until = time.monotonic() + BACKOFF_S

    text = _template_reply(action, cause, days_left, visitors, key)
    return text, "template", round((time.perf_counter() - t0) * 1000, 1)
