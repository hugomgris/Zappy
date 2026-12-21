#pragma once

#include <chrono>
#include <cstdlib>
#include <random>
#include <unistd.h>

// Every client process must draw its OWN random numbers.
//
// Without a seed, rand() starts from the same state in every process, so all clients got the
// same rally selfId, the same election jitter and the same leader nonce. The leader
// de-duplicates HERE confirmations by selfId (so it counted one peer, never the three it needs
// at level 4), and two simultaneous leaders could never break a nonce tie.
//
// random_device alone is not guaranteed to differ everywhere, so mix in the pid and the clock.
// Call once, at the start of main(), before any Behavior is created.
inline void seedProcessRandom() {
	unsigned seed = static_cast<unsigned>(std::random_device{}());
	seed ^= static_cast<unsigned>(getpid()) * 2654435761u;
	seed ^= static_cast<unsigned>(std::chrono::steady_clock::now().time_since_epoch().count());
	std::srand(seed);
}
