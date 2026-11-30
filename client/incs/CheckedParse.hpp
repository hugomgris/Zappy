#pragma once

#include <charconv>
#include <climits>
#include <optional>
#include <string>
#include <string_view>

// Strict integer parsing that never throws.
// Rejects: empty input, leading/trailing characters (spaces, '+', "12abc"), overflow,
// and values outside [min, max]. Use this instead of std::stoi/atoi on any external
// input (CLI, server messages, broadcasts from other teams).
inline std::optional<int> parseInt(std::string_view text, int min = INT_MIN, int max = INT_MAX) {
	int value = 0;
	const char* first = text.data();
	const char* last = text.data() + text.size();
	if (first == last)
		return std::nullopt;
	auto [ptr, ec] = std::from_chars(first, last, value);
	if (ec != std::errc() || ptr != last)
		return std::nullopt;
	if (value < min || value > max)
		return std::nullopt;
	return value;
}
