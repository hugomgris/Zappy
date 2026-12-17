#include <gtest/gtest.h>
#include "../regression/displacement_cases.hpp"

class DisplacementRecoveryTest : public ::testing::TestWithParam<int> {};

TEST_P(DisplacementRecoveryTest, ProductionRecoveryCase) {
    const auto& entry = DisplacementCases::cases.at(static_cast<std::size_t>(GetParam()));
    EXPECT_NO_THROW(entry.second()) << entry.first;
}

INSTANTIATE_TEST_SUITE_P(CoreFix03, DisplacementRecoveryTest, ::testing::Range(0, 21));
