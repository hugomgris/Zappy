#include "agent/Navigator.hpp"
#include "helpers/Logger.hpp"
#include <algorithm>
#include <array>
#include <cstdlib>
#include <iostream>
#include <string>
#include <vector>

// Link the actual server game.c with section garbage collection. No copied
// direction implementation or live server is used by this deterministic test.
extern "C" int compute_broadcast_direction(int, int, int, int, int, int, int);

namespace {
int checks = 0, failures = 0;
void check(bool condition, const std::string& context) {
    ++checks;
    if (!condition) {
        if (failures < 8) std::cerr << "FAIL " << context << '\n';
        ++failures;
    }
}
int wrap(int x, int size) { return (x % size + size) % size; }
int distance(int x, int y, int ex, int ey, int width, int height) {
    int dx = std::abs(x - ex), dy = std::abs(y - ey);
    return std::min(dx, width - dx) + std::min(dy, height - dy);
}
struct Pose { int x, y, facing; };
Pose execute(Pose p, const std::vector<NavCmd>& commands, int width, int height) {
    // Independent world-axis convention, not Navigator::localToWorldDelta.
    constexpr int dx[] = {0, 1, 0, -1}, dy[] = {-1, 0, 1, 0};
    for (auto c : commands) {
        if (c == NavCmd::TurnLeft) p.facing = (p.facing + 3) % 4;
        else if (c == NavCmd::TurnRight) p.facing = (p.facing + 1) % 4;
        else {
            p.x = wrap(p.x + dx[p.facing], width);
            p.y = wrap(p.y + dy[p.facing], height);
        }
    }
    return p;
}
void canonicalPlans() {
    using N = NavCmd;
    const std::array<std::vector<N>, 9> expected = {{
        {}, {N::Forward}, {N::Forward}, {N::TurnLeft, N::Forward},
        {N::TurnLeft, N::Forward}, {N::TurnRight, N::TurnRight, N::Forward},
        {N::TurnRight, N::Forward}, {N::TurnRight, N::Forward}, {N::Forward}
    }};
    for (int facing = 0; facing < 4; ++facing) {
        for (int sector = 0; sector <= 8; ++sector)
            check(Navigator::planApproachDirection(sector, static_cast<Orientation>(facing)) == expected[sector],
                  "canonical sector=" + std::to_string(sector) + " facing=" + std::to_string(facing));
        for (int sector : {-99, -1, 9, 99})
            check(Navigator::planApproachDirection(sector, static_cast<Orientation>(facing)).empty(),
                  "invalid sector=" + std::to_string(sector));
    }
}
void canonicalServerDirections() {
    // Subject: front, front-left, left, back-left, back, back-right,
    // right, front-right. Independent local (right, forward) samples.
    constexpr int right[] = {0, -2, -2, -2, 0, 2, 2, 2};
    constexpr int forward[] = {2, 2, 0, -2, -2, -2, 0, 2};
    for (int f = 0; f < 4; ++f) for (int k = 1; k <= 8; ++k) {
        int r = right[k-1], a = forward[k-1], dx = 0, dy = 0;
        switch (f) {
            case 0: dx = r; dy = -a; break;
            case 1: dx = a; dy = r; break;
            case 2: dx = -r; dy = a; break;
            case 3: dx = -a; dy = -r; break;
        }
        check(compute_broadcast_direction(5, 5, f, 5+dx, 5+dy, 11, 11) == k,
              "server subject sector=" + std::to_string(k) + " facing=" + std::to_string(f));
    }
}
void exhaustiveServerClientPair() {
    // Odd/even dimensions, half-map ties, seams/corners and degenerate axes.
    const std::array<std::array<int, 2>, 5> boards = {{{1,1}, {1,7}, {6,1}, {7,9}, {8,10}}};
    for (auto board : boards) {
        int width = board[0], height = board[1];
        int beforeChecks = checks, beforeFailures = failures;
        for (int y = 0; y < height; ++y) for (int x = 0; x < width; ++x)
        for (int ey = 0; ey < height; ++ey) for (int ex = 0; ex < width; ++ex)
        for (int f = 0; f < 4; ++f) {
            int k = compute_broadcast_direction(x, y, f, ex, ey, width, height);
            auto plan = Navigator::planApproachDirection(k, static_cast<Orientation>(f));
            Pose after = execute({x, y, f}, plan, width, height);
            int before = distance(x, y, ex, ey, width, height);
            bool good = before == 0 ? plan.empty() :
                (!plan.empty() && distance(after.x, after.y, ex, ey, width, height) == before - 1);
            check(good, "paired board=" + std::to_string(width) + "x" + std::to_string(height) +
                  " listener=" + std::to_string(x) + "," + std::to_string(y) +
                  " emitter=" + std::to_string(ex) + "," + std::to_string(ey) +
                  " facing=" + std::to_string(f) + " sector=" + std::to_string(k));
        }
        std::cout << "Board " << width << 'x' << height << ": " << checks-beforeChecks
                  << " paired checks, " << failures-beforeFailures << " failures\n";
    }
}
}
int main() {
    Logger::setLevel(LogLevel::Error);
    canonicalPlans(); canonicalServerDirections(); exhaustiveServerClientPair();
    std::cout << checks << " steering checks, " << failures << " failures\n";
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
