#include "http_fetcher.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstring>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <winhttp.h>
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <curl/curl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#endif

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
		if (b0 >= 224)
			return true;
		return false;
	}

	bool IsBlockedIPv6(const struct in6_addr &addr)
	{
		const uint8_t *b = addr.s6_addr;
		bool allZero = true;
		for (int i = 0; i < 15; ++i)
		{
			if (b[i] != 0)
			{
				allZero = false;
				break;
			}
		}
		if (allZero && (b[15] == 0 || b[15] == 1))
			return true;
		if ((b[0] & 0xFE) == 0xFC)
			return true;
		if (b[0] == 0xFE && (b[1] & 0xC0) == 0x80)
			return true;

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
		return false;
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

	bool CheckHostNotPrivate(const std::string &host, std::string &errOut)
	{
		std::string lowerHost = ToLowerAscii(host);
		if (lowerHost == "localhost" || lowerHost == "localhost.localdomain" ||
			(lowerHost.size() > 10 && lowerHost.substr(lowerHost.size() - 10) == ".localhost"))
		{
			errOut = "Blocked local hostname";
			return false;
		}

#ifdef _WIN32
		struct WinsockGuard
		{
			bool active = false;
			WinsockGuard()
			{
				WSADATA wsa;
				active = (WSAStartup(MAKEWORD(2, 2), &wsa) == 0);
			}
			~WinsockGuard()
			{
				if (active) WSACleanup();
			}
		} wsaGuard;
#endif

		struct addrinfo hints {};
		hints.ai_family = AF_UNSPEC;
		hints.ai_socktype = SOCK_STREAM;

		struct addrinfo *res = nullptr;
		if (getaddrinfo(host.c_str(), nullptr, &hints, &res) != 0 || res == nullptr)
		{
			return true;
		}

		bool blocked = false;
		for (struct addrinfo *p = res; p != nullptr; p = p->ai_next)
		{
			if (p->ai_family == AF_INET)
			{
				auto *sin = reinterpret_cast<struct sockaddr_in *>(p->ai_addr);
				uint32_t ip4 = ntohl(sin->sin_addr.s_addr);
				if (IsBlockedIPv4(ip4))
				{
					blocked = true;
					break;
				}
			}
			else if (p->ai_family == AF_INET6)
			{
				auto *sin6 = reinterpret_cast<struct sockaddr_in6 *>(p->ai_addr);
				if (IsBlockedIPv6(sin6->sin6_addr))
				{
					blocked = true;
					break;
				}
			}
		}
		freeaddrinfo(res);

		if (blocked)
		{
			errOut = "Blocked private/loopback IP address";
			return false;
		}
		return true;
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

	return CheckHostNotPrivate(host, errOut);
}

#ifdef _WIN32

namespace
{
	std::wstring Utf8ToWide(const std::string &s)
	{
		if (s.empty()) return {};
		int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), nullptr, 0);
		if (len <= 0) return {};
		std::wstring out(static_cast<size_t>(len), L'\0');
		MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), &out[0], len);
		return out;
	}

	std::string WideToUtf8(const std::wstring &w)
	{
		if (w.empty()) return {};
		int len = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
		if (len <= 0) return {};
		std::string out(static_cast<size_t>(len), '\0');
		WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()), &out[0], len, nullptr, nullptr);
		return out;
	}

	std::string QueryFinalUrlWinHttp(HINTERNET hRequest)
	{
		DWORD bytes = 0;
		WinHttpQueryOption(hRequest, WINHTTP_OPTION_URL, nullptr, &bytes);
		if (GetLastError() != ERROR_INSUFFICIENT_BUFFER || bytes < sizeof(wchar_t))
		{
			return {};
		}
		std::wstring buf(bytes / sizeof(wchar_t), L'\0');
		if (!WinHttpQueryOption(hRequest, WINHTTP_OPTION_URL, &buf[0], &bytes))
		{
			return {};
		}
		while (!buf.empty() && buf.back() == L'\0')
		{
			buf.pop_back();
		}
		return WideToUtf8(buf);
	}
} // namespace

