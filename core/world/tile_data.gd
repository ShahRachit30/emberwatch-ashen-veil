class_name TileTypes
extends RefCounted

## Tile type constants and deterministic traversal / LOS rules.

enum Kind {
	VOID = 0,
	FLOOR = 1,
	WALL = 2,
	DOOR_CLOSED = 3,
	DOOR_OPEN = 4,
	STAIRS_DOWN = 5,
	SHRINE = 6,
	TRAP = 7,
	CHEST = 8,
}


static func is_walkable(kind: int) -> bool:
	return kind != Kind.VOID and kind != Kind.WALL


static func blocks_sight(kind: int) -> bool:
	return kind == Kind.VOID or kind == Kind.WALL or kind == Kind.DOOR_CLOSED


static func movement_cost(kind: int) -> float:
	if kind == Kind.DOOR_CLOSED:
		return 1.25
	if kind == Kind.TRAP:
		return 1.5
	return 1.0
