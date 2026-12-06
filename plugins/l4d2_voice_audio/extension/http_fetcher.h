#ifndef _INCLUDE_HTTP_FETCHER_H_
#define _INCLUDE_HTTP_FETCHER_H_

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

struct HttpFetchResult
{
	bool success = false;
	bool tooLarge = false;
	long statusCode = 0;
	std::string error;
	std::string finalUrl;
	std::vector<uint8_t> body;
};

/**
 * Validates that URL uses http:// or https:// and does not target loopback,
 * private LAN, or link-local addresses (SSRF defense).
 */
bool ValidateExternalHttpUrl(const std::string &url, std::string &errOut);

/**
 * Downloads an HTTP/HTTPS resource into memory with redirect following,
 * timeouts, max size cap, and atomic cancellation support.
 */
HttpFetchResult FetchUrlToMemory(
	const std::string &url,
	size_t maxBytes,
	const std::atomic<bool> &cancelFlag,
	const std::string &referer = "",
	const std::string &cookie = ""
);

/**
 * Fetches response Set-Cookie headers via HEAD request (e.g. bilibili.com buvid3/b_nut).
 */
bool FetchResponseCookies(
	const std::string &url,
	const std::atomic<bool> &cancelFlag,
	std::string &cookieOut,
	std::string &errOut
);

/**
 * Resolves HTTP redirects (e.g. b23.tv short links) and returns the final URL.
 */
bool ResolveRedirectLocation(
	const std::string &url,
	const std::atomic<bool> &cancelFlag,
	std::string &finalUrlOut,
	std::string &errOut
);

#endif // _INCLUDE_HTTP_FETCHER_H_
