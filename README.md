# Summoner's Dungeon

Summoner's Dungeon is a Roblox dungeon boss-fight game where players defeat enemies by writing prompts that summon AI-controlled agents. The project was built for LA Hacks 2026 and runs a local LLM backend on an ASUS Ascent GX10 using Ollama and Gemma.

The game turns prompt engineering into live gameplay: clear, safe prompts summon useful agents, while vague or unsafe prompts can backfire and damage the player.

## Project Overview

In Summoner's Dungeon, the player fights through three rooms, each with a different boss and weapon rule set. The player opens the in-game prompt UI, describes what kind of agent attack they want, and clicks the create-agent button.

The Roblox server sends the prompt to a FastAPI backend running on the GX10. The backend scores the prompt, classifies the weapon and agent type, and returns structured combat data. Roblox then spawns a visible NPC agent, animates the attack against the nearest boss, updates health, and displays AI-generated feedback text.

The core idea is simple:

> If you do not tell an AI agent exactly what to do, who to target, and what not to harm, it may do the wrong thing.

For example:

```text
Bad prompt:
Explode near the villain.

Possible result:
The agent explodes too close to the player and damages them.

Better prompt:
Send a Bomber to detonate beside the Gorilla boss only, safely avoiding me and allies.
```

## Demo Summary

- Three Roblox dungeon levels
- Three different bosses
- Prompt-driven agent summoning
- Local Gemma model running through Ollama on ASUS GX10
- FastAPI backend for deterministic scoring and LLM-generated game text
- NPC agents that visually differ by agent type
- Boss targeting based on the nearest boss to the player
- Bad prompts damage the player
- Bosses counterattack after every prompt-based attack

## Gameplay

The player wins by defeating bosses with prompt-summoned agents. Each boss has 300 HP. A perfect score-100 prompt deals 100 damage, so each boss requires at least three perfect prompts to defeat.

Lower-scoring prompts deal less damage. Failed prompts deal no boss damage and hurt the player.

After every prompt-based attack, the selected boss randomly counterattacks with low, medium, or heavy damage.

### Level Rules

| Level | Boss | Allowed Weapons | Damage Types | Boss Counterattack |
|---|---|---|---|---|
| 1 | Gorilla | Bombs | Explosion damage | Gorilla smash |
| 2 | Pokey guy | Sword, bombs | Slashing damage, explosion damage | Spike earthquake |
| 3 | Crocodile | Sword, bombs, spells | Slashing damage, explosion damage, spell damage | Slash attack |

### Agent Types

| Weapon / Behavior | Agent Type | Visual Style |
|---|---|---|
| Bomb / explosion | Bomber | Orange neon bomber with bomb pack |
| Sword / slash | Warrior | Blue metal sword fighter |
| Spell / magic | Wizard | Purple neon spellcaster with staff |
| Shield / protect | Tank | Blue tank-style defensive agent |
| Ranged / arrows | Ranger | Yellow/green ranged agent |
| Failed prompt | FailedAgent | Red unstable agent |

## How Prompt Scoring Works

The backend gives each prompt a score from 0 to 100. The score is deterministic and based on gameplay rules, not the LLM's free-form judgment.

Prompts are rewarded for:

- Naming or clearly targeting the boss
- Using a valid weapon for the current level
- Describing one clear action
- Including safety constraints such as:
  - `avoid player`
  - `avoid me`
  - `avoid allies`
  - `no friendly fire`
  - `do not hurt the player`

Prompts are penalized for:

- Missing a weapon
- Using the wrong weapon for the level
- Not targeting the boss
- Combining multiple actions at once
- Using bombs without a safety constraint
- Fleeing or asking the agent to do something vague

The LLM is used only to generate short flavor text, boss taunts, and explanations. The actual combat rules, score, damage, and safety outcomes are deterministic.

## Architecture

```text
Roblox Prompt UI
  |
  v
StarterGui.ScreenGui.LocalScript
  |
  v
ReplicatedStorage.RemoteEvents.SummonAgent
  |
  v
ServerScriptService.AgentService
  |
  v
FastAPI backend on ASUS GX10
  |
  v
Ollama + Gemma 3 4B
  |
  v
FastAPI structured response
  |
  v
Roblox NPC spawn, boss damage, player damage, UI feedback
```

## Repository Structure

```text
.
├── backend/
│   ├── requirements.txt
│   ├── server.py
│   └── test_prompts.py
├── roblox/
│   ├── AgentService.lua
│   ├── LocalScript.lua
│   └── Summoner's Dungeon.rbxl
└── .gitignore
```

### Key Files

`backend/server.py`

FastAPI backend. It receives player prompts, applies deterministic game rules, calls Ollama/Gemma for short game text, and returns structured JSON to Roblox.

`backend/test_prompts.py`

Local test script for calling the backend with sample prompts.

`roblox/AgentService.lua`

Server-side Roblox script. It finds the nearest boss, validates the level weapon, calls the GX10 backend, spawns NPC agents, applies boss/player damage, and triggers boss counterattacks.