HttpFetchResult FetchUrlToMemory(
	const std::string &url,
	size_t maxBytes,
	const std::atomic<bool> &cancelFlag,
	const std::string &referer,
	const std::string &cookie)
{
	HttpFetchResult result;
	if (!ValidateExternalHttpUrl(url, result.error))
	{
		return result;
	}

	std::string scheme, host, pathAndQuery;
	uint16_t port = 0;
	if (!ExtractHostAndPort(url, scheme, host, port, pathAndQuery))
	{
		result.error = "Invalid URL";
		return result;
	}

	HINTERNET hSession = WinHttpOpen(
		L"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
		WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
		WINHTTP_NO_PROXY_NAME,
		WINHTTP_NO_PROXY_BYPASS,
		0
	);
	if (!hSession)
	{
		result.error = "WinHttpOpen failed";
		return result;
	}

	WinHttpSetTimeouts(hSession, 10000, 10000, 15000, 30000);

	DWORD redirectPolicy = WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS;
	WinHttpSetOption(hSession, WINHTTP_OPTION_REDIRECT_POLICY, &redirectPolicy, sizeof(redirectPolicy));

	std::wstring wHost = Utf8ToWide(host);
	std::wstring wPath = Utf8ToWide(pathAndQuery);

	HINTERNET hConnect = WinHttpConnect(hSession, wHost.c_str(), port, 0);
	if (!hConnect)
	{
		WinHttpCloseHandle(hSession);
		result.error = "WinHttpConnect failed";
		return result;
	}

	DWORD flags = (scheme == "https") ? WINHTTP_FLAG_SECURE : 0;
	HINTERNET hRequest = WinHttpOpenRequest(
		hConnect, L"GET", wPath.c_str(), nullptr,
		WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags
	);
	if (!hRequest)
	{
		WinHttpCloseHandle(hConnect);
		WinHttpCloseHandle(hSession);
		result.error = "WinHttpOpenRequest failed";
		return result;
	}

	std::string effRef = PickEffectiveReferer(host, referer);
	std::wstring wHeaders = L"Referer: " + Utf8ToWide(effRef) + L"\r\n";
	if (!cookie.empty())
	{
		wHeaders += L"Cookie: " + Utf8ToWide(cookie) + L"\r\n";
	}
	BOOL sent = WinHttpSendRequest(
		hRequest, wHeaders.c_str(), static_cast<DWORD>(-1),
		WINHTTP_NO_REQUEST_DATA, 0, 0, 0
	);
	if (!sent || !WinHttpReceiveResponse(hRequest, nullptr))
	{
		DWORD err = GetLastError();
		WinHttpCloseHandle(hRequest);
		WinHttpCloseHandle(hConnect);
		WinHttpCloseHandle(hSession);
		result.error = "HTTP request failed (WinHTTP error " + std::to_string(err) + ")";
		return result;
	}

	result.finalUrl = QueryFinalUrlWinHttp(hRequest);

	DWORD statusCode = 0;
	DWORD statusSize = sizeof(statusCode);
	WinHttpQueryHeaders(
		hRequest,
		WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
		WINHTTP_HEADER_NAME_BY_INDEX,
		&statusCode,
		&statusSize,
		WINHTTP_NO_HEADER_INDEX
	);
	result.statusCode = static_cast<long>(statusCode);

	if (statusCode < 200 || statusCode >= 300)
	{
		WinHttpCloseHandle(hRequest);
		WinHttpCloseHandle(hConnect);
		WinHttpCloseHandle(hSession);
		result.error = "HTTP status " + std::to_string(statusCode);
		return result;
	}

	if (maxBytes == 0)
	{
		result.success = true;
		WinHttpCloseHandle(hRequest);
		WinHttpCloseHandle(hConnect);
		WinHttpCloseHandle(hSession);
		return result;
	}

	while (!cancelFlag.load(std::memory_order_relaxed))
	{
		DWORD avail = 0;
		if (!WinHttpQueryDataAvailable(hRequest, &avail))
		{
			result.error = "WinHttpQueryDataAvailable failed";
			break;
		}
		if (avail == 0)
		{
			result.success = true;
			break;
		}

		if (result.body.size() + avail > maxBytes)
		{
			result.tooLarge = true;
			result.error = "Audio file exceeds max size limit";
			break;
		}

		size_t oldSize = result.body.size();
		result.body.resize(oldSize + avail);
		DWORD readBytes = 0;
		if (!WinHttpReadData(hRequest, result.body.data() + oldSize, avail, &readBytes))
		{
			result.error = "WinHttpReadData failed";
			break;
		}
		result.body.resize(oldSize + readBytes);
	}

	WinHttpCloseHandle(hRequest);
	WinHttpCloseHandle(hConnect);
	WinHttpCloseHandle(hSession);

	if (cancelFlag.load(std::memory_order_relaxed))
	{
		result.success = false;
		result.error = "Cancelled";
	}
	return result;
}

