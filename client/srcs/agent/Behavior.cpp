#include "Behavior.hpp"
#include "../helpers/Logger.hpp"
#include "../../incs/CheckedParse.hpp"

#include <limits>
#include <cstdlib>
#include <unistd.h>
#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <unordered_map>
#include <unordered_set>

namespace {
struct RallyTracker {
	int selfId = (std::rand() % 900000) + 100000;
	int followedLeaderNonce = 0;
	int64_t lastLeaderBeaconMs = 0;
	int64_t lastHereSentMs = 0;
	int64_t lastRallyVisionMs = 0;
	int64_t passiveIncantUntilMs = 0;
	int64_t lastForkCustomMs = 0;
	int64_t lastPingSentMs = -1;
	bool passiveKoPending = false;
	bool forceForkNext = false;
	int childrenSpawned = 0;
	int hatchPolls = 0;
	bool prepShared = false;
	int lastSameLevelPingDir = -1;
	int64_t lastSameLevelPingMs = 0;
	std::unordered_set<int> confirmedPeers;
	struct PeerInfo { int64_t lastSeenMs = 0; int level = 1; };
	std::unordered_map<int, PeerInfo> activeTeamPeers;

	void prunePeers(int64_t nowMs) {
		for (auto it = activeTeamPeers.begin(); it != activeTeamPeers.end(); ) {
			if (nowMs - it->second.lastSeenMs > 20000) it = activeTeamPeers.erase(it);
			else ++it;
		}
	}

	int countActivePeers(int64_t nowMs) {
		prunePeers(nowMs);
		return static_cast<int>(activeTeamPeers.size());
	}

	int countPeersEligibleForWave(int64_t nowMs, int myLevel) {
		prunePeers(nowMs);
		int c = 0;
		// Count peers at my level or within 1 level behind (who can still catch up to my wave)
		for (const auto& kv : activeTeamPeers) {
			if (kv.second.level >= myLevel) ++c;
		}
		return c;
	}
};
std::unordered_map<const Behavior*, RallyTracker> g_rallyTrackers;

int64_t rallyTimeoutForLevel(int level) {
	return (level >= 6) ? 18000 : 14000;
}
}

static const LevelReq& levelReq(int level) {
	static const LevelReq table[7] = {
		{ 1, { 0, 1, 0, 0, 0, 0, 0 } },
		{ 2, { 0, 1, 1, 1, 0, 0, 0 } },
		{ 2, { 0, 2, 0, 1, 0, 2, 0 } },
		{ 4, { 0, 1, 1, 2, 0, 1, 0 } }, 
		{ 4, { 0, 1, 2, 1, 3, 0, 0 } },
		{ 6, { 0, 1, 2, 3, 0, 1, 0 } }, 
		{ 6, { 0, 2, 2, 2, 2, 2, 1 } },
	};

	if (level < 1 || level > 7)
		return table[0];
	return table[level - 1];
}

static const std::vector<std::string> STONE_PRIORITY = {
	"thystame", "phiras", "mendiane", "sibur", "deraumere", "linemate"
};

static int foodRallyForLevel(int level) {
    static const int table[7] = {
        12,
        16,
        18,
        20,
        21,
        23,
        24,
    };
    if (level < 1 || level > 7) return 20;
    return table[level - 1];
}

static int foodFollowForLevel(int level) {
    static const int table[7] = {
        8,
        9,
        10,
        11,
        12,
        13,
        13,
    };
    if (level < 1 || level > 7) return 12;
    return table[level - 1];
}

static int foodSafeForLevel(int level) {
    if (level >= 6) return 16;
    if (level >= 4) return 14;
    return 12;
}

Behavior::Behavior(Sender& sender, WorldState& state, std::string& teamName) : _sender(sender), _state(state), _teamName(teamName) {
	_sender.setAbandonedReplyHandler([this](const std::string& cmd, const ServerMessage& msg) {
		onAbandonedReply(cmd, msg);
	});
}

void Behavior::notifyPassiveIncantation(int64_t nowMs) {
	auto& tr = g_rallyTrackers[this];
	tr.passiveIncantUntilMs = nowMs + 3600;
	tr.passiveKoPending = true;
	clearNavPlan();
	Logger::info("Behavior: passive elevation en cours received — locking on tile for ritual");
}

bool Behavior::consumePassiveIncantationKo(int64_t nowMs) {
	auto& tr = g_rallyTrackers[this];
	if (tr.passiveKoPending && nowMs <= tr.passiveIncantUntilMs + 1500) {
		tr.passiveKoPending = false;
		tr.passiveIncantUntilMs = 0;
		return true;
	}
	return false;
}

void Behavior::clearPassiveIncantation() {
	auto& tr = g_rallyTrackers[this];
	tr.passiveKoPending = false;
	tr.passiveIncantUntilMs = 0;
}

void Behavior::reconcileMovement(const std::string& command) {
		int orientation = static_cast<int>(_state.player.orientation);
		if (command == "gauche")
			_state.player.orientation = static_cast<Orientation>((orientation + 3) % 4);
		else if (command == "droite")
			_state.player.orientation = static_cast<Orientation>((orientation + 1) % 4);
		else if (command == "avance") {
			switch (_state.player.orientation) {
				case Orientation::N: --_state.player.y; break;
				case Orientation::E: ++_state.player.x; break;
				case Orientation::S: ++_state.player.y; break;
				case Orientation::W: --_state.player.x; break;
			}
			if (_state.mapWidth > 0)
				_state.player.x = (_state.player.x % _state.mapWidth + _state.mapWidth) % _state.mapWidth;
			if (_state.mapHeight > 0)
				_state.player.y = (_state.player.y % _state.mapHeight + _state.mapHeight) % _state.mapHeight;
		}
}

void Behavior::onAbandonedReply(const std::string& command, const ServerMessage& msg) {
	// A discarded plan cannot undo a command already executed on the server.
	// Keep dead reckoning coherent, but never resume the discarded plan.
	if (msg.isOk()) {
		reconcileMovement(command);
		if (command == "incantation" && _pendingLevelUp) {
			if (_state.player.level < 8) ++_state.player.level;
			_pendingLevelUp = false;
		}
	}
	if (msg.isOk() && (command == "avance" || command == "gauche" || command == "droite") &&
		!_isLeader && (_aiState == AIState::MovingToRally || _aiState == AIState::Rallying) &&
		(command == "avance" || _broadcastDirection != 0)) {
		_broadcastDirection = -1;
		_hereSent = false;
		_waitingForBroadcast = true;
		_isRallying = false;
		_aiState = AIState::MovingToRally;
	}
	clearNavPlan();
	setVisionStale();
	setInventoryStale();
}

void Behavior::onDisplacement(int sourceDirection) {
	if (sourceDirection < 1 || sourceDirection > 7 || sourceDirection % 2 == 0) return;

	// K names the side the push came FROM. Move one tile in the opposite
	// direction without rotating the victim. Wire order includes prior turns.
	int pushFacing = (static_cast<int>(_state.player.orientation) +
		(13 - sourceDirection) / 2) % 4;
	if (_state.mapWidth > 0 && _state.mapHeight > 0) {
		static constexpr int dx[] = {0, 1, 0, -1};
		static constexpr int dy[] = {-1, 0, 1, 0};
		_state.player.x = (_state.player.x + dx[pushFacing] + _state.mapWidth) % _state.mapWidth;
		_state.player.y = (_state.player.y + dy[pushFacing] + _state.mapHeight) % _state.mapHeight;
	}

	// Do not run obsolete failure callbacks here: some change the FSM or send
	// DONE. Already-sent commands still execute; their replies must drain FIFO.
	std::erase_if(_deferred, [](const auto& q) { return q.first != "fork" && q.first != "connect_nbr"; });
	_sender.abandonSpatialCommands();
	_commandInFlight = false;
	AIState previous = _aiState;
	if (_pendingLevelUp && !_sender.awaitingIncantation()) {
		if (_state.player.level < 8) ++_state.player.level;
		_pendingLevelUp = false;
	}
	disbandRally(false);
	_stonesPlaced = false;
	_incantationReady = false;
	_readyForIncantation = false;
	_readyForIncantationTime = 0;
	_shouldStopMoving = false;
	_state.vision.clear();
	setVisionStale();
	setInventoryStale();

	// Fork/hatch callbacks do not depend on the old tile. Keep their bookkeeping.
	if (previous == AIState::Forking || previous == AIState::WaitingForHatch)
		_aiState = previous;
	else
		_aiState = (_state.player.food() < FOOD_SAFE) ? AIState::CollectFood : AIState::CollectStones;
}

