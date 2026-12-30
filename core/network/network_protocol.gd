class_name NetworkProtocol
extends RefCounted

# v12 added world/revision-bound gameplay replication for player movement,
# enemies, loot, combat presentation, and shared field interactions.
# v13 adds authoritative stamina: PlayerRuntimeSnapshot carries stamina and
# max_stamina, and a throttled unreliable combat runtime channel mirrors
# regeneration. Old and new payload shapes are never mixed within one version;
# the handshake rejects mismatched peers.
# v14 adds the dodge intent channel: a reliable PlayerDodgeCommand (sequence +
# strict facing) and the authoritative dodge presentation broadcast that mirrors
# it. i-frames, stamina and position stay host-side and are never sent as a
# client decision.
# v15 expands presentation-only attack/dodge events with semantic animation
# metadata and adds a HURT presentation event. Gameplay action state and timers
# remain server-only; Save data is unchanged.
# v16 replaces client-selected escape results with world/revision-bound intents,
# and adds authoritative return-channel and death-drop replication. Save is unchanged.
# v17: indexed item snapshots and revision-checked owner slot intents.
# DROP is an optional action in the existing slot intent. Earlier hosts reject
# the unknown action through the existing slot result without changing state.
# v18 adds the live loot throw origin. Rosters carry null and skip the throw.
# v19 adds the approved collector and body position to loot despawn.
# v20 adds the host->owner gameplay notification RPC (one bounded string).
# v21 carries the Save v6 quest record (run history, report, claim) and adds the
# owner-only achievement snapshot and the ready baseline batch RPCs.
# v22 keeps every wire shape of v21 but sends the quest/achievement baseline
# once per connection and session instead of at every world change, and keeps
# live updates flowing while the peer loads another world. A v21 client would
# wait for a per-world batch that never comes, so the generations do not mix.
# v23 adds the fixed-slot skill channel (player skills S7): a reliable
# PlayerSkillCommand (slot + sequence + session/connection/world/life context),
# a requester-only PlayerSkillResult, the owner-only PlayerSkillStateSnapshot
# and a same-world PlayerSkillPresentation. No earlier shape changes, but a v22
# peer has none of these RPCs, so the generations do not mix.
# v24 adds constellation perks (P7): a reliable PerkPurchaseIntent, the
# requester-only PerkPurchaseResult and the owner-only PerkStateSnapshot (ranks,
# points, revisions), and PlayerSkillStateSnapshot gains perk_revision. A v23
# peer has neither the RPCs nor that field, so the generations do not mix.
# v25 adds the craftable recovery potions and the hotbar's consumable items:
# PlayerItemStateSnapshot always carries the owner's current mana, and the
# shared content gains potion items and recipes. Same-version peers are not
# compared by content, so a v24 build, which has neither, is refused here.
# v26 adds Fireball to the owner skill state and replicates its launch pose.
# v27 adds Heal to every owner skill snapshot and a full-health refusal.
# v28 adds compact owner-only mana regeneration updates on the item channel.
# v29 adds two mana perk IDs. Older peers reject their owner rank snapshots.
# v30 carries authoritative ground depth and its speed in player transforms.
# v31 adds enemy depth motion and the depth of loot drops.
# v32 adds the authoritative launch depth to Fireball presentation events.
# v33 sends same-world enemy arrow launch poses. Damage stays on the host.
# v34 adds visible main-hand weapons and confirmed player arrow launches.
# v35 adds Archer perks, cursor offsets on attacks and confirmed bow angles.
# v36 sends an authoritative XYZ heading for each released player arrow.
# v37 adds BUY and SELL to the resident conversation protocol.
# v38 separates expedition sales and includes private loot counts in shop replies.
# v39 assigns separate forest and village worlds that older peers cannot load.
# v40 binds a whole trade quantity to the request and its reply.
# v41 adds one merchant request for a selection from the bag and expedition.
# v42 adds a single merchant request for multiple purchase lines.
# v43 replicates overhead reactions on enemy snapshots and player hurt events.
# v44 adds event type 12 to the owner-only achievement snapshot.
# v45 adds slot-directed storage transfers.
# v46 adds sorting and splitting shared storage slots.
# v47 adds auto-deposit with a settlement revision guard.
# v48 adds deposit-all for the main bag.
# v49 requires the crash-site quest and shared camp flags on both peers.
const VERSION := 49
const MAX_NOTIFICATION_LENGTH := 512

static func valid_notification(message: Variant) -> bool:
	return message is String and not (message as String).is_empty() \
		and (message as String).length() <= MAX_NOTIFICATION_LENGTH

static func valid_command_sender(sender_id: int, actor_peer_id: int, known_peer: bool) -> bool:
	return sender_id > 0 and sender_id == actor_peer_id and known_peer

static func valid_snapshot(position: Vector2, velocity: Vector2, facing: float, movement_mode: int) -> bool:
	return position.is_finite() and velocity.is_finite() and is_finite(facing) \
		and movement_mode >= MovementComponent.Mode.GROUND \
		and movement_mode <= MovementComponent.Mode.CLIMB
