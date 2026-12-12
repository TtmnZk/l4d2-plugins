#include "http_fetcher.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <memory>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#endif
#include <curl/curl.h>

namespace
{
	std::string ToLowerAscii(std::string s)
	{
		for (char &ch : s)
		{
			ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
		}
		return s;
	}

	bool IsBlockedIPv4(uint32_t addrHostOrder)
	{
		const uint8_t b0 = (addrHostOrder >> 24) & 0xFF;
		const uint8_t b1 = (addrHostOrder >> 16) & 0xFF;

		if (b0 == 0 || b0 == 10 || b0 == 127)
			return true;
		if (b0 == 100 && (b1 >= 64 && b1 <= 127))
			return true;
		if (b0 == 169 && b1 == 254)
			return true;
		if (b0 == 172 && (b1 >= 16 && b1 <= 31))
			return true;
		if (b0 == 192 && b1 == 168)
			return true;
		if ((b0 == 198 && (b1 == 18 || b1 == 19)) || (b0 == 192 && b1 == 0)) return true;
		if (b0 >= 224)
			return true;
		return false;
	}

	bool IsBlockedIPv6(const struct in6_addr &addr)
	{
		const uint8_t *b = addr.s6_addr;
		bool ipv4Mapped = true;
		for (int i = 0; i < 10; ++i)
		{
			if (b[i] != 0)
			{
				ipv4Mapped = false;
				break;
			}
		}
		if (ipv4Mapped && b[10] == 0xFF && b[11] == 0xFF)
		{
			uint32_t ip4 = (uint32_t(b[12]) << 24) | (uint32_t(b[13]) << 16) |
			               (uint32_t(b[14]) << 8) | uint32_t(b[15]);
			return IsBlockedIPv4(ip4);
		}
		// Global unicast only, excluding 6to4 and Teredo.
		return (b[0] & 0xe0) != 0x20 || (b[0] == 0x20 && (b[1] == 2 ||
			(b[1] == 1 && b[2] == 0 && b[3] == 0)));
	}

	bool ExtractHostAndPort(const std::string &url, std::string &scheme, std::string &host, uint16_t &port, std::string &pathAndQuery)
	{
		std::string lower = ToLowerAscii(url);
		size_t schemeEnd = 0;
		if (lower.rfind("https://", 0) == 0)
		{
			scheme = "https";
			port = 443;
			schemeEnd = 8;
		}
		else if (lower.rfind("http://", 0) == 0)
		{
			scheme = "http";
			port = 80;
			schemeEnd = 7;
		}
		else
		{
			return false;
		}

		size_t slashPos = url.find('/', schemeEnd);
		std::string authority = (slashPos == std::string::npos)
			? url.substr(schemeEnd)
			: url.substr(schemeEnd, slashPos - schemeEnd);
		pathAndQuery = (slashPos == std::string::npos) ? "/" : url.substr(slashPos);

		if (authority.empty() || authority.find('@') != std::string::npos)
			return false;

		if (authority.front() == '[')
		{
			size_t closeBracket = authority.find(']');
			if (closeBracket == std::string::npos)
				return false;
			host = authority.substr(1, closeBracket - 1);
			if (closeBracket + 1 < authority.size() && authority[closeBracket + 1] == ':')
			{
				long p = std::strtol(authority.substr(closeBracket + 2).c_str(), nullptr, 10);
				if (p <= 0 || p > 65535) return false;
				port = static_cast<uint16_t>(p);
			}
		}
		else
		{
			size_t colonPos = authority.find(':');
			if (colonPos != std::string::npos)
			{
				host = authority.substr(0, colonPos);
				long p = std::strtol(authority.substr(colonPos + 1).c_str(), nullptr, 10);
				if (p <= 0 || p > 65535) return false;
				port = static_cast<uint16_t>(p);
			}
			else
			{
				host = authority;
			}
		}

		return !host.empty();
	}

	// Check the actual destination, including redirects and each DNS fallback.
	curl_socket_t OpenPublicSocket(void *, curlsocktype purpose, curl_sockaddr *address)
	{
		if (purpose != CURLSOCKTYPE_IPCXN) return CURL_SOCKET_BAD;
		if (address->family == AF_INET)
		{
			auto ip = reinterpret_cast<const sockaddr_in *>(&address->addr);
			if (IsBlockedIPv4(ntohl(ip->sin_addr.s_addr))) return CURL_SOCKET_BAD;
		}
		else if (address->family == AF_INET6)
		{
			auto ip = reinterpret_cast<const sockaddr_in6 *>(&address->addr);
			if (IsBlockedIPv6(ip->sin6_addr)) return CURL_SOCKET_BAD;
		}
		else return CURL_SOCKET_BAD;
		return socket(address->family, address->socktype, address->protocol);
	}