bool ResolveRedirectLocation(
	const std::string &url,
	const std::atomic<bool> &cancelFlag,
	std::string &finalUrlOut,
	std::string &errOut)
{
	HttpFetchResult res = FetchUrlToMemory(url, 0, cancelFlag, "https://www.bilibili.com/");
	if (!res.success)
	{
		errOut = res.error;
		return false;
	}
	finalUrlOut = res.finalUrl.empty() ? url : res.finalUrl;
	return true;
}

bool FetchResponseCookies(
	const std::string &url,
	const std::atomic<bool> &cancelFlag,
	std::string &cookieOut,
	std::string &errOut)
{
	cookieOut.clear();
	errOut.clear();

	if (!ValidateExternalHttpUrl(url, errOut))
	{
		return false;
	}

	std::string scheme, host, pathAndQuery;
	uint16_t port = 0;
	if (!ExtractHostAndPort(url, scheme, host, port, pathAndQuery))
	{
		errOut = "Invalid URL";
		return false;
	}

	if (cancelFlag.load(std::memory_order_relaxed))
	{
		errOut = "Cancelled";
		return false;
	}

	HINTERNET hSession = WinHttpOpen(
		L"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
		WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
		WINHTTP_NO_PROXY_NAME,
		WINHTTP_NO_PROXY_BYPASS,
		0
	);
	if (!hSession)
	{
		errOut = "WinHttpOpen failed";
		return false;
	}

	WinHttpSetTimeouts(hSession, 10000, 10000, 10000, 15000);
	DWORD redirectPolicy = WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS;
	WinHttpSetOption(hSession, WINHTTP_OPTION_REDIRECT_POLICY, &redirectPolicy, sizeof(redirectPolicy));

	std::wstring wHost = Utf8ToWide(host);
	std::wstring wPath = Utf8ToWide(pathAndQuery);

	HINTERNET hConnect = WinHttpConnect(hSession, wHost.c_str(), port, 0);
	if (!hConnect)
	{
		WinHttpCloseHandle(hSession);
		errOut = "WinHttpConnect failed";
		return false;
	}

	DWORD flags = (scheme == "https") ? WINHTTP_FLAG_SECURE : 0;
	HINTERNET hRequest = WinHttpOpenRequest(
		hConnect, L"HEAD", wPath.c_str(), nullptr,
		WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags
	);
	if (!hRequest)
	{
		WinHttpCloseHandle(hConnect);
		WinHttpCloseHandle(hSession);
		errOut = "WinHttpOpenRequest failed";
		return false;
	}

	BOOL sent = WinHttpSendRequest(
		hRequest, WINHTTP_NO_ADDITIONAL_HEADERS, 0,
		WINHTTP_NO_REQUEST_DATA, 0, 0, 0
	);
	if (!sent || !WinHttpReceiveResponse(hRequest, nullptr))
	{
		DWORD err = GetLastError();
		WinHttpCloseHandle(hRequest);
		WinHttpCloseHandle(hConnect);
		WinHttpCloseHandle(hSession);
		errOut = "Cookie request failed (WinHTTP error " + std::to_string(err) + ")";
		return false;
	}

	DWORD headerIndex = 0;
	for (;;)
	{
		DWORD size = 0;
		WinHttpQueryHeaders(
			hRequest,
			WINHTTP_QUERY_SET_COOKIE,
			WINHTTP_HEADER_NAME_BY_INDEX,
			nullptr,
			&size,
			&headerIndex
		);
		DWORD err = GetLastError();
		if (err == ERROR_WINHTTP_HEADER_NOT_FOUND || err != ERROR_INSUFFICIENT_BUFFER || size < sizeof(wchar_t))
		{
			break;
		}

		std::wstring wVal(size / sizeof(wchar_t), L'\0');
		if (!WinHttpQueryHeaders(
			hRequest,
			WINHTTP_QUERY_SET_COOKIE,
			WINHTTP_HEADER_NAME_BY_INDEX,
			&wVal[0],
			&size,
			&headerIndex))
		{
			break;
		}
		while (!wVal.empty() && wVal.back() == L'\0')
		{
			wVal.pop_back();
		}

		std::string val = WideToUtf8(wVal);
		size_t semi = val.find(';');
		if (semi != std::string::npos)
		{
			val.resize(semi);
		}
		size_t first = 0;
		while (first < val.size() && (val[first] == ' ' || val[first] == '\t')) ++first;
		size_t last = val.size();
		while (last > first && (val[last - 1] == ' ' || val[last - 1] == '\t')) --last;
		val = val.substr(first, last - first);

		if (!val.empty() && val.find('=') != std::string::npos)
		{
			if (!cookieOut.empty()) cookieOut += "; ";
			cookieOut += val;
		}
	}

	WinHttpCloseHandle(hRequest);
	WinHttpCloseHandle(hConnect);
	WinHttpCloseHandle(hSession);

	if (cookieOut.empty())
	{
		errOut = "No cookies returned";
		return false;
	}
	return true;
}

