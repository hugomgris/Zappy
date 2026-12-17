#include "MessageParser.hpp"
#include "../helpers/Logger.hpp"
#include "../../incs/CheckedParse.hpp"

#include <cctype>
#include <sstream>

namespace {

std::string trim(const std::string& s) {
	std::size_t start = 0;
	while (start < s.size() && std::isspace(static_cast<unsigned char>(s[start])))
		++start;
	std::size_t end = s.size();
	while (end > start && std::isspace(static_cast<unsigned char>(s[end - 1])))
		--end;
	return s.substr(start, end - start);
}

bool tryParseInventory(const std::string& inner, Inventory& out) {
	std::stringstream ss(inner);
	std::string part;
	int matched = 0;
	while (std::getline(ss, part, ',')) {
		std::istringstream ps(trim(part));
		std::string name;
		int count = 0;
		std::string extra;
		if (!(ps >> name >> count) || (ps >> extra))
			return false;
		if      (name == "nourriture") { out.nourriture = count; matched++; }
		else if (name == "linemate")   { out.linemate   = count; matched++; }
		else if (name == "deraumere")  { out.deraumere  = count; matched++; }
		else if (name == "sibur")      { out.sibur      = count; matched++; }
		else if (name == "mendiane")   { out.mendiane   = count; matched++; }
		else if (name == "phiras")     { out.phiras     = count; matched++; }
		else if (name == "thystame")   { out.thystame   = count; matched++; }
		else return false;
	}
	return matched > 0;
}

std::vector<VisionTile> parseVision(const std::string& inner) {
	std::vector<VisionTile> tiles;
	int currentLevel = 0;
	int tilesInLevel = 1;
	int tilesProcessed = 0;

	std::size_t pos = 0;
	while (true) {
		if (tilesProcessed >= tilesInLevel) {
			currentLevel++;
			tilesInLevel = 2 * currentLevel + 1;
			tilesProcessed = 0;
		}
		std::size_t comma = inner.find(',', pos);
		std::string seg = (comma == std::string::npos)
			? inner.substr(pos)
			: inner.substr(pos, comma - pos);

		VisionTile tile;
		tile.distance = currentLevel;
		tile.localX = tilesProcessed - currentLevel;
		tile.localY = currentLevel;

		std::istringstream iss(seg);
		std::string word;
		while (iss >> word) {
			if (word == "player")
				tile.playerCount++;
			else
				tile.items.push_back(word);
		}
		tiles.push_back(std::move(tile));
		tilesProcessed++;

		if (comma == std::string::npos)
			break;
		pos = comma + 1;
	}
	return tiles;
}

} // namespace

ServerMessage MessageParser::parse(const std::string& raw) {
	Logger::debug("RX: " + raw);
	ServerMessage msg;
	msg.raw = raw;

	std::string line = trim(raw);
	if (line.empty())
		return msg;

	if (line == "BIENVENUE") {
		msg.type = MsgType::Bienvenue;
		return msg;
	}

	if (line == "mort") {
		msg.type = MsgType::Response;
		msg.status = "died";
		return msg;
	}

	if (line == "ok" || line == "ko") {
		msg.type = MsgType::Response;
		msg.status = line;
		return msg;
	}

	if (line == "elevation en cours") {
		msg.type = MsgType::Response;
		msg.cmd = "incantation";
		msg.status = "in_progress";
		return msg;
	}

	const std::string lvlPrefix = "niveau actuel : ";
	if (line.rfind(lvlPrefix, 0) == 0) {
		msg.type = MsgType::Event;
		msg.cmd = "incantation";
		msg.status = "level_up";
		msg.arg = trim(line.substr(lvlPrefix.size()));
		return msg;
	}

	const std::string msgPrefix = "message ";
	if (line.rfind(msgPrefix, 0) == 0) {
		std::string rest = line.substr(msgPrefix.size());
		std::size_t comma = rest.find(',');
		if (comma != std::string::npos) {
			std::string dirStr = trim(rest.substr(0, comma));
			std::string text = rest.substr(comma + 1);
			msg.type = MsgType::Broadcast;
			msg.messageText = text;
			std::optional<int> dir = parseInt(dirStr, 0, 8);
			if (dir)
				msg.broadcastDirection = *dir;
			else
				Logger::warn("Failed to parse message direction: " + dirStr);
			return msg;
		}
	}

	// Subject spelling plus compatibility with this server's legacy colon form.
	for (const std::string& prefix : {std::string("deplacement "), std::string("deplacement: ")}) {
		if (line.rfind(prefix, 0) != 0) continue;
		auto direction = parseInt(trim(line.substr(prefix.size())), 1, 7);
		if (direction && (*direction % 2) == 1) {
			msg.type = MsgType::Event;
			msg.cmd = "deplacement";
			msg.status = std::to_string(*direction);
		}
		return msg;
	}

	if (line.front() == '{' && line.back() == '}') {
		std::string inner = line.substr(1, line.size() - 2);
		Inventory inv;
		if (tryParseInventory(inner, inv)) {
			msg.type = MsgType::Response;
			msg.cmd = "inventaire";
			msg.status = "ok";
			msg.inventory = inv;
			return msg;
		}
		msg.type = MsgType::Response;
		msg.cmd = "voir";
		msg.status = "ok";
		msg.vision = parseVision(inner);
		return msg;
	}

	if (auto slots = parseInt(line, 0)) {
		msg.type = MsgType::Response;
		msg.cmd = "connect_nbr";
		msg.status = "ok";
		msg.connectNbr = *slots;
		return msg;
	}

	Logger::warn("MessageParser: unrecognized plain-text line: " + line);
	return msg;
}
