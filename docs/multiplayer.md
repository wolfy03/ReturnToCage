# Multiplayer foundation

The 3D park has its own small ENet layer (`park3d/park_net.gd`), described in [3D 공원](park3d.md#함께-하기). Everything below is about the 2.5D game.

This is an experimental 2-4 player cooperative host game foundation. It is intended for localhost and direct-IP LAN development tests, not internet play.

## Shared storage

Every player can deposit from the main bag and withdraw from shared storage. For both directions the host checks world readiness and the authoritative actor's interaction shape and depth against the settlement chest. Protocol v45 added deposit, withdrawal and storage moves. Protocol v46 adds shared sorting and stack splitting. The host checks chest proximity for both operations. The host checks both slot contents and the player's item revision before committing the two layouts together. A destination of -1 requests automatic placement for deposits and withdrawals. Pending expedition loot still requires the host to claim it.

Protocol v47 adds auto-deposit. The host checks the settlement revision and the owner's inventory revision before matching main-bag items by ID against the current shared storage. It commits the quantities that fit in a single transfer, preserving equipment identities and leaving unrelated items and overflow in the bag.

Protocol v48 adds Store all. It uses the same revision and proximity checks as auto-deposit and accepts every item type in the main bag, including types absent from storage. Equipped items and protected slots stay with the player.

## Crash site

Protocol v49 requires both peers to understand the crash-site quest IDs and shared unlock flags. A party member can report to Bori and claim a feature for everyone. The host and local scenes add each interaction target when the shared progression snapshot changes. Saves without the crash_landing flag retain the established settlement.

## Workbench access

Crafting and facility upgrades use the existing settlement commands. The host checks the requesting player's interaction shape and depth against the workbench in that player's world before spending storage materials. Opening the window is local and costs nothing. Cage furniture uses its own menu and is independent of the workbench.

## Local debug controls

F10 is available offline and on a fully initialized host in debug builds. Joining a server closes the panel and clears its toggles. Map travel has no RPC. The host uses preflight, spawn assignment and roster replication for its own player. Moving across expeditions transfers only the host's unsecured inventory. Returning to settlement uses normal loot settlement. Other peers still need a valid nearby gate, passage or escape.

## Forest maps (protocol v39)

Each trail and the village has a separate world ID. The host checks the current
world revision, nearby passage and adjacent destination before moving a player.
The six main maps, three side paths and treetop share one expedition until the player returns to the settlement.
At Berry Grove, `forest_fork` uses the existing passage request. The host checks the
lane and the path behind it against the same target. Returning from the first path
uses `trail_fork`. Returning from the village still uses `trail_east`.
The treetop requires reaching the upper passage in `forest_path_3`.
The host selects the caterpillar's target, checks its facing and reach at the strike,
and applies the shove. For all regions, the host samples downward speed before
landing and updates player health once on impact. Clients receive the existing enemy,
movement and health snapshots. No additional input command is required.
All participants need the same region content.
Clients predating v39 cannot load these destinations.

## Traffic achievement (protocol v44)

Owner achievement snapshots can contain event type 12 for a pigeon pushed into traffic and killed by a vehicle. Older clients reject this statistic, so the handshake requires v44. The host verifies the contributor before emitting the personal event alongside the ordinary kill.

## Overhead reactions (protocol v43)

The host chooses a stun variant once per impact. Player hurt events carry that choice with the duration.
Enemy snapshots carry the current reaction (none, sweat, stars or chicks), including on world entry.
Only the authority resolves vehicle damage, flight to the pavement, and the two-second control lock.

## Village trade (protocol v42)

BUY, SELL and SELL_LOOT carry an item ID, a zero run and a positive integer `quantity`.
Other intents carry zero quantity. The host consumes the sequence, checks the current world
revision, actor, approved Podo conversation and counter reach, then calculates the total
from the unit price. It commits the entire quantity in one operation or rejects the trade.
The existing owner item snapshot carries the resulting bag. Bori accepts, reports and pays
only village errands. Their progress uses the existing personal quest replication path.
SELL_LOOT spends only the sender's current expedition loot. Found pebbles move into
the bag at face value. Insufficient loot never triggers a sale from the bag.
BUY_BATCH targets Podo with a zero run and zero top-level quantity. Only this action
carries a nonempty `purchase` array of [item ID, quantity] rows. The host checks unique item IDs,
positive integer quantities and current buy prices, then exchanges the entire payment for all goods.
A purchase cannot draw from expedition loot. The shop preview uses the same inventory layout checks.
SELL_BATCH targets Podo with a zero run and zero top-level quantity. Only this action
carries a `sale` array of [item ID, quantity, from loot] rows. The host allows at most
one row per item per source, rejects empty selections and recalculates all prices.
It stages bag removals, expedition removals and the pebble payment before committing either inventory.
The result envelope requires a `loot` object. Only successful TALK to Podo, SELL_LOOT and SELL_BATCH
include nonempty counts, sent privately to the requester. The client matches the pending
sequence, quantity, session and world revision before displaying them. Both peers must run the same protocol version.

## Player bows (protocol v36)

The sequenced player transform includes the visible main-hand weapon ID. Equipping a weapon
changes the stationary snapshot even when the player stands still. The draw uses the existing
attack event. Only a committed shot triggers a reliable `PlayerArrowChannel` event for ready
peers in the same world and revision. This child of NetworkManager keeps handshake RPC IDs
stable. The attack request includes a relative cursor target. Only the host can authorize
aim using the archer's weapon and personal perks. The host supplies the weapon, launch
position, depth, facing and normalized XYZ direction. The host resolves ground depth
from the projected cursor and same-world enemy hurtboxes at draw time. Clients project
the confirmed trajectory onto the same line as the draw animation. Idle cursor tracking
is local. Presentation arrows carry no damage context. Ammo changes use the existing owner-only inventory snapshot.
Both roles reject v35 peers at the handshake.

## Ground depth

The host initializes enemies from the spawn marker's depth before patrol setup and the first snapshot.
The existing depth motion field carries this value to clients. Gather requests still carry only an ID.
The server checks the player's depth against the authored pickup within 58 px, including on custom sites.

The host includes the launch depth with the origin and facing of each Fireball. Replicas use this pose even when the caster's movement snapshot arrives later. Only Fireball events carry these three fields. Receivers require a finite float depth within the playable ground bounds and reject previous protocol versions during the handshake.

Inventory drops use the authoritative actor's depth. The existing loot snapshot carries it to all viewers. Throw origins remain in map coordinates, and the visual applies the same depth offset at both ends of the arc.

## Authority model

The host finishes canonical GameplayEvent mutations before publishing their quest revisions or releasing pending inventory and facility notifications. Save, New Game and network session replacement respect the same synchronous transaction boundary. The protocol and movement snapshot channels retain their existing contracts.

The host runs both the authoritative server and its local client. Remote clients send movement and attack/pickup intent only:

`local input -> move command -> server validation -> server MovementComponent -> authoritative transform snapshot -> client interpolation`

Attack requests contain only a monotonic sequence, and pickup requests contain only a server-issued loot entity ID. They never contain target, damage, item, or quantity results. Enemy AI, hit detection, health/death, loot RNG, and personal unsecured-loot mutation run only on the server. The server derives identity from `multiplayer.get_remote_sender_id()` and rejects unknown/spoofed senders, stale sequences, malformed values, invalid life phases, and out-of-range pickups.

`peer_id` remains the transient ENet/RPC routing identity. Each installation keeps a persistent logical `player_id` in `user://local_player_profile.json`, with a redundant copy at `user://local_player_profile.json.bak`; the client submits that identity during handshake and the host attaches it only after format and active-duplicate validation. Profile version `1` remains the load contract. A valid primary is canonical and repairs a missing, invalid, or stale backup. A valid backup recovers a missing or corrupt primary without changing the identity. If profile files existed but neither copy is valid, the profile reports `IDENTITY_RECOVERY_REQUIRED` instead of silently generating a replacement ID; the startup gate can inspect Save v4/v5 identities and requires an explicit recovery choice. The validated mapping is replicated in the session snapshot. Personal progression and canonical in-session `PlayerState` ownership are keyed by `player_id`; actor ownership, movement routing, and sender validation remain keyed by active `peer_id`. This identity is not authenticated account ownership and can later be replaced by an external identity provider.

`GameSession` owns one canonical in-memory `PlayerState` per persistent `player_id`. `GameSession.players[peer_id]` is only the active attachment view and references that exact object; `GameSession.player` remains the local compatibility facade. A disconnect removes the peer runtime, actor, command caches, and active identity mapping, but the host retains the canonical state and personal progression until the multiplayer session ends. Reconnecting with the same inactive `player_id` attaches the existing state to the new peer and sends its current owner-only item and personal quest snapshots. Shared settlement, adventure, and difficulty models remain server-owned.

On clients, `PlayerState.health` is a read-only mirror of the latest validated server runtime snapshot. The snapshot does not rewrite stats, equipment, effects, inventory, or shared state. `PlayerActor` separately applies presentation: ALIVE displays mirrored health, while DEAD and RESPAWNING actors remain visually at zero health until the new life actor is spawned.

Godot's inherited `Object.is_connected(signal, callable)` reserves the requested `is_connected` name. `NetworkManager.is_session_connected()` is therefore the no-argument connection-state query on Godot 4.7.2.

## Start a host

1. Run the project normally.
2. In **Experimental Multiplayer**, select **Host** for a fresh session or **Host Save** for the primary saved session.
3. A fresh Host creates the authoritative session. Host Save first performs full detached Save staging, opens ENet with handshakes gated, applies the canonical snapshot, attaches only the local profile as peer `1`, and enables remote handshakes only after the restored session is ready.
4. The host listens on UDP port `7777` and enters the shared settlement test map.

## Join a host

1. Run another game instance.
2. Enter `127.0.0.1` for a same-machine host, or the host machine's LAN IPv4 address.
3. Select **Join**. The client validates protocol version `15`, verifies that its roster entry matches its local persistent profile, receives session metadata plus its owner-private state, then enters the settlement.
4. Select **Disconnect** to leave safely.

Ending an entered multiplayer session always performs transport cleanup, resets `GameSession` to one offline local player, removes the current world, and returns the AppRoot to **Main Menu**. This applies to manual host/client leave and server disconnect. A connection failure before session synchronization remains on the existing menu without a redundant world transition.

Allow inbound UDP `7777` in the host machine firewall for LAN testing. NAT traversal, UPnP, relay services, matchmaking, Steam networking, and host migration are not included.

## Local automated probe

The optional helper launches isolated headless Godot processes with separate temporary local-profile files and enforces a timeout. It checks actual ENet host/join, two or three peer registries and actors, persistent identity continuity across a fresh reconnect, owner-private base-stat/survival/effect/safe-position synchronization, private local-personal plus shared quest snapshots, owner-only inventory/equipment snapshots, remote equip/item-use/deposit/withdraw commands, concurrent withdrawal, client-requested facility upgrade and crafting, shared storage/unlock mirrors, storage-overflow pending loot and claim, late-join settlement state, the enemy roster, movement/climbing, combat/loot, health presentation, disconnect cleanup, and host disconnect notification.

```powershell
python tools/test_multiplayer_local.py --godot C:\Godot\Godot_v4.8-stable_win64_console.exe --players 2
python tools/test_multiplayer_local.py --godot C:\Godot\Godot_v4.8-stable_win64_console.exe --players 3
python tools/test_multiplayer_local.py --godot C:\Godot\Godot_v4.8-stable_win64_console.exe --players 2 --host-disconnect
```

The process-restart probe uses separate native `user://` roots for A, B, and C and reuses only the same player's directory after terminating every phase-one Godot process. It seeds a production Save v6, launches a new Host Saved Game process, reconnects newly launched client processes by persistent `player_id`, and compares canonical/private/shared state plus authoritative actor placement. It also performs a same-session reconnect after the process restart, duplicate-active-identity rejection, and final host-loss cleanup. Failure artifacts retain bounded logs and JSON phase/status diagnostics.

```powershell
python tools/test_multiplayer_restart.py --godot C:\Godot\Godot_v4.8-stable_win64_console.exe --players 2 --scenario valid
python tools/test_multiplayer_restart.py --godot C:\Godot\Godot_v4.8-stable_win64_console.exe --players 2 --scenario invalid
python tools/test_multiplayer_restart.py --godot C:\Godot\Godot_v4.8-stable_win64_console.exe --players 3 --scenario valid
```

For a visual same-machine test, each process needs its own installation-profile identity. Launch each development instance with a different `--local-profile-path=<absolute-json-path>` user argument (after Godot's `--` separator); the automated helper configures this automatically. An override `X` derives `X.bak` and `X.tmp` without a special-case path policy. Two ordinary instances sharing the default `user://` profile are intentionally rejected as a duplicate active identity. Verify that each accepted instance reads input only for its own hamster, all actors occupy distinct spawn points, remote transforms interpolate, closing a client removes its actor on the host and remaining clients, and closing the host returns clients to the menu with a disconnect message.

## Supported now

- Host creation with `ENetMultiplayerPeer`
- Direct-IP client join and leave
- Protocol-version handshake
- Persistent local profiles with `player_` plus 128-bit lowercase hex identities, atomic temporary writes, and same-identity `.bak` redundancy
- Client-submitted, host-validated active `peer_id <-> player_id` mapping in the session snapshot
- Duplicate active persistent-identity rejection and same-profile fresh reconnect identity continuity
- Two to four peer registry and `PlayerState` creation from `GameStartDefinition`
- Server-owned player spawn/despawn in settlement and adventure scenes
- Horizontal movement, vertical climbing, and jump commands
- Server-authoritative movement simulation and transform snapshots
- Basic client interpolation
- Peer-specific life IDs, death results, and life phases
- Individual same-world respawn without ending the party adventure
- Validated health/life runtime presentation snapshots (separate from save data)
- Intent-only player attack requests with sequence replay protection
- Server-only enemy AI, hit resolution, additive `DamageContext.knockback`, health, and death resolution; movement snapshots carry the resulting transform/velocity with no knockback RPC
- Server-only Player HURT/hit-stun and attack interruption. HURT is not replicated; authoritative movement snapshots expose only its resulting motion, and server command endpoints reject attacks, quick-item use, loot pickup, gather, region entry, and Settlement return/escape while HURT
- Definition-driven enemy actors (`enemy_id -> EnemyDefinition.actor_scene -> EnemyAgent`) on server and clients
- Stable world-local network entity IDs for enemies and loot
- Enemy spawn/despawn plus 20 Hz interpolated transform snapshots and reliable health/state events
- Stationary cadence: player and enemy transforms keep their 20 Hz slot, but `StationarySnapshotGate` skips a
  slot whose quantized content (position and velocity to 0.1, facing, locomotion mode or enemy state/health) and
  audience (`NetworkManager.snapshot_audience`: replication-ready peers in the world plus the host's own
  presentation) are unchanged since the last send, re-sending every 0.5 s so a lost final stop is repaired.
  Starting, stopping, turning, a mode change and a new receiver are sent in their slot. Wire format and
  protocol are unchanged. Measured with `tools/measure_multiplayer_traffic.py` (host + 3 clients in the Forest,
  5 s phases, local ENet): host send idle 96.5 -> 56.3 KiB/s, moving 97 -> 73, combat 103 -> 58, with moving
  player transforms still at the full rate. Building a recipient list costs about 20 us, roughly 0.4% of one
  core at the measured rate, so the lists are not cached.
- Server-only Resource-driven loot rolls and replicated loot actors
- Distance/life/entity validated pickup requests with atomic double-claim protection
- Peer-specific expedition unsecured loot and isolated death loss
- `PERSONAL`, `PARTY`, and `WORLD` quest scopes (`WORLD` currently uses shared canonical storage)
- Server-only typed gameplay-event routing with killer/collector logical identity
- Private personal quest snapshots plus shared quest snapshots with stale-revision rejection
- PERSONAL rewards to the owning server `PlayerState`; PARTY/WORLD rewards to settlement storage
- Intent-only craft and facility-upgrade requests with server sender/life/phase validation and monotonic anti-replay sequences
- Atomic shared-storage craft transactions and atomic facility cost/level/unlock commits
- Reliable, revisioned settlement snapshots for storage, pending overflow loot, facility levels, and resident domain state
- Separate revisioned shared-progression snapshots for regions, exits, flags, and discovered escape points
- Read-only client settlement mirrors with malformed/stale snapshot rejection
- World-ready and fresh-join synchronization of current settlement and shared progression state
- Server-authoritative equip, unequip, consumable use, and personal inventory/shared-storage transfer commands
- One batched player item revision for inventory/protected-inventory/equipment transactions and owner-only reliable snapshots
- Stable equipment-instance command identity, monotonic anti-replay validation, and private inventory isolation
- Cross-inventory/equipment instance validation and atomic two-container transfer previews
- Offline single-player compatibility
- Save v6 with shared state plus canonical attached/detached players keyed only by persistent `player_id`
- Host-authoritative multiplayer save; clients cannot write saves and host load requires no active remote peers
- Host Saved Game orchestration with pre-transport Save staging and a restoring-state handshake gate
- Protocol v15 synchronization: v14 gameplay contracts plus semantic Attack/Dodge/HURT presentation-only events

`inventory_changed` remains a local-player UI compatibility signal. `quest_changed` is a compatibility notification; `quest_state_changed` carries scope and logical owner for replication. Peer-specific health/life presentation remains separate.

`SettlementState.pending_loot` is shared server-authoritative state. Its public getter always returns deep-copied ItemStacks, including on the host. A storage-full secure operation and a successful pending claim each produce exactly one settlement revision. Clients receive the mirror on late join and fresh reconnect; pending records share instance-ID validation with primary settlement storage.

Each connected player's server `PlayerState.inventory`, `protected_inventory`, and `equipment` are canonical. Clients receive only their own revisioned `PlayerItemStateSnapshot`; another peer's full private item state is never broadcast. Equip and unequip use stable instance IDs, consumable requests contain only an item ID, and storage transfers contain only direction, item identity, and amount. A same-session reconnect reuses the retained PlayerState, including health, survival, effects, all private item containers, and item revision.

Protocol v10 introduced the separate owner-only `PlayerPrivateStateSnapshot` containing `player_id`, base stats, survival state, non-equipment active effects, and last-safe position. Protocol v11 retains that contract and additionally requires the session snapshot, private state, session/owner-bound spawn assignment, and owner world assignment to apply before `session_synchronized` opens the world. The server derives each private target from the accepted sender mapping and sends the payload only with `rpc_id(owner_peer_id)`; clients cannot request an arbitrary identity. The client validates the complete payload against its profile and attached local `player_id`, stages all replacement models, then atomically replaces those private domains. The destination scene consumes the cached spawn assignment while it is created, before the local actor acknowledges revision-bound world readiness. Inventory/equipment and PERSONAL quests retain their existing owner-only revisioned services, health/life retains its runtime snapshot, and shared domains remain outside this DTO. Reapplying a snapshot replaces effects and derived modifiers instead of accumulating them.

Spawn ownership is server-side. The accepted persistent `player_id`, not a current or historical `peer_id`, determines whether an attachment is returning. A returning player in Settlement first offers its server-maintained `last_safe_position`; the active Settlement scene checks finiteness, configured bounds, collision clearance, and walkable support. World-invalid coordinates fall back deterministically through configured `PlayerSpawnPoint` markers and the successful fallback heals `last_safe_position`. A genuinely new player ignores that field and receives the first available validated marker; configured marker slots are runtime-only and are never saved. Adventure scenes retain entry-slot spawning and never overwrite the Settlement-safe position.

The attach transaction records whether the canonical PlayerState existed before mutation. If private/spawn preparation fails, returning state is detached and retained, while a just-created fresh state is detached and removed. In both cases active identity maps, world-ready state, and spawn caches are cleared. Disconnect is idempotent and retains only server canonical state; transport reset clears session/private/spawn receive gates plus all runtime spawn decisions. A client-supplied position is never accepted.

Handshake rejection sends its reliable reason before a short delayed disconnect. The quarantine cache is scoped to the current transport generation, and the delayed callback captures both `peer_id` and that generation. Resetting or replacing the transport advances the generation and clears quarantine, so an old timer cannot disconnect or mutate a later connection even if ENet reuses the same numeric peer ID. A peer that disconnects before its timer fires is removed from quarantine and makes the callback a no-op.

Enemy kill credit requires a player-attributed server damage source. A single kill or pickup event can advance the contributing player's PERSONAL quests and the shared PARTY/WORLD quests. Ownerless environment kills grant no quest progress.

Disconnecting during an expedition explicitly forfeits that peer's current `PlayerAdventureState` and unsecured loot. Other peers' expedition loot and settlement storage are left unchanged. Joining again creates a new empty player-adventure state; same-session PlayerState reattachment does not restore the forfeited expedition participation.

Personal quest progression is not erased by a transient peer disconnect inside the host session, because it is owned by logical `player_id`, not by the connection. A reconnecting peer presenting that inactive identity receives the retained personal quest state. Save v6 persists attached and detached canonical PlayerStates and personal progression (quests, archived records and achievements) under that same identity. On clients, a disconnected remote peer's private placeholder state is discarded rather than retained as reconnect authority.

`finish_adventure()` remains the offline compatibility operation. Multiplayer exits use `finish_player_adventure(peer_id)`: only that participant's unsecured loot is secured and only that `PlayerWorldState` returns to Settlement. Other players sharing the Adventure world keep their participation and loot.

Save v6 stores PARTY/WORLD quests in shared progression and PERSONAL quests and achievements under their owning `player_id`. It never stores peer IDs or runtime replication state. Offline and host saves use the same schema; clients remain read-only.

**Save v6 and protocol v21 (STEP 5-3).** Protocol v21 carries everything Save v6 can hold for a quest — its run, completion and claim counts, report and claim flags, and progress keyed by stable `objective_id` — so Host Saved Game no longer refuses a save for its quest history (the STEP 4 `SaveManager.host_compatibility_error()` boundary is removed). Archived quest records never travel. Personal achievements travel only to their owner; see [Quest and achievement replication](#quest-and-achievement-replication-step-5-3-protocol-v21).

**Shipped activation (STEP 5-2).** The host runs the extended quest rules and records every player's achievements on its own dispatcher; from protocol v21 each client mirrors its own record (read-only). Quest unlock flags granted by a claim are a known source of `SharedProgressionSnapshot`. The reward request still has no run, so the host claims the requester's current run; explicit expected runs arrive with the STEP 5-4 intents.

Persistent death drops store an optional stable `owner_player_id`; the runtime `owner_peer_id` is never serialized. This preserves per-player recovery ownership across a Save v6 host restart. Migrated legacy drops without an owner retain their historical shared-recovery behavior.

## 4-C.5 stable baseline

The verified baseline has no known P0 or P1 defects. Save production uses only `export_persistent_state() -> Save v6` and `migrate() -> prepare_persistent_restore() -> apply_persistent_snapshot()`. Legacy flat builders remain test/migration fixtures only. Automated Godot checks, process-restart save/load, two- and three-player ENet probes, repeated same-identity reconnect, and forced host-disconnect cleanup pass on Godot 4.7.2.

The startup `AppRoot` identity gate treats valid, newly created, and backup-recovered profiles as ready. An unrecoverable profile opens a modal identity dialog backed by deterministic candidates from the primary Save v4. A single candidate is preselected but never auto-committed; multiple candidates require an explicit selection and confirmation. Cancel keeps New Game, Load, Host, and Join disabled and exposes a menu action that reopens recovery. The explicit Create New Player path has a separate warning confirmation because it does not attach existing Save player records.

The backend validates the selected candidate through the complete detached staging path before requesting identity commit through `NetworkManager`. `LocalPlayerProfile` remains the profile-file persistence implementation but is not exposed as a mutable general service. Recovery does not apply the staged Save session or use legacy saves or the game-save `.bak` as identity sources. After profile persistence succeeds, `AppRoot` explicitly activates one fresh offline `GameSession` local identity and verifies that it matches the profile before enabling session actions. Activation failure can be retried without recommitting the profile.

Host Saved Game is distinct from offline Load followed by Host. `SaveManager.prepare_load()` migrates and fully stages without live mutation, `NetworkManager.begin_host_restore()` opens only gated transport, `GameSession.apply_persistent_snapshot()` restores all canonical records with only the host attached, and `NetworkManager.finalize_host_restore()` builds the peer-1 roster, opens the handshake gate, then emits the session-ready `hosting_started` signal. A peer that submits its handshake before readiness is explicitly disconnected with `Server is restoring session` and may reconnect after the host is ready; it never receives a partial attachment. Saved remote players remain detached under persistent `player_id` until their identity reconnects; no old peer ID or fake attachment is restored. Invalid staging opens no server, bind failure applies no snapshot, and post-open failure closes transport before restoring one offline local identity.

`HOSTING_RESTORING` distinguishes transport ownership from gameplay authority. In that state ENet is open and `is_server()` is true for server-side transport/RPC validation, while `is_session_connected()`, `is_host_session_ready()`, and `is_authoritative_simulation()` are false. Consequently New Game, gameplay commands, play-time/effect ticks, and other authoritative simulation remain blocked even after the detached snapshot has been installed. Only successful `finalize_host_restore()` enters `HOSTING`, marks the session entered, opens handshakes, and enables gameplay authority. Offline single-player remains locally authoritative.

The 4-D process-restart lifecycle is covered by independent 2-player and 3-player OS-process probes. They verify profile primary/backup reuse, production Host Saved Game staging, detached canonical restoration, same-object reattachment, owner-private and revisioned item/quest synchronization, returning/fallback actor placement before readiness, B/C privacy isolation, symmetric runtime mappings, duplicate-active-identity rejection, repeated reconnect, and host-loss cache cleanup. Save v4 and Profile v1 remain unchanged. Deferred work is product infrastructure such as authenticated account identity, cloud saves, NAT traversal, dedicated servers, host migration, and active-Adventure persistence.

## Independent world participation and runtime (introduced in Protocol v12)

`GameSession.phase` remains an offline and compatibility facade, but multiplayer location authority is `player_id -> PlayerWorldState`. A stable state identifies `settlement` or `adventure:<region_id>` and carries an incrementing revision. `peer_id` is used only to attach the active transport peer to that canonical state. Fresh joins and reconnects begin in Settlement; disconnecting from Adventure forfeits unsecured loot and resets the detached world state to Settlement without deleting the canonical `PlayerState`.

Clients request a region or Settlement return; the host derives the sender identity, validates life/current world/content entry/pending state, commits one player's world state, and sends only that owner a `PlayerWorldAssignment`. The assignment contains no scene path. `SceneRouter` resolves the authoritative region through `ContentRegistry`, rejects wrong session/player/stale revisions, and changes only the local process presentation. After the destination `PlayerSpawnManager` consumes its authoritative spawn and world-filtered roster, the client acknowledges `(world_id, revision)`. Commands remain blocked while that acknowledgement is pending.

Each `PlayerSpawnManager` declares its world identity and creates actors only for peers whose canonical assignment matches it. Destination roster delivery is hosted by the stable `NetworkManager` autoload rather than scene-relative RPC paths, so Settlement and Sewer clients can have different scene trees. A leaving actor is removed from the old roster, while same-world peers are added deterministically.

Protocol v12 completes the independent runtime boundary. `ServerWorldRoot` is persistent beside the host's presentation `WorldLayer`; each occupied world owns one `ServerWorldRuntime` under a rendering-disabled `SubViewport` with its own `World2D`. The host can therefore present Settlement while `adventure:sewer_region` continues authoritative player physics, enemy AI, combat, loot, gather state, and its world-local clock; conversely, the host may present Sewer while a remote client continues independently in Settlement. The first participant creates the runtime, additional participants reuse it, and the last participant leaving removes it. Re-entry creates one fresh runtime; empty-field persistence remains intentionally unsupported.

Authoritative actors and presentation mirrors are distinct roles of the existing actor scenes. Runtime actors simulate and presentation actors consume snapshots. Stable `NetworkManager` RPC brokers carry `world_id` and the receiving peer's current world revision for player transform/runtime/attack presentation, enemy spawn/state/despawn, loot spawn/despawn, respawn, and gather consumption. Recipients are selected from ready peers in the same world, and a client rejects packets whose world or revision no longer matches its local assignment. Owner-private item, equipment, quest, and v10 private-state snapshots remain owner-only and are not world filtered; shared settlement/progression mirrors retain their prior global contract.

Enemy, loot and death-drop managers own an explicit world ID, which routes their RPCs and validates what they receive. Entity registration needs no world key: every world scene (each host `ServerWorldRuntime` instantiates its own) has exactly one `NetworkEntityRegistry` with one entity list and one ID counter shared by its enemies, loot and death drops. Equal numeric IDs in different worlds therefore live in different registries and do not alias, an issued ID never replaces an entity already registered under it, and loot IDs come from a process-wide counter so a pickup intent for an old item can never resolve to a new one, even in a recreated runtime. Combat uses actors in the isolated physics world; enemy targeting additionally requires an authoritative player actor in the same world root. Loot and gather requests derive the sender's current world on the server, validate the world, living runtime, authoritative Player HURT, distance, and availability, and broadcast results only to ready peers in that world. Settlement craft, facility, and storage-transfer commands retain server-side Settlement readiness checks.

Adventure sessions are indexed by Adventure world and tick independently of the host camera. An individual return removes only that player's authoritative and presentation actor; the shared runtime and the other participants' adventure/loot state remain. Adventure disconnect retains canonical `PlayerState`, forfeits unsecured participation, removes runtime mappings, and resets the reconnect assignment to Settlement.

Run the independent process checks with:

```text
python tools/test_multiplayer_worlds.py --godot <godot> --players 2
python tools/test_multiplayer_worlds.py --godot <godot> --players 3
python tools/test_multiplayer_world_runtime.py --godot <godot> --players 2
python tools/test_multiplayer_world_runtime.py --godot <godot> --players 3
```

## Authoritative stamina replication (introduced in Protocol v13)

`CombatRuntimeState`(`PlayerRuntimeState.combat`)가 스태미나의 유일한 권위 소유자다. 이
모델은 네트워크를 전혀 모르며, 복제는 두 경로로 나뉜다.

- **신뢰 경로 (이벤트 기반).** 기존 `PlayerRuntimeSnapshot` 에 `stamina` 와 `max_stamina`
  를 추가했다. world-ready, life 변경, 부활, 체력 변경처럼 이미 존재하던 이벤트에서만
  전송되며, 스태미나 때문에 이 reliable RPC 의 빈도를 올리지 않는다. payload 검증은
  `0 <= stamina <= max_stamina`, `max_stamina >= 0`, 유한값을 요구하고 위반 시 스냅샷
  전체를 거절한다.
- **지속 경로 (throttled).** 재생으로 계속 변하는 값은 `PlayerCombatRuntimeSnapshot`
  (`peer_id`, `stamina`, `max_stamina`, `sequence`)이 전담한다.
  `NetworkPlayerComponent.combat_snapshot_tick()` 이
  `COMBAT_STATE_INTERVAL = 0.1`(10 Hz) 주기로만 확인하고, 마지막으로 보낸 값과
  `is_equal_approx` 로 같으면 아예 전송하지 않는다. 따라서 최대치에서 대기 중인
  플레이어는 패킷을 만들지 않는다. 전송은 `unreliable_ordered` 채널 3
  (`_receive_player_combat_runtime`)이며, 다른 월드 페이로드와 같이
  `(world_id, revision)` 과 `replication_ready_remote_peer_ids(world_id)` 를 따른다.

클라이언트는 `GameSession.apply_player_combat_runtime_snapshot()` 으로 기존
`CombatRuntimeState` 객체의 값만 갱신한다. 객체를 교체하면 각 `CombatComponent` 가 들고
있는 참조가 끊어지기 때문이다. 수신 측은 `sequence` 가 마지막으로 적용한 값보다 클 때만
적용하므로 늦게 도착한 패킷이 최신 값을 덮어쓰지 않는다. 신뢰 스냅샷이 스태미나를 교정하면
서버는 다음 throttle tick 을 강제로 한 번 보내, 다른 채널에 떠 있던 오래된 값이 부활/최대치
교정을 되돌리지 못하게 한다.

호스트는 왕복이 필요 없다. 로컬 플레이어는 권위 `CombatRuntimeState` 를 직접 읽으므로
combat 스냅샷을 자기 자신에게 emit 하지 않는다. 클라이언트의 `CombatComponent` 는 계속
`set_process(false)` 이며 스태미나를 스스로 재생하지 않는다(예측 없음). HUD 는
`GameSession.get_player_stamina()` / `get_player_max_stamina()` 로 런타임 미러를 읽고,
`player_combat_runtime_changed` 시그널로 갱신된다. 스태미나는 여전히 transient 이며
Save v4 에 포함되지 않는다.

## Authoritative Player HURT (Stage 6, Protocol remained v13)

Player HURT는 권위 `PlayerActor` 안의 scene-local combat action이다. 서버의 accepted damage가
`DamageContext.causes_hurt=true`이고 non-lethal일 때만 `PlayerHurtComponent`가 attack pending
state/hitbox를 정리하고 0.25초 timer/control lock을 시작한다. knockback은 이 판단과 독립적으로
권위 velocity에 먼저 더해진다. periodic/starvation은 `causes_hurt=false`라 attack이나 입력을
중단하지 않는다.

HURT state와 remaining time은 복제하지 않는다. 새 RPC, snapshot field, payload 변경이 없어서
`NetworkProtocol.VERSION = 13`을 유지한다. 원격 presentation actor는 기존 20 Hz transform/
velocity snapshot만 받아 서버 knockback 이동을 보간한다. world-runtime process E2E는 실제
`EnemyAgent.perform_attack()`으로 서버 플레이어를 피격시키고, 서버와 원격 client presentation
모두 같은 +x 방향으로 이동하는지 tolerance를 두고 확인한다.

클라이언트는 HURT를 모르므로 공격 intent를 계속 보낼 수 있지만 서버 `CombatComponent.attack()`이
HURT action에서 거절하고 sequence는 기존 정책대로 소비한다. 같은 우회를 막기 위해 consumable
use, loot pickup, gather의 서버 명령 종착점도 송신자가 아닌 권위 PlayerActor의 HURT를 검사한다.
HURT gameplay state 자체는 여전히 복제하지 않는다. Protocol v15부터 실제 HURT 시작/refresh를
알리는 presentation-only event만 전송하며 client prediction과 CombatAction replication은 없다.

`InteractionTarget.activated`는 client presentation에서 실행될 수 있으므로 authority boundary가
아니다. enter-region과 return/escape는 최종 `NetworkManager` mutation 함수에서 공통
`_validate_authoritative_world_interaction()`을 호출한다. 이 helper는 peer/player/runtime/world-ready,
ALIVE 상태와 현재 world의 authoritative PlayerActor identity, death, HURT를 검사한다. 따라서
remote client가 HURT를 전혀 몰라도 서버가 transition 전에 요청을 거절하고 world/revision,
Adventure participation, pending transition, spawn assignment를 바꾸지 않는다. HURT 종료 뒤에는
같은 요청이 정상 처리된다. quest dialog/crafting/facility 제한은 필요할 때 명령별 정책으로
추가하며 이번 보강은 interaction system 전체를 재설계하지 않는다.

## Authoritative Dodge + i-frame (Stage 7, introduced in Protocol v14)

Dodge는 HURT와 같은 scene-local combat action이지만, HURT와 달리 **클라이언트가 시작을
요청한다.** 따라서 이번 단계에서 처음으로 dodge 전용 intent 채널이 생겼고
`NetworkProtocol.VERSION` 이 **14** 로 올라갔다. v13 peer 는 handshake 에서 거절된다.

- **Intent (client → host, reliable).** `dodge` 는 edge-trigger action 이므로 매 tick 나가는
  unreliable movement packet 에 태우지 않는다. 드롭된 한 프레임이 입력을 조용히 삼키기
  때문이다. `NetworkManager.submit_player_dodge(peer_id, sequence, direction)` →
  `_request_player_dodge`(`any_peer`, `reliable`) 경로로 `PlayerDodgeCommand`(`sequence`,
  `direction`)만 전달한다.
- **Direction 결정 순서 (client 측).** `PlayerInputComponent` 가 dodge 버튼 edge 에서
  `Input.get_axis(&"move_left", &"move_right")` 를 직접 읽어 `dodge_requested(±1 또는 0)` 로
  넘긴다. cached `move_axis` 는 `_process` 에서만 갱신되므로, 방향 전환과 dodge 가 같은
  프레임에 일어나면 이전 프레임 값을 보게 된다. `NetworkDodgeComponent` 는 그 의도를 우선
  사용하고, 0 일 때만 `actor.facing` 으로 fallback 한다. **wire 에는 언제나 정규화된 `±1`
  하나만 실린다** — raw axis 값은 나가지 않는다.
- **검증 순서.** `NetworkDodgeComponent._server_execute_dodge()` 는 `is_valid_after()` 로
  sequence 를 확인하고 **게임플레이 검증보다 먼저 소비한다.** 그 다음에야 direction,
  life/phase, `PlayerDodgeComponent.try_begin()` 을 본다. 거절된 스팸이 dodge 가능해진 뒤
  같은 번호로 재생되지 않는다. `direction` 은 정확히 `+1` 또는 `-1` 만 허용하며 그 외 값은
  정규화하지 않고 거절한다 — 그렇지 않으면 direction 필드가 속도 배율이 된다. 비교는
  `is_equal_approx` 가 아니라 **exact** 다: 호스트가 이 값에 authored dodge speed 를 곱하므로
  `0.999999` 를 받아주는 것은 계약 위반이다.
- **Presentation (host → same-world ready peers, reliable).**
  `broadcast_player_dodge()` / `_receive_player_dodge` 가 `(world_id, revision)` 에 묶여
  나간다. 클라이언트는 받은 facing 을 mirror 하고 롤을 재생할 뿐, DODGE state 에 들어가지도,
  i-frame 을 열지도, 스태미나를 쓰지도, 스스로 이동하지도 않는다.

권위 측 규칙:

- i-frame 은 `DodgeDefinition.iframe_start_seconds` / `iframe_end_seconds` (half-open) 만이
  소유한다. `HealthComponent.evasion_invulnerable` 은 **타이머가 없는 gate** 이고
  `PlayerDodgeComponent` 가 열고 닫는다. 기존 post-hit `invulnerability_seconds` 나
  `god_mode` 를 재사용하지 않는다.
- `DamageContext.can_be_evaded` 가 true 인 피해만 흘려보낸다. periodic/starvation 은
  `can_be_evaded = false` 라서 dodge 로 생존 압박을 앉아서 넘길 수 없다.
- 스태미나는 시작 시점에 정확히 한 번 지불되고 **절대 환불되지 않는다** — 벽에 막혀도,
  낭떠러지로 떨어져도, HURT 로 끊겨도 마찬가지다.
- DODGE 는 `IDLE` 에서만 시작하고 `IDLE` 또는 `HURT` 로만 나간다. 공격을 롤로 캔슬할 수
  없고 hit-stun 을 롤로 탈출할 수도 없다. 시작 조건의 "지상" 은
  `movement.mode == GROUND` **그리고** `CharacterBody2D.is_on_floor()` 둘 다다 — `mode` 는
  physics tick 당 한 번만 갱신돼 stale 할 수 있다. 진행 중 낭떠러지를 벗어나면 그대로
  평범한 `AIR` 낙하가 된다(새 locomotion mode 를 만들지 않는다).
- 정상 종료(duration 완주)만 dodge 가 쓴 `velocity.x` 를 0 으로 되돌린다. 수직 속도는
  건드리지 않으므로 낭떠러지에서 끝난 dodge 는 gravity 가 준 낙하를 유지한다. HURT
  interrupt / reset / death 의 공용 cleanup 은 velocity 를 전혀 건드리지 않는다 — 건드리면
  dodge 를 끊은 그 넉백을 삼키게 된다.
- 진행 중인 return-item channel 은 dodge 를 막지 않는다. 모든 검증과 action 전이, 스태미나
  지불이 끝나 dodge 가 확정된 뒤에 `PlayerDodgeComponent` 가 채널을 **한 번만** 취소한다.
  거절된 dodge 는 `return_channel` 도 `movement.enabled` 도 바꾸지 않는다. gameplay 로 거절된
  원격 명령이라도 sequence 는 이미 소비된 상태다.
- `MovementComponent` 의 input gate 는 이제 **소유자별**이다
  (`set_control_lock(source, locked)`, `CONTROL_LOCK_HURT` / `CONTROL_LOCK_DODGE`). 각 소유자는
  자기 lock 만 해제하므로, HURT 로 끊긴 dodge 가 hit-stun 도중에 조작을 돌려주지 못한다.

`_validate_authoritative_world_interaction()` 은 HURT 와 함께 DODGE 도 검사하고, loot pickup /
gather / consumable use 의 서버 종착점도 동일하게 확장했다. dodge state·i-frame·남은 시간은
복제하지 않으며 Save v4 에도 들어가지 않는다(transient). Protocol v15의 dodge event에는
presentation duration만 추가됐고 CombatAction replication은 여전히 없다.

## Combo, authoritative input buffer and cancel windows (Stage 8, Protocol remains v14)

이번 단계는 **wire 를 전혀 바꾸지 않는다.** 새 RPC 도, 새 payload 도 없고 기존
`PlayerAttackCommand` / `PlayerDodgeCommand` 를 그대로 쓴다. 따라서
`NetworkProtocol.VERSION = 14` 와 Save v4 를 유지한다.

바뀐 것은 **호스트 안에서 intent 가 언제 실행되는가** 다.

```
client intent
  → reliable Attack/Dodge command
  → NetworkComponent: authority · sequence 소비 · life/session 검증
  → CombatInputBufferComponent (권위 scheduler)
       ├─ 지금 가능       → 즉시 실행
       ├─ transient lock  → buffer (0.15s)
       └─ IDLE 인데 거절  → reject
  → CombatComponent / PlayerDodgeComponent
  → 실제 시작 순간에만 presentation broadcast
```

- **Input Buffer 는 client prediction 이 아니다.** 클라이언트는 여전히 자기 presentation
  actor 를 근거로 "지금 공격/캔슬/콤보 가능" 을 판단하지 않는다. buffer 는 이미 인증·검증된
  intent 가 *언제* 실행될지만 정하는 서버 측 스케줄러이며, `NetworkManager` 도 RPC 도 peer 도
  모른다. 실행 결과는 `attack_executed` / `dodge_executed` 시그널로만 알린다.
- **sequence 는 수신 시점에 소비된다.** buffer 에 들어갔다고 소비를 미루지 않으므로,
  buffer 된 sequence 를 다시 보내도 duplicate 로 거절된다. 교체되어 버려진 intent 의 번호도
  이미 소비된 상태다.
- **presentation timing 이 이번 단계의 핵심 계약이다.** 수신 시점에는 아무 event 도 나가지
  않는다. `attack_presented` / `dodge_presented` 는 실제로 `ATTACK_STARTUP` / `DODGE` 가
  시작되는 순간에 **정확히 한 번** 나가며, 즉시 실행과 buffer 실행이 같은 경로를 쓴다.
  교체되어 실행되지 않은 intent 는 영영 presentation 을 만들지 않는다.
- **combo 와 cancel 은 authored window 가 결정한다.** `AttackDefinition` 마다
  `chain_window` / `dodge_cancel_window`(half-open `[start, end)`)가 있고, 8차의 모든 window 는
  recovery 안에만 존재한다. `CombatActionController` 에 `ATTACK_RECOVERY → ATTACK_STARTUP`
  과 `ATTACK_RECOVERY → DODGE` 가 추가됐지만, graph 상 허용은 필요조건일 뿐 실제 허가는
  window 가 낸다. 두 전이 모두 IDLE 을 거치지 않으므로 관찰자가 콤보 도중 IDLE 을 보지 않는다.
- **combo index·step elapsed·pending intent·buffer 잔여시간은 복제하지 않는다.** 전부
  scene-local 이며 Save v4 에도 들어가지 않는다. Protocol v15 remote presentation actor는
  실제 시작된 step 번호/key만 event로 받고 combo나 buffer gameplay 상태를 스스로 판단하지 않는다.
- **권위 interaction guard 는 그대로다.** HURT/DODGE 중 item·loot·gather·world transition
  거절 정책은 유지되며, intent 가 buffer 에 들어 있다는 사실만으로 우회되지 않는다. 마찬가지로
  Dodge intent 가 buffer 에만 들어간 상태는 return channel 을 취소하지 않는다 — 취소는 7차
  정책 그대로 실제 dodge commit 시점에만 일어난다.

권위 전투 시간은 **단일 physics clock** 이다. attack timeline, cancel/chain window,
input buffer 만료, HURT, dodge, movement 가 전부 `PlayerActor._physics_process` 에서
`hurt → dodge → combat → input_buffer → movement` 순서로 진행한다. 이 순서가 계약이다 —
combat 이 buffer 보다 먼저 와야 이번 프레임에 열린 window 를 이번 프레임에 쓰고, 만료 경계에서
callback 종류에 따라 입력이 달리 버려지지 않는다. 비권위 presentation actor 는 이 분기에
도달하지 않으므로 남의 공격 시간을 진행시키지 않는다. 이 변경은 scheduling 에 국한되며
presentation timing·sequence 정책·payload 는 그대로다.

또 하나의 lifecycle 규칙: **새 direct hit 가 HURT 를 시작하거나 refresh 하면 그 이전에 buffer
된 intent 는 폐기된다.** 최초 피격과 재피격이 같은 규칙을 쓰므로, 피격 이전의 의도가 두 번의
피격을 넘어 살아남아 혼자 발동하지 않는다. 재피격은 여전히 `HURT → HURT` state signal 을
만들지 않고, clear 이후의 새 입력은 정상적으로 buffer 된다. `causes_hurt = false` 피해와 dodge
i-frame 으로 회피된 공격은 HURT 를 만들지 않으므로 buffer 도 건드리지 않는다.

world-runtime process E2E 는 이 경계를 한 시나리오로 확인한다: 호스트가 remote B 를
hit-stun 으로 묶은 뒤 B 의 attack intent 를 받아 **buffer** 하고, 그 동안 클라이언트에는
presentation 이 가지 않으며, hit-stun 을 풀면 intent 가 실행되고 그때 **한 번** presentation 이
도착하는지 검증한다. Protocol v15 회귀는 이어서 buffered follow-up이 step 1로 chain되어
`attack_1 → attack_2` metadata가 순서대로 도착하는지도 확인한다.

## Combat presentation / animation (Stage 9, Protocol v15)

v15는 gameplay state snapshot이 아니라 실제로 시작된 visual action의 reliable event 계약을
확장한다. 모든 RPC는 계속 `NetworkManager`에만 있고 기존 world id/revision routing과 channel을
재사용한다.

- Attack: `(peer_id, sequence, facing, combo_step, presentation_key,
  startup_seconds, active_seconds, recovery_seconds)`
- Dodge: `(peer_id, sequence, direction, duration_seconds)`
- HURT: `(peer_id, sequence, duration_seconds)`

Attack/Dodge event는 command receipt나 buffer 진입이 아니라 action이 실제 시작될 때 한 번만
발생한다. HURT event는 최초 진입과 HURT refresh 모두 발생하며 lethal/non-reaction/evaded hit은
발생시키지 않는다. 수신 측은 non-negative sequence, exact `±1` direction/facing, non-empty key,
finite positive bounded duration을 검사하고 stale/duplicate/malformed event를 무시한다.

remote `PlayerAnimationPresenter`는 event timer와 기존 transform snapshot만 사용한다. event 수신은
CombatAction transition, health/damage, stamina, 위치를 변경하지 않는다. private equipment를
공개하거나 combo/HURT/Dodge remaining을 복제하지 않는다. 따라서 Protocol은 15로 올랐지만 Save는
v4 그대로이며 presentation transient는 직렬화되지 않는다.

remote actor는 실제 CombatAction priority를 재구성하지 않는다. Attack, Dodge, HURT event는 이미
서버에서 action이 시작됐다는 확정 통지이므로 가장 최근에 유효하게 도착한 event가 local transient
visual을 교체한다. local render timer가 아직 HURT/Dodge를 재생 중이어도 뒤에 도착한 event를
버리지 않는다. Attack/Dodge/HURT의 sequence namespace는 서로 독립이며 각 종류 안에서만
stale/duplicate를 거절한다. Death는 health/lifecycle snapshot으로 판정하는 유일한 절대 visual
override이며 이 ordering 정책도 gameplay state를 변경하지 않는다.

## Disconnect recovery (Stage 1)

Host leave, explicit Client leave, and server loss share the offline-menu reset.
`NetworkManager` retires transport attachments, ready/roster caches, pending
transitions and spawn assignments before resetting `GameSession` to one local
profile identity. The host-local `AdventureState.active_session` facade is also
cleared; unsecured expedition loot is abandoned. Existing local possessions,
persistent death-drop records and disk Save v4/Profile v1 are preserved.

`GameHUD` is visible only with a nonempty session ID outside `MENU`. Menu entry
hides it and unbinds the previous actor's signals. Deferred actor binding checks
the session and binding generation. `SceneRouter` clears its world/session/revision
cache so a restored Save can reuse its session ID with a fresh lower revision.

`AppRoot` coalesces repeated end notifications and blocks session actions until
queued scene deletion has crossed a frame boundary, then refreshes the existing
identity gate and MultiplayerPanel. Retired connection signals are ignored when
they do not match the current transport state. Existing transport-generation
guards still reject old timers. No wire payload, roster display policy, Save or
Profile schema changes are involved (Protocol 16 / Save 4 / Profile 1).

The reproduction and real mouse/ENet regression commands are in
[testing.md](testing.md#disconnect-menu-recovery).

## Per-player gameplay notifications (STEP 3, introduced in Protocol v20)

`GameSession.last_message` is only **this process's own** HUD status line (a plain field).
Writing it is a local notification (`GameplayNotificationService.notify_local`); only a
notification received from the host emits `remote_message_received` so the HUD refreshes. Local
writes and session cleanup never run UI callbacks synchronously. Authoritative code that acts
for a peer never writes it directly, because on a host that would put a remote player's private
result on the host HUD. `GameSession.notifications` (a RefCounted service, not an autoload)
routes text by persistent `player_id`:

| Category | API | Recipients |
|---|---|---|
| Local UI / session / network error | `notify_local` (or `last_message =`) | this process only |
| Player-private gameplay result | `notify_player(player_id, msg)` / `notify_peer(peer_id, msg)` | the local HUD if that player is local; otherwise only the peer currently authenticated as that `player_id` |
| Settlement-wide event | `notify_shared(msg, actor_player_id)` | local HUD (unless the host is the actor) and every session peer except the actor |

Classification of the existing writers:

- Personal, delivered to a remote owner: Adventure gather (`Unsecured loot`), individual death
  summary, individual return/escape (`Expedition secured` / `Storage full`), escape-point and
  return-item failures, quest start.
- Personal, local only for remote actors because the requester already gets the same text through
  its own command-result RPC: craft, facility-upgrade result, quest reward claim, death-callback
  errors. These are never re-sent, so a remote requester sees its result once.
- Shared: a successful facility upgrade (the actor receives its command result, not the broadcast).
- Local: UI messages (pause, Save/Load results, backup-recovery notice, identity activation,
  phase/session errors, offline party finish and pending-loot claim).

Wire: the RPC is `GameplayNotificationChannel._receive(message)`, `@rpc("authority")`, on a
dedicated child node `/root/NetworkManager/GameplayNotifications`, so only the host can send it.
It is not on `NetworkManager` itself: adding any RPC method to NetworkManager's RPC table crashed
mixed Windows release/editor processes (0xC0000005) in the export ENet validation, verified by CI
bisection, so that table is left unchanged; a client has no RPC to notify the host or another client. The host sends it
only through `send_gameplay_notification(player_id, ...)` (peer from the authenticated
`player_id` mapping, peer > 1, `can_send_to_peer`) or `broadcast_shared_notification(...)`
(`all_ready_remote_peer_ids()` minus the actor). The receiver ignores it on the host, before the
session is entered, and for anything `NetworkProtocol.valid_notification()` rejects (non-string,
empty, longer than `MAX_NOTIFICATION_LENGTH` = 512). Adding the RPC changes the RPC surface, so
the protocol moved to v20 and a v19 peer is rejected at handshake.

Lifecycle: `reset_to_offline_local_player()` (every multiplayer session end) and a successful
`apply_network_snapshot()` (join or reconnect) clear the local message, so a disconnected or
reconnected player never shows status text from the previous connection. Because routing uses the
current `player_id` → peer mapping at send time, a reconnected identity receives its new notices on
its new peer ID. Gameplay state, Save v5 and Profile v1 are unchanged.

## Jump delivery on the unreliable move channel (Protocol remains v20)

Move commands are sent every client frame on an `unreliable_ordered` channel. A jump is one key press, and
until this change it was carried by exactly one of those packets: when the transport dropped that packet
the host never saw the press. With three peers on one machine this lost about one jump in three probe runs,
and the same loss was the `input_authority` failure in the release lifecycle.

The wire format is unchanged. The meaning of the existing `jump_pressed` flag is now a short level instead
of a single-packet edge:

- **Client** (`NetworkPlayerComponent.outgoing_move_command`): after a press, the flag stays raised on the
  move commands of the next `JUMP_RESEND_SECONDS` (0.15 s). A blocked UI cancels the window - its neutral
  packets must not carry an old press - and a cancelled press does not return when the block ends.
- **Host** (`NetworkPlayerComponent.incoming_move_command`): a run of raised flags is one press. The jump
  request is emitted on the rising edge, at whichever command of the run arrives first, so one press is
  still exactly one `jump_requested`.

Jump rules are untouched: the host still jumps only from the floor (or out of a climb), a press in the air
is still rejected at the edge and is not buffered, and there is no coyote time. A second press within the
0.15 s window merges into the first; a grounded jump lasts about 0.7 s, so the two cannot both be valid.

An older host with a newer client sees several raised flags and calls its jump handler for each; after the
first the actor is airborne and the rest are ignored. A newer host with an older client sees a one-packet
run, which is one edge. Mixed peers therefore behave correctly and the handshake version did not change.

This lowers the loss from "one packet" to "every packet for 0.15 s", at which point movement itself has
stalled. It is not a delivery guarantee. A guarantee needs a reliable jump intent like `PlayerDodgeCommand`,
which is a new RPC and therefore Protocol v21; that was not done here because nothing else required a
version change and the monster editor contract pins v20. `tests/unit/test_network_input_validation.gd`
covers the resend run, the cancelled press and one edge per press with 0, 1 and 4 leading packets lost.

## Quest and achievement replication (STEP 5-3, Protocol v21)

`QuestReplicationService` (`world/multiplayer/quest_replication_service.gd`, a child of `NetworkServices`)
is the only sender. Clients never change quest or achievement state; they mirror what the host sends.

- **Quest DTO.** `QuestStateSnapshot` = `{quest_id, scope, owner_player_id, revision, record}`. `record` is
  the Save v6 quest record (`QuestSaveCodec.to_v6`) and is checked with the same structure rules as the
  file reader, plus: progress keys exactly equal the current definition's objective IDs, and the rebuilt
  state passes `QuestState.invariant_errors()`. A PERSONAL snapshot must name the receiving player; a
  shared one must have no owner. The client applies it in place (`QuestState.apply_record`), so mirror and
  listener references survive a new run.
- **Achievement DTO.** `AchievementStateSnapshot` = `{owner_player_id, revision, record}`, `record` being
  the Save v6 achievement record read by the strict `AchievementSaveCodec.read_v6`. An owner that has no
  record yet sends an empty one. The client accepts it only for its own `player_id` and only with a
  revision newer than the last one for that owner (`ProgressionState.accept_achievement_revision`), and
  copies the values into its existing `AchievementState` (`mirror_values`). The host sends a live update
  only to the owner's ready peer (`GameSession.achievement_state_changed`); no peer ever receives another
  player's record, and the host never sends it in shared payloads.
- **Live quest updates.** A PERSONAL quest goes to its owner's peer; a PARTY/WORLD quest goes to every
  baselined remote peer. From protocol v22 the audience is bound to the connection and session, not to a
  world: once a peer has its baseline it receives every quest and achievement change, including the ones made
  while it loads another world (`QuestReplicationService._baselined_peers`, cleared when the peer leaves and
  when the host session is replaced).
- **Ready baseline (once per connection, protocol v22).** When a peer first becomes world-ready on its
  connection the host sends one batch on the reliable channel; later world changes of the same connection send
  none, and the client's sync state stays READY through them. A new connection (reconnect, host change, a
  restored Host Saved Game) receives a new batch. A change made before the batch is read into it, and every
  change after it follows it on the same channel. The batch is:
  `begin(batch, session_id)`, each shared and own quest, the own achievement record, `end(batch, quest
  count)`. The client starts a batch only for its current session and ignores a batch number at or below
  the latest begun one on the same transport generation; a new transport generation (reconnect, a restarted
  host that reuses its saved session ID) starts over. At a matching `end` it drops quest mirrors the batch
  did not contain (`GameSession.retain_quest_mirrors`) and sets `baseline_complete`. An empty baseline (no
  quests) completes; a batch whose `end` never came, or whose count differs from the records accepted
  (a refused record is not counted), stays incomplete until the next `begin`. Only unique `(owner, quest)`
  records count (STEP 5.1): a repeated record is neither applied a second time nor counted, so one record sent
  twice can never complete a batch that announced two, and an incomplete batch never prunes mirrors or emits
  `baseline_completed`. These decisions live in the
  RefCounted `QuestBaselineBatch`, which touches no session state. Because the RPCs
  share one reliable channel, a live update sent after the batch arrives after it.
- **Handshake.** v21 changed the quest DTO shape and added two RPC families. v22 keeps every RPC and payload
  of v21 but changes when the baseline is sent: a v21 client waits for a batch at each world change and would
  fail without it, so `NetworkProtocol.VERSION` is 22 and a v21 peer is rejected at handshake in either role
  (`tools/test_multiplayer_protocol.py`, and `tools/test_quest_v21_compat.py` against the real v21 sources).
- **Requests stay world-bound.** Replication no longer drops out of READY during a transition, so the client
  itself refuses to send a quest request until its new world is loaded (`NetworkManager.is_local_world_ready`),
  cancels its pending requests when it leaves a world, and the host forgets that peer's approved conversation
  on every world change. The host still checks world, revision, world readiness, attachment and the
  authoritative actor for each intent.
- **Verification.** `--protocol-v21-only` (DTO round trip, refusals, owner check, revision order, in-place
  mirrors, baseline batch: empty, superseded, interrupted, other session, late, new transport generation) and `test_multiplayer_quest_scope`;
  `--step5-stabilization-only` adds the duplicate-record cases, and the ENet authority probe sends a real
  duplicated baseline to a client (applied once, incomplete, mirror kept, next normal baseline completes);
  the ENet local probe requires `baseline_complete`, the
  killer's own kill statistic and no foreign achievement record; the restart probe requires the seeded
  kill statistic to survive Save v6 and the host restart and no foreign record on any client.

### Same protocol, different content (STEP 6.2)

The protocol (v21, and v22 with its connection baseline) says how a record travels, not which quests exist. The supported
case is two copies of the same content build. Measured over ENet between this build and the last v22 build without the
STEP 6.2 content (`73df441`, `tools/test_quest_v21_compat.py --content`); STEP 6.1 itself speaks v21 and is now refused at
the handshake:

| Pair | What happens |
|---|---|
| New host, older client, no new quest accepted yet | The baseline is READY. Unknown achievement unlocks stay in the mirror as data and are never shown |
| New host accepts a new quest while the older client is connected | The older client creates no state for it. The older build ignores the live record without a message; this build ends its READY state with the reason |
| Older client joins while a new quest is active (also after the host restored a save) | The whole baseline is refused. No shared, personal or achievement record is applied, commands are not sent, and the journal says that synchronization failed. Movement and expeditions go on |
| Older host, new client | The client lists its own quests; the host answers "Unknown quest" and creates nothing. Quests both builds know still work |

The host's own records do not change in any of these cases. Nothing detects the difference during the handshake. Doing so needs a
content fingerprint in the join payload, which is a wire change and so a protocol version decision; it is proposed in the
[STEP 6.2 report](quest_achievement_step6_2_content_report.md), not implemented.

## Quest and achievement intents (STEP 5-4, Protocol v21)

A client asks; the host decides. `QuestIntentCommand` carries exactly six fields — `action`
(TALK, ACCEPT, REPORT, CLAIM, CLAIM_ACHIEVEMENT), `target_id` (resident, quest or achievement ID),
`expected_run`, `sequence`, `world_id`, `world_revision` — and never progress, an amount or an outcome.
ACCEPT names the run the requester saw before accepting (0 for a quest never started); REPORT and CLAIM
name the current run; TALK and CLAIM_ACHIEVEMENT carry 0. Any other shape, type, ID format or range is
refused, without normalising.

`QuestReplicationService.execute_intent(peer, payload)` is the one validation path for a remote peer
(`_request_intent`, any_peer, reliable), the host player and offline play. Its order is fixed:

1. sender: a known peer whose authenticated `player_id` is the attached player (an unknown sender gets
   no answer);
2. the sequence is **consumed** (per peer, strictly increasing) before anything else, so a malformed or
   rejected request can never be replayed later;
3. the payload validator;
4. world: the request's `(world_id, world_revision)` must be the player's current world, and in
   multiplayer the peer must be world-ready;
5. actor: the living authoritative `PlayerActor` of that world — not dead, not HURT, not DODGE (remote
   presentation actors never answer, HURT and DODGE are not replicated);
6. TALK: the target is a resident (`QuestObjectiveDefinition.is_resident`, not locked) whose interaction
   target in the actor's world scene is in reach (`InteractionTarget.is_in_range` on the server's own
   transforms). An approved TALK opens a conversation for that peer and reports **one** `TALK_TO_NPC`;
7. ACCEPT/REPORT/CLAIM need that peer's conversation, still on the same attachment, world and revision,
   with the resident still in reach. It becomes the `QuestInteractionContext` the quest rules check
   (NPC start policy, report NPC); the rules then check eligibility and the expected run;
8. CLAIM_ACHIEVEMENT is owner-only by construction — the owner is the requester — and needs no
   conversation; an unknown, locked, rewardless or already paid achievement and a full bag are refused.

Each result reaches the player once through `GameplayNotificationService.notify_player` (the local HUD
or the owner's peer). Since STEP 6 the requesting client also gets a structured result for its own request:
`SettlementReplicationService._receive_command_result` carries it as type 2 (`QUEST_INTENT_RESULT`, matched by
sequence), and type 3 (`QUEST_INTENT_CAPABILITY`), sent after each baseline, tells the client that this host answers
that way. The protocol stays v21: a host that never sends type 3 leaves the journal read-only. The run-less reward request of STEP 5-3
(`_request_reward`/`_receive_reward_result`) is removed.

A conversation is one approved TALK: steps inside it (accept, report, claim) report no further talks, and
talking again opens a new conversation that counts again. The Milo interaction opens the dialogue GUI
(`QuestInterface.open_resident`), which sends only TALK; accept, report and claim are the player's own buttons. On a
host without the capability it falls back to `QuestReplicationService.request_npc_conversation`, which sends TALK and
then the single step `next_quest_step()` reads from the requester's own state — the mirror on a client. The server runtime copy
of Milo is only the host's reach check; runtime actors take no local input.

Verification: `--quest-intents-only` (`tests/integration/test_quest_intents.gd`) and the quest block of
`tools/test_multiplayer_authority.py` (out of reach, no conversation, HURT, the accepted quest reaching the
requester's mirror, replayed sequence, stale world revision, malformed action — each over real ENet).

## Unreliable delivery after a late peer (STEP 6.1)

Godot's ENet lowers a peer's *packet throttle* when acknowledgements arrive late and then drops unreliable
packets, down to 1 of 32, recovering over many seconds. A peer that loads a world answers late once, so it
could afterwards receive about one movement snapshot per second: other players teleported and never showed
`run`. `NetworkManager._keep_unreliable_delivery()` sets the throttle deceleration to 0 on every direct link
when it connects. ENet passes the setting to the other end, so an older v21 peer gets it from either side. The
protocol, channels and payloads are unchanged.

Verification: `tools/test_quest_gui_enet.py --players 3 --host-change` makes one peer answer 900 ms late while
reliable messages arrive and requires a share of 32/32 (`QUEST GUI THROTTLE`); before the change it is 0/32.

## Application shutdown with an open transport

On application exit autoloads leave the tree after the boot scene. `NetworkManager._exit_tree()`
releases its `multiplayer` transport callbacks and closes the ENet peer directly, without the
session-end path, so a peer that is still connected cannot run gameplay/UI callbacks while the engine
tears the tree down. A Windows release host that quit with a connected editor client crashed
(0xC0000005) after a passing export validation; that race could not be reproduced on Linux, so the
Windows export validation in CI is the regression check.

## Player skill messages (player skills S7, Protocol v23)

`NetworkProtocol.VERSION` is **23**. v23 keeps every v22 RPC and payload and adds the fixed-slot skill channel, so a v22
peer (and the v21 generations) is refused at the handshake in either role. `tools/test_quest_v21_compat.py` now pairs the
current build with the v22 build as a mixed-protocol pair; its same-content mode has only the current pair left. Save is v7.

The four RPCs live on `PlayerSkillChannel` (`/root/NetworkManager/PlayerSkills`), not on `NetworkManager`. Adding them to
`NetworkManager` changed its RPC checksum, and then a v22 peer could not even receive `_reject_handshake` ("rpc node
checksum failed"): the refusal was not clean. With `NetworkManager`'s RPC table unchanged (41 methods, as in v22), the
v22↔v23 pairs are refused by version in both roles (measured with `tools/test_quest_v21_compat.py`).

| Message | Direction | Shape (all fields required, no others) |
|---|---|---|
| `PlayerSkillCommand` (`PlayerSkills._request`, reliable, any_peer) | client -> host | `slot` (1/2), `sequence` (1..2^31-1), `session_id`, `connection` (host serial from the owner state), `world_id`, `world_revision`, `life_id` |
| `PlayerSkillResult` (`PlayerSkills._receive_result`) | host -> requester only | `sequence`, `slot`, `code` (`SkillUseResult.Code`), `skill_id` (must match the slot's content, empty only for `INVALID_SLOT`), `stamina_cost` (finite, >= 0) |
| `PlayerSkillStateSnapshot` (`PlayerSkills._receive_state`) | host -> owner only | `session_id`, `player_id` (must be the receiver's profile), `connection`, `revision` (> 0), `slots`: exactly one entry per fixed slot `{slot, skill_id, stamina_cost, granted, cooldown, effect}` |
| `PlayerSkillPresentation` (`PlayerSkills._receive_presented`) | host -> ready peers of the user's world | `world_id`, `world_revision`, `peer_id`, `skill_id`, `sequence`, plus `origin`, `depth`, `facing` for Fireball |

- The sender of a request is `multiplayer.get_remote_sender_id()`; nothing in the payload names a player, a cost, an effect
  or a perk. A malformed command is still delivered parsed so the host can consume its `sequence` first (S8).
- Owner state values are checked as a whole: slot set, content IDs per slot, finite non-negative numbers, cooldown at most
  the definition, effect at most its duration and at most the cooldown. Any error drops the whole snapshot.
- Presentation carries no private state (cost, cooldown, effect time, access) and is accepted only for the current world
  and revision. A client never runs an effect from it.
- S7 declared and validated these messages; S8 connects them (below).

### Activation and owner synchronisation (player skills S8)

`PlayerSkillReplicationService` (`core/boot.tscn` → `NetworkServices`) owns both sides.

- **Host.** The host's own key and every remote request reach `_on_command()`. A request is handled only for a peer with a
  connection serial (assigned when its world first becomes ready; a reconnect gets a new one). The sequence must grow and is
  consumed per connection before any rule, so a duplicate, an older number or a refused number reused for another slot is
  ignored, and actor replacement cannot rewind it. A malformed command is answered `INVALID_SLOT`. Then sender
  (`valid_command_sender`), world readiness, session, connection, world and revision, and life (`life_id`) are compared —
  an old session/connection is `INVALID_SESSION`, another world `INVALID_ACTOR`, a packet sent before a death `NOT_ALIVE` —
  and `GameSession.try_use_skill()` decides once. The reply goes only to the requester; a success is presented to ready peers
  of the same world only and the owner receives its whole state.
- **Owner state.** Sent reliably to the owner only: on every world ready (join, mid-game join, re-entry, transitions —
  this also corrects anything missed during a transition), after a use, and when the owner's skill signature changes
  (a skill effect starts or ends, a cooldown finishes, access or cost changes), coalesced to one send per frame. Time passing
  alone sends nothing. Stamina stays on `PlayerCombatRuntimeSnapshot`.
- **Client.** A key press becomes a request only after the first owner state of this session and connection arrived and
  while the local world is ready. A reply is accepted only for a request still pending on this connection; a world
  assignment, a new connection or the end of the session discards pending requests. The owner state replaces the mirrored
  cooldowns and the `skill:` effects as a whole (equipment, food and quests untouched, the `EffectRuntimeModel` and
  `StatBlock` objects kept, so the equipment window and `preview_equipment_stats()` follow); it is applied again when a
  private-state re-application replaces the effect model. The host's own player is authoritative and never mirrored.
  The HUD counts down between corrections for display only. A presentation never runs an effect.
- Verified over real ENet with `tools/test_multiplayer_skills.py --players 2|3|4` (2-4 processes; with 3-4 players one or
  two players play in the Sewer while the host and B stay in the Settlement).

## Constellation perks (P7, Protocol v24)

`NetworkProtocol.VERSION` is **24**. v24 adds the perk channel and `PlayerSkillStateSnapshot.perk_revision`; v23, v22 and
v21 peers are refused at the handshake in both roles (`tools/test_quest_v21_compat.py` pairs the v23 build as `v23base`).
The RPCs live on `PerkChannel` (`/root/NetworkManager/Perks`), so `NetworkManager` keeps its 41 RPC methods.

| Message | Direction | Shape (all fields required, no others) |
|---|---|---|
| `PerkPurchaseIntent` (`Perks._request`, reliable, any_peer) | client -> host | `perk_id`, `expected_rank`, `expected_revision`, `sequence`, `session_id`, `connection`, `world_id`, `world_revision` |
| `PerkPurchaseResult` (`Perks._receive_result`) | host -> requester only | `sequence`, `perk_id`, `code` (GameSession perk code or `invalid`), `revision` |
| `PerkStateSnapshot` (`Perks._receive_state`) | host -> owner only | `session_id`, `player_id`, `connection`, `revision`, `perk_revision`, `total_points`, `available_points`, `ranks[{perk_id, rank}]` |

- **Host** (`PerkReplicationService`, `NetworkServices`). A connection serial is given when a peer's world first becomes
  ready (a reconnect gets a new one). A request is handled only for a known connection; the sequence must grow and is
  consumed before any rule; a malformed request is answered `invalid`; another session, connection, world or revision is
  `invalid`; then `GameSession.rank_up_perk_command()` (P6) decides and the code goes back to the requester only.
- **Owner state.** The whole state (an empty rank list too, which completes the sync) goes to the owner on every world
  ready (join, reconnect, load, transitions) and on every `perk_state_changed`. A change while the owner's world is loading
  waits for the next ready, which sends the latest full state. It is independent of the quest/achievement baseline.
  Nobody else receives a player's ranks, points, revision or skill costs; presentation stays as it was.
- **Pairing with skills.** The skill owner state carries the `perk_revision` its access and costs came from, and a change of
  that revision resends it. A client enables purchases only when both mirrors carry the same perk revision; until then
  (e.g. the two arrived in reverse order) it waits.
- **Client.** Requests only after the first perk state of this session and connection, while the world is ready, one at a
  time. A reply is accepted only for the pending request; a world assignment, a new connection or the end of the session
  discards it. The mirror replaces the local ranks, adopts the host's perk revision and points (a late achievement mirror
  never adds points; clients never recompute the budget) and re-applies the perk effects to the mirrored stats.
- Verified over real ENet with `tools/test_multiplayer_skills.py` (B buys First Breath; only B's ranks and points change).

## Potions and the eight-key hotbar (Protocol v25)

`NetworkProtocol.VERSION` is **25**. The potions added craftable `health_potion`, `mana_potion` and `stamina_potion` items and
recipes, and `PlayerItemStateSnapshot` now carries `mana`: the owner's current mana, sent with every bag revision so a mana
potion's consumption and restoration arrive together. The field is **required** (a finite number >= 0); there is no v24 shape
in v25. The handshake does not compare content, so the version is what keeps a v24 build (which has neither the items nor the
field) out: v24, v23, v22 and v21 peers are refused in both roles (`tools/test_quest_v21_compat.py` pairs the last v24 build
`307f861` as `v24base`). No RPC was added; `NetworkManager` keeps 41 RPC methods.

- **Use.** A potion is an ordinary item-use intent (item ID only). The host checks life, HURT and DODGE on the authoritative
  actor (`PlayerItemReplicationService`), then `ItemUseService.use_potion()` refuses a full resource before consuming.
  Health goes through `PlayerState.set_health()` and the existing health replication; stamina goes through
  `CombatRuntimeState.regenerate()` and the existing throttled combat snapshot; mana goes through the item snapshot above.
- **Hotbar.** Keys 1-8 are a client-side layout (`PlayerState.hotbar`, `SkillHotbar`). Pressing a key sends the existing
  command for what is there: a skill's fixed `slot` through `PlayerSkillCommand`, an item's ID through the item-use intent.
  The layout itself is never sent, so the host cannot be asked to run a slot the layout invented. A client keeps its layout
  in `user://client_skill_hotbars.cfg` (see [save_format.md](save_format.md)).

## Not synchronized yet

Stage 2 player presentation roster recovery is described in
[player_roster_recovery.md](player_roster_recovery.md). Host-local roster delivery
and Client RPC receipt share the same identity/session/world/revision checks;
presentation signals never create or remove authoritative runtime actors.

Protocol 16 gameplay authority, server return channels, death-drop recovery,
world-specific discovery, and transition preflight are documented in
[gameplay_authority_hardening.md](gameplay_authority_hardening.md), including the
additional real ENet negative/lifecycle regression commands.

- Other-player equipment appearance summaries (full item state remains owner-private)
- Unsecured-loot item use
- Resident runtime movement and animation (resident persistent/domain state is mirrored)
- Party scene transitions and coordinated expedition start/return
- Host migration
- Dedicated server builds
- Internet matchmaking, relay, NAT traversal, and Steam integration

## Equipment and consumption GUI (Stage 4-B)

The inventory and equipment windows use the existing command and result
packets. The attached player and current world readiness are checked on the
server for equipment and consumption actions. Clients keep one in-flight
request per command type and apply the existing owner-private item snapshot.


`PlayerItemReplicationService` has one validation-only seam: an inbound hold that keeps the Host's owner
messages (item snapshot, command result, slot result) where they arrive, in arrival order, until it is released.
The transport keeps polling and every other message is handled as usual. No message can open it - there is no RPC
for it and `NetworkProtocol.VERSION` is unchanged - and it is refused outside a debug build or an
`--export-validation=` run. Ending the session closes it and discards what it held, so a reply never reaches a later
session. Tests must use this instead of `SceneTree.multiplayer_poll = false`, which stops ENet itself: the Host
drops a peer that stops acknowledging for about 5 seconds (`docs/runtime_stabilization.md` section 7).
## Indexed inventory synchronization (Protocol v17)

The owner-private item and shared storage snapshots now retain capacity and exact slot indices. Existing item-ID/instance-ID commands remain, and the new slot intents are server-approved with owner, session, world, revision, sequence and cell-fingerprint validation. v16 handshakes are rejected. See [inventory_persistence.md](inventory_persistence.md) for the precise wire and test contracts.

Stage 5 adds equipment slot IDs 2–4 to the existing v17 item snapshot. The
owner is still the only recipient of private equipment. New gear requires
the Stage 5 content and slot definitions on each participating peer.

## Enemy roster for the host, target reselection and the frog (Forest Trail)

No payload changed; `NetworkProtocol.VERSION` stays 20.

- **The host's own presentation restores live enemies.** `EnemySpawnManager._on_peer_world_ready`
  and `NetworkManager.send_enemy_roster` now deliver the roster to the local host peer through
  `enemy_spawn_received`, the same way the loot roster already did. Before this, a host player who
  entered a region another player already occupied saw none of the enemies alive there.
- **Target reselection.** `EnemyAgent._select_target()` keeps its target only while that player is
  valid and within `chase_range * 1.35`. Beyond that the nearest valid player in the same world is
  chosen, so a distant first target no longer makes an enemy ignore players next to it. Target
  choice remains server-only.
- **Frog states reuse the enemy snapshot.** `EnemyState.snapshot_state()` lets a state pick its
  replicated value; the frog's waiting states report `IDLE` and `prepare`/`hop` report `MOVING`.
  Replicas derive jump, fall, landing and the pre-hop crouch from the mirrored state and velocity.
- **Server runtime enemies build no visuals** (`presentation_enabled = not authoritative_runtime`).
- `tools/test_multiplayer_forest.py` covers these with two and three ENet processes.
