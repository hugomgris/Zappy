#pragma once

#include <string>

struct Arguments {
	std::string		teamName = "";
	int				port = -1;
	std::string		hostname = "localhost";
	std::string		key = "SOME_KEY";
	bool			forkEnabled = true;
	bool			debug = false;
	bool			help = false;
};