void Behavior::disbandRally(bool wasLeader) {
	_stonesReady				= false;
	_claimSent					= false;
	_hereSent					= false;
	_isLeader					= false;
	_isMovingToRally			= false;
	_isRallying					= false;
	_peerConfirmedCount			= 0;
	_broadcastDirection			= -1;
	_waitingForBroadcast		= false;
	_rallyLevel					= 0;
	_rallyBroadcastCount		= 0;
	_lastMovingToRallyVisionMs	= 0;
	_movingToRallyTimeoutMs		= 0;
	_claimJitterEndMs			= 0;
	_leadingTimeoutMs			= 0;
	_rallyingTimeoutMs			= 0;
	clearNavPlan();
	{
		auto& tr = g_rallyTrackers[this];
		tr.followedLeaderNonce = 0;
		tr.lastLeaderBeaconMs = 0;
		tr.lastHereSentMs = 0;
		tr.passiveIncantUntilMs = 0;
		tr.prepShared = false;
		tr.confirmedPeers.clear();
	}

	_leaderNonce = 0;
	if (wasLeader) {
		int levelAtDisband = _state.player.level;
		_ignoreDone = false;
		_commandInFlight = true;
		submitCommand(std::string("broadcast ") + "DONE:" + _teamName + ":" + std::to_string(levelAtDisband), [this](const ServerMessage&) {
			_commandInFlight = false;
		});

		Logger::info("Client with level " + std::to_string(_state.player.level) + " disbanded as LEADER");
	} else {
		_broadcastDirection = -1;
		setVisionStale();

		Logger::info("Client with level " + std::to_string(_state.player.level) + " disbanded as FOLLOWER");
	}
}

void Behavior::submitCommand(const std::string& line, std::function<void(const ServerMessage&)> cb) {
	auto result = _sender.submit(line, cb);
	if (result.code == ErrorCode::WouldBlock) {
		// One FSM barrier normally suffices; reserve bounded asynchronous headroom.
		if (_deferred.size() == 16) { _sender.invalidate(); return; }
		_deferred.push_back({line, std::move(cb)});
	} else if (!result.ok()) {
		_sender.invalidate();
	}
}

void Behavior::executeNavCmd(NavCmd first) {
	_navPlan.push_front(first);
	_navBatchActive = true;
	_commandInFlight = true;
	while (!_navPlan.empty() && _sender.queuedCount() < 32 && !_sender.hasFailed()) {
		NavCmd cmd = _navPlan.front();
		std::string line = cmd == NavCmd::Forward ? "avance" : cmd == NavCmd::TurnLeft ? "gauche" : "droite";
		auto result = _sender.submit(line, [this, line](const ServerMessage& msg) {
			_commandInFlight = false;
			if (msg.isOk()) {
				reconcileMovement(line);
				setVisionStale();
			} else {
				_sender.abandonSpatialCommands();
				clearNavPlan();
				setVisionStale();
				setInventoryStale();
			}
		});
		if (!result.ok()) break; // Unaccepted work stays in the plan.
		_navPlan.pop_front();
	}
}

void Behavior::tick(int64_t nowMs) {
	_lastTickMs = nowMs;
	while (!_deferred.empty()) {
		auto& entry = _deferred.front();
		auto result = _sender.submit(entry.first, entry.second);
		if (result.code == ErrorCode::WouldBlock) break;
		_deferred.pop_front();
		if (!result.ok()) { _sender.invalidate(); return; }
	}
	if (_navBatchActive) {
		if (!_navPlan.empty() && _sender.queuedCount() < 32) {
			auto next = _navPlan.front(); _navPlan.pop_front();
			executeNavCmd(next);
		}
		if (_sender.idle() && _navPlan.empty()) {
			_navBatchActive = false;
			_commandInFlight = false;
		}
	}
	if (!_pendingLevelUp && nowMs < g_rallyTrackers[this].passiveIncantUntilMs) {
		return; // Stay completely still on tile while ritual completes
	}
	if (hasCommandInFlight() || !_sender.idle() || !_deferred.empty()) return;

	if (nowMs - _lastInventoryRefreshMs > 1500) {
		_lastInventoryRefreshMs = nowMs;
		if (!isInventoryStale() && !hasCommandInFlight()) {
			refreshInventory();
			return;
		}
	}

	if (_aiState == AIState::MovingToRally) {
		if (isVisionStale() && nowMs - _lastMovingToRallyVisionMs > 2500) {
			_lastMovingToRallyVisionMs = nowMs;
			refreshVision();
			return;
		}
	} else {
		if (isVisionStale()) { refreshVision(); return; }
	}

	if (isInventoryStale()) { refreshInventory(); return; }

	// Poll connect_nbr opportunistically every 600ms so hatched eggs are claimed before starving
	if (_forkInProgress && !_connectNbrInFlight && _sender.pendingCount() == 0 &&
		nowMs - _lastHatchPollMs >= 2000 &&
		_aiState != AIState::Incantating && _aiState != AIState::Rallying && _aiState != AIState::CollectFood) {
		tickWaitingForHatch(nowMs);
		return;
	}

	if (_pendingLevelUp && _aiState != AIState::Incantating && !_sender.awaitingIncantation()) {
		_pendingLevelUp = false;
		g_rallyTrackers[this].passiveIncantUntilMs = 0;
		if (_state.player.level < 8) _state.player.level++;
		Logger::info("Behavior: passive level_up — now level " + std::to_string(_state.player.level));
		disbandRally(false);
		_stonesPlaced = false;
		_incantationReady = false;
		_aiState = (_state.player.level >= 8) ? AIState::Idle : AIState::CollectStones;
		setInventoryStale();
		setVisionStale();
		return;
	}

	{
		auto& tr = g_rallyTrackers[this];
		if (nowMs > 0 && !_forkInProgress && _state.player.food() >= FOOD_CRITICAL && (_aiState == AIState::CollectFood || _aiState == AIState::CollectStones) &&
			(tr.lastPingSentMs < 0 || nowMs - tr.lastPingSentMs > 4500) &&
			!hasCommandInFlight() && _sender.pendingCount() == 0) {
			tr.lastPingSentMs = nowMs;
			_commandInFlight = true;
			submitCommand(
				std::string("broadcast ") + "PING:" + _teamName + ":" +
				std::to_string(tr.selfId) + ":" + std::to_string(_state.player.level),
				[this](const ServerMessage&) { _commandInFlight = false; });
			return;
		}
	}

	switch (_aiState) {
		case AIState::CollectFood:      tickCollectFood();				break;
		case AIState::CollectStones:    tickCollectStones();			break;
		case AIState::Incantating:      tickIncantating();				break;
		case AIState::ClaimingLeader:   tickClaimingLeader();			break;
		case AIState::Leading:          tickLeading(nowMs);				break;
		case AIState::MovingToRally:    tickMovingToRally(nowMs);		break;
		case AIState::Rallying:         tickRallying(nowMs);			break;
		case AIState::Forking:			tickForking();					break;
		case AIState::WaitingForHatch:	tickWaitingForHatch(nowMs);		break;
		case AIState::Idle:             tickIdle();						break;
	}
}

void Behavior::refreshVision() {
	if (_commandInFlight) return; 

	_commandInFlight = true;
	submitCommand("voir", [this](const ServerMessage& msg) {
		_commandInFlight = false;
		if (msg.vision.has_value()) {
			_state.vision = msg.vision.value();
			_staleVision = false;

			Logger::info("Refreshed vision in state [" + std::to_string(static_cast<int>(_aiState)) + "] at x=" + std::to_string(_state.player.x) + ", y=" + std::to_string(_state.player.y) + ": " + msg.raw);

			if (!_navPlan.empty() && !_navTarget.empty() &&
				!_state.visionHasItem(_navTarget)) {
				Logger::debug("Behavior: target '" + _navTarget +
					"' no longer visible, clearing nav plan");
				clearNavPlan();
			}
		} else if (msg.isKo()) {
			Logger::warn("Voir failed");
		}
	});
}

