#pragma once
#include "agent/Behavior.hpp"
#include <array>
#include <stdexcept>
#include <string>
#include <vector>
namespace HatchCases {
inline void require(bool ok,const char* text) { if(!ok) throw std::runtime_error(text); }
#define HC_CHECK(x) ::HatchCases::require((x),#x)
struct Peer : PlainClient {
    std::vector<std::string> sent;
    IoResult sendText(const std::string& text) override { sent.push_back(text);IoResult r{};r.status=NetStatus::Ok;return r; }
};
struct ObservedBehavior : Behavior {
    using Behavior::Behavior;
    int launches=0;bool launchSucceeds=true;
    bool spawnChildClient() override { ++launches;return launchSucceeds; }
};
inline ServerMessage response(std::string cmd="",std::string status="ok") {
    ServerMessage m;m.type=MsgType::Response;m.cmd=std::move(cmd);m.status=std::move(status);return m;
}
struct Fixture {
    Peer peer;Sender sender{peer};WorldState world;std::string team="T";ObservedBehavior behavior{sender,world,team};
    Fixture() { world.mapWidth=10;world.mapHeight=10;world.player.inventory.nourriture=30;world.player.level=2;world.forkEnabled=true; }
    void egg() { behavior.setAIState(AIState::Forking);behavior.tickForking();sender.processResponse(response());peer.sent.clear(); }
    void slots(int value) { auto m=response("connect_nbr");m.connectNbr=value;sender.processResponse(m); }
    void fresh() {
        behavior.refreshVision();auto v=response("voir");v.vision=std::vector<VisionTile>{VisionTile{}};sender.processResponse(v);
        behavior.refreshInventory();auto inv=response("inventaire");inv.inventory=world.player.inventory;sender.processResponse(inv);
    }
};
inline void slowHatch() {
    Fixture t;t.egg();
    for(int64_t now : {2000LL,35000LL,600000LL}) {
        t.behavior.tickWaitingForHatch(now);HC_CHECK(t.sender.pendingCount()==1);t.slots(0);
        HC_CHECK(t.behavior.getState()==AIState::WaitingForHatch && t.behavior.launches==0);
    }
}
inline void positiveAfterLongPause() {
    Fixture t;t.egg();t.behavior.tickWaitingForHatch(600000);t.slots(1);
    HC_CHECK(t.behavior.launches==1 && t.behavior.getState()==AIState::CollectStones);
    HC_CHECK(t.world.player.remainingSlots==1);
}
inline void pollBudget() {
    Fixture t;t.egg();t.behavior.tickWaitingForHatch(1999);HC_CHECK(t.peer.sent.empty());
    t.behavior.tickWaitingForHatch(2000);HC_CHECK(t.peer.sent.size()==1);t.slots(0);
    t.behavior.tickWaitingForHatch(3999);HC_CHECK(t.peer.sent.size()==1);
    t.behavior.tickWaitingForHatch(4000);HC_CHECK(t.peer.sent.size()==2);
}
inline void outstandingPollOwnsReply() {
    Fixture t;t.egg();t.behavior.tickWaitingForHatch(2000);
    for(int64_t now : {4000LL,35000LL,600000LL}) t.behavior.tickWaitingForHatch(now);
    HC_CHECK(t.peer.sent.size()==1 && t.sender.pendingCount()==1);
    t.slots(0);t.behavior.tickWaitingForHatch(602000);HC_CHECK(t.peer.sent.size()==2);
}
inline void malformedReplyRetainsEgg() {
    Fixture t;t.egg();t.behavior.tickWaitingForHatch(2000);t.sender.processResponse(response("connect_nbr"));
    HC_CHECK(t.behavior.launches==0 && t.behavior.getState()==AIState::WaitingForHatch);
    t.behavior.tickWaitingForHatch(4000);HC_CHECK(t.sender.pendingCount()==1);t.slots(1);HC_CHECK(t.behavior.launches==1);
}
inline void negativeSlotsIgnored() {
    Fixture t;t.egg();t.behavior.tickWaitingForHatch(2000);t.slots(-1);HC_CHECK(t.behavior.launches==0);
    t.behavior.tickWaitingForHatch(4000);HC_CHECK(t.sender.pendingCount()==1);
}
inline void noRepeatedLaunch() {
    Fixture t;t.egg();t.behavior.tickWaitingForHatch(2000);t.slots(9);
    for(int64_t now : {4000LL,35000LL,600000LL}) t.behavior.tickWaitingForHatch(now);
    HC_CHECK(t.behavior.launches==1 && t.sender.pendingCount()==0);
}
inline void failedLaunchCanRetry() {
    Fixture t;t.egg();t.behavior.launchSucceeds=false;t.behavior.tickWaitingForHatch(2000);t.slots(1);
    HC_CHECK(t.behavior.launches==1 && t.behavior.getState()==AIState::WaitingForHatch);
    t.behavior.launchSucceeds=true;t.behavior.tickWaitingForHatch(4000);t.slots(1);
    HC_CHECK(t.behavior.launches==2 && t.behavior.getState()==AIState::CollectStones);
}
inline void foodDetourRetainsEgg() {
    Fixture t;t.egg();t.world.player.inventory.nourriture=4;t.behavior.tickWaitingForHatch(35000);
    HC_CHECK(t.behavior.getState()==AIState::CollectFood && t.peer.sent.empty());
    t.world.player.inventory.nourriture=30;HC_CHECK(!t.behavior.shouldFork());
    t.fresh();t.peer.sent.clear();
    // More than 1500 ms since the last refresh: this tick is spent on the periodic inventory
    // refresh. Answer it, then the next tick resumes the egg observation.
    t.behavior.tick(4000);HC_CHECK(t.peer.sent.back()=="inventaire\n");
    {auto inv=response("inventaire");inv.inventory=t.world.player.inventory;t.sender.processResponse(inv);}
    t.behavior.tick(4001);
    HC_CHECK(t.behavior.getState()==AIState::WaitingForHatch && t.peer.sent.back()=="connect_nbr\n");
    t.slots(1);HC_CHECK(t.behavior.launches==1);
}
inline void noEggNoPolling() {
    Fixture t;t.behavior.setAIState(AIState::WaitingForHatch);t.behavior.tickWaitingForHatch(600000);
    HC_CHECK(t.peer.sent.empty() && t.behavior.launches==0);
}
inline void failedForkHasNoEgg() {
    Fixture t;t.behavior.setAIState(AIState::Forking);t.behavior.tickForking();t.sender.processResponse(response("","ko"));
    t.peer.sent.clear();t.behavior.tickWaitingForHatch(600000);HC_CHECK(t.peer.sent.empty());
    HC_CHECK(t.behavior.getState()==AIState::CollectStones);
}
inline void displacedEggSurvivesSlowClock() {
    Fixture t;t.egg();t.behavior.onDisplacement(1);t.behavior.tickWaitingForHatch(600000);t.slots(1);
    HC_CHECK(t.behavior.launches==1 && !t.sender.hasFailed());
}
using Case=std::pair<const char*,void(*)()>;
inline const std::array<Case,12> cases = {{{"slow hatch has no wall-clock failure deadline",slowHatch},
{"availability after a long pause permits launch",positiveAfterLongPause},{"poll cadence bounds traffic",pollBudget},
{"outstanding poll retains exclusive wire ownership",outstandingPollOwnsReply},{"malformed reply preserves the egg",malformedReplyRetainsEgg},
{"negative slot counts cannot launch",negativeSlotsIgnored},{"one observed slot cannot repeatedly launch",noRepeatedLaunch},
{"failed process creation can retry",failedLaunchCanRetry},{"food detour retains and resumes egg observation",foodDetourRetainsEgg},
{"no egg means no hatch polling",noEggNoPolling},{"failed fork creates no pending egg",failedForkHasNoEgg},
{"displaced pending egg survives a slow clock",displacedEggSurvivesSlowClock}}};
#undef HC_CHECK
}
