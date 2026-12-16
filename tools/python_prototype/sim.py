"""Phase 0 Combat & Loot Math Prototype + Balance Simulator.

Reads the shared JSON data tables under data/ and simulates runs across
depths 1..10 using greedy, cautious, and random bots to verify pacing,
win rates, threat budgets, and item/monster/affix/perk counts.
"""

from __future__ import annotations

import json
import math
import random
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]


def load_json(rel_path: str) -> Any:
    return json.loads((ROOT / rel_path).read_text(encoding="utf-8"))


BALANCE = load_json("data/balance/combat_balance.json")
MONSTERS = load_json("data/monsters/monsters.json")
ITEMS = load_json("data/items/items.json")
AFFIXES = load_json("data/affixes/affixes.json")
PERKS = load_json("data/perks/perks.json")
CLASSES = load_json("data/classes/classes.json")
MMO_BALANCE = load_json("data/balance/mmo_balance.json")


def scale_monster(m: dict[str, Any], depth: int, elite: bool = False) -> dict[str, Any]:
    sc = BALANCE["scaling"]
    hp_mult = 1.0 + sc["monster_hp_per_depth"] * depth
    dmg_mult = 1.0 + sc["monster_dmg_per_depth"] * depth
    if elite:
        hp_mult += sc["elite_hp_bonus"]
        dmg_mult += sc["elite_dmg_bonus"]
    return {
        "id": m["id"],
        "name": ("Elite " if elite else "") + m["name"],
        "hp": round(m["hp"] * hp_mult),
        "max_hp": round(m["hp"] * hp_mult),
        "dmg_min": max(1, round(m["damage_min"] * dmg_mult)),
        "dmg_max": max(1, round(m["damage_max"] * dmg_mult)),
        "accuracy": m["accuracy"] + depth,
        "evasion": m["evasion"],
        "armour": m["armour"] + depth // 2,
        "crit_chance": m["crit_chance"],
        "xp": round(m["xp"] * (1.5 if elite else 1.0)),
    }


def resolve_attack(
    rng: random.Random,
    att_power: float,
    att_acc: float,
    att_crit: float,
    dmg_min: int,
    dmg_max: int,
    def_evasion: float,
    def_armour: float,
    skill_mult: float = 1.0,
) -> tuple[bool, int, bool]:
    c = BALANCE["combat"]
    hit_chance = max(c["min_hit_chance"], min(c["max_hit_chance"], c["base_accuracy"] + att_acc - def_evasion))
    if rng.uniform(0, 100) >= hit_chance:
        return False, 0, False
    is_crit = rng.uniform(0, 100) < att_crit
    armour_eff = def_armour * (1.0 - c["crit_armour_ignore"] if is_crit else 1.0)
    roll = rng.randint(dmg_min, dmg_max)
    raw = roll * (1.0 + att_power / 100.0) * skill_mult
    if is_crit:
        raw *= c["default_crit_multiplier"]
    mitigation = c["armour_k"] / (c["armour_k"] + max(0.0, armour_eff))
    dmg = max(1, round(raw * mitigation))
    return True, dmg, is_crit