void Behavior::refreshInventory() {
	if (_commandInFlight) return;

	_commandInFlight = true;
	submitCommand("inventaire", [this](const ServerMessage& msg) {
		_commandInFlight = false;
		if (msg.inventory.has_value()) {
			Logger::info("Refreshed inventory in state [" + std::to_string(static_cast<int>(_aiState)) + "] at x=" + std::to_string(_state.player.x) + ", y=" + std::to_string(_state.player.y) + ": " + msg.raw);
			_state.player.inventory = msg.inventory.value();
			_staleInventory = false;
		} else if (msg.isKo()) {
			Logger::warn("Inventaire failed");
		}
	});
}

void Behavior::tickCollectFood() {
	if (_state.player.food() <= 1) {
		if (isVisionStale()) {
			refreshVision();
			return;
		}
		
		if (_state.countItemOnCurrentTile("nourriture") > 0) {
			clearNavPlan();
			_commandInFlight = true;
			submitCommand("prend nourriture", [this](const ServerMessage& msg) {
				_commandInFlight = false;
				if (msg.isOk()) {
					_state.player.inventory.nourriture++;
					setInventoryStale();
					Logger::info("Emergency food pickup successful! Food now: " + 
								std::to_string(_state.player.food()));
				} else {
					Logger::error("Emergency food pickup FAILED!");
				}
				setVisionStale();
			});
			return;
		}
		
		if (_state.visionHasItem("nourriture")) {
			auto tile = _state.nearestTileWithItem("nourriture");
			if (tile.has_value()) {
				if (_navPlan.empty()) {
					auto plan = Navigator::planPath(_state.player.orientation, tile->localX, tile->localY);
					_navPlan.assign(plan.begin(), plan.end());
				}
				if (!_navPlan.empty()) {
					NavCmd next = _navPlan.front(); _navPlan.pop_front();
					executeNavCmd(next);
				}
				return;
			}
		}

		Logger::error("CRITICAL: Food = " + std::to_string(_state.player.food()) +
					" but no food visible! Moving randomly!");
		if (_navPlan.empty()) {
			auto plan = Navigator::explorationStep(_explorationStep);
			_navPlan.assign(plan.begin(), plan.end());
		}
		if (!_navPlan.empty()) {
			NavCmd next = _navPlan.front(); _navPlan.pop_front();
			executeNavCmd(next);
		}
		return;
	}
	
	int foodTarget = (_stonesReady) ? foodRallyForLevel(_state.player.level) : std::max(FOOD_SAFE, foodSafeForLevel(_state.player.level));
	if (_state.player.inventory.nourriture >= foodTarget) {
		_stonesReady = false;
		clearNavPlan();
		if (_forkInProgress) {
			_aiState = AIState::WaitingForHatch;
			tickWaitingForHatch(_lastTickMs);
			return;
		}
		_aiState = AIState::CollectStones;
		return;
	}

	if (_state.countItemOnCurrentTile("nourriture")) {
		Logger::info("Found food on current tile! Picking up. Food in inventory: " + 
				std::to_string(_state.player.inventory.nourriture));
		clearNavPlan();
		_commandInFlight = true;
		submitCommand("prend nourriture", [this](const ServerMessage& msg) {
			_commandInFlight = false;
			if (msg.isOk()) {
				_state.player.inventory.nourriture++;
				setInventoryStale();
			}
			setVisionStale();
		});
		return;
	} else {
		if (!_state.vision.empty()) {
			std::string items;
			for (const auto& item : _state.vision[0].items) {
				items += item + " ";
			}
			Logger::info("Current tile has: " + items + " Food count: " + 
						std::to_string(_state.countItemOnCurrentTile("nourriture")));
		}
	}

	if (_state.visionHasItem("nourriture")) {
		if (_navPlan.empty() || _navTarget != "nourriture") {
			clearNavPlan();
			auto tile = _state.nearestTileWithItem("nourriture");
			if (!tile.has_value()) {
				setVisionStale();
				return;
			}
			auto& t = tile.value();
			auto plan = Navigator::planPath(_state.player.orientation, t.localX, t.localY);
			_navPlan.assign(plan.begin(), plan.end());
			_navTarget = "nourriture";
		}
		if (!_navPlan.empty()) {
			NavCmd next = _navPlan.front(); _navPlan.pop_front();
			executeNavCmd(next);
		}
		return;
	}

	if (_navPlan.empty()) {
		auto plan = Navigator::explorationStep(_explorationStep);
		_navPlan.assign(plan.begin(), plan.end());
		_navTarget.clear();
	}
	if (!_navPlan.empty()) {
		NavCmd next = _navPlan.front(); _navPlan.pop_front();
		executeNavCmd(next);
	}
}

void Behavior::tickCollectStones() {
	if (_state.player.food() < FOOD_CRITICAL) {
		_aiState = AIState::CollectFood;
		clearNavPlan();
		return;
	}

	if (shouldFork()) {
		Logger::info("FORKING");
		_aiState = AIState::Forking;
		clearNavPlan();
		return;
	} else
		Logger::info("FORKING attempt FAILED");

	computeMissingStones();

	bool coopReady = false;
	if (!_easyMode && _state.player.level >= 4 && _state.player.level <= 7 && !_stonesNeeded.empty()) {
		const auto& r = levelReq(_state.player.level).stones;
		const Inventory& inv = _state.player.inventory;
		int needTotal = r.linemate + r.deraumere + r.sibur + r.mendiane + r.phiras + r.thystame;
		int have = std::min(r.linemate, inv.linemate) + std::min(r.deraumere, inv.deraumere) +
		           std::min(r.sibur, inv.sibur) + std::min(r.mendiane, inv.mendiane) +
		           std::min(r.phiras, inv.phiras) + std::min(r.thystame, inv.thystame);
		if (_state.player.level == 7) {
			if ((inv.thystame >= 1 && have >= 5) || have >= 7) coopReady = true;
		} else if (have >= std::max(3, needTotal - 2)) {
			coopReady = true;
		}
	}

	if (_stonesNeeded.empty() || coopReady) {
		const LevelReq& req = levelReq(_state.player.level);
		if (!_easyMode && req.players > 1) {
			auto& tr = g_rallyTrackers[this];
			int totalPeers = tr.countActivePeers(_lastTickMs);
			int sameOrHigher = tr.countPeersEligibleForWave(_lastTickMs, _state.player.level);
			bool needsBootstrapFork = _state.forkEnabled && !_forkInProgress && !_forkSent &&
				_state.player.level >= 2 && _state.player.level <= 7 && totalPeers < 9 &&
				(tr.forceForkNext || (tr.childrenSpawned < 3 && sameOrHigher < req.players - 1 && totalPeers < 8));
			if (needsBootstrapFork) {
				if (_state.player.food() < 15) {
					_stonesReady = true;
					_aiState = AIState::CollectFood;
					return;
				}
				tr.forceForkNext = false;
				_aiState = AIState::Forking;
				clearNavPlan();
				return;
			}
			if (_state.player.food() < foodRallyForLevel(_state.player.level)) {
				Logger::info("Behavior: stones ready but food too low (" +
					std::to_string(_state.player.food()) +
					"), collecting food before rally");
				_stonesReady = true;
				_aiState = AIState::CollectFood;
				return;
			}
			Logger::info("Behavior: all stones ready for level " +
				std::to_string(_state.player.level) +
				" (needs " + std::to_string(req.players) +
				" players) — claiming leadership");
			_aiState = AIState::ClaimingLeader;
			clearNavPlan();
		} else {
			if (_state.player.level == 1) {
				if (_state.countItemOnCurrentTile("linemate") >= req.stones.linemate) {
					_aiState = AIState::Incantating;
				} else {
					Logger::info("Level 1: need to find linemate on ground");
					_aiState = AIState::CollectStones;
				}
			} else {
				_aiState = AIState::Incantating;
			}
			_incantationReady = false;
			clearNavPlan();
		}
		return;
	}

	for (const auto& stone : _stonesNeeded) {
		if (_state.countItemOnCurrentTile(stone)) {
			clearNavPlan();
			_commandInFlight = true;
			submitCommand("prend " + stone, [this](const ServerMessage& msg) {
				_commandInFlight = false;
				if (msg.isOk()) setInventoryStale();
				setVisionStale();
			});
			return;
		}
	}

	if (_state.player.food() < foodSafeForLevel(_state.player.level) && _state.countItemOnCurrentTile("nourriture")) {
		_commandInFlight = true;
		submitCommand("prend nourriture", [this](const ServerMessage& msg) {
			_commandInFlight = false;
			if (msg.isOk()) {
				_state.player.inventory.nourriture++;
				setInventoryStale();
			}
			setVisionStale();
		});
		return;
	}

	if (_state.player.food() < foodFollowForLevel(_state.player.level) && _state.visionHasItem("nourriture")) {
		clearNavPlan();
		auto tile = _state.nearestTileWithItem("nourriture");
		if (tile.has_value()) {
			auto plan = Navigator::planPath(_state.player.orientation, tile->localX, tile->localY);
			_navPlan.assign(plan.begin(), plan.end());
			_navTarget = "nourriture";
			if (!_navPlan.empty()) {
				NavCmd next = _navPlan.front(); _navPlan.pop_front();
				executeNavCmd(next);
			}
			return;
		}
	}

	std::string previousTarget = _navTarget;
	auto tile = getNearestTileWithNeededResource();

	if (tile.localX == std::numeric_limits<int>::max()) {
		if (_navPlan.empty()) {
			auto& tr = g_rallyTrackers[this];
			// Flock gently toward same-level teammates 65% of blind exploration steps so packs stay grouped!
			if (_state.player.level >= 3 && tr.lastSameLevelPingDir > 0 &&
				(_lastTickMs - tr.lastSameLevelPingMs) < 5500 && (_explorationStep++ % 3 != 0)) {
				auto plan = Navigator::planApproachDirection(tr.lastSameLevelPingDir, _state.player.orientation);
				tr.lastSameLevelPingDir = -1;
				_navPlan.assign(plan.begin(), plan.end());
			} else {
				auto plan = Navigator::explorationStep(_explorationStep);
				_navPlan.assign(plan.begin(), plan.end());
			}
			_navTarget.clear();
		}
	} else if (_navPlan.empty() || _navTarget != previousTarget) {
		auto plan = Navigator::planPath(_state.player.orientation, tile.localX, tile.localY);
		Logger::debug("Behavior: CollectStones: planned " + std::to_string(plan.size()) +
			" steps to " + _navTarget + " at (" +
			std::to_string(tile.localX) + "," + std::to_string(tile.localY) + ")");
		_navPlan.assign(plan.begin(), plan.end());
	}

	if (!_navPlan.empty()) {
		NavCmd next = _navPlan.front(); _navPlan.pop_front();
		executeNavCmd(next);
	}
}

