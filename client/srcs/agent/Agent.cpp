#include "Agent.hpp"
#include "../helpers/Logger.hpp"
#include "../../incs/CheckedParse.hpp"

#include <sstream>

Agent::Agent(const std::string& host, const int port, const std::string& teamName, const std::string& key)
	: _host(host), _port(port), _teamName(teamName), _key(key),
	  _sender(_client), _behavior(_sender, _state, _teamName) {
	_state.serverHost = host;
	_state.serverPort = port;
	_state.serverKey = key;
}

Agent::~Agent() {
	stop();
	_client.close();
}

Result Agent::connect(int timeoutMs) {
	Logger::info("Connecting to " + _host + ":" + std::to_string(_port));

	Result res = _client.connect(_host, _port);
	if (!res.ok()) return res;

	int64_t nowMs = 0;
	auto startTime = std::chrono::steady_clock::now();

	while (!_client.isConnected()) {
		Result tickRes = _client.tick(nowMs);
		if (!tickRes.ok())
			return Result::failure(ErrorCode::NetworkError, "TCP setup failed: " + tickRes.message);
		std::this_thread::sleep_for(std::chrono::milliseconds(10));
		nowMs += 10;

		auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
			std::chrono::steady_clock::now() - startTime).count();
		if (elapsed > timeoutMs)
			return Result::failure(ErrorCode::NetworkError, "TCP connection timeout");
	}
	Logger::info("TCP connected");

	res = waitForBienvenue(nowMs, timeoutMs);
	if (!res.ok()) return res;

	res = performLogin(nowMs, timeoutMs);
	if (!res.ok()) return res;

	Logger::info("Logged in as " + _teamName);
	return Result::success();
}

Result Agent::waitForBienvenue(int64_t& nowMs, int timeoutMs) {
	auto startTime = std::chrono::steady_clock::now();

	while (true) {
		Result tickRes = _client.tick(nowMs);
		if (!tickRes.ok())
			return Result::failure(ErrorCode::NetworkError,
				"TCP error waiting for BIENVENUE: " + tickRes.message);

		std::string line;
		IoResult io = _client.recvLine(line);
		if (io.status == NetStatus::Ok) {
			ServerMessage msg = MessageParser::parse(line);
			if (msg.type == MsgType::Bienvenue) {
				Logger::info("Received BIENVENUE");
				return Result::success();
			}
		} else if (io.status == NetStatus::ConnectionClosed) {
			return Result::failure(ErrorCode::NetworkError, "Server closed before BIENVENUE");
		}

		std::this_thread::sleep_for(std::chrono::milliseconds(20));
		nowMs += 20;

		auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
			std::chrono::steady_clock::now() - startTime).count();
		if (elapsed > timeoutMs)
			return Result::failure(ErrorCode::ProtocolError, "No BIENVENUE received");
	}
}

Result Agent::performLogin(int64_t& nowMs, int timeoutMs) {
	Result res = _sender.sendLogin(_teamName, _key);
	if (!res.ok()) return res;

	auto startTime = std::chrono::steady_clock::now();
	std::optional<int> remainingSlots;

	while (true) {
		Result tickRes = _client.tick(nowMs);
		if (!tickRes.ok())
			return Result::failure(ErrorCode::NetworkError,
				"TCP error during login: " + tickRes.message);

		std::string line;
		IoResult io = _client.recvLine(line);
		while (io.status == NetStatus::Ok) {
			if (line == "ko") {
				return Result::failure(ErrorCode::ProtocolError, "Login rejected (ko)");
			}
			if (!remainingSlots.has_value()) {
				auto slots = parseInt(line, 0);
				if (!slots)
					return Result::failure(ErrorCode::ProtocolError, "Invalid slot count: " + line);
				remainingSlots = *slots;
			} else {
				std::istringstream iss(line);
				int w = 0, h = 0;
				if (!(iss >> w >> h) || w <= 0 || h <= 0)
					return Result::failure(ErrorCode::ProtocolError, "Invalid map dimensions: " + line);
				ServerMessage welcome;
				welcome.type = MsgType::Welcome;
				welcome.remainingSlots = *remainingSlots;
				welcome.mapWidth = w;
				welcome.mapHeight = h;
				_state.onWelcome(welcome);
				Logger::info("Login successful: slots=" + std::to_string(*remainingSlots) +
					" map=" + std::to_string(w) + "x" + std::to_string(h));
				return Result::success();
			}
			io = _client.recvLine(line);
		}
		if (io.status == NetStatus::ConnectionClosed)
			return Result::failure(ErrorCode::NetworkError, "Server closed during login");

		std::this_thread::sleep_for(std::chrono::milliseconds(20));
		nowMs += 20;

		auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
			std::chrono::steady_clock::now() - startTime).count();
		if (elapsed > timeoutMs)
			return Result::failure(ErrorCode::ProtocolError, "No welcome received");
	}
}

