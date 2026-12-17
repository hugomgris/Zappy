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
		bool _incantationLevelUp = false;
		struct QueuedCommand { std::string line; std::function<void(const ServerMessage&)> callback; };
		std::deque<QueuedCommand> _outbox;
		bool _pumping = false;
		unsigned _dispatchDepth = 0;
		void pump();

		Result sendLine(const std::string& line);

	public:
		static constexpr std::size_t WINDOW = 10;
		static constexpr std::size_t LOCAL_QUEUE = 64;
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

		// WouldBlock means no ownership was accepted; caller retains the work.
		virtual Result submit(const std::string& line, std::function<void(const ServerMessage&)> callback);
		std::size_t queuedCount() const { return _outbox.size(); }
		bool idle() const { return _pending.empty() && _outbox.empty(); }
		void discardQueuedNavigation();
		void invalidate() { _failed = true; }

		virtual void expect(const std::string& cmd, std::function<void(const ServerMessage&)> callback);
		void processResponse(const ServerMessage& msg);
		// A participant level-up is not proof that our own ritual has finished.
		// Keep its slot until a typed inventory witness disambiguates the stream.
		void noteIncantationLevelUp();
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
