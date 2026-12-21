#include <gtest/gtest.h>
#include "../../incs/ProcessSeed.hpp"

#include <array>
#include <vector>
#include <sys/wait.h>
#include <unistd.h>

// The rally logic draws three numbers per client from rand(): selfId (the leader de-duplicates
// HERE by it), the election jitter, and the leader nonce. When the client never seeded rand(),
// every process drew the identical triple (789383, 600, 592777), so at level 4 the leader saw a
// single distinct peer and the whole game stopped there.
//
// Each child below stands for one client process: seed the way main() does, then draw the same
// numbers Behavior draws, and report them to the parent.
namespace {

std::array<int, 3> drawLikeAClient() {
	std::array<int, 3> v;
	v[0] = (std::rand() % 900000) + 100000;   // selfId
	v[1] = (std::rand() % 8) * 100;           // jitter ms
	v[2] = (std::rand() % 900000) + 100000;   // leader nonce
	return v;
}

// Starts a "client process": fork, seed as main() does (or not), draw, send the numbers back.
std::array<int, 3> runFakeClient(bool seed) {
	int fds[2];
	EXPECT_EQ(pipe(fds), 0);
	pid_t pid = fork();
	if (pid == 0) {
		close(fds[0]);
		if (seed)
			seedProcessRandom();
		else
			std::srand(1);                        // what an unseeded process effectively had
		auto v = drawLikeAClient();
		ssize_t w = write(fds[1], v.data(), sizeof(v));
		(void)w;
		_exit(0);
	}
	close(fds[1]);
	std::array<int, 3> v{-1, -1, -1};
	ssize_t r = read(fds[0], v.data(), sizeof(v));
	(void)r;
	close(fds[0]);
	int status = 0;
	waitpid(pid, &status, 0);
	return v;
}

} // namespace

TEST(ProcessSeed, UnseededProcessesDrawIdenticalNumbers_TheBug) {
	// Documents the failure this guards against: this is exactly what the client did.
	auto a = runFakeClient(false);
	auto b = runFakeClient(false);
	EXPECT_EQ(a, b);
	EXPECT_EQ(a[0], 789383);   // the selfId every client had
	EXPECT_EQ(a[2], 592777);   // the nonce both team2 leaders drew
}

TEST(ProcessSeed, SeededProcessesDrawDifferentSelfIdAndNonce) {
	// Many clients, as in the 6-team probe: none may share a selfId or a nonce.
	constexpr int kClients = 30;
	std::vector<std::array<int, 3>> draws;
	for (int i = 0; i < kClients; ++i)
		draws.push_back(runFakeClient(true));

	for (int i = 0; i < kClients; ++i) {
		for (int j = i + 1; j < kClients; ++j) {
			EXPECT_NE(draws[i][0], draws[j][0]) << "clients " << i << " and " << j << " share a selfId";
			EXPECT_NE(draws[i][2], draws[j][2]) << "clients " << i << " and " << j << " share a nonce";
		}
	}
	// And they must not all have drawn the numbers an unseeded process draws.
	for (const auto& d : draws)
		EXPECT_NE(d[0], 789383);
}