Result Agent::run() {
	_running = true;
	_networkThread = std::make_unique<std::thread>(&Agent::networkLoop, this);
	return Result::success();
}

void Agent::stop() {
	_running = false;
	if (_networkThread && _networkThread->joinable())
		_networkThread->join();
	_client.close();
	_sender.resetConnection();
}

void Agent::networkLoop() {
	int64_t nowMs = 0;
	int64_t lastStatusTime = 0;

	while (_running) {
		auto tickStart = std::chrono::steady_clock::now();

		nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
			std::chrono::steady_clock::now().time_since_epoch()).count();

		Result tickRes = _client.tick(nowMs);
		if (!tickRes.ok()) {
			Logger::error("TCP tick error: " + tickRes.message);
			_running = false;
			break;
		}

		processIncomingMessages(nowMs);

		if (!_running) break;
		if (!_client.isConnected() || _sender.hasFailed()) {
			// A replacement TCP connection represents a new player, not a
			// resumption of this avatar and its old behaviour state.
			Logger::error("Connection lost or reply stream invalid; stopping this agent");
				break;
			}
		// No wall-clock command expiry: t may change and the game may pause.
		// Disconnect/errors terminate the session; silence does not cancel work.
		_behavior.tick(nowMs);
		if (_sender.hasFailed()) break;

		if (nowMs - lastStatusTime > 5000) {
			Logger::info("Status: level=" + std::to_string(_state.player.level) +
				" behavior=" + std::to_string(static_cast<int>(_behavior.getState())) +
				" food=" + std::to_string(_state.player.inventory.nourriture));
			lastStatusTime = nowMs;
		}

		auto tickElapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
			std::chrono::steady_clock::now() - tickStart).count();
		int sleepMs = std::max(0LL, 50LL - tickElapsed);
		if (sleepMs > 0) {
			std::this_thread::sleep_for(std::chrono::milliseconds(sleepMs));
		}
	}

	_client.close();
	_sender.resetConnection();
	_running = false;
	Logger::info("Network loop ended");
}

void Agent::processIncomingMessages(int64_t nowMs) {
	(void)nowMs;

	std::string line;
	IoResult io = _client.recvLine(line);

	while (io.status == NetStatus::Ok) {
		Logger::debug("RX: " + line);
		ServerMessage msg = MessageParser::parse(line);

		if (msg.isDeath()) {
			Logger::error("Player died! Stopping...");
			_running = false;
			break;
		}

		switch (msg.type) {
			case MsgType::Response:
				if (msg.isInProgress() && !_sender.awaitingIncantation()) {
					_behavior.notifyPassiveIncantation(nowMs);
					break;
				}
				if (msg.isKo() && msg.cmd.empty() && !_sender.awaitingIncantation() &&
					_behavior.consumePassiveIncantationKo(nowMs)) {
					Logger::info("Agent: swallowed passive incantation ko");
					break;
				}
				_sender.processResponse(msg);
				break;

			case MsgType::Event:
				if (msg.cmd == "deplacement") {
					auto direction = parseInt(msg.status, 1, 7);
					if (direction) _behavior.onDisplacement(*direction);
				} else if (msg.status == "level_up") {
					_behavior.clearPassiveIncantation();
					_behavior.setPendingLevelUp(true);
					// Also resolve any pending incantation command on the leader.
					ServerMessage incDone;
					incDone.type = MsgType::Response;
					incDone.cmd = "incantation";
					incDone.status = "ok";
					if (_sender.awaitingIncantation())
					_sender.processResponse(incDone);
				}
				break;

			case MsgType::Broadcast:
				_behavior.onBroadcast(msg);
				break;

			case MsgType::GameEnd:
				Logger::info("Game ended! Team " + msg.winnerTeam + " won!");
				_victory = true;
				_running = false;
				break;

			case MsgType::Error:
				Logger::error("Server error: " + msg.raw);
				break;

			default:
				break;
		}

		io = _client.recvLine(line);
	}
}
