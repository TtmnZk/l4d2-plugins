#ifndef _INCLUDE_BILIBILI_RESOLVER_H_
#define _INCLUDE_BILIBILI_RESOLVER_H_

#include <atomic>
#include <string>
#include <vector>

struct BilibiliResolvedAudio
{
	std::string title;
	std::vector<std::string> candidateUrls;
};

/**
 * Resolves a virtual bili:// URI into a display title and ordered DASH audio URLs.
 * Supported forms:
 *   bili://BV1GJ411x7h7
 *   bili://BV1GJ411x7h7?p=2
 *   bili://av170001
 *   bili://av170001?p=2
 *   bili://b23/https://b23.tv/xxxxxx
 */
bool ResolveBilibiliAudio(
	const std::string &biliUri,
	const std::atomic<bool> &cancelFlag,
	BilibiliResolvedAudio &out,
	std::string &errOut
);

#endif // _INCLUDE_BILIBILI_RESOLVER_H_
