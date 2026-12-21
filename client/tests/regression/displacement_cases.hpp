#pragma once
#include "agent/Behavior.hpp"
#include "protocol/MessageParser.hpp"
#include <algorithm>
#include <array>
#include <cstdlib>
#include <functional>
#include <stdexcept>
#include <string>
#include <vector>

namespace DisplacementCases {
inline void require(bool ok, const char* what) { if (!ok) throw std::runtime_error(what); }
#define DC_CHECK(x) ::DisplacementCases::require((x), #x)
struct Peer : PlainClient {
    std::vector<std::string> sent;
    IoResult sendText(const std::string& s) override {
        sent.push_back(s); IoResult r{}; r.status = NetStatus::Ok; return r;
    }
};
inline ServerMessage response(std::string cmd = "", std::string status = "ok") {
    ServerMessage m; m.type=MsgType::Response; m.cmd=std::move(cmd); m.status=std::move(status); return m;
}
inline ServerMessage broadcast(std::string text, int direction) {
    ServerMessage m; m.type=MsgType::Broadcast; m.messageText=std::move(text); m.broadcastDirection=direction; return m;
}
struct Fixture {
    Peer peer; Sender sender{peer}; WorldState world; std::string team="T"; Behavior behavior{sender,world,team};
    Fixture() { world.mapWidth=10; world.mapHeight=10; world.player.inventory.nourriture=30; }
    void vision() {
        auto m=response("voir"); VisionTile t; t.playerCount=1; m.vision=std::vector<VisionTile>{t};
        sender.processResponse(m);
    }
    void inventory() {
        auto m=response("inventaire"); m.inventory=world.player.inventory; sender.processResponse(m);
    }
    void fresh() {
        behavior.refreshVision(); vision(); behavior.refreshInventory(); inventory(); peer.sent.clear();
    }
    void leader(int level=2) {
        world.player.level=level; fresh(); behavior.setAIState(AIState::ClaimingLeader);
        // The election jitter is at most 700 ms, so a second tick at 850 ms always completes it.
        // Keep both ticks within 1500 ms of the start: past that, tick() spends itself on the
        // periodic inventory refresh and the state machine does not advance.
        std::srand(1); behavior.tick(100); behavior.tick(850);
        DC_CHECK(behavior.getState()==AIState::Leading); peer.sent.clear();
    }
    bool sentHere() const {
        return std::any_of(peer.sent.begin(),peer.sent.end(),[](const std::string& s){return s.rfind("broadcast HERE:",0)==0;});
    }
};
inline void parserForms() {
    for (const std::string prefix : {"deplacement ", "deplacement: "}) {
        for (int k : {1,3,5,7}) {
            auto m=MessageParser::parse(prefix+std::to_string(k));
            DC_CHECK(m.type==MsgType::Event && m.cmd=="deplacement" && m.status==std::to_string(k));
        }
        for (const std::string k : {"", "0", "2", "4", "6", "8", "-1", "9", "1 junk", "99999999999999999"})
            DC_CHECK(MessageParser::parse(prefix+k).type==MsgType::Unknown);
    }
}
inline void pushMatrix() {
    // Source-side offsets relative to the listener: front, left, back, right.
    constexpr int sourceOffset[]={0,3,2,1};
    constexpr int dx[]={0,1,0,-1},dy[]={-1,0,1,0};
    for(int f=0;f<4;++f) for(int i=0;i<4;++i) for(int x : {0,5,9}) for(int y : {0,5,9}) {
        Fixture t; t.world.player.x=x; t.world.player.y=y; t.world.player.orientation=static_cast<Orientation>(f);
        int push=(f+sourceOffset[i]+2)%4;
        t.behavior.onDisplacement(1+i*2);
        DC_CHECK(t.world.player.x==(x+dx[push]+10)%10);
        DC_CHECK(t.world.player.y==(y+dy[push]+10)%10);
        DC_CHECK(t.world.player.orientation==static_cast<Orientation>(f));
        DC_CHECK(t.behavior.isVisionStale() && t.behavior.isInventoryStale());
        DC_CHECK(t.peer.sent.empty());
    }
}
inline void zeroDimensions() {
    Fixture t;t.world.mapWidth=0;t.world.mapHeight=0;t.behavior.onDisplacement(1);
    DC_CHECK(t.world.player.x==0 && t.world.player.y==0);
}
inline void invalidDirection() {
    Fixture t;t.fresh();t.behavior.setAIState(AIState::Rallying);
    for(int k : {-1,0,2,4,6,8,9}) t.behavior.onDisplacement(k);
    DC_CHECK(t.behavior.getState()==AIState::Rallying && !t.behavior.isVisionStale());
}
inline void lateMovement() {
    Fixture t;int original=0;t.sender.expect("avance",[&](const ServerMessage&){++original;});
    t.behavior.onDisplacement(7); // From right, pushed west across seam.
    DC_CHECK(t.world.player.x==9 && t.world.player.y==0 && t.sender.pendingCount()==1);
    t.behavior.tick(100);DC_CHECK(t.peer.sent.empty());
    t.sender.processResponse(response());
    DC_CHECK(original==0 && t.world.player.x==9 && t.world.player.y==9);
    DC_CHECK(t.sender.pendingCount()==0 && !t.sender.hasFailed());
    t.behavior.tick(101);DC_CHECK(t.peer.sent.back()=="voir\n");t.vision();
    t.behavior.tick(102);DC_CHECK(t.peer.sent.back()=="inventaire\n");
}
inline void lateVision() {
    Fixture t;t.behavior.refreshVision();t.behavior.onDisplacement(1);t.vision();
    DC_CHECK(t.behavior.isVisionStale() && t.world.vision.empty());
    DC_CHECK(t.sender.pendingCount()==0 && !t.sender.hasFailed());
}
inline void lateInventory() {
    Fixture t;t.behavior.refreshInventory();t.behavior.onDisplacement(1);
    auto m=response("inventaire");Inventory inv;inv.nourriture=999;m.inventory=inv;t.sender.processResponse(m);
    DC_CHECK(t.world.player.food()==30 && t.behavior.isInventoryStale());
}
inline void latePickup() {
    Fixture t;int original=0;t.sender.expect("prend linemate",[&](const ServerMessage&){++original;});
    t.behavior.onDisplacement(3);t.sender.processResponse(response());
    DC_CHECK(original==0 && t.behavior.isInventoryStale() && t.behavior.isVisionStale());
    DC_CHECK(t.sender.pendingCount()==0);
}
inline void navigationPlanDiscarded() {
    Fixture t;t.fresh();t.world.player.inventory.nourriture=0;
    VisionTile food;food.localX=-1;food.localY=2;food.items={"nourriture"};t.world.vision={VisionTile{},food};
    t.behavior.tickCollectFood();DC_CHECK(t.peer.sent.front()=="gauche\n");
    DC_CHECK(t.sender.pendingCount()==5); // Already-sent batch must drain.
    t.behavior.onDisplacement(1);t.sender.processResponse(response());
    DC_CHECK(t.world.player.orientation==Orientation::W);
    while(t.sender.pendingCount())t.sender.processResponse(response());
    DC_CHECK(t.world.player.x==9&&t.world.player.y==9&&t.world.player.orientation==Orientation::N);
    t.behavior.tick(100);DC_CHECK(t.peer.sent.back()=="voir\n");
    // Old target and queued forwards must not survive the refresh.
    t.vision();t.behavior.tick(101);DC_CHECK(t.peer.sent.back()=="inventaire\n");
    t.inventory();auto before=t.peer.sent.size();t.behavior.tick(102);DC_CHECK(t.peer.sent.at(before)=="droite\n");
}
inline void repeatedPushes() {
    Fixture t;t.sender.expect("droite",[](const ServerMessage&){throw std::runtime_error("obsolete callback");});
    t.behavior.onDisplacement(1);t.behavior.onDisplacement(7);
    DC_CHECK(t.sender.pendingCount()==1 && t.world.player.x==9 && t.world.player.y==1);
    t.sender.processResponse(response("","ko"));
    DC_CHECK(t.world.player.orientation==Orientation::N && !t.sender.hasFailed());
}
inline void incantationDrains() {
    Fixture t;t.world.vision={VisionTile{}};t.world.vision[0].items={"linemate"};
    t.behavior.setAIState(AIState::Incantating);t.behavior.tickIncantating();t.behavior.tickIncantating();
    DC_CHECK(t.peer.sent.back()=="incantation\n");auto sent=t.peer.sent.size();
    t.behavior.onDisplacement(1);DC_CHECK(t.peer.sent.size()==sent && t.sender.pendingCount()==1);
    t.sender.processResponse(response("incantation","in_progress"));DC_CHECK(t.sender.pendingCount()==1);
    t.behavior.setPendingLevelUp(true);t.sender.processResponse(response("incantation"));
    DC_CHECK(t.world.player.level==2 && t.sender.pendingCount()==0 && t.behavior.getState()==AIState::CollectStones);
}
inline void forkSurvives() {
    Fixture t;t.behavior.setAIState(AIState::Forking);t.behavior.tickForking();t.behavior.onDisplacement(1);
    DC_CHECK(t.behavior.getState()==AIState::Forking && t.sender.pendingCount()==1);
    t.sender.processResponse(response());DC_CHECK(t.behavior.getState()==AIState::WaitingForHatch);
}
inline void connectNbrSurvives() {
    Fixture t;t.behavior.setAIState(AIState::Forking);t.behavior.tickForking();t.sender.processResponse(response());
    t.behavior.tickWaitingForHatch(3000);DC_CHECK(t.peer.sent.back()=="connect_nbr\n");
    t.behavior.onDisplacement(1);auto m=response("connect_nbr");m.connectNbr=0;t.sender.processResponse(m);
    DC_CHECK(t.sender.pendingCount()==0 && t.behavior.getState()==AIState::WaitingForHatch);
    t.behavior.tickWaitingForHatch(6000);DC_CHECK(t.sender.pendingCount()==1 && t.peer.sent.back()=="connect_nbr\n");
}
inline void hereLocality() {
    Fixture t;t.leader();
    for(int k=1;k<=8;++k) {t.behavior.onBroadcast(broadcast("HERE:T:2",k));DC_CHECK(t.behavior.getState()==AIState::Leading);}
    auto missing=broadcast("HERE:T:2",0);missing.broadcastDirection.reset();t.behavior.onBroadcast(missing);
    DC_CHECK(t.behavior.getState()==AIState::Leading);
    t.behavior.onBroadcast(broadcast("HERE:T:2",0));DC_CHECK(t.behavior.getState()==AIState::Rallying);
}
inline void hereIdentityChecks() {
    Fixture t;t.leader();
    for(const std::string text : {"HERE:OTHER:2","HERE:T:3","HERE:T:nope"}) t.behavior.onBroadcast(broadcast(text,0));
    DC_CHECK(t.behavior.getState()==AIState::Leading);
}
inline void leaderLosesOldRally() {
    Fixture t;t.leader();t.behavior.onDisplacement(1);
    DC_CHECK(t.behavior.getState()==AIState::CollectStones);
    t.behavior.onBroadcast(broadcast("HERE:T:2",0));DC_CHECK(t.behavior.getState()==AIState::CollectStones);
}
inline void lateForwardInvalidatesArrival() {
    Fixture t;t.sender.expect("avance",[](const ServerMessage&){});
    t.behavior.onBroadcast(broadcast("RALLY:T:1:123",0));
    DC_CHECK(!t.sentHere() && t.sender.pendingCount()==1);
    t.sender.processResponse(response());DC_CHECK(t.behavior.getState()==AIState::MovingToRally);
    t.behavior.tickMovingToRally(100);auto n=t.peer.sent.size();t.behavior.tickMovingToRally(101);
    DC_CHECK(t.peer.sent.size()==n && !t.sentHere()); // Wait for a fresh bearing.
    t.behavior.onBroadcast(broadcast("RALLY:T:1:123",0));
    t.behavior.tickRallying(102);t.behavior.tickRallying(103);
    DC_CHECK(t.sentHere());
}
inline void turnPreservesArrival() {
    Fixture t;t.sender.expect("droite",[](const ServerMessage&){});
    t.behavior.onBroadcast(broadcast("RALLY:T:1:123",0));DC_CHECK(!t.sentHere());
    t.sender.processResponse(response());DC_CHECK(t.world.player.orientation==Orientation::E);
    t.behavior.tickRallying(100);t.behavior.tickRallying(101);DC_CHECK(t.sentHere());
    t.sender.processResponse(response());auto n=t.peer.sent.size();t.behavior.tickRallying(102);
    DC_CHECK(t.peer.sent.size()==n); // No repeated HERE without a new arrival.
}
inline void duplicatesNeedPhysicalPlayers() {
    Fixture t;t.leader(4);
    for(int i=0;i<3;++i) t.behavior.onBroadcast(broadcast("HERE:T:4",0));
    DC_CHECK(t.behavior.getState()==AIState::Rallying);
    t.behavior.tickRallying(100);t.behavior.tickRallying(101);t.behavior.tickRallying(2000);
    DC_CHECK(t.behavior.getState()==AIState::Rallying);
    DC_CHECK(t.behavior.isVisionStale());
}
inline void localPlayersPermitIncantation() {
    Fixture t;t.leader(2);t.world.vision[0].playerCount=2;
    t.behavior.onBroadcast(broadcast("HERE:T:2",0));
    t.behavior.tickRallying(100);t.behavior.tickRallying(101);t.behavior.tickRallying(1200);
    DC_CHECK(t.behavior.getState()==AIState::Incantating);
}
inline void invalidRallyIgnored() {
    Fixture t;
    for(int k : {-1,9}) t.behavior.onBroadcast(broadcast("RALLY:T:1:123",k));
    DC_CHECK(t.behavior.getState()==AIState::CollectFood && t.peer.sent.empty());
}
using Case=std::pair<const char*, void(*)()>;
inline const std::array<Case,21> cases = {{{"parser accepts both valid displacement spellings",parserForms},
{"push source-direction matrix and torus wrapping",pushMatrix}, {"unknown dimensions do not divide by zero",zeroDimensions},
{"invalid source directions do not mutate state",invalidDirection},{"late move reconciles then refreshes in order",lateMovement},
{"late vision cannot restore the old tile",lateVision},{"late inventory cannot restore old data",lateInventory},
{"late pickup cannot run an obsolete callback",latePickup},{"old navigation target and steps are discarded",navigationPlanDiscarded},
{"repeated pushes preserve a pending failed turn",repeatedPushes},{"incantation drains without obsolete FSM callbacks",incantationDrains},
{"fork bookkeeping survives displacement",forkSurvives},{"connect_nbr bookkeeping survives displacement",connectNbrSurvives},
{"HERE must originate on the leaders tile",hereLocality},{"HERE retains team and level checks",hereIdentityChecks},
{"displaced leader drops old rally confirmations",leaderLosesOldRally},{"late forward invalidates same-tile arrival",lateForwardInvalidatesArrival},
{"late turn preserves same-tile arrival and HERE sends once",turnPreservesArrival},
{"duplicate HERE cannot invent physical players",duplicatesNeedPhysicalPlayers},
{"local peers and physical players permit incantation",localPlayersPermitIncantation},{"invalid rally bearings are ignored",invalidRallyIgnored}}};
#undef DC_CHECK
}
