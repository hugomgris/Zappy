#include "Sender.hpp"
#include "../helpers/Logger.hpp"

#include <algorithm>
#include <vector>

Sender::Sender(PlainClient& client) : _client(client) {}

Result Sender::sendLine(const std::string& line) {
	if (_failed)
		return Result::failure(ErrorCode::ProtocolError, "Sender requires a fresh connection");
	// Never send an eleventh command that the server is allowed to ignore.
	if (_pending.size() >= 10) {
		return Result::failure(ErrorCode::WouldBlock, "Command window full");
	}
	IoResult res = _client.sendText(line + "\n");
	if (res.status != NetStatus::Ok) {
		_failed = true;
		return Result::failure(ErrorCode::NetworkError, res.message);
	}
	return Result::success();
}

Result Sender::sendLogin(const std::string& teamName, const std::string& key) {
	(void)key;
	return sendLine(teamName);
}

Result Sender::sendVoir() { return sendLine("voir"); }
Result Sender::sendInventaire() { return sendLine("inventaire"); }
Result Sender::sendAvance() { return sendLine("avance"); }
Result Sender::sendDroite() { return sendLine("droite"); }
Result Sender::sendGauche() { return sendLine("gauche"); }
Result Sender::sendPrend(const std::string& resource) { return sendLine("prend " + resource); }
Result Sender::sendPose(const std::string& resource) { return sendLine("pose " + resource); }
Result Sender::sendBroadcast(const std::string& msg) { return sendLine("broadcast " + msg); }
Result Sender::sendIncantation() { return sendLine("incantation"); }
Result Sender::sendFork() { return sendLine("fork"); }
Result Sender::sendConnectNbr() { return sendLine("connect_nbr"); }

namespace {
std::string commandKey(const std::string& line) {
	auto end = line.find(' ');
	std::string verb = line.substr(0, end);
	return (verb == "prend" || verb == "pose") ? line : verb;
}
bool isNavigation(const std::string& line) {
	return line == "avance" || line == "gauche" || line == "droite";
}
}

Result Sender::submit(const std::string& line, std::function<void(const ServerMessage&)> callback) {
	if (_failed) return Result::failure(ErrorCode::ProtocolError, "Sender requires a fresh connection");
	if (line.empty() || line.front() == ' ' || line.find_first_of("\r\n") != std::string::npos)
		return Result::failure(ErrorCode::InvalidArgs, "Expected one nonempty protocol command");
	if (_outbox.size() >= LOCAL_QUEUE)
		return Result::failure(ErrorCode::WouldBlock, "Local command queue full");
	_outbox.push_back({line, std::move(callback)});
	pump();
	return _failed ? Result::failure(ErrorCode::NetworkError, "Command write failed") : Result::success();
}

void Sender::pump() {
	if (_pumping || _dispatchDepth || _failed) return;
	_pumping = true;
	while (!_failed && _pending.size() < WINDOW && !_outbox.empty()) {
		auto job = std::move(_outbox.front());
		_outbox.pop_front();
		// Transport-accepted data cannot be withdrawn. Reserve its owner first.
		_pending.push_back({commandKey(job.line), std::chrono::steady_clock::now(), std::move(job.callback)});
		IoResult io = _client.sendText(job.line + "\n");
		if (io.status != NetStatus::Ok) _failed = true;
	}
	_pumping = false;
}

void Sender::discardQueuedNavigation() {
	std::erase_if(_outbox, [](const QueuedCommand& q) { return isNavigation(q.line); });
}

void Sender::expect(const std::string& cmd,
		std::function<void(const ServerMessage&)> callback) {
	if (_failed) return;
	// Even an intentionally empty callback must reserve its wire reply.
	if (_pending.size() >= 10) {
		_failed = true;
		return;
	}

	PendingCommand command;
	command.cmd = cmd;
	command.callback = callback;
	command.sentAt = std::chrono::steady_clock::now();

	_pending.push_back(command);
	Logger::debug("Sender: expectResponse for command: " + cmd);
}

void Sender::noteIncantationLevelUp() {
	if (!awaitingIncantation() || _incantationLevelUp || _failed) return;
	// Behaviour deliberately treats incantation as a dependency barrier. The
	// witness must be its immediate successor, never an eleventh wire command.
	if (_pending.size() != 1 || !_outbox.empty()) {
		_failed = true;
		Logger::error("Sender: incantation completion requires an isolated barrier");
		return;
	}
	_incantationLevelUp = true;
	// Inventory has a typed response and no world mutation. If our ritual was
	// superseded, its anonymous ko arrives BEFORE this witness. If it succeeded,
	// the witness arrives without another terminal incantation reply.
	(void)submit("inventaire", {});
}

