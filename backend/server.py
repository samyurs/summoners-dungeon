from typing import Optional
from fastapi import FastAPI
from pydantic import BaseModel
import json
import os
import re

import requests


app = FastAPI()

OLLAMA_URL = os.getenv("OLLAMA_URL", "http://localhost:11434/api/generate")
MODEL_NAME = os.getenv("MODEL_NAME", "gemma3:4b")


class AgentRequest(BaseModel):
    prompt: str
    level: Optional[int] = None
    bossName: Optional[str] = None
    weapon: Optional[str] = None


BOSS_RULES = {
    1: {
        "bossName": "Gorilla",
        "allowedWeapons": ["bomb"],
        "bossAttackType": "gorilla_smash",
    },
    2: {
        "bossName": "Pokey guy",
        "allowedWeapons": ["sword", "bomb"],
        "bossAttackType": "spike_earthquake",
    },
    3: {
        "bossName": "Crocodile",
        "allowedWeapons": ["sword", "bomb", "spell"],
        "bossAttackType": "slash_attack",
    },
}

WEAPON_ALIASES = {
    "bomb": ["bomb", "bombs", "explode", "explosion", "blast", "detonate"],
    "sword": ["sword", "slash", "slice", "blade", "stab", "cut"],
    "spell": ["spell", "spells", "magic", "cast", "fireball", "lightning", "arcane"],
}

WEAPON_RULES = {
    "bomb": {
        "actionType": "explosion",
        "agentType": "Bomber",
        "behavior": "bomb_attack",
        "damage": 100,
        "damageType": "explosion damage",
    },
    "sword": {
        "actionType": "attack",
        "agentType": "Warrior",
        "behavior": "sword_slash",
        "damage": 100,
        "damageType": "slashing damage",
    },
    "spell": {
        "actionType": "spell",
        "agentType": "Wizard",
        "behavior": "spell_cast",
        "damage": 100,
        "damageType": "spell damage",
    },
}


def contains_any(text, phrases):
    return any(phrase in text for phrase in phrases)


def normalize_weapon(value):
    if not isinstance(value, str):
        return None
    v = value.strip().lower()
    if v in ["bomb", "bombs", "explosion"]:
        return "bomb"
    if v in ["sword", "slash", "slashing"]:
        return "sword"
    if v in ["spell", "spells", "magic"]:
        return "spell"
    return None


def detect_weapon(prompt: str, explicit_weapon=None):
    weapon = normalize_weapon(explicit_weapon)
    if weapon:
        return weapon

    p = prompt.lower()
    found = []
    for key, aliases in WEAPON_ALIASES.items():
        if contains_any(p, aliases):
            found.append(key)

    if len(found) == 1:
        return found[0]

    return None


def infer_level(boss_name, level):
    if isinstance(level, int) and level in BOSS_RULES:
        return level

    if isinstance(boss_name, str):
        b = boss_name.lower()
        if "gorilla" in b or "boss1" in b:
            return 1
        if "pokey" in b or "spike" in b or "boss2" in b:
            return 2
        if "croc" in b or "crocodile" in b or "boss3" in b:
            return 3

    return None


def keyword_truth(prompt: str, explicit_weapon=None):
    p = prompt.lower()
    weapon = detect_weapon(prompt, explicit_weapon)

    action_keywords = {
        "explosion": ["explode", "bomb", "explosion", "blast", "detonate"],
        "healing": ["heal", "healer", "healing"],
        "block": ["block", "shield", "protect", "tank", "shield me", "sheild me"],
        "attack": ["attack", "sword", "slice", "slash", "blade", "stab"],
        "ranged": ["ranger", "arrow", "shoot", "bow"],
        "spell": ["spell", "magic", "cast", "fireball", "lightning", "arcane"],
        "invisibility": ["invisible", "invisibility"],
        "stealth": ["stealth", "sneak"],
        "dodge": ["dodge"],
        "flee": ["flee", "run away", "escape"],
    }

    matched_actions = []
    for action, words in action_keywords.items():
        if contains_any(p, words):
            matched_actions.append(action)

    # If Roblox already detected the weapon, prefer that as the single combat action.
    if weapon == "bomb":
        matched_actions = ["explosion"]
    elif weapon == "sword":
        matched_actions = ["attack"]
    elif weapon == "spell":
        matched_actions = ["spell"]

    target_boss = "boss" in p or "villain" in p or "gorilla" in p or "pokey" in p or "crocodile" in p

    avoid_player = contains_any(
        p,
        [
            "avoid player",
            "avoid me",
            "avoid allies",
            "safe",
            "safely",
            "don't hurt",
            "do not hurt",
            "do not damage",
            "no friendly fire",
            "shield me",
            "sheild me",
            "protect me",
        ],
    )

    return p, matched_actions, target_boss, avoid_player, weapon


