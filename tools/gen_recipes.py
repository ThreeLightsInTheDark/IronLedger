#!/usr/bin/env python3
"""Writes Data/Recipes.lua: each crafting recipe's category (the headings of the game's profession window) and its
reagents, for the profession directory (UI/Panels/Professions.lua). Crafters sync only which recipes they know, so
this is what lets the directory group and explain them without more traffic.

From the wago.tools DB2 tables: SkillLineAbility (a recipe's category), TradeSkillCategory (the category names and
their order), SpellReagents (reagents and counts) and ItemSparse (the reagents' names: Forever hides an item until a
player has found it, so a name lookup in the game can fail). The categories match what the game's own window
reports (checked against the categories ProfessionsForever recorded from the live window).

A category whose name the data writes in capitals ("SEASON OF DISCOVERY") is written in Title Case. Placeholder
categories ("Tailoring - UNCATEGORIZED", "... - NYI / PH") and recipes without one are left out, and the directory
shows them under Other.

Run it when Forever patches: tools/gen_recipes.py

Usage: tools/gen_recipes.py [--build 1.60.1.71139] [--refresh]
    no --build   use the newest wowf build wago.tools lists
    --refresh    download the tables again even if cached
"""
import argparse
from pathlib import Path

import wago
from wago import cached_table, latest_build, rows

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Data" / "Recipes.lua"

wago.AGENT = "IronLedger-recipes-generator (run by hand)"

TABLES = ("SkillLineAbility", "TradeSkillCategory", "SpellReagents", "ItemSparse")
PLACEHOLDER = ("UNCATEGORIZED", "NYI", "PROTOTYPE")

# Groups over the game's categories, so a profession with thirty categories lists a dozen lines: ours, not the
# game's (it has one level). profession -> [(group key, group name, [(category name, name inside the group)])].
# The group name goes through the locale table; a category not listed stands on its own. Every name listed must be
# one of that profession's categories, or the script stops.
def _strip(names, prefix="", suffix=""):
    return [(n, n[len(prefix):len(n) - len(suffix)] if n.startswith(prefix) and n.endswith(suffix) else n)
            for n in names]


ARMOR_SLOTS = ["Helmets", "Pauldrons", "Chestguards", "Bracers", "Gauntlets", "Belts", "Legguards", "Boots"]
GROUPS = {
    "Blacksmithing": [
        ("plate", "Plate Armor", _strip(["Plate " + n for n in ARMOR_SLOTS], "Plate ")),
        ("mail", "Mail Armor", _strip(["Mail " + n for n in ARMOR_SLOTS], "Mail ")),
        ("twohand", "Two-Handed Weapons", _strip(["Two-Handed Axes", "Two-Handed Maces", "Polearms",
                                                  "Two-Handed Swords"], "Two-Handed ")),
        ("onehand", "One-Handed Weapons", _strip(["One-Handed Axes", "Daggers", "Fist Weapons", "One-Handed Maces",
                                                  "One-Handed Swords"], "One-Handed ")),
    ],
    "Leatherworking": [
        ("leather", "Leather Armor", _strip(["Leather " + n for n in ARMOR_SLOTS], "Leather ")),
        ("mail", "Mail Armor", _strip(["Mail " + n for n in ARMOR_SLOTS], "Mail ")),
    ],
    "Tailoring": [
        ("armor", "Armor", _strip(["Hoods", "Spaulders", "Robes and Vests", "Bracers", "Gloves", "Belts", "Leggings",
                                   "Shoes", "Cloaks", "Shirts"])),
        ("bags", "Bags", _strip(["Bags", "Specialty Bags"])),
    ],
    "Enchanting": [
        ("armorEnchants", "Armor Enchants", _strip(["Chest Enchants", "Bracer Enchants", "Glove Enchants", "Boots Enchants",
                                            "Cloak Enchants", "Amulet Enchants", "Shield Enchants",
                                            "Off-Hand Enchants"], suffix=" Enchants")),
        ("weaponEnchants", "Weapon Enchants", [("Two-Handed Weapon Enchants", "Two-Handed"), ("Weapon Enchants", "Weapon")]),
        ("crafted", "Crafted Items", _strip(["Wands", "Staves", "Relics", "Curios", "Off-Hands",
                                             "Runed Enchanting Rods", "Wizard Oils"])),
    ],
    "Cooking": [
        ("stat", "Stat Food", _strip(["Stamina Food", "Strength Food", "Agility Food", "Intellect Food",
                                      "Spell Damage Food", "Attack Power Food", "Combat Prowess Food", "Armor Food"],
                                     suffix=" Food")),
        ("drinks", "Drinks", _strip(["Delightful Drinks", "Soothing Drinks"])),
    ],
    "Engineering": [
        ("headgear", "Headgear", _strip(["Cloth Headgear", "Leather Headgear", "Mail Headgear", "Plate Headgear"],
                                        suffix=" Headgear")),
    ],
    "Alchemy": [
        ("transmute", "Transmutations", _strip(["Lesser Transmutations", "Greater Transmutations"],
                                               suffix=" Transmutations")),
    ],
}


def title_case(name):
    if name != name.upper():
        return name
    small = {"of", "the", "and", "a", "an", "in", "on", "for", "to"}
    words = name.lower().split()
    return " ".join(w if i > 0 and w in small else w.capitalize() for i, w in enumerate(words))


