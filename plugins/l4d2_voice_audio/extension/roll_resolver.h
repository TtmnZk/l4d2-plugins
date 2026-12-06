#ifndef _INCLUDE_ROLL_RESOLVER_H_
#define _INCLUDE_ROLL_RESOLVER_H_

#include <atomic>
#include <string>
#include <vector>

struct RollCandidate
{
	std::string title;
	std::vector<std::string> urls; // direct HTTP(S) URLs, or single "bili://BV..." URI
	std::string referer;
};

/**
 * Validates syntax and optional custom template URL for a virtual roll:// URI.
 * Supported targets: roll://osu[?tpl=...], roll://wy[?tpl=...], roll://bili
 */
bool ValidateRollUri(const std::string &rollUri, std::string &errOut);

/**
 * Fetches live site charts/lists and returns shuffled playable candidates
 * for automatic fallback/retry on the worker thread.
 */
bool ResolveRollCandidates(
	const std::string &rollUri,
	const std::atomic<bool> &cancelFlag,
	std::vector<RollCandidate> &outCandidates,
	std::string &errOut
);

#endif // _INCLUDE_ROLL_RESOLVER_H_