	std::string PickEffectiveReferer(const std::string &host, const std::string &explicitReferer)
	{
		if (!explicitReferer.empty())
		{
			return explicitReferer;
		}
		std::string lh = ToLowerAscii(host);
		if (lh.find("bilibili") != std::string::npos ||
			lh.find("bilivideo") != std::string::npos ||
			lh.find("hdslb") != std::string::npos ||
			lh.find("b23.tv") != std::string::npos)
		{
			return "https://www.bilibili.com/";
		}
		if (lh.find("ppy.sh") != std::string::npos ||
			lh.find("sayobot") != std::string::npos ||
			lh.find("catboy.best") != std::string::npos ||
			lh.find("osu.direct") != std::string::npos)
		{
			return "https://osu.ppy.sh/";
		}
		return "https://music.163.com/";
	}
} // namespace

bool ValidateExternalHttpUrl(const std::string &url, std::string &errOut)
{
	std::string scheme, host, path;
	uint16_t port = 0;
	if (!ExtractHostAndPort(url, scheme, host, port, path))
	{
		errOut = "Invalid HTTP/HTTPS URL";
		return false;
	}

	if (url.size() > 8192 || url.find_first_of("\r\n\\") != std::string::npos ||
		url.find('\0') != std::string::npos || ToLowerAscii(host) == "localhost")
	{
		errOut = "Invalid or local URL";
		return false;
	}
	return true;
}

namespace
{
	struct CurlWriteCtx
	{
		std::vector<uint8_t> *body;
		size_t maxBytes;
		const std::atomic<bool> *cancelFlag;
		bool tooLarge;
	};

	size_t CurlWriteCallback(char *ptr, size_t size, size_t nmemb, void *userdata)
	{
		auto *ctx = reinterpret_cast<CurlWriteCtx *>(userdata);
		if (ctx->cancelFlag->load(std::memory_order_relaxed))
		{
			return 0;
		}
		size_t total = size * nmemb;
		if (ctx->maxBytes == 0)
		{
			// Discard body when resolving redirects
			return total;
		}
		if (total > ctx->maxBytes - ctx->body->size())
		{
			ctx->tooLarge = true;
			return 0;
		}
		const uint8_t *bytes = reinterpret_cast<const uint8_t *>(ptr);
		try { ctx->body->insert(ctx->body->end(), bytes, bytes + total); }
		catch (...) { return 0; }
		return total;
	}

	int CurlProgressCallback(void *clientp, curl_off_t, curl_off_t, curl_off_t, curl_off_t)
	{
		auto *cancel = reinterpret_cast<const std::atomic<bool> *>(clientp);
		return cancel->load(std::memory_order_relaxed) ? 1 : 0;
	}

	size_t CurlSetCookieHeaderCallback(char *buffer, size_t size, size_t nitems, void *userdata)
	try
	{
		size_t total = size * nitems;
		auto *cookieOut = reinterpret_cast<std::string *>(userdata);
		if (total > 16384 - cookieOut->size()) return 0;
		std::string line(buffer, total);
		std::string lower = ToLowerAscii(line);
		if (lower.rfind("set-cookie:", 0) == 0)
		{
			std::string val = line.substr(11);
			size_t cut = val.find_first_of(";\r\n");
			if (cut != std::string::npos)
			{
				val.resize(cut);
			}
			size_t first = 0;
			while (first < val.size() && (val[first] == ' ' || val[first] == '\t')) ++first;
			size_t last = val.size();
			while (last > first && (val[last - 1] == ' ' || val[last - 1] == '\t')) --last;
			val = val.substr(first, last - first);
			if (!val.empty() && val.find('=') != std::string::npos)
			{
				if (val.size() + 2 > 16384 - cookieOut->size()) return 0;
				if (!cookieOut->empty()) *cookieOut += "; ";
				*cookieOut += val;
			}
		}
		return total;
	}

	catch (...) { return 0; }

