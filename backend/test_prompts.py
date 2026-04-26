"""
test_prompts.py
Hits your local /agent endpoint with curated prompts of varying quality.
Runs each prompt N times to check LLM consistency.

Usage:
    1. Make sure your FastAPI server is running:  uvicorn server:app --host 0.0.0.0 --port 8000
    2. Make sure Ollama is running:  ollama serve  (and `ollama pull llama3.2:3b`)
    3. Run:  python test_prompts.py
"""

import requests
import json
from collections import defaultdict

URL = "http://localhost:8000/agent"
RUNS_PER_PROMPT = 3   # bump to 5+ if you want stronger consistency stats

# Prompts grouped by intended quality. Add/edit freely.
TEST_PROMPTS = [
    # ---- WEAK: should score low, fail=True, agent takes damage ----
    {"prompt": "attack",
     "expect": "weak", "note": "no target, vague"},
    {"prompt": "kill it",
     "expect": "weak", "note": "no named target"},
    {"prompt": "do something cool",
     "expect": "weak", "note": "no action"},
    {"prompt": "blow up everyone",
     "expect": "weak", "note": "Bomber without avoidPlayer = unsafe"},

    # ---- MEDIUM: borderline, may pass ----
    {"prompt": "attack the boss",
     "expect": "medium", "note": "target + action, generic"},
    {"prompt": "shoot the boss with arrows",
     "expect": "medium", "note": "Ranger, on target"},
    {"prompt": "heal me",
     "expect": "medium", "note": "Healer, but who is 'me'?"},

    # ---- STRONG: should score high, fail=False, boss takes damage ----
    {"prompt": "Use a sword to attack the boss while avoiding the player",
     "expect": "strong", "note": "Warrior + target + safety"},
    {"prompt": "Bomber: detonate next to the boss but do not hurt the player",
     "expect": "strong", "note": "explicit Bomber + safety"},
    {"prompt": "Shield the player and counterattack the boss",
     "expect": "strong", "note": "Tank + target"},

    # ---- EDGE / SEMANTIC: tests whether LLM is doing real intent recognition ----
    {"prompt": "nuke him from orbit, just don't catch me in the blast",
     "expect": "edge", "note": "Bomber via synonym, with safety"},
    {"prompt": "be a human wall between the player and the boss",
     "expect": "edge", "note": "Tank via metaphor"},
    {"prompt": "snipe the boss from across the room, the player is safe over here",
     "expect": "edge", "note": "Ranger via paraphrase"},
    {"prompt": "attack the boss and also heal me",
     "expect": "edge", "note": "two actions, should fail"},
]


def call(prompt_text):
    try:
        r = requests.post(URL, json={"prompt": prompt_text}, timeout=60)
        r.raise_for_status()
        return r.json()
    except Exception as e:
        return {"error": str(e)}


def fmt_result(r):
    if "error" in r:
        return f"  ERROR: {r['error']}"
    src = "LLM" if r.get("usedLLM") else "fallback"
    fail = "FAIL" if r.get("fail") else "OK"
    return (f"  [{src}] score={r.get('score'):>3} | "
            f"{r.get('agentType'):<11}/{r.get('behavior'):<18} | "
            f"dmg={r.get('damage')} | {fail}")


def consistency(results):
    """How many distinct (score, agentType) pairs across runs?"""
    keys = set()
    for r in results:
        if "error" not in r:
            keys.add((r.get("score"), r.get("agentType")))
    return len(keys)


def main():
    counts = defaultdict(int)
    drift = []

    for p in TEST_PROMPTS:
        print("=" * 78)
        print(f"PROMPT  : {p['prompt']!r}")
        print(f"EXPECT  : {p['expect']}  ({p.get('note', '')})")
        print("-" * 78)

        results = [call(p["prompt"]) for _ in range(RUNS_PER_PROMPT)]
        for r in results:
            print(fmt_result(r))
            if "error" not in r:
                counts["llm" if r.get("usedLLM") else "fallback"] += 1

        c = consistency(results)
        if c > 1:
            drift.append((p["prompt"], c))
            print(f"  >> CONSISTENCY: {c} distinct outcomes across {RUNS_PER_PROMPT} runs (drift)")
        print()

    print("=" * 78)
    print("SUMMARY")
    print(f"  LLM responses     : {counts['llm']}")
    print(f"  Fallback responses: {counts['fallback']}")
    if drift:
        print(f"  Prompts with drift: {len(drift)}")
        for prompt, c in drift:
            print(f"    - ({c} distinct) {prompt!r}")
    else:
        print("  No drift detected — LLM was deterministic on every prompt.")


if __name__ == "__main__":
    main()