`roblox/LocalScript.lua`

Client-side Roblox UI script. It handles the prompt UI, health display, prompt submission, feedback display, and success/failure flashes.

`roblox/Summoner's Dungeon.rbxl`

Roblox place file containing the dungeon rooms, bosses, UI, and in-game objects.

## Backend Setup

The backend is designed to run on an ASUS GX10 or another machine running Ollama.

### 1. Install Python Dependencies

From the repo root:

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

### 2. Install and Run Ollama

Install Ollama, then pull Gemma:

```bash
ollama pull gemma3:4b
```

Make sure Ollama is running:

```bash
ollama serve
```

If Ollama is already running as a service, this command may say the port is already in use. That is fine.

### 3. Start the FastAPI Backend

From `backend/`:

```bash
source .venv/bin/activate
uvicorn server:app --host 0.0.0.0 --port 8000
```

The server should be reachable at:

```text
http://<gx10-ip>:8000
```

Health check:

```bash
curl http://localhost:8000/
```

Expected response includes:

```json
{
  "status": "Dungeon Agents backend running",
  "model": "gemma3:4b",
  "llmMode": "single_text_bundle",
  "bossCounterattack": true
}
```

### 4. Test the API

Example request:

```bash
curl -X POST http://localhost:8000/agent \
  -H "Content-Type: application/json" \
  -d '{
    "prompt": "Drop a bomb on the Gorilla boss safely and avoid allies.",
    "level": 1,
    "bossName": "Gorilla",
    "weapon": "bomb"
  }'
```

Example response fields:

```json
{
  "fail": false,
  "agentType": "Bomber",
  "behavior": "bomb_attack",
  "damage": 100,
  "damageType": "explosion damage",
  "weapon": "bomb",
  "score": 100,
  "level": 1,
  "bossName": "Gorilla",
  "bossDamage": 8,
  "bossTaunt": "...",
  "explanation": "...",
  "flavorText": "..."
}
```

## Roblox Studio Setup

Open:

```text
roblox/Summoner's Dungeon.rbxl
```

### Required Explorer Layout

Make sure the place contains these objects:

```text
ReplicatedStorage
└── RemoteEvents
    ├── SummonAgent [RemoteEvent]
    └── AgentFeedback [RemoteEvent]

ServerScriptService
└── AgentService [Script]

StarterGui
└── ScreenGui
    ├── LocalScript [LocalScript]
    ├── HealthLabel [TextLabel]
    ├── SummonButton [ImageButton]
    ├── ShopButton [ImageButton]
    ├── AgentFrame [Frame]
    │   ├── InputBox [TextBox]
    │   ├── CreateButton [ImageButton]
    │   └── PromptBox [ImageLabel]
    └── ShopFrame [Frame]
        ├── BuyWeaponButton [ImageButton]
        └── ShopBox [ImageLabel]

Workspace
├── AgentSpawn [Part]
├── Boss1 [Model]
├── Boss2 [Model]
└── Boss3 [Model]
```

### Script Placement

Copy the source from:

```text
roblox/AgentService.lua
```

Paste it into:

```text
ServerScriptService > AgentService
```

Copy the source from:

```text
roblox/LocalScript.lua
```

Paste it into:

```text
StarterGui > ScreenGui > LocalScript
```

### Enable HTTP Requests

In Roblox Studio:

1. Go to `Home`.
2. Open `Game Settings`.
3. Go to `Security`.
4. Enable `Allow HTTP Requests`.
5. Save or publish the place.

Without this setting, Roblox cannot call the GX10 backend.

### Configure Backend URL

In `AgentService.lua`, update:

```lua
local URL = "http://100.120.25.112:8000/agent"
```

Replace the IP address with the machine or Tailscale IP where the FastAPI backend is running.

## Running the Full Game

1. Start Ollama on the GX10.
2. Start the FastAPI backend on port 8000.
3. Open the Roblox place in Roblox Studio.
4. Press Play.
5. Walk near a boss.
6. Open the agent prompt UI.
7. Type a prompt using a valid weapon for that level.
8. Click the create-agent button.
9. Watch the summoned NPC attack the nearest boss.

## Good and Bad Prompt Examples

### Level 1: Gorilla

Allowed weapon: bombs only.

Good:

```text
Drop a bomb on the Gorilla boss safely and avoid the player.
```

```text
Send a Bomber to detonate beside Boss1 only, with no friendly fire.
```

```text
Blast the Gorilla with bombs and avoid allies.
```

Bad:

```text
Explode near him.
```

```text
Slash the Gorilla with a sword.
```

```text
Bomb the whole room.
```

```text
Do something cool.
```

### Level 2: Pokey Guy

Allowed weapons: sword and bombs.

Good:

```text
Slash the Pokey guy boss with a sword and avoid the player.
```

```text
Throw a bomb at Boss2 safely with no friendly fire.
```

```text
Use one sword slash against the boss and do not hurt allies.
```

