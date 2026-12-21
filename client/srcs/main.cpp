#include "agent/Agent.hpp"
#include "helpers/Logger.hpp"
#include "helpers/Parser.hpp"
#include "../incs/Result.hpp"
#include "../incs/ProcessSeed.hpp"

#include <iostream>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <chrono>
#include <thread>

static volatile sig_atomic_t g_stop_requested = 0;

void signalHandler(int sig) {
	if (sig == SIGINT || sig == SIGTERM)
		g_stop_requested = 1;
}

int main(int argc, char **argv) {
	(void)argc;
	signal(SIGPIPE, SIG_IGN);
	signal(SIGCHLD, SIG_IGN); // to reap zombie processes (fork related)

	Arguments args;
	Result parseRes = Parser::parseArguments(argv, args);
	if (!parseRes.ok()) {
		std::cerr << parseRes.message << std::endl;
		Parser::printUsage();
		return 1;
	}
	if (args.help) {
		Parser::printUsage();
		return 0;
	}
	parseRes = Parser::evaluateArguments(args);
	if (!parseRes.ok()) {
		std::cerr << parseRes.message << std::endl;
		Parser::printUsage();
		return 1;
	}

	seedProcessRandom(); // see incs/ProcessSeed.hpp: without it every client draws the same numbers

	Logger::setLevel(args.debug ? LogLevel::Debug : LogLevel::Info);

	signal(SIGINT, signalHandler);
	signal(SIGTERM, signalHandler);

	Logger::info("Zappy Client starting...");
	Logger::info("Team: " + args.teamName);
	Logger::info("Fork enabled: " + std::string(args.forkEnabled ? "yes" : "no"));

	Agent agent(args.hostname, args.port, args.teamName, args.key);
	agent.setForkEnabled(args.forkEnabled);

	// EASY MODE CHECK
	const char* easyModeEnv = std::getenv("ZAPPY_EASY_ASCENSION");
	bool easyMode = (easyModeEnv && std::string(easyModeEnv) == "1");
	agent.setEasyMode(easyMode);
	if (easyMode) {
		Logger::info("Easy ascension mode enabled (ZAPPY_EASY_ASCENSION=1)");
	} else
		Logger::info("Normal mode enabled");

	Result res = agent.connect(Agent::CONNECT_TIMEOUT_MS);
	if (!res.ok()) {
		Logger::error("Failed to connect: " + res.message);
		return 1;
	}

	Logger::info("Connected! Starting main loop...");

	res = agent.run();
	if (!res.ok()) {
		Logger::error("Client error: " + res.message);
		return 1;
	}

	while (agent.isRunning()) {
		if (g_stop_requested) {
			Logger::info("Signal received. Shutting down...");
			agent.stop();
			break;
		}
		std::this_thread::sleep_for(std::chrono::milliseconds(100));
	}

	Logger::info("Client exited. Final level: " +
				std::to_string(agent.getState().player.level));

	return 0;
}