void Sender::processResponse(const ServerMessage& msg) {
	if (msg.type != MsgType::Response || _failed || _pending.empty()) return;

	// The one allowed implicit completion is witnessed by the exact typed
	// successor we reserved, not by searching ahead through arbitrary replies.
	if (_incantationLevelUp && awaitingIncantation() && msg.cmd == "inventaire") {
		if (_pending.size() != 2 || _pending[1].cmd != "inventaire") {
			_failed = true;
			return;
		}
		ServerMessage done;
		done.type = MsgType::Response; done.cmd = "incantation"; done.status = "ok";
		++_dispatchDepth;
		processResponse(done);
		--_dispatchDepth;
		if (_failed || _pending.empty()) return;
	}

	// Participants also receive this asynchronous notification when another
	// player leads an incantation. It owns no reply slot in their ledger.
	if (msg.cmd == "incantation" && msg.status == "in_progress" &&
		_pending.front().cmd != "incantation") return;

	// Typed replies must agree with the FIFO head too. Searching ahead hides
	// a broken stream and leaves the old unnamed reply free to steal new work.
	std::string key = msg.cmd;
	if (!msg.arg.empty() && (key == "prend" || key == "pose"))
		key += " " + msg.arg;
	if (!key.empty() && key != _pending.front().cmd) {
		_failed = true;
		Logger::error("Sender: reply does not match FIFO head");
		return;
	}
	if (msg.status == "in_progress" && key == "incantation") {
		// Copy before calling: a callback may cancel, enqueue or reset.
		auto cb = _pending.front().callback;
		if (cb) cb(msg);
		return;
	}
	if (_pending.front().cmd == "incantation") _incantationLevelUp = false;
	auto entry = std::move(_pending.front());
	_pending.pop_front();
	// Invalidate dependent unsent work before refilling the newly freed slot.
	++_dispatchDepth;
	if (entry.callback) entry.callback(msg);
	else if (_abandonedReply) _abandonedReply(entry.cmd, msg);
	--_dispatchDepth;
	pump();
}

void Sender::checkTimeouts(int timeoutMs) {
	auto now = std::chrono::steady_clock::now();
	std::vector<std::pair<std::string, std::function<void(const ServerMessage&)>>> expired;

	for (auto& pending : _pending) {
		auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(now - pending.sentAt).count();
		if (pending.callback && elapsed >= timeoutMs) {
			expired.emplace_back(pending.cmd, std::move(pending.callback));
			pending.callback = {}; // tombstone: the server still owes this reply
		}
	}

	for (const auto& [cmd, cb] : expired) {
		if (cb) {
			ServerMessage t;
			t.type = MsgType::Error;
			t.cmd = cmd;
			t.status = "timeout";
			cb(t);
		}
	}
}

void Sender::cancelAll() {
	++_dispatchDepth;
	std::vector<std::pair<std::string, std::function<void(const ServerMessage&)>>> cancelled;

	for (auto& q : _outbox) {
		if (q.callback) cancelled.emplace_back(commandKey(q.line), std::move(q.callback));
	}
	_outbox.clear();
	for (auto& p : _pending) {
		if (p.callback) cancelled.emplace_back(p.cmd, std::move(p.callback));
		p.callback = {};
	}

	for (const auto& [cmd, cb] : cancelled) {
		if (cb) {
			ServerMessage t;
			t.type = MsgType::Error;
			t.cmd = cmd;
			t.status = "cancelled";
			cb(t);
		}
	}
	--_dispatchDepth;
	pump();
}

void Sender::abandonSpatialCommands() {
	std::erase_if(_outbox, [](const QueuedCommand& q) {
		auto key = commandKey(q.line);
		return key != "fork" && key != "connect_nbr";
	});
	for (auto& p : _pending) {
		if (p.cmd != "fork" && p.cmd != "connect_nbr") p.callback = {};
	}
}

void Sender::resetConnection() {
	_incantationLevelUp = false;
	_outbox.clear();
	_pending.clear();
	_failed = false;
}
