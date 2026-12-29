extends RefCounted
class_name SimEnums

## Shared logic enums (§14.3). Kept in their own file so every logic struct can
## reference them without creating a circular dependency.


# DESIGN 4.1/4.2: the hero faces one of four directions; N/E/S/W match the NES pad.
enum DIR { N = 0, E = 1, S = 2, W = 3 }

# DESIGN 4.2 hero state machine. DEAD and IDLE are terminal-ish states the view reads
# but never branches gameplay on outside the state machine itself.
enum HERO_STATE { WALKING = 0, PUSHING = 1, BLOCKED = 2, DEAD = 3, IDLE = 4 }
