#include <gtest/gtest.h>
#include "../../srcs/helpers/Parser.hpp"
#include "../../incs/DataStructs.hpp"
#include "../../srcs/helpers/Logger.hpp"

// NOTE: argv arrays are declared one slot larger than their initialiser list, so the
// last element is value-initialised to nullptr (argv must be nullptr-terminated).

TEST(Parser, ArgumentsAreCorrectlyParsedAndValidated_WhenGoodArgumentsFull) {
	const char *inputArguments[9] = {"Client", "-n", "alpha", "-p", "8674", "-h", "localhost", "--no-fork"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);

	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::Ok));

	EXPECT_EQ(parsedArguments.teamName, "alpha");
	EXPECT_EQ(parsedArguments.port, 8674);
	EXPECT_EQ(parsedArguments.hostname, "localhost");
	EXPECT_FALSE(parsedArguments.forkEnabled);

	parseResult = Parser::evaluateArguments(parsedArguments);
	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::Ok));
}

TEST(Parser, ArgumentsAreCorrectlyParsedAndValidated_WhenGoodArgumentsPartial) {
	const char *inputArguments[6] = {"Client", "-n", "alpha", "-p", "8674"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);

	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::Ok));

	EXPECT_EQ(parsedArguments.teamName, "alpha");
	EXPECT_EQ(parsedArguments.port, 8674);
	EXPECT_EQ(parsedArguments.hostname, "localhost");
	EXPECT_TRUE(parsedArguments.forkEnabled);
	EXPECT_EQ(parsedArguments.key, "SOME_KEY");

	parseResult = Parser::evaluateArguments(parsedArguments);
	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::Ok));
}

TEST(Parser, ParsesOptionalFlags_WhenDebugAndKeyGiven) {
	const char *inputArguments[9] = {"Client", "-n", "alpha", "-p", "8674", "--debug", "--key", "SECRET"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);

	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::Ok));
	EXPECT_TRUE(parsedArguments.debug);
	EXPECT_EQ(parsedArguments.key, "SECRET");
}

TEST(Parser, RejectsInputArguments_WhenBadFlag) {
	const char *inputArguments[9] = {"Client", "-a", "alpha", "-p", "8674", "-h", "localhost", "--no-fork"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);

	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::InvalidArgs));
}

TEST(Parser, RejectsInputArguments_WhenFlagMissesItsValue) {
	const char *inputArguments[6] = {"Client", "-n", "alpha", "-p"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);

	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::InvalidArgs));
}

TEST(Parser, RejectsInputArguments_WhenPortIsNotANumber) {
	const char *inputArguments[6] = {"Client", "-n", "alpha", "-p", "abc"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);

	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::InvalidArgs));
}

TEST(Parser, RejectsInputArguments_WhenPortIsOutOfRange) {
	const char *zero[6] = {"Client", "-n", "alpha", "-p", "0"};
	const char *big[6] = {"Client", "-n", "alpha", "-p", "70000"};

	Arguments a = {};
	EXPECT_EQ(static_cast<int>(Parser::parseArguments(const_cast<char**>(zero), a).code), static_cast<int>(ErrorCode::InvalidArgs));
	Arguments b = {};
	EXPECT_EQ(static_cast<int>(Parser::parseArguments(const_cast<char**>(big), b).code), static_cast<int>(ErrorCode::InvalidArgs));
}

TEST(Parser, ReportsMissingArguments_WhenTeamAndPortAbsent) {
	const char *inputArguments[8] = {"Client", "-h", "localhost", "--debug"};

	Arguments parsedArguments = {};
	Result parseResult = Parser::parseArguments(const_cast<char**>(inputArguments), parsedArguments);
	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::Ok));

	parseResult = Parser::evaluateArguments(parsedArguments);
	EXPECT_EQ(static_cast<int>(parseResult.code), static_cast<int>(ErrorCode::MissingArgs));
}