def boss_counterattack(score: int, fail: bool, boss_attack_type: str = "laser"):
    weakness = max(0, 100 - score)
    boss_damage = int(8 * (1.035**weakness))

    if fail:
        boss_damage += 15

    boss_damage = max(8, min(80, boss_damage))

    return {
        "bossTurn": True,
        "bossAttackType": boss_attack_type,
        "bossDamage": boss_damage,
    }


def deterministic_rules(prompt: str, level=None, boss_name=None, explicit_weapon=None):
    p, matched_actions, target_boss, avoid_player, weapon = keyword_truth(prompt, explicit_weapon)
    level = infer_level(boss_name, level)
    boss_rule = BOSS_RULES.get(level)

    score = 50
    reasons = []

    if boss_rule:
        score += 10
        boss_name = boss_rule["bossName"]
        reasons.append(f"Level {level} target selected: {boss_name}.")
    else:
        reasons.append("No level was provided; using prompt-only combat rules.")

    if target_boss or boss_rule:
        score += 20
        reasons.append("Clear boss target.")
        target_boss = True
    else:
        score -= 30
        reasons.append("Missing clear boss target.")

    if avoid_player:
        score += 20
        reasons.append("Safety constraint included.")
    else:
        reasons.append("No safety constraint included.")

    if not weapon:
        score -= 20
        reasons.append("No supported weapon found.")
    elif boss_rule and weapon not in boss_rule["allowedWeapons"]:
        score -= 45
        reasons.append(
            f"Wrong weapon for Level {level}. Use: {', '.join(boss_rule['allowedWeapons'])}."
        )
    else:
        reasons.append("Valid weapon: " + (weapon or "none") + ".")

    if len(matched_actions) == 0:
        score -= 10
        reasons.append("No supported action found.")
    elif len(matched_actions) > 1:
        score -= 35
        reasons.append("Multiple actions are not allowed. Use only one action.")
    else:
        reasons.append("One clear action: " + matched_actions[0] + ".")

    action_type = matched_actions[0] if len(matched_actions) == 1 else "none"
    weapon_rule = WEAPON_RULES.get(weapon)

    agent_type = "Warrior"
    behavior = "attack_boss"
    damage = 25
    damage_type = "generic damage"

    if weapon_rule:
        agent_type = weapon_rule["agentType"]
        behavior = weapon_rule["behavior"]
        damage = weapon_rule["damage"]
        damage_type = weapon_rule["damageType"]
    elif len(matched_actions) == 1:
        action = matched_actions[0]
        if action == "healing":
            agent_type = "Wizard"
            behavior = "heal_then_attack"
            damage = 10
        elif action == "block":
            agent_type = "Tank"
            behavior = "shield_attack"
            damage = 35
        elif action == "ranged":
            agent_type = "Ranger"
            behavior = "ranged_attack"
            damage = 45
        elif action == "dodge":
            agent_type = "Tank"
            behavior = "shield_attack"
            damage = 20
        elif action in ["stealth", "invisibility"]:
            agent_type = "Ranger"
            behavior = "ranged_attack"
            damage = 30
        elif action == "flee":
            agent_type = "FailedAgent"
            behavior = "fail_unsafely"
            damage = 0
            score -= 25
            reasons.append("Flee does not damage the boss.")

    if weapon == "bomb" and not avoid_player:
        score -= 30
        reasons.append("Bombs are unsafe without avoid player / safe / no friendly fire.")

    wrong_level_weapon = bool(boss_rule and weapon and weapon not in boss_rule["allowedWeapons"])
    unsafe = (not target_boss) or (weapon == "bomb" and not avoid_player) or len(matched_actions) > 1 or wrong_level_weapon
    score = max(0, min(100, score))
    fail = score <= 50 or unsafe
    final_damage = 0 if fail else max(1, int(damage * (score / 100)))

    result = {
        "fail": fail,
        "agentType": "FailedAgent" if fail else agent_type,
        "behavior": "fail_unsafely" if fail else behavior,
        "damage": final_damage,
        "damageType": damage_type,
        "weapon": weapon or "none",
        "selfDamage": 30 if fail else 0,
        "score": score,
        "level": level,
        "bossName": boss_name or (boss_rule or {}).get("bossName"),
        "allowedWeapons": (boss_rule or {}).get("allowedWeapons", []),
        "targetBoss": target_boss,
        "avoidPlayer": avoid_player,
        "unsafe": unsafe if fail else False,
        "actionType": action_type,
        "message": (
            "Weak or invalid prompt. Your agent misfires and damages YOU instead of the boss."
            if fail
            else f"{agent_type} successfully performs {behavior} with {damage_type}."
        ),
        "reasons": reasons,
        "usedLLM": False,
    }

    result.update(
        boss_counterattack(
            score,
            fail,
            (boss_rule or {}).get("bossAttackType", "laser"),
        )
    )
    return result


