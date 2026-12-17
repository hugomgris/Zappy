#include "hatch_cases.hpp"
#include "helpers/Logger.hpp"
#include <iostream>
int main() {
    Logger::setLevel(LogLevel::Error);
    int failures=0;
    for(const auto& [name,fn] : HatchCases::cases) {
        try { fn(); std::cout << "PASS " << name << '\n'; }
        catch(const std::exception& e) { ++failures; std::cerr << "FAIL " << name << ": " << e.what() << '\n'; }
    }
    std::cout << HatchCases::cases.size() << " hatch timing cases, " << failures << " failures\n";
    return failures ? 1 : 0;
}