#else // Linux / libcurl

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
		if (ctx->body->size() + total > ctx->maxBytes)
		{
			ctx->tooLarge = true;
			return 0;
		}
		const uint8_t *bytes = reinterpret_cast<const uint8_t *>(ptr);
		ctx->body->insert(ctx->body->end(), bytes, bytes + total);
		return total;
	}

	int CurlProgressCallback(void *clientp, curl_off_t, curl_off_t, curl_off_t, curl_off_t)
	{
		auto *cancel = reinterpret_cast<const std::atomic<bool> *>(clientp);
		return cancel->load(std::memory_order_relaxed) ? 1 : 0;
	}

	size_t CurlSetCookieHeaderCallback(char *buffer, size_t size, size_t nitems, void *userdata)
	{
		size_t total = size * nitems;
		auto *cookieOut = reinterpret_cast<std::string *>(userdata);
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
				if (!cookieOut->empty()) *cookieOut += "; ";
				*cookieOut += val;
			}
		}
		return total;
	}
} // namespace

HttpFetchResult FetchUrlToMemory(
	const std::string &url,
	size_t maxBytes,
	const std::atomic<bool> &cancelFlag,
	const std::string &referer,
	const std::string &cookie)
{
	HttpFetchResult result;
	if (!ValidateExternalHttpUrl(url, result.error))
	{
		return result;
	}

	std::string scheme, host, pathAndQuery;
	uint16_t port = 0;
	ExtractHostAndPort(url, scheme, host, port, pathAndQuery);
	std::string effRef = PickEffectiveReferer(host, referer);

	static bool curlInited = []() {
		return curl_global_init(CURL_GLOBAL_DEFAULT) == 0;
	}();
	(void)curlInited;

	CURL *curl = curl_easy_init();
	if (!curl)
	{
		result.error = "curl_easy_init failed";
		return result;
	}

	CurlWriteCtx ctx{ &result.body, maxBytes, &cancelFlag, false };

	curl_easy_setopt(curl, CURLOPT_URL, url.c_str());
	curl_easy_setopt(curl, CURLOPT_USERAGENT, "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36");
	curl_easy_setopt(curl, CURLOPT_REFERER, effRef.c_str());
	if (!cookie.empty())
	{
		curl_easy_setopt(curl, CURLOPT_COOKIE, cookie.c_str());
	}
	curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1L);
	curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 8L);
	curl_easy_setopt(curl, CURLOPT_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS);
	curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS);
	curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 10L);
	curl_easy_setopt(curl, CURLOPT_TIMEOUT, 60L);
	curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
	curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, CurlWriteCallback);
	curl_easy_setopt(curl, CURLOPT_WRITEDATA, &ctx);
	curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, CurlProgressCallback);
	curl_easy_setopt(curl, CURLOPT_XFERINFODATA, const_cast<std::atomic<bool> *>(&cancelFlag));
	curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);

	CURLcode rc = curl_easy_perform(curl);
	curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &result.statusCode);

	char *effUrl = nullptr;
	if (curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &effUrl) == CURLE_OK && effUrl != nullptr)
	{
		result.finalUrl = effUrl;
	}

	if (ctx.tooLarge)
	{
		result.tooLarge = true;
		result.error = "Audio file exceeds max size limit";
	}
	else if (cancelFlag.load(std::memory_order_relaxed))
	{
		result.error = "Cancelled";
	}
	else if (rc != CURLE_OK)
	{
		result.error = std::string("HTTP error: ") + curl_easy_strerror(rc);
	}
	else if (result.statusCode < 200 || result.statusCode >= 300)
	{
		result.error = "HTTP status " + std::to_string(result.statusCode);
	}
	else
	{
		result.success = true;
	}

	curl_easy_cleanup(curl);
	return result;
}

