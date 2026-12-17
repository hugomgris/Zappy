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
		_failed = true;
		return Result::failure(ErrorCode::ProtocolError, "Command window exhausted");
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

void Sender::processResponse(const ServerMessage& msg) {
	if (msg.type != MsgType::Response || _failed || _pending.empty()) return;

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
	auto entry = std::move(_pending.front());
	_pending.pop_front();
	if (entry.callback) entry.callback(msg);
	else if (_abandonedReply) _abandonedReply(entry.cmd, msg);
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
	std::vector<std::pair<std::string, std::function<void(const ServerMessage&)>>> cancelled;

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
}

void Sender::abandonSpatialCommands() {
	for (auto& p : _pending) {
		if (p.cmd != "fork" && p.cmd != "connect_nbr") p.callback = {};
	}
}

void Sender::resetConnection() {
	_pending.clear();
	_failed = false;
}
