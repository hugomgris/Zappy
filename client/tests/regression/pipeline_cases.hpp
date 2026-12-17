#pragma once
#include "agent/Behavior.hpp"
#include <array>
#include <functional>
#include <stdexcept>
#include <string>
#include <vector>
namespace PipelineCases {
inline void require(bool ok,const char* text){if(!ok)throw std::runtime_error(text);}
#define PC_CHECK(x) ::PipelineCases::require((x),#x)
struct Peer:PlainClient {
    std::vector<std::string> sent;bool fail=false;std::function<void()> writeHook;
    IoResult sendText(const std::string& line) override {
        sent.push_back(line);if(writeHook)writeHook();IoResult r{};r.status=fail?NetStatus::NetworkError:NetStatus::Ok;return r;
    }
};
inline ServerMessage reply(std::string cmd="",std::string status="ok"){
    ServerMessage m;m.type=MsgType::Response;m.cmd=std::move(cmd);m.status=std::move(status);return m;
}
struct Fixture {
    Peer peer;Sender sender{peer};WorldState world;std::string team="T";Behavior behavior{sender,world,team};
    Fixture(){world.mapWidth=10;world.mapHeight=10;world.player.level=7;world.player.inventory.nourriture=4;}
    void plan(int distance=7){
        behavior.refreshVision();auto v=reply("voir");VisionTile food;food.localX=7;food.localY=distance;food.items={"nourriture"};
        v.vision=std::vector<VisionTile>{VisionTile{},food};sender.processResponse(v);
        behavior.refreshInventory();auto i=reply("inventaire");i.inventory=world.player.inventory;sender.processResponse(i);
        peer.sent.clear();behavior.tickCollectFood();
    }
    void drain(){int limit=100;while(sender.pendingCount()&&--limit)sender.processResponse(reply());PC_CHECK(limit>0);}
};
inline void slidingWindow(){
    Peer p;Sender s(p);std::vector<int> order;
    for(int i=0;i<40;++i)PC_CHECK(s.submit("avance",[&,i](const ServerMessage&){order.push_back(i);}).ok());
    PC_CHECK(p.sent.size()==10&&s.pendingCount()==10&&s.queuedCount()==30&&!s.hasFailed());
    for(int i=0;i<40;++i){s.processResponse(reply());PC_CHECK(order.size()==static_cast<std::size_t>(i+1)&&order.back()==i);PC_CHECK(s.pendingCount()<=10);}
    PC_CHECK(s.idle()&&p.sent.size()==40);
}
inline void localQueueBound(){
    Peer p;Sender s(p);for(int i=0;i<74;++i)PC_CHECK(s.submit("avance",{}).ok());
    PC_CHECK(s.queuedCount()==64);PC_CHECK(s.submit("droite",{}).code==ErrorCode::WouldBlock&&!s.hasFailed());
    s.processResponse(reply());PC_CHECK(s.submit("droite",{}).ok());
}
inline void atomicRegistration(){
    Peer p;Sender s(p);int n=0;p.writeHook=[&]{PC_CHECK(s.pendingCount()==1);s.processResponse(reply());};
    PC_CHECK(s.submit("avance",[&](const ServerMessage&){++n;}).ok());PC_CHECK(n==1&&s.idle());
}
inline void cancelBothQueues(){
    Peer p;Sender s(p);int n=0;
    for(int i=0;i<40;++i)s.submit("avance",[&](const ServerMessage& m){PC_CHECK(m.status=="cancelled");++n;});
    s.cancelAll();PC_CHECK(n==40&&s.pendingCount()==10&&s.queuedCount()==0);
    for(int i=0;i<10;++i){s.processResponse(reply());}
    PC_CHECK(n==40&&p.sent.size()==10&&s.idle());
}
inline void cancellationBeforeRefill(){
    Peer p;Sender s(p);s.submit("avance",[&](const ServerMessage&){s.abandonSpatialCommands();});
    for(int i=0;i<20;++i)s.submit("avance",{});
    s.processResponse(reply());PC_CHECK(p.sent.size()==10&&s.queuedCount()==0&&s.pendingCount()==9);
}
inline void cancellationReentry(){
    Peer p;Sender s(p);int n=0;
    s.submit("avance",[&](const ServerMessage&){s.submit("voir",[&](const ServerMessage&){++n;});});
    s.cancelAll();PC_CHECK(s.pendingCount()==2&&p.sent.back()=="voir\n");
    s.processResponse(reply());PC_CHECK(n==0);s.processResponse(reply("voir"));PC_CHECK(n==1);
}
inline void progressKeepsSlot(){
    Peer p;Sender s(p);int n=0;s.submit("incantation",[&](const ServerMessage&){++n;});
    for(int i=0;i<12;++i)s.submit("avance",{});
    s.processResponse(reply("incantation","in_progress"));PC_CHECK(n==1&&s.pendingCount()==10&&p.sent.size()==10);
    s.processResponse(reply("incantation"));PC_CHECK(n==2&&p.sent.size()==11);
}
inline void typedMismatchFailsClosed(){
    Peer p;Sender s(p);for(int i=0;i<12;++i)s.submit("avance",{});
    s.processResponse(reply("voir"));PC_CHECK(s.hasFailed()&&p.sent.size()==10&&s.queuedCount()==2);
}
inline void partialWriteFailure(){
    Peer p;Sender s(p);for(int i=0;i<12;++i)s.submit("avance",{});
    p.fail=true;s.processResponse(reply());PC_CHECK(s.hasFailed()&&p.sent.size()==11);PC_CHECK(!s.submit("voir",{}).ok());
}
inline void closedReset(){
    Peer p;Sender s(p);for(int i=0;i<12;++i)s.submit("avance",{});
    p.close();s.resetConnection();PC_CHECK(s.idle()&&!s.hasFailed());PC_CHECK(s.submit("voir",{}).ok());
}
inline void navigationActuallyPipelines(){
    Fixture f;f.plan();PC_CHECK(f.peer.sent.size()==10&&f.sender.pendingCount()==10&&f.sender.queuedCount()==6);
    PC_CHECK(f.world.player.x==0&&f.world.player.y==0&&f.world.player.orientation==Orientation::N);
    f.sender.processResponse(reply());PC_CHECK(f.world.player.orientation==Orientation::E&&f.world.player.x==0);
    f.drain();PC_CHECK(f.peer.sent.size()==16&&f.world.player.x==7&&f.world.player.y==3&&f.world.player.orientation==Orientation::N);
}
inline void visionIsBarrier(){
    Fixture f;f.plan();while(f.sender.pendingCount()>1||f.sender.queuedCount())f.sender.processResponse(reply());
    auto sent=f.peer.sent.size();f.behavior.tick(1000);PC_CHECK(f.peer.sent.size()==sent);
    f.sender.processResponse(reply());f.behavior.tick(1001);PC_CHECK(f.peer.sent.back()=="voir\n");
}
inline void koDropsUnsentPlan(){
    Fixture f;f.plan();f.sender.processResponse(reply("","ko"));
    PC_CHECK(f.sender.queuedCount()==0&&f.sender.pendingCount()==9&&f.peer.sent.size()==10);
    f.drain();PC_CHECK(f.peer.sent.size()==10&&f.world.player.x==9&&f.world.player.y==3&&f.world.player.orientation==Orientation::W);
    f.behavior.tick(1000);PC_CHECK(f.peer.sent.back()=="voir\n");
}
inline void pushDropsUnsentPlan(){
    Fixture f;f.plan();f.behavior.onDisplacement(3);
    PC_CHECK(f.sender.queuedCount()==0&&f.sender.pendingCount()==10);f.drain();
    PC_CHECK(f.peer.sent.size()==10&&f.world.player.x==8&&f.world.player.y==9&&f.world.player.orientation==Orientation::N);
}
inline void rallyDropsUnsentPlan(){
    Fixture f;f.plan();ServerMessage m;m.type=MsgType::Broadcast;m.messageText="RALLY:T:7:123";m.broadcastDirection=0;
    f.behavior.onBroadcast(m);PC_CHECK(f.sender.queuedCount()==0&&f.sender.pendingCount()==10);
    f.drain();PC_CHECK(f.peer.sent.size()==10&&f.behavior.getState()==AIState::MovingToRally);
}
inline void nonspatialSurvivesPush(){
    Fixture f;int fork=0,slots=0;for(int i=0;i<10;++i)f.sender.submit("avance",{});
    f.sender.submit("fork",[&](const ServerMessage&){++fork;});
    f.sender.submit("connect_nbr",[&](const ServerMessage&){++slots;});
    f.behavior.onDisplacement(1);f.drain();PC_CHECK(fork==1&&slots==1&&f.sender.idle());
}
inline void invalidLinesDoNotOwnSlots(){
    Peer p;Sender s(p);for(const std::string line:{""," avance","avance\nvoir","droite\r"})PC_CHECK(!s.submit(line,{}).ok());
    PC_CHECK(s.idle()&&p.sent.empty()&&!s.hasFailed());
}
inline void callbackSubmissionOrder(){
    Peer p;Sender s(p);s.submit("avance",[&](const ServerMessage&){s.submit("voir",{});});
    for(int i=0;i<12;++i)s.submit("droite",{});
    s.processResponse(reply());PC_CHECK(p.sent.back()=="droite\n");
    for(int i=0;i<12;++i){s.processResponse(reply());}
    PC_CHECK(p.sent.back()=="voir\n");s.processResponse(reply("voir"));PC_CHECK(s.idle());
}
inline void deferredBarrierRetries(){
    Fixture f;for(int i=0;i<74;++i)PC_CHECK(f.sender.submit("broadcast filler",{}).ok());
    f.behavior.refreshVision();PC_CHECK(f.sender.queuedCount()==64);f.sender.processResponse(reply());f.behavior.tick(100);
    for(int i=1;i<74;++i)f.sender.processResponse(reply());
    PC_CHECK(f.peer.sent.back()=="voir\n"&&f.sender.pendingCount()==1);
    auto v=reply("voir");v.vision=std::vector<VisionTile>{VisionTile{}};f.sender.processResponse(v);
    PC_CHECK(!f.behavior.isVisionStale()&&f.sender.idle());
}
inline void longPlanRetainsUnsentTail(){
    Fixture f;f.plan(60);PC_CHECK(f.sender.pendingCount()==10&&f.sender.queuedCount()==32);
    for(int i=0;i<69;++i){
        PC_CHECK(f.sender.pendingCount()>0&&f.sender.pendingCount()<=10&&f.sender.queuedCount()<=32);
        f.behavior.tick(100+i);f.sender.processResponse(reply());
    }
    PC_CHECK(f.peer.sent.size()==69&&f.world.player.x==7&&f.world.player.y==0);
    f.behavior.tick(200);PC_CHECK(f.peer.sent.back()=="voir\n");
}
using Case=std::pair<const char*,void(*)()>;
inline const std::array<Case,20> cases={{{"forty submissions drain FIFO through ten slots",slidingWindow},
{"bounded local queue provides retryable backpressure",localQueueBound},{"reply registration precedes transport write",atomicRegistration},
{"cancellation handles both sent and unsent work once",cancelBothQueues},{"callbacks invalidate before refill",cancellationBeforeRefill},
{"cancellation callback can submit new work",cancellationReentry},{"incantation progress retains its slot",progressKeepsSlot},
{"typed mismatch fails closed without pumping",typedMismatchFailsClosed},{"partial write failure stops pumping",partialWriteFailure},
{"closed connection reset drops both queues",closedReset},{"behaviour sends a real movement window without speculative state",navigationActuallyPipelines},
{"vision decisions wait for the whole movement batch",visionIsBarrier},{"ko discards unsent steps and reconciles sent ones",koDropsUnsentPlan},
{"push discards unsent steps and reconciles sent ones",pushDropsUnsentPlan},{"rally cancels unsent steps without premature HERE",rallyDropsUnsentPlan},
{"fork and connect_nbr survive spatial invalidation",nonspatialSurvivesPush},{"invalid command lines own no slots",invalidLinesDoNotOwnSlots},
{"callback submissions do not overtake queued work",callbackSubmissionOrder},{"behaviour retries a barrier after local backpressure",deferredBarrierRetries},
{"long movement plan retains and refills its bounded unsent tail",longPlanRetainsUnsentTail}}};
#undef PC_CHECK
}