void Behavior::tickIdle() {
	if (_forkInProgress) return;
	_aiState = AIState::CollectStones;
}

void Behavior::tickClaimingLeader() {
	if (_claimSent) return;

	if (_claimJitterEndMs == 0) {
		int jitterMs = (std::rand() % 8) * 100;
		_claimJitterEndMs = _lastTickMs + jitterMs;
		Logger::info("Behavior: ClaimingLeader — jitter " + std::to_string(jitterMs) + "ms");
		return;
	}
	if (_lastTickMs < _claimJitterEndMs)
		return;

	_claimJitterEndMs     = 0;
	_claimSent            = false;
	_isLeader             = true;
	_leaderNonce          = (std::rand() % 900000) + 100000;
	_rallyLevel           = _state.player.level;
	_peerConfirmedCount   = 0;
	g_rallyTrackers[this].confirmedPeers.clear();
	_lastRallyBroadcastMs = 0;
	_leadingTimeoutMs     = 0;
	_aiState              = AIState::Leading;
	Logger::info("Behavior: broadcast leader election won (nonce=" +
		std::to_string(_leaderNonce) + ") — entering Leading");
}

void Behavior::tickLeading(int64_t nowMs) {
	if (!_isLeader) {
		Logger::error("Behavior: tickLeading called but _isLeader is false — recovering");
		disbandRally(false);
		_aiState = AIState::CollectStones;
		return;
	}

	if (_leadingTimeoutMs == 0) {
		_leadingTimeoutMs     = nowMs;
		_lastRallyBroadcastMs = nowMs - 600;
		_rallyBroadcastCount  = 0;
		Logger::info("Behavior: Leading - level " + std::to_string(_state.player.level) + " for team " + _teamName);
	}

	if (nowMs - _leadingTimeoutMs >= rallyTimeoutForLevel(_state.player.level)) {
		Logger::warn("Behavior: Leading timed out — disbanding");
		disbandRally(true);
		_aiState = AIState::CollectStones;
		return;
	}

	if (_state.player.food() < FOOD_CRITICAL) {
		Logger::warn("Behavior: Leading - food critical, disbanding");
		disbandRally(true);
		_aiState = AIState::CollectFood;
		return;
	}

	if (nowMs - _lastRallyBroadcastMs >= 200) {
		_lastRallyBroadcastMs = nowMs;
		_rallyBroadcastCount++;
		_commandInFlight = true;
		
		Logger::info("Leader sending RALLY  for team " + _teamName + " and level " + std::to_string(_state.player.level) + " from position x=" +
					std::to_string(_state.player.x) + ", y=" + std::to_string(_state.player.y));

		submitCommand(std::string("broadcast ") + "RALLY:" + _teamName + ":" + std::to_string(_state.player.level) + ":" + std::to_string(_leaderNonce), [this](const ServerMessage&) {
			_commandInFlight = false;
		});
		return;
	}

	if (_rallyBroadcastCount < 3) {
		return;
	}

	if (_state.vision.empty()) {
		setVisionStale();
		return;
	}

	Logger::info("Behavior: Leading — initial broadcast burst done, entering Rallying");
	_isRallying = false;
	_aiState = AIState::Rallying;
}