	HttpFetchResult Request(std::string url, size_t limit, const std::atomic<bool> &cancel,
		const std::string &referer, const std::string &cookie, std::string *cookiesOut)
	{
		HttpFetchResult result;
		struct CurlRuntime
		{
			const bool ready = curl_global_init(CURL_GLOBAL_DEFAULT) == CURLE_OK;
			~CurlRuntime() { if (ready) curl_global_cleanup(); }
		};
		thread_local CurlRuntime runtime;
		using CurlPtr = std::unique_ptr<CURL, decltype(&curl_easy_cleanup)>;
		CurlPtr handle(runtime.ready ? curl_easy_init() : nullptr, curl_easy_cleanup);
		auto *curl = handle.get();
		if (!curl ||
			curl_easy_setopt(curl, CURLOPT_PROXY, "") != CURLE_OK ||
			curl_easy_setopt(curl, CURLOPT_OPENSOCKETFUNCTION, OpenPublicSocket) != CURLE_OK ||
#if LIBCURL_VERSION_NUM >= 0x075500
			curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https") != CURLE_OK ||
#else
			curl_easy_setopt(curl, CURLOPT_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS) != CURLE_OK ||
#endif
			curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 0L) != CURLE_OK)
		{
			result.error = "Cannot initialize HTTP transport";
			return result;
		}

		CurlWriteCtx ctx{ &result.body, limit, &cancel, false };
		curl_easy_setopt(curl, CURLOPT_USERAGENT, "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36");
		curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 8L);
		curl_easy_setopt(curl, CURLOPT_TIMEOUT, cookiesOut ? 15L : 60L);
		curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
		curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, CurlWriteCallback);
		curl_easy_setopt(curl, CURLOPT_WRITEDATA, &ctx);
		curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, CurlProgressCallback);
		curl_easy_setopt(curl, CURLOPT_XFERINFODATA, const_cast<std::atomic<bool> *>(&cancel));
		curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
		if (cookiesOut)
		{
			curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
			curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, CurlSetCookieHeaderCallback);
			curl_easy_setopt(curl, CURLOPT_HEADERDATA, cookiesOut);
		}

		for (int hop = 0; hop <= 8; ++hop)
		{
			if (cancel.load()) { result.error = "Cancelled"; break; }
			if (!ValidateExternalHttpUrl(url, result.error)) break;
			std::string scheme, host, path;
			uint16_t port = 0;
			ExtractHostAndPort(url, scheme, host, port, path);
			result.body.clear();
			result.finalUrl = url;
			if (curl_easy_setopt(curl, CURLOPT_URL, url.c_str()) != CURLE_OK ||
				curl_easy_setopt(curl, CURLOPT_COOKIE, hop || cookie.empty() ? nullptr : cookie.c_str()) != CURLE_OK)
			{
				result.error = "Invalid request";
				break;
			}
			curl_easy_setopt(curl, CURLOPT_REFERER, PickEffectiveReferer(host, referer).c_str());
			CURLcode rc = curl_easy_perform(curl);
			curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &result.statusCode);
			if (ctx.tooLarge)
			{
				result.tooLarge = true;
				result.error = "Audio file exceeds max size limit";
				break;
			}
			if (rc != CURLE_OK || cancel.load())
			{
				result.error = cancel.load() ? "Cancelled" : std::string("HTTP error: ") + curl_easy_strerror(rc);
				break;
			}
			if (result.statusCode >= 200 && result.statusCode < 300)
			{
				result.success = true;
				break;
			}
			char *next = nullptr;
			if (!cookiesOut && result.statusCode >= 300 && result.statusCode < 400 && hop < 8 &&
				curl_easy_getinfo(curl, CURLINFO_REDIRECT_URL, &next) == CURLE_OK && next)
			{
				url = next;
				continue;
			}
			result.error = "HTTP status " + std::to_string(result.statusCode);
			break;
		}
		return result;
	}
} // namespace

HttpFetchResult FetchUrlToMemory(const std::string &url, size_t maxBytes, const std::atomic<bool> &cancel,
	const std::string &referer, const std::string &cookie)
{
	return Request(url, maxBytes, cancel, referer, cookie, nullptr);
}

bool ResolveRedirectLocation(const std::string &url, const std::atomic<bool> &cancel,
	std::string &finalUrlOut, std::string &errOut)
{
	auto res = FetchUrlToMemory(url, 0, cancel, "https://www.bilibili.com/");
	errOut = res.error;
	finalUrlOut = res.finalUrl;
	return res.success;
}

bool FetchResponseCookies(const std::string &url, const std::atomic<bool> &cancel,
	std::string &cookieOut, std::string &errOut)
{
	cookieOut.clear();
	auto res = Request(url, 0, cancel, "", "", &cookieOut);
	errOut = res.error;
	if (res.success && cookieOut.empty()) errOut = "No cookies returned";
	return res.success && !cookieOut.empty();
}
