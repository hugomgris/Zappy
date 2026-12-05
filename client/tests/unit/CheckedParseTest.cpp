#include <gtest/gtest.h>
#include "../../incs/CheckedParse.hpp"

TEST(CheckedParse, AcceptsPlainIntegers) {
	EXPECT_EQ(parseInt("0"), 0);
	EXPECT_EQ(parseInt("42"), 42);
	EXPECT_EQ(parseInt("-7"), -7);
	EXPECT_EQ(parseInt("8674"), 8674);
}

TEST(CheckedParse, RejectsEmptyAndGarbage) {
	EXPECT_FALSE(parseInt(""));
	EXPECT_FALSE(parseInt("xx"));
	EXPECT_FALSE(parseInt("12abc"));
	EXPECT_FALSE(parseInt("abc12"));
	EXPECT_FALSE(parseInt(" 12"));
	EXPECT_FALSE(parseInt("12 "));
	EXPECT_FALSE(parseInt("+5"));
	EXPECT_FALSE(parseInt("1.5"));
	EXPECT_FALSE(parseInt("-"));
}

TEST(CheckedParse, RejectsOverflow) {
	EXPECT_FALSE(parseInt("99999999999999999999"));
	EXPECT_FALSE(parseInt("2147483648"));
	EXPECT_EQ(parseInt("2147483647"), 2147483647);
}

TEST(CheckedParse, EnforcesRange) {
	EXPECT_EQ(parseInt("1", 1, 8), 1);
	EXPECT_EQ(parseInt("8", 1, 8), 8);
	EXPECT_FALSE(parseInt("0", 1, 8));
	EXPECT_FALSE(parseInt("9", 1, 8));
}