void Behavior::tickIncantating() {
	if (_state.player.food() < FOOD_CRITICAL) {
		Logger::warn("Behavior: Incantating — food critical, aborting");
		disbandRally(_isLeader);
		_stonesPlaced = false;
		_incantationReady = false;
		_aiState = AIState::CollectFood;
		return;
	}

	if (!_incantationReady) {
		setVisionStale();
		_incantationReady = true;
		return;
	}

	const LevelReq& requirements = levelReq(_state.player.level);

	if (_state.player.level == 1) {
        auto& tile = _state.vision[0];
        if (tile.countItem("linemate") >= requirements.stones.linemate) {
            _commandInFlight = true;
            submitCommand("incantation", [this](const ServerMessage& msg) {
                if (msg.isInProgress()) return;
                _commandInFlight = false;
                if (_pendingLevelUp) {
                    _state.player.level++;
                    Logger::info("Level up! Now level " + std::to_string(_state.player.level));
                    _pendingLevelUp = false;
                    _aiState = AIState::CollectStones;
                } else {
                    Logger::warn("Incantation failed");
                    _aiState = AIState::CollectStones;
                }
                _incantationReady = false;
            });
            return;
        } else {
            Logger::info("Level 1: no linemate on tile, collecting...");
            _aiState = AIState::CollectStones;
            _incantationReady = false;
            return;
        }
    }

	if (!_stonesPlaced) {
		if (_easyMode) {
			auto& tile = _state.vision[0];
			if (tile.countItem("linemate") < 1) {
				_commandInFlight = true;
				submitCommand("pose linemate", [this](const ServerMessage& msg) {
					_commandInFlight = false;
					if (msg.isOk()) {
						_state.player.inventory.linemate--;
						setInventoryStale();
					}
					setVisionStale();
				});
				return;
			}
		} else {;
			auto& tile = _state.vision[0];

			#define TRY_POSE(stone_name) \
				if (requirements.stones.stone_name > 0 && \
					tile.countItem(#stone_name) < requirements.stones.stone_name && \
					_state.player.inventory.stone_name > 0) { \
					_commandInFlight = true; \
					submitCommand("pose " #stone_name, [this](const ServerMessage& msg) { \
						_commandInFlight = false; \
						if (msg.isOk()) { \
							_state.player.inventory.stone_name--; \
							if (!_state.vision.empty()) _state.vision[0].items.push_back(#stone_name); \
						} else { \
							Logger::warn("Behavior: pose " #stone_name " failed (ko), aborting Incantating"); \
							disbandRally(_isLeader); \
							_stonesPlaced = false; \
							_incantationReady = false; \
							_aiState = AIState::CollectStones; \
							setInventoryStale(); \
							setVisionStale(); \
						} \
					}); \
					return; \
				}

			TRY_POSE(linemate)
			TRY_POSE(deraumere)
			TRY_POSE(sibur)
			TRY_POSE(mendiane)
			TRY_POSE(phiras)
			TRY_POSE(thystame)
			#undef TRY_POSE
		}

		_stonesPlaced = true;
		setVisionStale();
		return;
	}

	if (_staleVision) return;

	auto& tile = _state.vision[0];
	bool stonesOk;
	if (_easyMode) {
		stonesOk = tile.countItem("linemate") >= 1;
	} else {
		auto req = levelReq(_state.player.level);
		stonesOk =
			tile.countItem("linemate")  >= req.stones.linemate  &&
			tile.countItem("deraumere") >= req.stones.deraumere &&
			tile.countItem("sibur")     >= req.stones.sibur     &&
			tile.countItem("mendiane")  >= req.stones.mendiane  &&
			tile.countItem("phiras")    >= req.stones.phiras    &&
			tile.countItem("thystame")  >= req.stones.thystame;
	}

	if (!stonesOk) {
		Logger::warn("Behavior: stones missing after placement, back to CollectStones");
		disbandRally(_isLeader);
		_stonesPlaced = false;
		_incantationReady = false;
		_aiState = AIState::CollectStones;
		return;
	}

	_commandInFlight = true;

	Logger::info("Client sending incantation for team " + _teamName + " at level " + std::to_string(_state.player.level));

	submitCommand("incantation", [this](const ServerMessage& msg) {
		if (msg.isInProgress()) return;

		_commandInFlight = false;
		_stonesPlaced = false;
		_incantationReady = false;

		if (_pendingLevelUp) {
			int oldLevel = _state.player.level;
			_state.player.level++;
			Logger::info("Level up! Now level " + std::to_string(_state.player.level) + " in team " + _teamName);
			_pendingLevelUp = false;

			disbandRally(_isLeader);

			(void)oldLevel;
			_aiState = (_state.player.level >= 8) ? AIState::Idle : AIState::CollectStones;
		} else {
			Logger::warn("Incantation failed (ko/timeout), restarting stone collection");

			disbandRally(_isLeader);
			_aiState = AIState::CollectStones;
		}
	});
}

void Behavior::tickMovingToRally(int64_t nowMs) {
	if (_broadcastDirection == 0) {
		clearNavPlan();
		_commandInFlight = false;
		_isMovingToRally = false;
		_aiState = AIState::Rallying;
		return;
	}
	
	if (_shouldStopMoving) {
        _shouldStopMoving = false;
        if (_broadcastDirection == 0) {
            clearNavPlan();
            _isMovingToRally = false;
            _aiState = AIState::Rallying;
            return;
        }
    }
	
    if (_movingToRallyTimeoutMs == 0) {
		_isMovingToRally = true;
		_movingToRallyTimeoutMs = nowMs;
		_navTarget.clear();
		clearNavPlan();
		return;
	}

    if (nowMs - _movingToRallyTimeoutMs >= rallyTimeoutForLevel(_state.player.level)) {
        Logger::warn("Behavior: MovingToRally timed out");
        disbandRally(false);
        _aiState = AIState::CollectStones;
        return;
    }
	

    if (_state.player.food() < FOOD_CRITICAL) {
        Logger::warn("Behavior: MovingToRally — food critical, disbanding");
        disbandRally(false);
        _aiState = AIState::CollectFood;
        return;
    }
	

	if (_state.player.food() < FOOD_SAFE && _state.countItemOnCurrentTile("nourriture")) {
		_commandInFlight = true;
		submitCommand("prend nourriture", [this](const ServerMessage& msg) {
			_commandInFlight = false;
			if (msg.isOk()) { _state.player.inventory.nourriture++; setInventoryStale(); }
			setVisionStale();
		});
		return;
	}

    if (_broadcastDirection == -1) {
        if (hasCommandInFlight() || _waitingForBroadcast) return;

		auto plan = Navigator::explorationStep(_explorationStep);
		_navPlan.assign(plan.begin(), plan.end());
		if (!_navPlan.empty()) {
			NavCmd next = _navPlan.front(); _navPlan.pop_front();
			executeNavCmd(next);
		}
        
        return;
    }

	if (_broadcastDirection == 0) {
		clearNavPlan();
		_isMovingToRally = false;
		_aiState = AIState::Rallying;
		return;
	}

	if (_navPlan.empty() && _broadcastDirection != -1 && _broadcastDirection != 0) {
		if (_waitingForBroadcast) {
			return;
		}
		auto plan = Navigator::planApproachDirection(_broadcastDirection, _state.player.orientation);
		_navPlan.assign(plan.begin(), plan.end());
		Logger::info("Built new approach plan with " + std::to_string(plan.size()) + " commands");
		_waitingForBroadcast = true;
	}
	
	if (!_navPlan.empty()) {
		NavCmd next = _navPlan.front();
		_navPlan.pop_front();
		executeNavCmd(next);
	}
}

void Behavior::tickRallying(int64_t nowMs) {
	if (!_isRallying) {
        _isRallying = true;
        _rallyingTimeoutMs = nowMs;
        setVisionStale();
        return;
    }

	if (_state.player.food() < FOOD_CRITICAL) {
		Logger::warn("Behavior: Rallying — food critical, disbanding");
		bool wasLeader = _isLeader;
		disbandRally(wasLeader);
		_aiState = AIState::CollectFood;
		return;
	}

	if (!_isLeader) {
		auto& tr = g_rallyTrackers[this];
		if (tr.lastLeaderBeaconMs > 0 && nowMs - tr.lastLeaderBeaconMs > 15000 &&
			nowMs >= tr.passiveIncantUntilMs) {
			Logger::warn("Behavior: Rallying — leader beacon silent for 15s, disbanding");
			disbandRally(false);
			_aiState = (_state.player.food() < foodSafeForLevel(_state.player.level))
				? AIState::CollectFood : AIState::CollectStones;
			return;
		}
	}



	if (_pendingLevelUp) {
		_pendingLevelUp = false;
		_state.player.level++;
		Logger::info("Behavior: Rallying level_up — now level " +
			std::to_string(_state.player.level));
		_deferred.clear();
		_sender.cancelAll();
		_commandInFlight = false;
		disbandRally(_isLeader);
		_stonesPlaced = false;
		_incantationReady = false;
		_aiState = (_state.player.level >= 8) ? AIState::Idle : AIState::CollectStones;
		setInventoryStale();
		setVisionStale();
		return;
	}

	bool lonelyLeaderTimeout = _isLeader && _peerConfirmedCount == 0 && (nowMs - _rallyingTimeoutMs >= 6000);
	if (lonelyLeaderTimeout || nowMs - _rallyingTimeoutMs >= rallyTimeoutForLevel(_state.player.level)) {
		Logger::warn("Behavior: Rallying timed out (peers=" + std::to_string(_peerConfirmedCount) + ")");
		bool hadZeroPeers = (_peerConfirmedCount == 0);
		bool wasLeader = _isLeader;
		disbandRally(wasLeader);
		bool understaffed = (_peerConfirmedCount < levelReq(_state.player.level).players - 1) &&
		                    (g_rallyTrackers[this].countActivePeers(nowMs) < 9);
		if (wasLeader && (hadZeroPeers || understaffed) && _state.forkEnabled &&
			_state.player.level >= 2 && _state.player.level <= 7 &&
			g_rallyTrackers[this].childrenSpawned < 3) {
			g_rallyTrackers[this].forceForkNext = true;
		}
		_aiState = (_state.player.food() < foodSafeForLevel(_state.player.level)) ? AIState::CollectFood : AIState::CollectStones;
		return;
	}

	if (!_incantationReady && _state.player.food() < foodRallyForLevel(_state.player.level) &&
		_state.countItemOnCurrentTile("nourriture") > 0) {
		_commandInFlight = true;
		submitCommand("prend nourriture", [this](const ServerMessage& msg) {
			_commandInFlight = false;
			if (msg.isOk()) {
				_state.player.inventory.nourriture++;
				setInventoryStale();
			}
			setVisionStale();
		});
		return;
	}

	if (!_isLeader) {
		if (_broadcastDirection != 0) {
			_isRallying = false;
			_isMovingToRally = false;
			clearNavPlan();
			_aiState = AIState::MovingToRally;
			return;
		}
		auto& tr = g_rallyTrackers[this];
		if ((!_hereSent || nowMs - tr.lastHereSentMs >= 800) && _sender.pendingCount() == 0 && !_commandInFlight) {
			_hereSent = true;
			tr.lastHereSentMs = nowMs;
			_commandInFlight = true;
			submitCommand(
				std::string("broadcast ") + "HERE:" + _teamName + ":" +
				std::to_string(_state.player.level) + ":" +
				std::to_string(tr.followedLeaderNonce) + ":" +
				std::to_string(tr.selfId),
				[this](const ServerMessage&) { _commandInFlight = false; });
		}
		return;
	}

	if (_state.vision.empty()) {
			setVisionStale();
			return;
		}

	const auto& req = levelReq(_state.player.level);
	if (_peerConfirmedCount >= req.players - 1) {
		// Anonymous HERE messages cannot prove distinct senders. Also require
		// enough physical players in refreshed vision before starting the grace.
		if (_state.playersOnCurrentTile() < req.players) {
			_incantationReady = false;
			setVisionStale();
			return;
		}
		if (!_incantationReady) {
			_incantationReady = true;
			_readyForIncantationTime = nowMs;
			Logger::info("All peers confirmed, waiting 500ms grace...");
		}
		if (nowMs - _readyForIncantationTime >= 500) {
			Logger::info("Grace period ended, broadcasting PREP lock & incantating");
			_commandInFlight = true;
			submitCommand(
				std::string("broadcast ") + "PREP:" + _teamName + ":" +
				std::to_string(_state.player.level) + ":" + std::to_string(_leaderNonce),
				[this](const ServerMessage&) { _commandInFlight = false; });
			_aiState = AIState::Incantating;
			_incantationReady = false;
			_stonesPlaced = false;
			_readyForIncantation = false;
			_isRallying = false;
			return;
		}
	} else {
		_incantationReady = false;
	}

	if (nowMs - _lastRallyBroadcastMs >= 200) {
		_lastRallyBroadcastMs = nowMs;
		_commandInFlight = true;

		Logger::info("Leader sending RALLY  for team " + _teamName + " and level " + std::to_string(_state.player.level) + " from position x=" +
					std::to_string(_state.player.x) + ", y=" + std::to_string(_state.player.y));

		submitCommand(std::string("broadcast ") + "RALLY:" + _teamName + ":" + std::to_string(_state.player.level) + ":" + std::to_string(_leaderNonce), [this](const ServerMessage&) {
			_commandInFlight = false;
		});
		return;
	}

	auto& tr = g_rallyTrackers[this];
	if (nowMs - tr.lastRallyVisionMs >= 1200) {
		tr.lastRallyVisionMs = nowMs;
		setVisionStale();
	}
}

void Behavior::tickForking() {
	if (_forkSent) return;

	_forkSent        = true;
	_commandInFlight = true;

	Logger::info("Behavior: sending fork at level " +
		std::to_string(_state.player.level) +
		" food=" + std::to_string(_state.player.food()));

	submitCommand("fork", [this](const ServerMessage& msg) {
		_commandInFlight = false;
		_forkSent        = false;

		if (msg.isOk()) {
			Logger::info("Behavior: fork OK - egg laid, entering WaitingForHatch");
			_lastForkMs       = _lastTickMs;
			_lastHatchPollMs  = _lastTickMs;
			g_rallyTrackers[this].lastForkCustomMs = _lastTickMs;
			_pendingEggCount++;
			_forkInProgress   = true;
			g_rallyTrackers[this].hatchPolls = 0;
			_aiState          = AIState::WaitingForHatch;
		} else {
			Logger::warn("Behavior: fork KO - back to CollectStones");
			_forkInProgress = false;
			_aiState        = AIState::CollectStones;
		}
	});
}

void Behavior::tickWaitingForHatch(int64_t nowMs) {
	if (!_forkInProgress || _connectNbrInFlight || _commandInFlight || _sender.pendingCount() != 0)
		return;

	if (_state.player.food() < FOOD_CRITICAL) {
		Logger::warn("Behavior: collecting food while the egg remains pending");
		_aiState = AIState::CollectFood;
		return;
	}

	// Polling cadence is an I/O budget, not an estimate of game-time progress.
	// Without a player clock/t query, a pause or slow hatch has no safe deadline.

	if (nowMs - _lastHatchPollMs < 2000)
		return;

	_lastHatchPollMs = nowMs;
	_connectNbrInFlight = true;
	_commandInFlight = true;

	submitCommand("connect_nbr", [this](const ServerMessage& msg) {
		_commandInFlight = false;
		_connectNbrInFlight = false;

		if (!msg.connectNbr.has_value() || *msg.connectNbr < 0) {
			Logger::warn("Behavior: connect_nbr response unavailable or malformed");
			return;
		}

		int slots = msg.connectNbr.value();
		_state.player.remainingSlots = slots;
		Logger::info("Behavior: connect_nbr = " + std::to_string(slots));

		// Slots are team-wide. A positive count permits an attempt; it does not
		// prove this particular egg hatched, reserve a slot, or confirm login.
		auto& tr = g_rallyTrackers[this];
		if (slots > 0 && tr.countActivePeers(_lastTickMs) < 9 && spawnChildClient()) {
			tr.childrenSpawned++;
			tr.hatchPolls = 0;
			_pendingEggCount = std::max(0, _pendingEggCount - 1);
			_forkInProgress = false;
			if (_aiState == AIState::WaitingForHatch)
				_aiState = AIState::CollectStones;
		} else if (++tr.hatchPolls >= 40) {
			Logger::warn("Behavior: hatch poll cap reached — clearing pending fork");
			tr.hatchPolls = 0;
			_pendingEggCount = std::max(0, _pendingEggCount - 1);
			_forkInProgress = false;
			if (_aiState == AIState::WaitingForHatch)
				_aiState = AIState::CollectStones;
		}
	});
}

void Behavior::onBroadcast(const ServerMessage& msg) {
	if (!msg.messageText.has_value()) return;
	const std::string& text = msg.messageText.value();
	int direction = msg.broadcastDirection.value_or(-1);

	if (text.empty() || direction < 0 || direction > 8) return;

	Logger::debug("Behavior::onBroadcast: dir=" + std::to_string(direction) +
		" msg='" + text + "'");

	if (text.rfind("RALLY:", 0) == 0) {
		std::string rest = text.substr(6);
		size_t colonPos = rest.find(':');
		if (colonPos == std::string::npos) return;

		std::string team = rest.substr(0, colonPos);
		std::string afterTeam = rest.substr(colonPos + 1);
		size_t nonceColon = afterTeam.find(':');
		std::string levelStr = (nonceColon == std::string::npos) ? afterTeam : afterTeam.substr(0, nonceColon);
		int otherNonce = 0;
		if (nonceColon != std::string::npos) {
			auto parsedNonce = parseInt(afterTeam.substr(nonceColon + 1), 0);
			if (!parsedNonce) return;
			otherNonce = *parsedNonce;
		}
		std::optional<int> parsedLevel = parseInt(levelStr, 1, 8);
		if (!parsedLevel) {
			Logger::debug("Behavior: ignoring malformed broadcast (bad level): " + text);
			return;
		}
		int level = *parsedLevel;

		if (team != _teamName) return;
		if (level != _state.player.level) return;

		if (_isLeader) {
			if (otherNonce > _leaderNonce && _aiState != AIState::Incantating) {
				Logger::info("Behavior: yielding leadership to higher nonce " + std::to_string(otherNonce));
				_isLeader = false;
				_leaderNonce = 0;
				_peerConfirmedCount = 0;
				_leadingTimeoutMs = 0;
				_hereSent = false;
				auto& tr = g_rallyTrackers[this];
				tr.confirmedPeers.clear();
				tr.followedLeaderNonce = otherNonce;
				tr.lastLeaderBeaconMs = _lastTickMs;
				tr.lastHereSentMs = 0;
				_isRallying = false;
				_isMovingToRally = false;
				_aiState = (direction == 0) ? AIState::Rallying : AIState::MovingToRally;
			} else {
				return;
			}
		}

		{
			auto& tr = g_rallyTrackers[this];
			if (_lastTickMs < tr.passiveIncantUntilMs) {
				return; // Locked in active incantation on current tile
			}
			if (otherNonce != 0 && tr.followedLeaderNonce != 0 && otherNonce != tr.followedLeaderNonce) {
				bool leaderStillFresh = (tr.lastLeaderBeaconMs > 0 && (_lastTickMs - tr.lastLeaderBeaconMs) <= 6000);
				if (_aiState == AIState::Rallying && _broadcastDirection == 0 && direction != 0 && leaderStillFresh) {
					return; // Stay on active leader's tile while leader places stones, but release if leader went silent!
				}
				if (otherNonce < tr.followedLeaderNonce && leaderStillFresh &&
					(_aiState == AIState::MovingToRally || _aiState == AIState::Rallying)) {
					return;
				}
				_hereSent = false;
				tr.lastHereSentMs = 0;
			}
			if (otherNonce != 0) {
				tr.followedLeaderNonce = otherNonce;
				tr.lastLeaderBeaconMs = _lastTickMs;
			}
		}

		int previousDirection = _broadcastDirection;
		
		if (direction == 0) {
			Logger::info("Behavior: ON LEADER'S TILE! (direction 0 from server) -> team " +
							team + " level " + std::to_string(level));
			_deferred.clear();
			_sender.abandonSpatialCommands();
			_commandInFlight = false;
			clearNavPlan();
			if (_broadcastDirection != 0) _hereSent = false;
			_broadcastDirection = direction;
			_isMovingToRally = false;
			_isRallying = false;
			_aiState = AIState::Rallying;
			
			// HERE is sent from tickRallying only after old replies have drained.
			// An already-sent avance may still move us away from this tile.
			return;
		}
		
		_hereSent = false;
		_broadcastDirection = direction;
    	_broadcastReceivedFacing = _state.player.orientation;
		_waitingForBroadcast = false;

		if (_aiState == AIState::MovingToRally && direction != previousDirection) {
			bool planStartsWithForward = !_navPlan.empty() &&
				_navPlan.front() == NavCmd::Forward;
			if (!planStartsWithForward) {
				clearNavPlan();
			}
		}

		if (_aiState == AIState::Incantating) {
			return;
		}

		if (_aiState == AIState::CollectFood && _state.player.food() < FOOD_CRITICAL * 2) {
			return;
		}

		if (_aiState == AIState::CollectFood || _aiState == AIState::CollectStones) {
			if (_state.player.food() >= foodFollowForLevel(_state.player.level)) {
				Logger::info("Responding to rally because enough food:" + std::to_string(_state.player.food())
								+ " - team " + team + " level " + std::to_string(level));
				_stonesReady = false;
				_deferred.clear();
				_sender.abandonSpatialCommands();
				_commandInFlight = false;
				clearNavPlan();
				
				Logger::info("Going to MovingToRally state for team " + team + " at level " + std::to_string(_state.player.level) + " from position x=" + std::to_string(_state.player.x) +
							", y=" + std::to_string(_state.player.y) + " and orientation [" + 
							std::to_string(static_cast<int>(_state.player.orientation)) + "]");
				_isMovingToRally = false;
				_aiState = AIState::MovingToRally;
			} else {
				Logger::info("Received rally call when in state [" +
							std::to_string(static_cast<int>(_aiState)) +
							"] but NOT ENOUGH FOOD:" + std::to_string(_state.player.food()));
				if (_aiState == AIState::CollectStones) {
					_aiState = AIState::CollectFood;
					clearNavPlan();
				}
			}
			return;
		}

		if (_aiState == AIState::ClaimingLeader) {
			_claimJitterEndMs = 0;
			_isMovingToRally = false;
			_aiState = AIState::MovingToRally;
			return;
		}

		if (_aiState != AIState::MovingToRally && _aiState != AIState::Rallying) {
			Logger::info("Behavior: RALLY dir=" + std::to_string(direction) +
						" → MovingToRally");
			_isMovingToRally = false;
			_isRallying = false;
			_aiState = AIState::MovingToRally;
		}
		
		return;
	}

	if (text.rfind("PING:", 0) == 0) {
		std::string rest = text.substr(5);
		size_t c1 = rest.find(':');
		if (c1 == std::string::npos) return;
		std::string team = rest.substr(0, c1);
		if (team != _teamName) return;
		std::string afterTeam = rest.substr(c1 + 1);
		size_t c2 = afterTeam.find(':');
		std::string idStr = (c2 == std::string::npos) ? afterTeam : afterTeam.substr(0, c2);
		int peerLvl = 1;
		if (c2 != std::string::npos) {
			if (auto pl = parseInt(afterTeam.substr(c2 + 1), 1, 8)) peerLvl = *pl;
		}
		if (auto pid = parseInt(idStr, 0)) {
			auto& tr = g_rallyTrackers[this];
			if (*pid != 0 && *pid != tr.selfId) {
				tr.activeTeamPeers[*pid] = { _lastTickMs, peerLvl };
				if (peerLvl == _state.player.level && direction > 0) {
					tr.lastSameLevelPingDir = direction;
					tr.lastSameLevelPingMs = _lastTickMs;
				}
			}
		}
		return;
	}

	if (text.rfind("HERE:", 0) == 0) {
		// Record teammate census + level from HERE: for everyone BEFORE filtering to tile leader!
		{
			std::string r0 = text.substr(5);
			size_t p1 = r0.find(':');
			if (p1 != std::string::npos && r0.substr(0, p1) == _teamName) {
				std::string afterT = r0.substr(p1 + 1);
				size_t p2 = afterT.find(':');
				int hLvl = 1;
				if (auto pl = parseInt((p2 == std::string::npos) ? afterT : afterT.substr(0, p2), 1, 8)) hLvl = *pl;
				size_t lastCol = r0.rfind(':');
				if (lastCol != std::string::npos && lastCol > p1) {
					if (auto sid = parseInt(r0.substr(lastCol + 1), 0)) {
						auto& tr = g_rallyTrackers[this];
						if (*sid != 0 && *sid != tr.selfId) tr.activeTeamPeers[*sid] = { _lastTickMs, hLvl };
					}
				}
			}
		}
		if (direction != 0 || !_isLeader || _aiState == AIState::Incantating) return;

		std::string rest = text.substr(5);
		size_t c1 = rest.find(':');
		if (c1 == std::string::npos) return;
		std::string team = rest.substr(0, c1);

		std::string afterTeam = rest.substr(c1 + 1);
		size_t c2 = afterTeam.find(':');
		std::string levelStr = (c2 == std::string::npos) ? afterTeam : afterTeam.substr(0, c2);
		std::optional<int> parsedLevel = parseInt(levelStr, 1, 8);
		if (!parsedLevel) return;
		int level = *parsedLevel;

		int targetNonce = 0;
		int senderId = 0;
		if (c2 != std::string::npos) {
			std::string afterLevel = afterTeam.substr(c2 + 1);
			size_t c3 = afterLevel.find(':');
			std::string nonceStr = (c3 == std::string::npos) ? afterLevel : afterLevel.substr(0, c3);
			if (auto pn = parseInt(nonceStr, 0)) targetNonce = *pn;
			if (c3 != std::string::npos) {
				if (auto ps = parseInt(afterLevel.substr(c3 + 1), 0)) senderId = *ps;
			}
		}

		if (team == _teamName && senderId != 0 && senderId != g_rallyTrackers[this].selfId) {
			g_rallyTrackers[this].activeTeamPeers[senderId] = { _lastTickMs, level };
		}
		if (team != _teamName || level != _state.player.level) return;
		if (targetNonce != 0 && _leaderNonce != 0 && targetNonce != _leaderNonce) return;

		auto& tr = g_rallyTrackers[this];
		if (senderId != 0) {
			if (!tr.confirmedPeers.insert(senderId).second) return; // already counted this peer
			_peerConfirmedCount = static_cast<int>(tr.confirmedPeers.size());
		} else {
			_peerConfirmedCount++;
		}

		const auto& req = levelReq(_state.player.level);
		int needed = req.players - 1;

		Logger::info("Behavior: peer HERE (total=" + std::to_string(_peerConfirmedCount) + "/" +
						std::to_string(needed) + ") - team " + team + " level " + std::to_string(level));

		if (_peerConfirmedCount >= needed && _aiState == AIState::Leading) {
			Logger::info("Behavior: all peers confirmed → Rallying");
			_aiState = AIState::Rallying;
			_isRallying = false;
		}
		return;
	}

	if (text.rfind("PREP:", 0) == 0) {
		if (_isLeader || direction != 0) return;
		std::string rest = text.substr(5);
		size_t c1 = rest.find(':');
		if (c1 == std::string::npos) return;
		std::string team = rest.substr(0, c1);
		std::string afterTeam = rest.substr(c1 + 1);
		size_t c2 = afterTeam.find(':');
		std::string lvlStr = (c2 == std::string::npos) ? afterTeam : afterTeam.substr(0, c2);
		auto pl = parseInt(lvlStr, 1, 8);
		if (!pl || team != _teamName || *pl != _state.player.level) return;

		auto& tr = g_rallyTrackers[this];
		tr.lastLeaderBeaconMs = _lastTickMs;
		tr.passiveIncantUntilMs = _lastTickMs + 5500;
		clearNavPlan();

		// Contribute needed stones from follower's pocket onto the ritual tile (crucial for L7->8!)
		if (!tr.prepShared && _state.player.level >= 4) {
			tr.prepShared = true;
			const auto& req = levelReq(_state.player.level);
			#define SHARE_STONE(sname, cap) \
				if (req.stones.sname > 0 && _state.player.inventory.sname > 0) { \
					int nDrop = std::min(cap, _state.player.inventory.sname); \
					for (int k = 0; k < nDrop; ++k) { \
						submitCommand("pose " #sname, [this](const ServerMessage& m) { \
							if (m.isOk()) { _state.player.inventory.sname--; } \
						}); \
					} \
				}
			SHARE_STONE(thystame, 1)
			SHARE_STONE(phiras, 1)
			SHARE_STONE(mendiane, 1)
			SHARE_STONE(sibur, 1)
			SHARE_STONE(deraumere, 1)
			SHARE_STONE(linemate, 1)
			#undef SHARE_STONE
		}
		return;
	}

	if (text.rfind("DONE:", 0) == 0) {
		if (_isLeader) return;
		
		std::string rest = text.substr(5);
		size_t colonPos = rest.find(':');
		if (colonPos == std::string::npos) return;

		std::string team = rest.substr(0, colonPos);
		std::optional<int> parsedLevel = parseInt(rest.substr(colonPos + 1), 1, 8);
		if (!parsedLevel) {
			Logger::debug("Behavior: ignoring malformed broadcast (bad level): " + text);
			return;
		}
		int level = *parsedLevel;

		if (team != _teamName) return;
		if (level != _state.player.level) return;

		_deferred.clear();
		_sender.abandonSpatialCommands();
		_commandInFlight = false;

		if (_aiState == AIState::MovingToRally || _aiState == AIState::Rallying
			|| _broadcastDirection != -1 || _hereSent) {
			disbandRally(false);
			if (_aiState != AIState::CollectFood && _aiState != AIState::Incantating)
				_aiState = AIState::CollectStones;
		}
		return;
	}
}

void Behavior::computeMissingStones() {
	if (_state.vision.empty()) return;

	_stonesNeeded.clear();

	if (_state.player.level == 1) {
		if (_state.countItemOnCurrentTile("linemate") < 1) {
			_stonesNeeded.push_back("linemate");
		}
		return;
	}

	if (_easyMode) {
		if (_state.player.inventory.linemate < 1)
			_stonesNeeded.push_back("linemate");
		return;
	}

	const LevelReq& req = levelReq(_state.player.level);
	Inventory& inv = _state.player.inventory;

	for (const auto& stone : STONE_PRIORITY) {
		if      (stone == "linemate"  && req.stones.linemate  > inv.linemate)  _stonesNeeded.push_back(stone);
		else if (stone == "deraumere" && req.stones.deraumere > inv.deraumere) _stonesNeeded.push_back(stone);
		else if (stone == "sibur"     && req.stones.sibur     > inv.sibur)     _stonesNeeded.push_back(stone);
		else if (stone == "mendiane"  && req.stones.mendiane  > inv.mendiane)  _stonesNeeded.push_back(stone);
		else if (stone == "phiras"    && req.stones.phiras    > inv.phiras)    _stonesNeeded.push_back(stone);
		else if (stone == "thystame"  && req.stones.thystame  > inv.thystame)  _stonesNeeded.push_back(stone);
	}
}

VisionTile Behavior::getNearestTileWithNeededResource() {
	VisionTile nearest;
	nearest.localX = std::numeric_limits<int>::max();
	nearest.localY = std::numeric_limits<int>::max();

	for (const auto& stone : _stonesNeeded) {
		auto tile = _state.nearestTileWithItem(stone);
		if (tile.has_value()) {
			nearest = tile.value();
			_navTarget = stone;
			return nearest;
		}
	}

	return nearest;
}

bool Behavior::shouldFork() const {
	if (_state.player.level < 2)						return false;
	if (_state.player.level >= 8)						return false;
	auto& tr = g_rallyTrackers[this];
	if (tr.lastPingSentMs < 0 || (_lastTickMs - tr.lastPingSentMs < 1500 && tr.activeTeamPeers.empty())) return false;
	int totalPeers = tr.countActivePeers(_lastTickMs);
	// Hard ceiling: 9 active teammates + self = 10 total players per team (enough for a 2nd wave to catch up to L6!)
	if (totalPeers >= 9)								return false;
	int sameOrHigher = tr.countPeersEligibleForWave(_lastTickMs, _state.player.level);
	if (totalPeers >= 7 && sameOrHigher >= 5)			return false;
	int maxKids = (totalPeers < 5) ? 2 : ((sameOrHigher < 5) ? 3 : 1);
	if (tr.childrenSpawned >= maxKids)					return false;
	if (_state.player.food() < 15)						return false;
	if (!_state.forkEnabled)							return false;
	if (_pendingEggCount >= MAX_PENDING_EGGS)			return false;
	if (_forkInProgress || _forkSent)					return false;
	if (tr.lastForkCustomMs > 0 && _lastTickMs - tr.lastForkCustomMs < 3500)	return false; 

	if (_aiState == AIState::Leading ||
		_aiState == AIState::ClaimingLeader ||
		_aiState == AIState::MovingToRally ||
		_aiState == AIState::Rallying ||
		_aiState == AIState::Incantating)
		return false;

	return true;
}

bool Behavior::spawnChildClient() {
    Logger::info("Behavior: spawning child AI process for team " + _teamName);

    pid_t pid = fork();

    if (pid < 0) {
        Logger::error("Behavior: fork() syscall failed: " + std::string(strerror(errno)));
        return false;
    }

    if (pid == 0) {
        const char *root = std::getenv("ZAPPY_ROOT_DIR");
		std::string base = root ? root : ".";
		std::string logFile = base + "/logs/" + "[CHILD-" + _teamName + "-" + std::to_string(getpid())+ "].txt";
		std::string clientBin = base + "/client/client";
        
        int fd = open(logFile.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
		if (fd >= 0) {
			dup2(fd, STDERR_FILENO);
			close(fd);
		} else {
			Logger::error("Behavior: failed to open child log file " + logFile + ": " + strerror(errno));
		}
        std::string host = _state.serverHost;
        std::string port = std::to_string(_state.serverPort);
        std::string team = _teamName;

        // Same CLI as a human would type: ./client -n <team> -p <port> -h <host> --key <key>
        execl(clientBin.c_str(),
              clientBin.c_str(),
              "-n", team.c_str(),
              "-p", port.c_str(),
              "-h", host.c_str(),
              "--key", _state.serverKey.c_str(),
              (char*)NULL);

        std::cerr << "execl failed: " << strerror(errno) << std::endl;
        _exit(1);
    }

    Logger::info("Behavior: child AI process spawned, pid=" + std::to_string(pid));
    return true;
}