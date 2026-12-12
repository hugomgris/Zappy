#include <gtest/gtest.h>
#include "../../srcs/protocol/MessageParser.hpp"
#include "../../incs/DataStructs.hpp"
#include "../../srcs/helpers/Logger.hpp"

TEST(MessageParserTest, BienvenueResponse) {
	ServerMessage msg = MessageParser::parse("BIENVENUE");
	EXPECT_EQ(msg.type, MsgType::Bienvenue);
}

TEST(MessageParserTest, VoirOneTile) {
	const std::string raw = "{player nourriture phiras sibur}";
	ServerMessage msg = MessageParser::parse(raw);

	ASSERT_EQ(msg.type, MsgType::Response);
	ASSERT_EQ(msg.cmd, "voir");
	ASSERT_TRUE(msg.vision.has_value());

	const auto& tiles = msg.vision.value();
	ASSERT_EQ(static_cast<int>(tiles.size()), 1);

	EXPECT_EQ(tiles[0].distance, 0);
	EXPECT_EQ(tiles[0].localX,   0);
	EXPECT_EQ(tiles[0].localY,   0);
	EXPECT_EQ(tiles[0].playerCount, 1);
	EXPECT_TRUE(tiles[0].hasItem("phiras"));
	EXPECT_TRUE(tiles[0].hasItem("sibur"));
	EXPECT_TRUE(tiles[0].hasItem("nourriture"));
}

TEST(MessageParserTest, VoirFourTiles) {
	const std::string raw = "{player, linemate, sibur phiras, }";
	ServerMessage msg = MessageParser::parse(raw);

	ASSERT_TRUE(msg.vision.has_value());
	const auto& tiles = msg.vision.value();
	ASSERT_EQ(static_cast<int>(tiles.size()), 4);

	EXPECT_EQ(tiles[0].distance, 0);
	EXPECT_EQ(tiles[0].localX,   0);

	EXPECT_EQ(tiles[1].distance, 1);
	EXPECT_EQ(tiles[1].localX,  -1);
	EXPECT_TRUE(tiles[1].hasItem("linemate"));

	EXPECT_EQ(tiles[2].distance, 1);
	EXPECT_EQ(tiles[2].localX,   0);
	EXPECT_TRUE(tiles[2].hasItem("sibur"));
	EXPECT_TRUE(tiles[2].hasItem("phiras"));

	EXPECT_EQ(tiles[3].distance, 1);
	EXPECT_EQ(tiles[3].localX,  +1);
	EXPECT_EQ(static_cast<int>(tiles[3].items.size()), 0);
}

TEST(MessageParserTest, InventaireResponse) {
	const std::string raw =
		"{nourriture 5, linemate 1, deraumere 0, sibur 2, mendiane 0, phiras 3, thystame 0}";

	ServerMessage msg = MessageParser::parse(raw);

	ASSERT_EQ(msg.type, MsgType::Response);
	ASSERT_EQ(msg.cmd, "inventaire");
	ASSERT_TRUE(msg.isOk());
	ASSERT_TRUE(msg.inventory.has_value());

	const auto& inv = msg.inventory.value();
	EXPECT_EQ(inv.nourriture, 5);
	EXPECT_EQ(inv.linemate,   1);
	EXPECT_EQ(inv.deraumere,  0);
	EXPECT_EQ(inv.sibur,      2);
	EXPECT_EQ(inv.mendiane,   0);
	EXPECT_EQ(inv.phiras,     3);
	EXPECT_EQ(inv.thystame,   0);
}

TEST(MessageParserTest, BroadcastWithDirection) {
	ServerMessage msg = MessageParser::parse("message 3,regroup now");

	ASSERT_EQ(msg.type, MsgType::Broadcast);
	ASSERT_TRUE(msg.messageText.has_value());
	ASSERT_TRUE(msg.broadcastDirection.has_value());

	EXPECT_EQ(msg.messageText.value(),       "regroup now");
	EXPECT_EQ(msg.broadcastDirection.value(), 3);
}

TEST(MessageParserTest, DeathAndIncantationAndConnectNbr) {
	ServerMessage mort = MessageParser::parse("mort");
	EXPECT_TRUE(mort.isDeath());

	ServerMessage inc = MessageParser::parse("elevation en cours");
	EXPECT_EQ(inc.type, MsgType::Response);
	EXPECT_EQ(inc.cmd, "incantation");
	EXPECT_TRUE(inc.isInProgress());

	ServerMessage lvl = MessageParser::parse("niveau actuel : 2");
	EXPECT_EQ(lvl.type, MsgType::Event);
	EXPECT_TRUE(lvl.isLevelUp());

	ServerMessage slots = MessageParser::parse("7");
	EXPECT_EQ(slots.type, MsgType::Response);
	EXPECT_EQ(slots.cmd, "connect_nbr");
	ASSERT_TRUE(slots.connectNbr.has_value());
	EXPECT_EQ(slots.connectNbr.value(), 7);
}