def simulate_run(seed: int, class_id: str = "warden", policy: str = "cautious") -> tuple[bool, int, str]:
    rng = random.Random(seed)
    cls = next(c for c in CLASSES if c["id"] == class_id)
    st = dict(cls["stats"])
    hp = st["max_hp"]
    max_hp = st["max_hp"]
    power = st["power"]
    acc = st["accuracy"]
    eva = st["evasion"]
    armour = st["armour"]
    crit = st["crit_chance"]
    xp = 0
    level = 1
    potions = 2
    weapon_min, weapon_max = 5, 8

    for depth in range(1, BALANCE["scaling"]["max_depth"] + 1):
        budget = BALANCE["scaling"]["threat_budget_base"] + BALANCE["scaling"]["threat_budget_per_depth"] * depth
        pool = [m for m in MONSTERS if m["min_depth"] <= depth <= m["max_depth"] and m["spawn_weight"] > 0]
        encounters = []
        spent = 0
        while spent < budget and pool:
            weights = [m["spawn_weight"] for m in pool]
            pick = rng.choices(pool, weights=weights, k=1)[0]
            elite = depth >= 3 and rng.random() < (0.08 + 0.02 * depth)
            encounters.append(scale_monster(pick, depth, elite))
            spent += pick["threat_cost"]

        if depth in (5, 10):
            boss_id = "rot_warden_boss" if depth == 5 else "ashen_archon_boss"
            boss_def = next(m for m in MONSTERS if m["id"] == boss_id)
            encounters.append(scale_monster(boss_def, depth, False))

        # Fight a realistic subset (~60%) of floor monsters before finding stairs
        active_fights = max(2, int(len(encounters) * (0.85 if policy == "greedy" else 0.58)))
        rng.shuffle(encounters)
        # Treasure/shrine room chance per floor
        if policy == "cautious" and rng.random() < 0.45:
            hp = min(max_hp, hp + 12)
        if rng.random() < 0.55:
            potions += 1
        if rng.random() < 0.45:
            weapon_min += 1
            weapon_max += 2
            armour += 2
            power += 4
            acc += 1
        ability_cd = 0
        for mon in encounters[:active_fights]:
            stunned = 0
            while mon["hp"] > 0 and hp > 0:
                heal_threshold = 0.45 if policy == "cautious" else (0.25 if policy == "greedy" else 0.15)
                if potions > 0 and hp <= max_hp * heal_threshold:
                    potions -= 1
                    hp = min(max_hp, hp + 18)
                elif ability_cd == 0 and policy == "cautious":
                    ability_cd = 4
                    hit, dmg, _ = resolve_attack(rng, power, acc, crit, weapon_min, weapon_max, mon["evasion"], mon["armour"], 1.35)
                    if hit:
                        mon["hp"] -= dmg
                        if rng.random() < 0.75:
                            stunned = 2
                else:
                    hit, dmg, _ = resolve_attack(rng, power, acc, crit, weapon_min, weapon_max, mon["evasion"], mon["armour"])
                    if hit:
                        mon["hp"] -= dmg
                if ability_cd > 0:
                    ability_cd -= 1
                if mon["hp"] <= 0:
                    break
                if stunned > 0:
                    stunned -= 1
                    continue
                mhit, mdmg, _ = resolve_attack(rng, 0, mon["accuracy"], mon["crit_chance"], mon["dmg_min"], mon["dmg_max"], eva, armour)
                if mhit:
                    hp -= mdmg
            if hp <= 0:
                return False, depth, mon["name"]
            xp += mon["xp"]
            needed = round(BALANCE["scaling"]["xp_base"] * (level ** BALANCE["scaling"]["xp_exponent"]))
            while xp >= needed:
                xp -= needed
                level += 1
                max_hp += 6
                hp = min(max_hp, hp + 6)
                perk = rng.choice(PERKS)
                power += perk["modifiers"].get("power", 0)
                armour += perk["modifiers"].get("armour", 0)
                acc += perk["modifiers"].get("accuracy", 0)
                eva += perk["modifiers"].get("evasion", 0)
                crit += perk["modifiers"].get("crit_chance", 0)
                max_hp += perk["modifiers"].get("max_hp", 0)
                needed = round(BALANCE["scaling"]["xp_base"] * (level ** BALANCE["scaling"]["xp_exponent"]))
            if rng.random() < 0.25:
                potions += 1
            if rng.random() < 0.22:
                weapon_min += 1
                weapon_max += 2
                armour += 1
    return True, 10, "Victory"


