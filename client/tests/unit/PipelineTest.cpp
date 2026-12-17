#include <gtest/gtest.h>
#include "../regression/pipeline_cases.hpp"
class PipelineTest:public ::testing::TestWithParam<int>{};
TEST_P(PipelineTest,ProductionPipelineCase){const auto& e=PipelineCases::cases.at(static_cast<std::size_t>(GetParam()));EXPECT_NO_THROW(e.second())<<e.first;}
INSTANTIATE_TEST_SUITE_P(CoreFix05,PipelineTest,::testing::Range(0,20));
