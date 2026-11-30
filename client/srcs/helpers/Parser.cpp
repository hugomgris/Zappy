#include "Parser.hpp"
#include "../../incs/CheckedParse.hpp"

Result Parser::parseArguments(char** argv, Arguments& parsedArguments) {
	std::vector<std::string> args;
	for (int i = 1; argv[i]; ++i) {
		args.push_back(std::string(argv[i]));
	}

	for (size_t i = 0; i < args.size(); ++i) {
		const std::string& arg = args[i];

		if (arg == "--no-fork") {
			parsedArguments.forkEnabled = false;
			continue;
		}

		if (arg == "--debug") {
			parsedArguments.debug = true;
			continue;
		}

		if (arg == "--help") {
			parsedArguments.help = true;
			continue;
		}

		if (arg == "-n" || arg == "-p" || arg == "-h" || arg == "--key") {
			if (i + 1 >= args.size()) {
				return Result::failure(ErrorCode::InvalidArgs, "Error: Missing value for argument: " + arg);
			}
			const std::string& value = args[i + 1];
			if (arg == "-n") {
				parsedArguments.teamName = value;
			} else if (arg == "-p") {
				std::optional<int> port = parseInt(value, 1, 65535);
				if (!port) {
					return Result::failure(ErrorCode::InvalidArgs, "Error: Invalid port (expected 1-65535): " + value);
				}
				parsedArguments.port = *port;
			} else if (arg == "-h") {
				parsedArguments.hostname = value;
			} else if (arg == "--key") {
				parsedArguments.key = value;
			}
			++i;
			continue;
		}

		return Result::failure(ErrorCode::InvalidArgs, "Error: Unrecognized argument: " + arg);
	}

	return Result::success();
}

Result Parser::evaluateArguments(Arguments& parsedArguments) {
	if (parsedArguments.teamName.empty()) {
		return Result::failure(ErrorCode::MissingArgs, "Error: Missing required argument: team name");
	} else if (parsedArguments.port == -1) {
		return Result::failure(ErrorCode::MissingArgs, "Error: Missing required argument: port");
	}

	return Result::success();
}

void Parser::printParsedArguments(Arguments& parsedArguments) {
	Logger::debug("Parsed arguments:");
	Logger::debug("teamname: " + parsedArguments.teamName);
	Logger::debug("port: " + std::to_string(parsedArguments.port));
	Logger::debug("hostname: " + parsedArguments.hostname);
	Logger::debug(std::string("fork enabled: ") + (parsedArguments.forkEnabled ? "true" : "false"));
}

void Parser::printUsage() {
	std::cout << "Usage: ./client -n <team> -p <port> [-h <hostname>] [--no-fork] [--debug] [--key <key>]" << std::endl
				<< "  -n <team>      Name of the team (required)" << std::endl
				<< "  -p <port>      Port number, 1-65535 (required)" << std::endl
				<< "  -h <hostname>  Server host (default: localhost)" << std::endl
				<< "  --no-fork      Never fork new players (default: forking enabled)" << std::endl
				<< "  --debug        Verbose logging" << std::endl
				<< "  --key <key>    Server key (default: SOME_KEY)" << std::endl
				<< "  --help         Show this help" << std::endl;
}