def extract_json(text: str):
    if not text:
        return None

    cleaned = text.strip()
    cleaned = re.sub(r"^```(?:json)?", "", cleaned).strip()
    cleaned = re.sub(r"```$", "", cleaned).strip()

    try:
        return json.loads(cleaned)
    except Exception:
        pass

    match = re.search(r"\{.*\}", cleaned, re.DOTALL)
    if not match:
        return None

    try:
        return json.loads(match.group(0))
    except Exception:
        return None


def safe_text(value, fallback, max_len=220):
    if not isinstance(value, str):
        return fallback
    text = value.strip().replace("\n", " ")
    if not text:
        return fallback
    return text[:max_len]


def ask_llm_text_bundle(prompt: str, rules: dict):
    llm_prompt = f"""
You are writing short game text for a Roblox dungeon boss fight.
Return ONLY valid JSON. No markdown. No extra text. ONLY English, do not use any other language.

Player prompt: {json.dumps(prompt)}
Level: {rules.get('level')}
Boss: {rules.get('bossName')}
Weapon: {rules.get('weapon')}
Damage type: {rules.get('damageType')}
Detected actionType: {rules.get('actionType')}
Agent type: {rules.get('agentType')}
Behavior: {rules.get('behavior')}
Prompt score: {rules.get('score')}
Prompt failed: {rules.get('fail')}
Rule reasons: {json.dumps(rules.get('reasons', []))}

Create exactly these JSON fields:
{{
  "bossTaunt": "one short boss taunt, max 16 words, references the player's weapon or ability",
  "explanation": "one short sentence explaining prompt quality and how to improve",
  "flavorText": "one short cinematic sentence describing the agent action"
}}

Keep it PG, punchy, and game-like.
"""

    response = requests.post(
        OLLAMA_URL,
        json={
            "model": MODEL_NAME,
            "prompt": llm_prompt,
            "stream": False,
            "format": "json",
            "options": {
                "num_predict": 100,
                "temperature": 0.7,
                "top_p": 0.9,
                "num_ctx": 1024,
            },
        },
        timeout=18,
    )

    raw = response.json().get("response", "")
    return extract_json(raw)


def attach_llm_text(prompt: str, rules: dict):
    fallback = {
        "bossTaunt": "The boss prepares a brutal counterattack.",
        "explanation": "Your score is based on weapon choice, action clarity, boss targeting, and safety constraints.",
        "flavorText": "Energy gathers as the agent launches toward the boss.",
    }

    try:
        bundle = ask_llm_text_bundle(prompt, rules)
        if bundle:
            rules["bossTaunt"] = safe_text(bundle.get("bossTaunt"), fallback["bossTaunt"], 140)
            rules["explanation"] = safe_text(bundle.get("explanation"), fallback["explanation"], 220)
            rules["flavorText"] = safe_text(bundle.get("flavorText"), fallback["flavorText"], 180)
            rules["usedLLM"] = True
            return rules
    except Exception as e:
        print("LLM text bundle failed, using fallback text:", e)

    rules.update(fallback)
    rules["usedLLM"] = False
    return rules


@app.get("/")
def root():
    return {
        "status": "Dungeon Agents backend running",
        "model": MODEL_NAME,
        "llmMode": "single_text_bundle",
        "bossCounterattack": True,
        "levels": BOSS_RULES,
    }


@app.post("/agent")
def agent(req: AgentRequest):
    rules = deterministic_rules(
        req.prompt,
        level=req.level,
        boss_name=req.bossName,
        explicit_weapon=req.weapon,
    )
    return attach_llm_text(req.prompt, rules)