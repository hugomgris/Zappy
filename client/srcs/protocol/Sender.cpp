#include "Sender.hpp"
#include "../helpers/Logger.hpp"

#include <algorithm>
#include <vector>

Sender::Sender(PlainClient& client) : _client(client) {}

Result Sender::sendLine(const std::string& line) {
	IoResult res = _client.sendText(line + "\n");
	if (res.status != NetStatus::Ok)
		return Result::failure(ErrorCode::NetworkError, res.message);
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
	if (!callback) {
		Logger::warn("Sender::expect: null callback provided for command: " + cmd);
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
	if (msg.type != MsgType::Response)
		return;

	if (msg.status == "in_progress" && msg.cmd == "incantation") {
		Logger::debug("Sender: incantation in_progress, forwarding but keeping pending");
		auto it = std::find_if(_pending.begin(), _pending.end(),
			[](const PendingCommand& p) { return p.cmd == "incantation"; });
		if (it != _pending.end() && it->callback) {
			it->callback(msg);
		}
		return;
	}

	auto it = _pending.end();
	if (!msg.cmd.empty()) {
		std::string lookupKey = msg.cmd;
		if (!msg.arg.empty() && (msg.cmd == "prend" || msg.cmd == "pose"))
			lookupKey += " " + msg.arg;

		it = std::find_if(_pending.begin(), _pending.end(),
			[&](const PendingCommand& p) { return p.cmd == lookupKey; });
	} else if (!_pending.empty()) {
		// Plain-text ok/ko replies do not echo the command name: match FIFO.
		it = _pending.begin();
	}

	if (it != _pending.end()) {
		auto cb = it->callback;
		std::string matched = it->cmd;
		_pending.erase(it);
		if (cb) {
			cb(msg);
		}
		Logger::debug("Sender: matched pending '" + matched + "'");
	} else {
		Logger::warn("Sender: no pending command for msg.cmd='" + msg.cmd + "' status='" + msg.status + "'");
	}
}

void Sender::checkTimeouts(int timeoutMs) {
	auto now = std::chrono::steady_clock::now();
	std::vector<std::pair<std::string, std::function<void(const ServerMessage&)>>> expired;

	for (auto it = _pending.begin(); it != _pending.end(); ) {
		auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(now - it->sentAt).count();

		if (elapsed >= timeoutMs) {
			Logger::warn("Sender: timeout on '" + it->cmd + "'");
			expired.emplace_back(it->cmd, it->callback);
			it = _pending.erase(it);
		} else {
			++it;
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

	for (auto& p : _pending)
		cancelled.emplace_back(p.cmd, p.callback);
	_pending.clear();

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