bool ResolveRedirectLocation(
	const std::string &url,
	const std::atomic<bool> &cancelFlag,
	std::string &finalUrlOut,
	std::string &errOut)
{
	HttpFetchResult res = FetchUrlToMemory(url, 0, cancelFlag, "https://www.bilibili.com/");
	if (!res.success)
	{
		errOut = res.error;
		return false;
	}
	finalUrlOut = res.finalUrl.empty() ? url : res.finalUrl;
	return true;
}

bool FetchResponseCookies(
	const std::string &url,
	const std::atomic<bool> &cancelFlag,
	std::string &cookieOut,
	std::string &errOut)
{
	cookieOut.clear();
	errOut.clear();

	if (!ValidateExternalHttpUrl(url, errOut))
	{
		return false;
	}

	static bool curlInited = []() {
		return curl_global_init(CURL_GLOBAL_DEFAULT) == 0;
	}();
	(void)curlInited;

	CURL *curl = curl_easy_init();
	if (!curl)
	{
		errOut = "curl_easy_init failed";
		return false;
	}

	curl_easy_setopt(curl, CURLOPT_URL, url.c_str());
	curl_easy_setopt(curl, CURLOPT_USERAGENT, "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36");
	curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
	curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1L);
	curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 8L);
	curl_easy_setopt(curl, CURLOPT_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS);
	curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS);
	curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 10L);
	curl_easy_setopt(curl, CURLOPT_TIMEOUT, 15L);
	curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
	curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, CurlSetCookieHeaderCallback);
	curl_easy_setopt(curl, CURLOPT_HEADERDATA, &cookieOut);
	curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, CurlProgressCallback);
	curl_easy_setopt(curl, CURLOPT_XFERINFODATA, const_cast<std::atomic<bool> *>(&cancelFlag));
	curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);

	CURLcode rc = curl_easy_perform(curl);
	curl_easy_cleanup(curl);

	if (cancelFlag.load(std::memory_order_relaxed))
	{
		errOut = "Cancelled";
		return false;
	}
	if (rc != CURLE_OK)
	{
		errOut = std::string("HTTP error: ") + curl_easy_strerror(rc);
		return false;
	}
	if (cookieOut.empty())
	{
		errOut = "No cookies returned";
		return false;
	}
	return true;
}

#endif
