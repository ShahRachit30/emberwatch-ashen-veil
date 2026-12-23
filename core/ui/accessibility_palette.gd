class_name AccessibilityPalette
extends RefCounted

## Colour-blind safe palettes and shape cues so colour is never the sole indicator.

const PALETTES := ["default", "deuteranopia", "protanopia", "tritanopia"]
const TEXT_SCALES := [1.0, 1.25, 1.5, 2.0]
const DMG_SCALES := [0.85, 1.0, 1.35, 1.75]


static func for_mode(mode: String) -> Dictionary:
	match mode:
		"deuteranopia":
			return {
				"accent": Color(0.95, 0.68, 0.10, 1.0),
				"telegraph_enemy": Color(0.92, 0.58, 0.06, 1.0),
				"telegraph_ally": Color(0.18, 0.62, 0.96, 1.0),
				"hp_local": Color(0.22, 0.68, 0.98, 1.0),
				"hp_ally": Color(0.55, 0.84, 1.0, 1.0),
				"hp_enemy": Color(0.94, 0.52, 0.08, 1.0),
				"hp_boss": Color(0.98, 0.84, 0.18, 1.0),
				"enemy_marker": "[!]",
				"boss_marker": "[B!]",
				"ally_marker": "[+]",
				"rarity":
				{
					"common": Color(0.84, 0.84, 0.86, 1.0),
					"uncommon": Color(0.32, 0.72, 0.98, 1.0),
					"rare": Color(0.98, 0.74, 0.16, 1.0),
					"epic": Color(0.76, 0.58, 0.98, 1.0),
					"relic": Color(1.0, 0.90, 0.30, 1.0),
				},
			}
		"protanopia":
			return {
				"accent": Color(0.92, 0.76, 0.12, 1.0),
				"telegraph_enemy": Color(0.94, 0.66, 0.10, 1.0),
				"telegraph_ally": Color(0.20, 0.70, 0.98, 1.0),
				"hp_local": Color(0.24, 0.74, 0.98, 1.0),
				"hp_ally": Color(0.60, 0.88, 1.0, 1.0),
				"hp_enemy": Color(0.90, 0.58, 0.12, 1.0),
				"hp_boss": Color(1.0, 0.90, 0.25, 1.0),
				"enemy_marker": "[!]",
				"boss_marker": "[B!]",
				"ally_marker": "[+]",
				"rarity":
				{
					"common": Color(0.85, 0.85, 0.85, 1.0),
					"uncommon": Color(0.30, 0.74, 0.98, 1.0),
					"rare": Color(0.96, 0.78, 0.18, 1.0),
					"epic": Color(0.68, 0.64, 0.98, 1.0),
					"relic": Color(1.0, 0.92, 0.35, 1.0),
				},
			}
		"tritanopia":
			return {
				"accent": Color(0.96, 0.36, 0.44, 1.0),
				"telegraph_enemy": Color(0.96, 0.26, 0.38, 1.0),
				"telegraph_ally": Color(0.18, 0.84, 0.80, 1.0),
				"hp_local": Color(0.20, 0.86, 0.82, 1.0),
				"hp_ally": Color(0.56, 0.94, 0.92, 1.0),
				"hp_enemy": Color(0.94, 0.28, 0.40, 1.0),
				"hp_boss": Color(1.0, 0.56, 0.68, 1.0),
				"enemy_marker": "[!]",
				"boss_marker": "[B!]",
				"ally_marker": "[+]",
				"rarity":
				{
					"common": Color(0.85, 0.85, 0.85, 1.0),
					"uncommon": Color(0.24, 0.84, 0.82, 1.0),
					"rare": Color(0.98, 0.46, 0.54, 1.0),
					"epic": Color(0.96, 0.70, 0.78, 1.0),
					"relic": Color(1.0, 0.88, 0.88, 1.0),
				},
			}
		_:
			return {
				"accent": Color(0.90, 0.22, 0.22, 1.0),
				"telegraph_enemy": Color(0.98, 0.24, 0.24, 1.0),
				"telegraph_ally": Color(0.32, 0.82, 0.98, 1.0),
				"hp_local": Color(0.28, 0.88, 0.42, 1.0),
				"hp_ally": Color(0.35, 0.78, 0.96, 1.0),
				"hp_enemy": Color(0.88, 0.24, 0.24, 1.0),
				"hp_boss": Color(0.95, 0.75, 0.22, 1.0),
				"enemy_marker": "[!]",
				"boss_marker": "[B!]",
				"ally_marker": "[+]",
				"rarity":
				{
					"common": Color(0.82, 0.82, 0.84, 1.0),
					"uncommon": Color(0.36, 0.86, 0.46, 1.0),
					"rare": Color(0.35, 0.68, 0.98, 1.0),
					"epic": Color(0.76, 0.44, 0.96, 1.0),
					"relic": Color(0.98, 0.78, 0.24, 1.0),
				},
			}