def simulate_rift_run(seed: int, class_id: str = "warden", floors: int = 10) -> tuple[bool, int, str]:
    rng = random.Random(seed)
    cls = next(c for c in CLASSES if c["id"] == class_id)
    st = dict(cls["stats"])
    hp = st["max_hp"]
    max_hp = st["max_hp"]
    power = st["power"]
    acc = st["accuracy"]
    eva = st["evasion"]
    armour = st["armour"]
    crit = st["crit_chance"]
    xp = 0
    level = 1
    potions = 2
    revives_left = int(MMO_BALANCE.get("rifts", {}).get("max_revives_per_run", 3))
    weapon_min, weapon_max = 5, 8
    talents_learned = 0

    for depth in range(1, floors + 1):
        budget = BALANCE["scaling"]["threat_budget_base"] + BALANCE["scaling"]["threat_budget_per_depth"] * depth
        pool = [m for m in MONSTERS if m["min_depth"] <= depth <= m["max_depth"] and m["spawn_weight"] > 0]
        encounters = []
        spent = 0
        while spent < budget and pool:
            weights = [m["spawn_weight"] for m in pool]
            pick = rng.choices(pool, weights=weights, k=1)[0]
            elite = depth >= 3 and rng.random() < (0.08 + 0.02 * depth)
            encounters.append(scale_monster(pick, depth, elite))
            spent += pick["threat_cost"]

        if depth in (5, floors):
            boss_id = "rot_warden_boss" if depth == 5 else "ashen_archon_boss"
            boss_def = next(m for m in MONSTERS if m["id"] == boss_id)
            encounters.append(scale_monster(boss_def, depth, False))

        # Competent bot fights ~65% of floor rooms plus guaranteed boss on boss floors
        non_boss = [m for m in encounters if m["id"] not in ("rot_warden_boss", "ashen_archon_boss")]
        bosses = [m for m in encounters if m["id"] in ("rot_warden_boss", "ashen_archon_boss")]
        rng.shuffle(non_boss)
        active = non_boss[: max(2, int(len(non_boss) * 0.65))] + bosses

        if rng.random() < 0.55:
            potions += 1
        if rng.random() < 0.50:
            weapon_min += 1
            weapon_max += 2
            armour += 2
            power += 5
            acc += 2
        ability_cd = 0

        for mon in active:
            stunned = 0
            while mon["hp"] > 0:
                if hp <= 0:
                    if revives_left > 0:
                        revives_left -= 1
                        hp = max_hp
                    else:
                        return False, depth, mon["name"]
                if potions > 0 and hp <= max_hp * 0.48:
                    potions -= 1
                    hp = min(max_hp, hp + 20)
                elif ability_cd == 0:
                    ability_cd = 4
                    hit, dmg, _ = resolve_attack(rng, power, acc, crit, weapon_min, weapon_max, mon["evasion"], mon["armour"], 1.45)
                    if hit:
                        mon["hp"] -= dmg
                        if rng.random() < 0.75:
                            stunned = 2
                else:
                    hit, dmg, _ = resolve_attack(rng, power, acc, crit, weapon_min, weapon_max, mon["evasion"], mon["armour"])
                    if hit:
                        mon["hp"] -= dmg
                if ability_cd > 0:
                    ability_cd -= 1
                if mon["hp"] <= 0:
                    break
                if stunned > 0:
                    stunned -= 1
                    continue
                mhit, mdmg, _ = resolve_attack(rng, 0, mon["accuracy"], mon["crit_chance"], mon["dmg_min"], mon["dmg_max"], eva, armour)
                if mhit:
                    hp -= mdmg
            if hp <= 0:
                if revives_left > 0:
                    revives_left -= 1
                    hp = max_hp
                else:
                    return False, depth, mon["name"]

            xp += mon["xp"]
            needed = round(BALANCE["scaling"]["xp_base"] * (level ** BALANCE["scaling"]["xp_exponent"]))
            while xp >= needed and level < 20:
                xp -= needed
                level += 1
                max_hp += 7
                hp = min(max_hp, hp + 7)
                if level % 2 == 0 and talents_learned < 10:
                    talents_learned += 1
                    power += 6
                    armour += 4
                perk = rng.choice(PERKS)
                power += perk["modifiers"].get("power", 0)
                armour += perk["modifiers"].get("armour", 0)
                acc += perk["modifiers"].get("accuracy", 0)
                eva += perk["modifiers"].get("evasion", 0)
                crit += perk["modifiers"].get("crit_chance", 0)
                max_hp += perk["modifiers"].get("max_hp", 0)
                needed = round(BALANCE["scaling"]["xp_base"] * (level ** BALANCE["scaling"]["xp_exponent"]))
            if rng.random() < 0.30:
                potions += 1
            if rng.random() < 0.25:
                weapon_min += 1
                weapon_max += 2
                armour += 1
    return True, floors, "Victory"


def main() -> None:
    print(
        f"Data check: monsters={len(MONSTERS)}, items={len(ITEMS)}, "
        f"affixes={len(AFFIXES)}, perks={len(PERKS)}, classes={len(CLASSES)}"
    )
    for policy in ("cautious", "greedy", "random"):
        wins = 0
        depths = []
        deaths: dict[str, int] = {}
        n = 400
        for s in range(1, n + 1):
            won, depth, cause = simulate_run(s, "warden", policy)
            depths.append(depth)
            if won:
                wins += 1
            else:
                deaths[cause] = deaths.get(cause, 0) + 1
        top_deaths = sorted(deaths.items(), key=lambda kv: -kv[1])[:3]
        print(f"Policy={policy:8s} | win_rate={wins / n * 100:5.1f}% | avg_depth={sum(depths)/n:4.2f} | top_deaths={top_deaths}")

    # Rift 10-floor normal simulation with competent bot (1000 seeds across classes)
    rift_wins = 0
    rift_depths = []
    rift_deaths: dict[str, int] = {}
    rn = 1000
    cls_ids = [c["id"] for c in CLASSES]
    for s in range(1, rn + 1):
        cid = cls_ids[s % len(cls_ids)]
        won, depth, cause = simulate_rift_run(s, cid, 10)
        rift_depths.append(depth)
        if won:
            rift_wins += 1
        else:
            rift_deaths[cause] = rift_deaths.get(cause, 0) + 1
    top_rift_deaths = sorted(rift_deaths.items(), key=lambda kv: -kv[1])[:5]
    print(f"RiftBot=competent (10F) | win_rate={rift_wins / rn * 100:5.1f}% | avg_depth={sum(rift_depths)/rn:4.2f} | top_deaths={top_rift_deaths}")


if __name__ == "__main__":
    main()