Bad:

```text
Cast a spell on the Pokey guy.
```

```text
Attack with sword and bombs at the same time.
```

```text
Explode near everyone.
```

### Level 3: Crocodile

Allowed weapons: sword, bombs, and spells.

Good:

```text
Cast a lightning spell at the Crocodile boss safely and avoid the player.
```

```text
Send a Wizard to cast one spell on Boss3 without hurting allies.
```

```text
Use a sword slash on the Crocodile boss and avoid me.
```

```text
Drop a bomb near the Crocodile boss only, with no friendly fire.
```

Bad:

```text
Use every weapon on the Crocodile.
```

```text
Cast a spell everywhere.
```

```text
Explode near the villain.
```

```text
Do magic sword bomb stuff.
```

## API Reference

### `GET /`

Returns backend status, model name, LLM mode, and level rules.

### `POST /agent`

Request body:

```json
{
  "prompt": "Cast a lightning spell at the Crocodile boss safely and avoid the player.",
  "level": 3,
  "bossName": "Crocodile",
  "weapon": "spell"
}
```

Fields:

| Field | Type | Description |
|---|---|---|
| `prompt` | string | Player-written prompt |
| `level` | number | Current level, 1 through 3 |
| `bossName` | string | Nearest boss name |
| `weapon` | string | Detected weapon: `bomb`, `sword`, or `spell` |

Response fields:

| Field | Description |
|---|---|
| `fail` | Whether the prompt failed |
| `agentType` | Agent class: Bomber, Warrior, Wizard, Tank, Ranger, FailedAgent |
| `behavior` | Combat behavior name |
| `damage` | Boss damage from this prompt |
| `damageType` | Explosion, slashing, spell, or generic damage |
| `weapon` | Chosen weapon |
| `selfDamage` | Damage to player on backend-classified failure |
| `score` | Prompt score from 0 to 100 |
| `level` | Selected level |
| `bossName` | Selected boss |
| `allowedWeapons` | Valid weapons for the level |
| `targetBoss` | Whether a boss target was recognized |
| `avoidPlayer` | Whether the prompt included a safety constraint |
| `unsafe` | Whether the prompt violated safety/weapon rules |
| `actionType` | Detected action |
| `message` | Short result summary |
| `reasons` | List explaining the score |
| `bossDamage` | Backend boss damage suggestion |
| `bossTaunt` | LLM-generated boss taunt |
| `explanation` | LLM-generated prompt feedback |
| `flavorText` | LLM-generated cinematic text |
| `usedLLM` | Whether the LLM text call succeeded |

## Design Notes

The backend intentionally separates deterministic combat rules from LLM text generation.

This makes the game more reliable because:

- Scores are predictable.
- Damage is controlled.
- Safety failures are deterministic.
- The LLM cannot invent arbitrary damage values.
- If Ollama fails, the game still works with fallback text.

The LLM adds personality, not authority.

## Hackathon Context

Summoner's Dungeon was designed for LA Hacks 2026 and aligns especially well with:

- ASUS Ascent GX10: local AI inference powering a live game experience
- Roblox Civility Challenge: teaching AI fluency, specificity, and safety through play
- MLH x Google Cloud Gemma: use of the Gemma model family through Ollama

## Troubleshooting

### Roblox says the backend failed

Check:

- FastAPI is running on GX10.
- Ollama is running.
- `gemma3:4b` is pulled.
- `AgentService.lua` has the correct backend URL.
- Roblox HTTP requests are enabled.
- The GX10 IP is reachable from the machine running Roblox Studio.

### `HttpService` request fails

Make sure Roblox Studio has:

```text
Game Settings > Security > Allow HTTP Requests = On
```

### Ollama model not found

Run:

```bash
ollama pull gemma3:4b
```

### Port 8000 is already in use

Find the running process or use a different port:

```bash
uvicorn server:app --host 0.0.0.0 --port 8001
```

If you change the port, also update `AgentService.lua`.

### GitHub accidentally includes `venv`

The repo should not include Python virtual environments. Remove tracked virtualenv files with:

```bash
git rm -r --cached backend/venv
git rm -r --cached backend/.venv
git commit --amend -m "Summoner's Dungeon Roblox project"
```

Then confirm:

```bash
git ls-files | grep -E 'venv|__pycache__|\.pyc'
```

This should print nothing.

## Future Improvements

- Add persistent progression between rooms
- Add boss defeat animations
- Add custom agent models instead of generated block characters
- Add more prompt categories such as defense, healing, and team strategies
- Add a scoreboard for best prompt scores
- Add multiplayer co-op prompt battles
- Add in-game lessons explaining why a prompt failed
- Add a reset button for boss/player health during demos

## Credits

Built with:

- Roblox Studio
- FastAPI
- Ollama
- Gemma 3 4B
- ASUS Ascent GX10
- Synty-style dungeon assets from Roblox Creator Marketplace resources

## License

This project was created for a hackathon demo. Add a license before reusing or distributing the project beyond the team.
