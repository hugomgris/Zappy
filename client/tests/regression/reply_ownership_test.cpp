#include "protocol/Sender.hpp"
#include "agent/Behavior.hpp"
#include <functional>
#include <iostream>
#include <stdexcept>

#define CHECK(x) do { if (!(x)) throw std::runtime_error(#x); } while (false)
struct FakeClient : PlainClient {
    int sent = 0;
    bool fail = false;
    IoResult sendText(const std::string&) override {
        ++sent;
        IoResult r{}; r.status = fail ? NetStatus::NetworkError : NetStatus::Ok;
        return r;
    }
};
static ServerMessage reply(const std::string& cmd = "", const std::string& status = "ok") {
    ServerMessage r; r.type = MsgType::Response; r.cmd = cmd; r.status = status; return r;
}
static void lateReply(bool cancel) {
    FakeClient c; Sender s(c); int errors = 0, newReplies = 0;
    s.expect("avance", [&](const ServerMessage& r) { CHECK(r.type == MsgType::Error); ++errors; });
    if (cancel) s.cancelAll(); else s.checkTimeouts(0);
    CHECK(s.pendingCount() == 1); CHECK(errors == 1);
    s.expect("droite", [&](const ServerMessage& r) { CHECK(r.isOk()); ++newReplies; });
    s.processResponse(reply());
    CHECK(newReplies == 0); CHECK(s.pendingCount() == 1);
    s.processResponse(reply()); CHECK(newReplies == 1); CHECK(s.pendingCount() == 0);
}
static void repeatedCancellation() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("avance", [&](const ServerMessage&) { ++n; });
    s.cancelAll(); s.cancelAll(); s.checkTimeouts(0);
    CHECK(n == 1); CHECK(s.pendingCount() == 1);
    s.processResponse(reply()); CHECK(n == 1); CHECK(s.pendingCount() == 0);
}
static void reentrantCancel() {
    FakeClient c; Sender s(c); int done = 0;
    s.expect("avance", [&](const ServerMessage&) {
        s.cancelAll();
        s.expect("voir", [&](const ServerMessage&) { ++done; });
    });
    s.cancelAll(); CHECK(s.pendingCount() == 2);
    s.processResponse(reply()); CHECK(done == 0);
    s.processResponse(reply("voir")); CHECK(done == 1);
}
static void nullOwnsReply() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("avance", nullptr);
    s.expect("droite", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply()); CHECK(n == 0);
    s.processResponse(reply()); CHECK(n == 1);
}
static void typedReplyCannotSkip() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("avance", [&](const ServerMessage&) { ++n; });
    s.expect("voir", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply("voir"));
    CHECK(s.hasFailed()); CHECK(n == 0); CHECK(s.pendingCount() == 2);
}
static void repeatedTypedReply() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("voir", [](const ServerMessage&) {}); s.cancelAll();
    s.expect("voir", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply("voir")); CHECK(n == 0);
    s.processResponse(reply("voir")); CHECK(n == 1);
}
static void incantationProgress() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("incantation", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply("incantation", "in_progress"));
    CHECK(n == 1); CHECK(s.pendingCount() == 1);
    s.cancelAll(); CHECK(n == 2);
    s.expect("avance", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply("incantation", "in_progress"));
    CHECK(n == 2); CHECK(s.pendingCount() == 2);
    s.processResponse(reply("incantation")); CHECK(n == 2);
    s.processResponse(reply()); CHECK(n == 3);
}
static void progressCallbackCanCancel() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("incantation", [&](const ServerMessage& r) {
        ++n; if (r.isInProgress()) s.cancelAll();
    });
    s.processResponse(reply("incantation", "in_progress"));
    CHECK(n == 2); CHECK(s.pendingCount() == 1);
    s.processResponse(reply("incantation")); CHECK(n == 2);
}
static void fullWindow() {
    FakeClient c; Sender s(c);
    for (int i = 0; i < 10; ++i) {
        CHECK(s.sendAvance().ok()); s.expect("avance", [](const ServerMessage&) {});
    }
    CHECK(c.sent == 10); CHECK(!s.sendAvance().ok()); CHECK(c.sent == 10);
    CHECK(!s.hasFailed());
}
static void failedWrite() {
    FakeClient c; c.fail = true; Sender s(c);
    CHECK(!s.sendAvance().ok()); CHECK(s.hasFailed());
    s.expect("avance", [](const ServerMessage&) {}); CHECK(s.pendingCount() == 0);
}
static void resetAfterClose() {
    FakeClient c; Sender s(c);
    s.expect("avance", [](const ServerMessage&) {}); s.cancelAll();
    c.close(); s.resetConnection();
    CHECK(s.pendingCount() == 0); CHECK(!s.hasFailed());
    int n = 0; s.expect("droite", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply()); CHECK(n == 1);
}
static void abandonedMovement() {
    FakeClient c; Sender s(c); WorldState w; std::string team = "T"; Behavior b(s, w, team);
    w.mapWidth = 10; w.mapHeight = 10; w.player.orientation = Orientation::N;
    for (const auto& command : {"gauche", "avance", "droite"}) {
        s.expect(command, [](const ServerMessage&) {});
    }
    s.cancelAll(); s.processResponse(reply());
    CHECK(w.player.orientation == Orientation::W);
    s.processResponse(reply()); CHECK(w.player.x == 9); CHECK(w.player.y == 0);
    s.processResponse(reply()); CHECK(w.player.orientation == Orientation::N);
    CHECK(b.isVisionStale()); CHECK(b.isInventoryStale());
}
static void abandonedFailureDoesNotMove() {
    FakeClient c; Sender s(c); WorldState w; std::string team = "T"; Behavior b(s, w, team);
    s.expect("droite", [](const ServerMessage&) {}); s.cancelAll();
    s.processResponse(reply("", "ko")); CHECK(w.player.orientation == Orientation::N);
}
static void drainBlocksBehaviour() {
    FakeClient c; Sender s(c); WorldState w; std::string team = "T"; Behavior b(s, w, team);
    s.expect("avance", [](const ServerMessage&) {}); s.cancelAll();
    b.tick(0); CHECK(c.sent == 0);
    s.processResponse(reply()); b.tick(1); CHECK(c.sent == 1);
}
static void rallyCancelsTurnWithoutLosingTurn() {
    FakeClient c; Sender s(c); WorldState w; std::string team = "T"; Behavior b(s, w, team);
    w.mapWidth = 10; w.mapHeight = 10; w.player.inventory.nourriture = 30;
    s.expect("droite", [](const ServerMessage&) {});
    ServerMessage rally; rally.type = MsgType::Broadcast; rally.messageText = "RALLY:T:1:123";
    rally.broadcastDirection = 0; b.onBroadcast(rally);
    CHECK(s.pendingCount() == 1); // No premature HERE behind the old turn.
    CHECK(c.sent == 0);
    s.processResponse(reply()); CHECK(w.player.orientation == Orientation::E);
    CHECK(s.pendingCount() == 0);
}
static void participantProgressDoesNotConsumeReply() {
    FakeClient c; Sender s(c); int n = 0;
    s.expect("voir", [&](const ServerMessage&) { ++n; });
    s.processResponse(reply("incantation", "in_progress"));
    CHECK(!s.hasFailed()); CHECK(n == 0); CHECK(s.pendingCount() == 1);
    s.processResponse(reply("voir")); CHECK(n == 1);
}
int main() {
    int failures = 0;
    auto run = [&](const char* name, const std::function<void()>& fn) {
        try { fn(); std::cout << "PASS " << name << '\n'; }
        catch (const std::exception& e) { ++failures; std::cerr << "FAIL " << name << ": " << e.what() << '\n'; }
    };
    run("participant incantation is asynchronous", participantProgressDoesNotConsumeReply);
    run("timeout keeps wire ownership", [] { lateReply(false); });
    run("cancellation keeps wire ownership", [] { lateReply(true); });
    run("repeated cancellation notifies once", repeatedCancellation);
    run("cancellation callback re-entry", reentrantCancel);
    run("empty callback still owns reply", nullOwnsReply);
    run("typed reply cannot skip FIFO head", typedReplyCannotSkip);
    run("repeated typed replies drain in order", repeatedTypedReply);
    run("incantation intermediate does not pop", incantationProgress);
    run("incantation callback can cancel", progressCallbackCanCancel);
    run("eleventh command is never sent", fullWindow);
    run("failed write stops further expectations", failedWrite);
    run("closed connection resets ledger", resetAfterClose);
    run("abandoned movement reconciles and wraps", abandonedMovement);
    run("failed abandoned turn does not rotate", abandonedFailureDoesNotMove);
    run("behaviour waits for abandoned replies", drainBlocksBehaviour);
    run("rally cancellation preserves executed turn", rallyCancelsTurnWithoutLosingTurn);
    std::cout << "17 tests, " << failures << " failures\n";
    return failures ? 1 : 0;
}