def lua_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    parser = argparse.ArgumentParser(description="Generate recipe categories and reagents from wago.tools data.")
    parser.add_argument("--build", help="Forever build, such as 1.60.1.71139 (default: the newest)")
    parser.add_argument("--refresh", action="store_true", help="download the tables again")
    args = parser.parse_args()

    build = args.build or latest_build()
    t = {name: cached_table(build, name, args.refresh) for name in TABLES}

    cats = {int(r["ID"]): r for r in rows(t["TradeSkillCategory"])}
    lines_ = {int(r["SkillLineID"]) for r in cats.values() if r["ParentTradeSkillCategoryID"] == "0"}

    def usable(cid):
        c = cats.get(cid)
        if c is None or any(p in c["Name_lang"] for p in PLACEHOLDER):
            return False
        # A profession's own root (parent 0, order 0) is no heading; Season of Discovery is a root the game lists last.
        return c["ParentTradeSkillCategoryID"] != "0" or int(c["OrderIndex"] or 0) != 0

    recipe_cat, recipes = {}, set()
    for r in rows(t["SkillLineAbility"]):
        if int(r["SkillLine"]) not in lines_:
            continue
        spell, cid = int(r["Spell"]), int(r["TradeSkillCategoryID"] or 0)
        recipes.add(spell)
        if usable(cid) and spell not in recipe_cat:
            recipe_cat[spell] = cid

    reagents, used_items = {}, set()
    for r in rows(t["SpellReagents"]):
        spell = int(r["SpellID"])
        if spell not in recipes:
            continue
        flat = []
        for i in range(8):
            item, count = int(r[f"Reagent_{i}"] or 0), int(r[f"ReagentCount_{i}"] or 0)
            if item > 0 and count > 0:
                flat += [item, count]
                used_items.add(item)
        if flat:
            reagents[spell] = flat

    names = {}
    for r in rows(t["ItemSparse"]):
        item = int(r["ID"])
        if item in used_items:
            names[item] = r["Display_lang"]
    missing = used_items - names.keys()

    used_cats = sorted(set(recipe_cat.values()))

    # Each used category's group: (key, short name), checking every name GROUPS lists against the data.
    def profession(cid):
        c = cats[cid]
        parent = int(c["ParentTradeSkillCategoryID"])
        return cats[parent]["Name_lang"] if parent else None

    by_name = {}
    for cid in cats:
        if usable(cid) and profession(cid):
            by_name.setdefault((profession(cid), cats[cid]["Name_lang"]), []).append(cid)
    group_of, group_names = {}, {}
    for prof, groups in GROUPS.items():
        for key, gname, members in groups:
            if group_names.get(key, gname) != gname:
                raise SystemExit(f"GROUPS: key {key!r} names both {group_names[key]!r} and {gname!r}")
            group_names[key] = gname
            for name, short in members:
                ids = by_name.get((prof, name))
                if not ids:
                    raise SystemExit(f"GROUPS: {prof} has no category named {name!r} in build {build}")
                for cid in ids:
                    group_of[cid] = (key, short)
    out = [
        f"-- Generated by tools/gen_recipes.py from wago.tools DB2 tables (product wowf, build {build}). Do not edit.",
        "local _, IL = ...",
        "",
        "local L = IL.L",
        "",
        "-- [group key] = name: groups of categories, ours (tools/gen_recipes.py GROUPS), not the game's.",
        "IL.RecipeGroups = {",
    ]
    for key in sorted(group_names):
        out.append(f"    {key} = L[{lua_string(group_names[key])}],")
    out += ["}", "",
            "-- [category ID] = { name, order, group key, name inside the group }: the headings of the game's profession",
            "-- window, ordered within a profession.",
            "IL.RecipeCategories = {"]
    for cid in used_cats:
        c = cats[cid]
        extra = ""
        if cid in group_of:
            extra = f", {lua_string(group_of[cid][0])}, {lua_string(group_of[cid][1])}"
        out.append(f"    [{cid}] = {{ {lua_string(title_case(c['Name_lang']))}, {int(c['OrderIndex'] or 0)}{extra} }},")
    out += ["}", "", "-- [recipe spell ID] = category ID. A recipe not listed shows under Other.", "IL.RecipeCategory = {"]
    for spell in sorted(recipe_cat):
        out.append(f"    [{spell}] = {recipe_cat[spell]},")
    out += ["}", "", "-- [recipe spell ID] = { reagent item ID, count, ... } for one craft.", "IL.RecipeReagents = {"]
    for spell in sorted(reagents):
        out.append(f"    [{spell}] = {{ " + ", ".join(str(v) for v in reagents[spell]) + " },")
    out += ["}", "", "-- [reagent item ID] = name, for reagents the game hasn't loaded or the player hasn't found.",
            "IL.ReagentNames = {"]
    for item in sorted(names):
        out.append(f"    [{item}] = {lua_string(names[item])},")
    out.append("}")
    text = "\n".join(out) + "\n"
    old = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
    OUT.write_text(text, encoding="utf-8")
    print(f"build {build}: {len(recipe_cat)} recipes in {len(used_cats)} categories, {len(reagents)} with reagents, "
          f"{len(names)} reagent names -> {OUT.relative_to(ROOT)}" + (" (unchanged)" if text == old else " (changed)"))
    if missing:
        print(f"  {len(missing)} reagents have no ItemSparse row: {sorted(missing)[:20]}")


if __name__ == "__main__":
    main()
