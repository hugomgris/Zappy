#include "displacement_cases.hpp"
#include "helpers/Logger.hpp"
#include <iostream>
int main() {
    Logger::setLevel(LogLevel::Error);
    int failures=0;
    for(const auto& [name,fn] : DisplacementCases::cases) {
        try { fn(); std::cout << "PASS " << name << '\n'; }
        catch(const std::exception& e) { ++failures; std::cerr << "FAIL " << name << ": " << e.what() << '\n'; }
    }
    std::cout << DisplacementCases::cases.size() << " recovery cases, " << failures << " failures\n";
    return failures ? 1 : 0;
}
