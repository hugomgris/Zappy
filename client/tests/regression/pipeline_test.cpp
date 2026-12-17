#include "pipeline_cases.hpp"
#include "helpers/Logger.hpp"
#include <iostream>
int main(){Logger::setLevel(LogLevel::Error);int failures=0;
for(const auto& [name,fn]:PipelineCases::cases){try{fn();std::cout<<"PASS "<<name<<'\n';}catch(const std::exception& e){++failures;std::cerr<<"FAIL "<<name<<": "<<e.what()<<'\n';}}
std::cout<<PipelineCases::cases.size()<<" pipeline cases, "<<failures<<" failures\n";return failures?1:0;}
