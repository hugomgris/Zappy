#include <gtest/gtest.h>
#include "../regression/hatch_cases.hpp"
class HatchTimingTest : public ::testing::TestWithParam<int> {};
TEST_P(HatchTimingTest, ProductionHatchCase) {
    const auto& entry = HatchCases::cases.at(static_cast<std::size_t>(GetParam()));
    EXPECT_NO_THROW(entry.second()) << entry.first;
}
INSTANTIATE_TEST_SUITE_P(CoreFix04, HatchTimingTest, ::testing::Range(0, 12));
