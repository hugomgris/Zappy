#pragma once

#include "../net/PlainClient.hpp"
#include "Message.hpp"

#include <functional>
#include <chrono>
#include <deque>

class Sender {
	public:
		struct PendingCommand {
			std::string									cmd;
			std::chrono::steady_clock::time_point		sentAt;
			std::function<void(const ServerMessage&)>	callback;
		};

	private:
		PlainClient&				_client;
		std::deque<PendingCommand>	_pending;
		std::function<void(const std::string&, const ServerMessage&)> _abandonedReply;
		bool _failed = false;

		Result sendLine(const std::string& line);

	public:
		explicit Sender(PlainClient& client);
		virtual ~Sender() = default;

		Result sendLogin(const std::string& teamName, const std::string& key="SOME_KEY");

		virtual Result sendVoir();
		virtual Result sendInventaire();

		virtual Result sendAvance();
		virtual Result sendDroite();
		virtual Result sendGauche();

		virtual Result sendPrend(const std::string& resource);
		Result sendPose(const std::string& resource);

		Result sendBroadcast(const std::string& msg);

		Result sendIncantation();
		Result sendFork();
		Result sendConnectNbr();

		virtual void expect(const std::string& cmd, std::function<void(const ServerMessage&)> callback);
		void processResponse(const ServerMessage& msg);
		void checkTimeouts(int timeoutMs = 10000);

		// Abandon callbacks, not the ordered replies still owed by the server.
		void cancelAll();
		// Spatial invalidation is not a command failure: detach callbacks silently,
		// retain their FIFO slots, and preserve independent fork/connect_nbr work.
		void abandonSpatialCommands();
		std::size_t pendingCount() const { return _pending.size(); }
		bool hasFailed() const { return _failed; }
		bool awaitingIncantation() const {
			return !_pending.empty() && _pending.front().cmd == "incantation";
		}
		void setAbandonedReplyHandler(
			std::function<void(const std::string&, const ServerMessage&)> handler) {
			_abandonedReply = std::move(handler);
		}
		// Only after the owning connection has been closed. No callbacks run.
		void resetConnection();
};
