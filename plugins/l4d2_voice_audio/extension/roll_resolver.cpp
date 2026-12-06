#include "roll_resolver.h"

#include <algorithm>
#include <atomic>
#include <cctype>
#include <chrono>
#include <cstdint>
#include <mutex>
#include <random>
#include <unordered_set>
#include <utility>

#include "http_fetcher.h"
#include "json_scanner.h"

namespace
{
	std::mt19937 MakeRng()
	{
		static std::atomic<uint64_t> sCounter{ 1 };
		std::random_device rd;
		uint64_t r1 = static_cast<uint64_t>(rd());
		uint64_t r2 = static_cast<uint64_t>(rd());
		uint64_t now = static_cast<uint64_t>(
			std::chrono::steady_clock::now().time_since_epoch().count()
		);
		uint64_t seq = sCounter.fetch_add(1, std::memory_order_relaxed);
		uint64_t seed = ((r1 << 32) ^ r2) ^ now ^ (seq * 0x9E3779B97F4A7C15ULL);
		return std::mt19937(static_cast<std::mt19937::result_type>(seed ^ (seed >> 32)));
	}

	std::string UrlEncode(const std::string &s)
	{
		static const char kHex[] = "0123456789ABCDEF";
		std::string out;
		out.reserve(s.size() * 3);
		for (char ch : s)
		{
			unsigned char uc = static_cast<unsigned char>(ch);
			if (std::isalnum(uc) || uc == '.' || uc == '_' || uc == '~' || uc == '-')
			{
				out.push_back(static_cast<char>(uc));
			}
			else
			{
				out.push_back('%');
				out.push_back(kHex[(uc >> 4) & 0x0F]);
				out.push_back(kHex[uc & 0x0F]);
			}
		}
		return out;
	}

	int HexVal(unsigned char uc)
	{
		if (uc >= '0' && uc <= '9') return uc - '0';
		if (uc >= 'a' && uc <= 'f') return 10 + (uc - 'a');
		if (uc >= 'A' && uc <= 'F') return 10 + (uc - 'A');
		return -1;
	}

	std::string UrlDecode(const std::string &s)
	{
		std::string out;
		out.reserve(s.size());
		for (size_t i = 0; i < s.size(); ++i)
		{
			char c = s[i];
			if (c == '+')
			{
				out.push_back(' ');
			}
			else if (c == '%' && i + 2 < s.size())
			{
				int hi = HexVal(static_cast<unsigned char>(s[i + 1]));
				int lo = HexVal(static_cast<unsigned char>(s[i + 2]));
				if (hi >= 0 && lo >= 0)
				{
					out.push_back(static_cast<char>((hi << 4) | lo));
					i += 2;
				}
				else
				{
					out.push_back(c);
				}
			}
			else
			{
				out.push_back(c);
			}
		}
		return out;
	}

	std::string SanitizeTitle(std::string s)
	{
		for (char &c : s)
		{
			if (c == '\r' || c == '\n' || c == '\t')
			{
				c = ' ';
			}
		}
		size_t first = 0;
		while (first < s.size() && s[first] == ' ')
		{
			++first;
		}
		size_t last = s.size();
		while (last > first && s[last - 1] == ' ')
		{
			--last;
		}
		return s.substr(first, last - first);
	}

	std::string StripHtmlAndDecodeEntities(const std::string &s)
	{
		std::string stripped;
		stripped.reserve(s.size());
		bool inTag = false;
		for (char c : s)
		{
			if (c == '<')
			{
				inTag = true;
			}
			else if (c == '>')
			{
				inTag = false;
			}
			else if (!inTag)
			{
				stripped.push_back(c);
			}
		}

		std::string out;
		out.reserve(stripped.size());
		for (size_t i = 0; i < stripped.size(); ++i)
		{
			if (stripped[i] == '&')
			{
				if (stripped.compare(i, 5, "&amp;") == 0) { out.push_back('&'); i += 4; continue; }
				if (stripped.compare(i, 6, "&quot;") == 0) { out.push_back('"'); i += 5; continue; }
				if (stripped.compare(i, 4, "&lt;") == 0) { out.push_back('<'); i += 3; continue; }
				if (stripped.compare(i, 4, "&gt;") == 0) { out.push_back('>'); i += 3; continue; }
				if (stripped.compare(i, 5, "&#39;") == 0) { out.push_back('\''); i += 4; continue; }
				if (stripped.compare(i, 6, "&apos;") == 0) { out.push_back('\''); i += 5; continue; }
				if (stripped.compare(i, 6, "&nbsp;") == 0) { out.push_back(' '); i += 5; continue; }
			}
			out.push_back(stripped[i]);
		}
		return out;
	}

	int ParseDurationSeconds(const std::string &s)
	{
		if (s.empty())
		{
			return -1;
		}

		int parts[3] = { 0, 0, 0 };
		int count = 0;
		size_t i = 0;
		while (i < s.size())
		{
			if (count >= 3)
			{
				return -1;
			}
			int val = 0;
			bool hasDigit = false;
			while (i < s.size() && std::isdigit(static_cast<unsigned char>(s[i])))
			{
				hasDigit = true;
				val = val * 10 + (s[i] - '0');
				if (val > 100000) return -1;
				++i;
			}
			if (!hasDigit)
			{
				return -1;
			}
			parts[count++] = val;
			if (i < s.size())
			{
				if (s[i] != ':')
				{
					return -1;
				}
				++i;
				if (i == s.size())
				{
					return -1;
				}
			}
		}

		if (count == 1)
		{
			return parts[0];
		}
		if (count == 2)
		{
			return parts[0] * 60 + parts[1];
		}
		if (count == 3)
		{
			return parts[0] * 3600 + parts[1] * 60 + parts[2];
		}
		return -1;
	}

	std::string GetBilibiliSearchCookie(const std::atomic<bool> &cancelFlag, bool forceRefresh)
	{
		static std::mutex sMutex;
		static std::string sCachedCookie;
		static std::chrono::steady_clock::time_point sFetchedAt{};
		static bool sHasCache = false;

		{
			std::lock_guard<std::mutex> lock(sMutex);
			if (!forceRefresh && sHasCache && !sCachedCookie.empty())
			{
				auto age = std::chrono::steady_clock::now() - sFetchedAt;
				if (age < std::chrono::minutes(30))
				{
					return sCachedCookie;
				}
			}
		}

		std::string freshCookie;
		std::string err;
		if (!FetchResponseCookies("https://www.bilibili.com/", cancelFlag, freshCookie, err) || freshCookie.empty())
		{
			std::lock_guard<std::mutex> lock(sMutex);
			return sCachedCookie;
		}

		std::lock_guard<std::mutex> lock(sMutex);
		sCachedCookie = freshCookie;
		sFetchedAt = std::chrono::steady_clock::now();
		sHasCache = true;
		return sCachedCookie;
	}

	bool ParseRollUri(const std::string &rollUri, std::string &targetOut, std::string &tagOut, std::string &tplOut)
	{
		targetOut.clear();
		tagOut.clear();
		tplOut.clear();

		if (rollUri.rfind("roll://", 0) != 0)
		{
			return false;
		}

		std::string rest = rollUri.substr(7);
		size_t qpos = rest.find('?');
		if (qpos == std::string::npos)
		{
			targetOut = rest;
		}
		else
		{
			targetOut = rest.substr(0, qpos);
			std::string query = rest.substr(qpos + 1);
			if (query.rfind("tag=", 0) == 0)
			{
				size_t tplPos = query.find("&tpl=");
				std::string rawTag;
				if (tplPos != std::string::npos)
				{
					rawTag = query.substr(4, tplPos - 4);
					tplOut = query.substr(tplPos + 5);
				}
				else
				{
					rawTag = query.substr(4);
				}
				tagOut = SanitizeTitle(UrlDecode(rawTag));
			}
			else if (query.rfind("tpl=", 0) == 0)
			{
				tplOut = query.substr(4);
			}
		}

		return !targetOut.empty();
	}

	std::string ApplyTemplate(const std::string &tpl, const std::string &idStr)
	{
		size_t pos = tpl.find("%s");
		if (pos == std::string::npos)
		{
			return tpl + idStr;
		}
		std::string out = tpl;
		out.replace(pos, 2, idStr);
		return out;
	}

	struct OsuRollItem
	{
		int64_t id = 0;
		std::string artist;
		std::string title;
	};

	bool ParseSayobotItems(const std::string &json, std::vector<OsuRollItem> &outItems)
	{
		JsonScanner js(json);
		size_t dataVal = 0, dataEnd = 0;
		if (!js.FindKeyInSlice(0, json.size(), "data", dataVal) ||
			!js.ExtractBlockBounds(dataVal, '[', ']', dataEnd))
		{
			return false;
		}

		auto objs = js.SplitArrayObjects(dataVal, dataEnd);
		for (const auto &obj : objs)
		{
			OsuRollItem item;
			size_t v = 0;
			if (!js.FindKeyInSlice(obj.first, obj.second, "sid", v) ||
				!js.ParseInt64At(v, item.id) || item.id <= 0)
			{
				continue;
			}

			std::string artistU, artist, titleU, title;
			if (js.FindKeyInSlice(obj.first, obj.second, "artistU", v)) js.ParseStringAt(v, artistU);
			if (js.FindKeyInSlice(obj.first, obj.second, "artist", v)) js.ParseStringAt(v, artist);
			if (js.FindKeyInSlice(obj.first, obj.second, "titleU", v)) js.ParseStringAt(v, titleU);
			if (js.FindKeyInSlice(obj.first, obj.second, "title", v)) js.ParseStringAt(v, title);

			item.artist = SanitizeTitle(!artistU.empty() ? artistU : artist);
			item.title = SanitizeTitle(!titleU.empty() ? titleU : title);
			outItems.push_back(std::move(item));
		}

		return !outItems.empty();
	}

	bool ParseMirrorV2Items(const std::string &json, std::vector<OsuRollItem> &outItems)
	{
		JsonScanner js(json);
		auto objs = js.SplitArrayObjects(0, json.size());
		for (const auto &obj : objs)
		{
			OsuRollItem item;
			size_t v = 0;
			if (!js.FindKeyInSlice(obj.first, obj.second, "id", v) ||
				!js.ParseInt64At(v, item.id) || item.id <= 0)
			{
				continue;
			}

			std::string artist, title;
			if (js.FindKeyInSlice(obj.first, obj.second, "artist", v)) js.ParseStringAt(v, artist);
			if (js.FindKeyInSlice(obj.first, obj.second, "title", v)) js.ParseStringAt(v, title);

			item.artist = SanitizeTitle(artist);
			item.title = SanitizeTitle(title);
			outItems.push_back(std::move(item));
		}

		return !outItems.empty();
	}

	bool ResolveOsuRoll(
		const std::string &tplIn,
		const std::string &tag,
		const std::atomic<bool> &cancelFlag,
		std::vector<RollCandidate> &outCandidates,
		std::string &errOut)
	{
		const std::string tpl = tplIn.empty() ? "https://b.ppy.sh/preview/%s.mp3" : tplIn;
		const std::string prefix = tag.empty() ? "[Roll osu!] " : ("[Roll osu!\xC2\xB7" + tag + "] ");
		std::mt19937 rng = MakeRng();

		std::vector<OsuRollItem> items;

		if (!tag.empty())
		{
			const std::string encTag = UrlEncode(tag);

			// 1. Sayobot ranked, then all statuses
			const char *sayoUrls[2] = {
				"&5=1",
				""
			};
			for (int pass = 0; pass < 2 && items.empty() && !cancelFlag.load(std::memory_order_acquire); ++pass)
			{
				std::string url = "https://api.sayobot.cn/beatmaplist?0=40&1=0&2=4&3=" + encTag + sayoUrls[pass];
				HttpFetchResult res = FetchUrlToMemory(url, 2 * 1024 * 1024, cancelFlag, "https://osu.ppy.sh/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					ParseSayobotItems(json, items);
				}
			}

			// 2. catboy.best ranked, then all statuses
			const char *catboySuffix[2] = {
				"&status=1",
				""
			};
			for (int pass = 0; pass < 2 && items.empty() && !cancelFlag.load(std::memory_order_acquire); ++pass)
			{
				std::string url = "https://catboy.best/api/v2/search?query=" + encTag + "&limit=25" + catboySuffix[pass];
				HttpFetchResult res = FetchUrlToMemory(url, 4 * 1024 * 1024, cancelFlag, "https://osu.ppy.sh/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					ParseMirrorV2Items(json, items);
				}
			}

			// 3. osu.direct mirror
			if (items.empty() && !cancelFlag.load(std::memory_order_acquire))
			{
				std::string url = "https://osu.direct/api/v2/search?query=" + encTag + "&limit=25&status=1";
				HttpFetchResult res = FetchUrlToMemory(url, 4 * 1024 * 1024, cancelFlag, "https://osu.ppy.sh/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					ParseMirrorV2Items(json, items);
				}
			}

			if (items.empty())
			{
				errOut = "No osu! beatmaps found for tag: " + tag;
				return false;
			}
		}
		else
		{
			std::uniform_int_distribution<int> offsetDist(0, 18000);

			// 1. Sayobot (fast in CN, lightweight JSON)
			if (!cancelFlag.load(std::memory_order_acquire))
			{
				int offset = offsetDist(rng);
				std::string url = "https://api.sayobot.cn/beatmaplist?0=25&1=" + std::to_string(offset) + "&2=4&5=1";
				HttpFetchResult res = FetchUrlToMemory(url, 2 * 1024 * 1024, cancelFlag, "https://osu.ppy.sh/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					ParseSayobotItems(json, items);
				}
			}

			// 2. catboy.best mirror
			if (items.empty() && !cancelFlag.load(std::memory_order_acquire))
			{
				int offset = offsetDist(rng);
				std::string url = "https://catboy.best/api/v2/search?limit=20&status=1&offset=" + std::to_string(offset);
				HttpFetchResult res = FetchUrlToMemory(url, 4 * 1024 * 1024, cancelFlag, "https://osu.ppy.sh/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					ParseMirrorV2Items(json, items);
				}
			}

			// 3. osu.direct mirror
			if (items.empty() && !cancelFlag.load(std::memory_order_acquire))
			{
				int offset = offsetDist(rng);
				std::string url = "https://osu.direct/api/v2/search?limit=20&status=1&offset=" + std::to_string(offset);
				HttpFetchResult res = FetchUrlToMemory(url, 4 * 1024 * 1024, cancelFlag, "https://osu.ppy.sh/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					ParseMirrorV2Items(json, items);
				}
			}
		}

		if (!items.empty())
		{
			std::shuffle(items.begin(), items.end(), rng);
			size_t limit = std::min<size_t>(items.size(), 6);
			for (size_t i = 0; i < limit; ++i)
			{
				const auto &it = items[i];
				std::string idStr = std::to_string(it.id);

				RollCandidate cand;
				std::string display;
				if (!it.artist.empty() && !it.title.empty())
				{
					display = it.artist + " - " + it.title;
				}
				else if (!it.title.empty())
				{
					display = it.title;
				}
				else
				{
					display = "#" + idStr;
				}
				cand.title = prefix + display + " (#" + idStr + ")";
				cand.urls.push_back(ApplyTemplate(tpl, idStr));
				cand.referer = "https://osu.ppy.sh/";
				outCandidates.push_back(std::move(cand));
			}
			return !outCandidates.empty();
		}

		if (cancelFlag.load(std::memory_order_acquire))
		{
			return false;
		}

		// Last-resort fallback (untagged only): random beatmapset IDs
		std::uniform_int_distribution<int> idDist(100000, 2200000);
		for (int i = 0; i < 8; ++i)
		{
			std::string idStr = std::to_string(idDist(rng));
			RollCandidate cand;
			cand.title = prefix + "#" + idStr;
			cand.urls.push_back(ApplyTemplate(tpl, idStr));
			cand.referer = "https://osu.ppy.sh/";
			outCandidates.push_back(std::move(cand));
		}
		return true;
	}

	struct WyTrack
	{
		int64_t id = 0;
		std::string name;
		std::string artist;
	};

	void ParseNeteaseTracksArray(
		const JsonScanner &js,
		size_t arrStart,
		size_t arrEnd,
		int64_t maxDurationMs,
		std::vector<WyTrack> &outTracks)
	{
		auto objs = js.SplitArrayObjects(arrStart, arrEnd);
		for (const auto &obj : objs)
		{
			int64_t id = 0;
			int64_t fee = 0;
			int64_t duration = 0;
			size_t v = 0;

			if (!js.FindKeyInSlice(obj.first, obj.second, "id", v) ||
				!js.ParseInt64At(v, id) || id <= 0)
			{
				continue;
			}
			if (js.FindKeyInSlice(obj.first, obj.second, "fee", v))
			{
				js.ParseInt64At(v, fee);
			}
			if (js.FindKeyInSlice(obj.first, obj.second, "duration", v))
			{
				js.ParseInt64At(v, duration);
			}

			if (fee != 0 && fee != 8)
			{
				continue;
			}
			if (maxDurationMs > 0 && duration > maxDurationMs)
			{
				continue;
			}

			WyTrack tr;
			tr.id = id;
			if (js.FindKeyInSlice(obj.first, obj.second, "name", v))
			{
				js.ParseStringAt(v, tr.name);
				tr.name = SanitizeTitle(tr.name);
			}

			size_t artistsVal = 0, artistsEnd = 0;
			if (js.FindKeyInSlice(obj.first, obj.second, "artists", artistsVal) &&
				js.ExtractBlockBounds(artistsVal, '[', ']', artistsEnd))
			{
				auto artObjs = js.SplitArrayObjects(artistsVal, artistsEnd);
				if (!artObjs.empty())
				{
					size_t av = 0;
					if (js.FindKeyInSlice(artObjs[0].first, artObjs[0].second, "name", av))
					{
						js.ParseStringAt(av, tr.artist);
						tr.artist = SanitizeTitle(tr.artist);
					}
				}
			}

			if (tr.name.empty())
			{
				tr.name = "#" + std::to_string(tr.id);
			}
			outTracks.push_back(std::move(tr));
		}
	}

	bool ResolveNeteaseRoll(
		const std::string &tplIn,
		const std::string &tag,
		const std::atomic<bool> &cancelFlag,
		std::vector<RollCandidate> &outCandidates,
		std::string &errOut)
	{
		const std::string tpl = tplIn.empty()
			? "https://music.163.com/song/media/outer/url?id=%s.mp3"
			: tplIn;
		const std::string prefix = tag.empty() ? "[Roll \xE7\xBD\x91\xE6\x98\x93\xE4\xBA\x91] " : ("[Roll \xE7\xBD\x91\xE6\x98\x93\xE4\xBA\x91\xC2\xB7" + tag + "] ");

		std::mt19937 rng = MakeRng();
		std::vector<WyTrack> validTracks;

		if (!tag.empty())
		{
			const std::string encTag = UrlEncode(tag);
			constexpr int64_t kTagMaxDurationMs = 600000;

			// Step A: Curated playlists matching tag (type=1000)
			if (!cancelFlag.load(std::memory_order_acquire))
			{
				std::string plSearchUrl = "https://music.163.com/api/search/get/web?s=" + encTag + "&type=1000&limit=8&offset=0";
				HttpFetchResult res = FetchUrlToMemory(plSearchUrl, 4 * 1024 * 1024, cancelFlag, "https://music.163.com/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					JsonScanner js(json);

					size_t resultVal = 0, resultEnd = 0;
					size_t playlistsVal = 0, playlistsEnd = 0;
					if (js.FindKeyInSlice(0, json.size(), "result", resultVal) &&
						js.ExtractBlockBounds(resultVal, '{', '}', resultEnd) &&
						js.FindKeyInSlice(resultVal, resultEnd, "playlists", playlistsVal) &&
						js.ExtractBlockBounds(playlistsVal, '[', ']', playlistsEnd))
					{
						std::vector<int64_t> playlistIds;
						auto objs = js.SplitArrayObjects(playlistsVal, playlistsEnd);
						for (const auto &obj : objs)
						{
							size_t v = 0;
							int64_t plId = 0;
							if (js.FindKeyInSlice(obj.first, obj.second, "id", v) &&
								js.ParseInt64At(v, plId) && plId > 0)
							{
								playlistIds.push_back(plId);
							}
						}

						std::shuffle(playlistIds.begin(), playlistIds.end(), rng);
						size_t maxPls = std::min<size_t>(playlistIds.size(), 3);
						for (size_t i = 0; i < maxPls && validTracks.size() < 8; ++i)
						{
							if (cancelFlag.load(std::memory_order_acquire))
							{
								return false;
							}
							std::string detailUrl = "https://music.163.com/api/playlist/detail?id=" + std::to_string(playlistIds[i]);
							HttpFetchResult pRes = FetchUrlToMemory(detailUrl, 4 * 1024 * 1024, cancelFlag, "https://music.163.com/");
							if (!pRes.success || pRes.body.empty())
							{
								continue;
							}
							std::string pJson(reinterpret_cast<const char *>(pRes.body.data()), pRes.body.size());
							JsonScanner pJs(pJson);
							size_t pResultVal = 0, pResultEnd = 0;
							size_t pTracksVal = 0, pTracksEnd = 0;
							if (pJs.FindKeyInSlice(0, pJson.size(), "result", pResultVal) &&
								pJs.ExtractBlockBounds(pResultVal, '{', '}', pResultEnd) &&
								pJs.FindKeyInSlice(pResultVal, pResultEnd, "tracks", pTracksVal) &&
								pJs.ExtractBlockBounds(pTracksVal, '[', ']', pTracksEnd))
							{
								ParseNeteaseTracksArray(pJs, pTracksVal, pTracksEnd, kTagMaxDurationMs, validTracks);
							}
						}
					}
				}
			}

			// Step B: Direct song search fallback/supplement (type=1)
			if (validTracks.size() < 4 && !cancelFlag.load(std::memory_order_acquire))
			{
				std::string songSearchUrl = "https://music.163.com/api/search/get/web?s=" + encTag + "&type=1&limit=40&offset=0";
				HttpFetchResult res = FetchUrlToMemory(songSearchUrl, 4 * 1024 * 1024, cancelFlag, "https://music.163.com/");
				if (res.success && !res.body.empty())
				{
					std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
					JsonScanner js(json);

					size_t resultVal = 0, resultEnd = 0;
					size_t songsVal = 0, songsEnd = 0;
					if (js.FindKeyInSlice(0, json.size(), "result", resultVal) &&
						js.ExtractBlockBounds(resultVal, '{', '}', resultEnd) &&
						js.FindKeyInSlice(resultVal, resultEnd, "songs", songsVal) &&
						js.ExtractBlockBounds(songsVal, '[', ']', songsEnd))
					{
						ParseNeteaseTracksArray(js, songsVal, songsEnd, kTagMaxDurationMs, validTracks);
					}
				}
			}

			// Deduplicate by track ID
			std::vector<WyTrack> uniqueTracks;
			std::unordered_set<int64_t> seenIds;
			for (auto &tr : validTracks)
			{
				if (seenIds.insert(tr.id).second)
				{
					uniqueTracks.push_back(std::move(tr));
				}
			}
			validTracks = std::move(uniqueTracks);

			if (validTracks.empty())
			{
				errOut = "No playable NetEase songs found for tag: " + tag;
				return false;
			}

			std::shuffle(validTracks.begin(), validTracks.end(), rng);
			size_t limit = std::min<size_t>(validTracks.size(), 8);
			for (size_t i = 0; i < limit; ++i)
			{
				const auto &tr = validTracks[i];
				RollCandidate cand;
				cand.title = prefix + tr.name + (tr.artist.empty() ? "" : (" - " + tr.artist));
				cand.urls.push_back(ApplyTemplate(tpl, std::to_string(tr.id)));
				cand.referer = "https://music.163.com/";
				outCandidates.push_back(std::move(cand));
			}
			return !outCandidates.empty();
		}

		// Untagged: roll from curated live chart pool
		std::vector<std::string> chartIds = {
			"3778678",    // Hot Songs
			"3779629",    // New Songs
			"19723756",   // Soaring
			"2884035",    // Original
			"71385702",   // ACG
			"1978921795"  // Electronic
		};
		std::shuffle(chartIds.begin(), chartIds.end(), rng);

		size_t maxCharts = std::min<size_t>(chartIds.size(), 2);
		for (size_t c = 0; c < maxCharts && validTracks.empty(); ++c)
		{
			if (cancelFlag.load(std::memory_order_acquire))
			{
				return false;
			}

			std::string apiUrl = "https://music.163.com/api/playlist/detail?id=" + chartIds[c];
			HttpFetchResult res = FetchUrlToMemory(apiUrl, 4 * 1024 * 1024, cancelFlag, "https://music.163.com/");
			if (!res.success || res.body.empty())
			{
				continue;
			}

			std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
			JsonScanner js(json);

			size_t resultVal = 0, resultEnd = 0;
			size_t tracksVal = 0, tracksEnd = 0;
			if (js.FindKeyInSlice(0, json.size(), "result", resultVal) &&
				js.ExtractBlockBounds(resultVal, '{', '}', resultEnd) &&
				js.FindKeyInSlice(resultVal, resultEnd, "tracks", tracksVal) &&
				js.ExtractBlockBounds(tracksVal, '[', ']', tracksEnd))
			{
				ParseNeteaseTracksArray(js, tracksVal, tracksEnd, 420000, validTracks);
			}
		}

		if (validTracks.empty())
		{
			errOut = "Failed to roll NetEase playlist";
			return false;
		}

		std::shuffle(validTracks.begin(), validTracks.end(), rng);
		size_t limit = std::min<size_t>(validTracks.size(), 6);
		for (size_t i = 0; i < limit; ++i)
		{
			const auto &tr = validTracks[i];
			RollCandidate cand;
			cand.title = prefix + tr.name + (tr.artist.empty() ? "" : (" - " + tr.artist));
			cand.urls.push_back(ApplyTemplate(tpl, std::to_string(tr.id)));
			cand.referer = "https://music.163.com/";
			outCandidates.push_back(std::move(cand));
		}

		return !outCandidates.empty();
	}

	bool ResolveBiliRoll(
		const std::string &tag,
		const std::atomic<bool> &cancelFlag,
		std::vector<RollCandidate> &outCandidates,
		std::string &errOut)
	{
		const std::string prefix = tag.empty() ? "[Roll B\xE7\xAB\x99] " : ("[Roll B\xE7\xAB\x99\xC2\xB7" + tag + "] ");
		std::mt19937 rng = MakeRng();

		struct BiliItem
		{
			std::string bvid;
			std::string title;
		};

		if (!tag.empty())
		{
			const std::string encTag = UrlEncode(tag);
			std::string cookie = GetBilibiliSearchCookie(cancelFlag, false);

			auto fetchSearchPage = [&](int page, std::vector<BiliItem> &primary, std::vector<BiliItem> &relaxed) {
				if (cancelFlag.load(std::memory_order_acquire))
				{
					return;
				}
				std::string searchUrl =
					"https://api.bilibili.com/x/web-interface/search/type?search_type=video&keyword=" +
					encTag + "&page=" + std::to_string(page);

				HttpFetchResult res = FetchUrlToMemory(
					searchUrl, 4 * 1024 * 1024, cancelFlag, "https://search.bilibili.com/", cookie
				);
				if (res.statusCode == 412 && !cancelFlag.load(std::memory_order_acquire))
				{
					cookie = GetBilibiliSearchCookie(cancelFlag, true);
					res = FetchUrlToMemory(
						searchUrl, 4 * 1024 * 1024, cancelFlag, "https://search.bilibili.com/", cookie
					);
				}
				if (!res.success || res.body.empty())
				{
					return;
				}

				std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
				JsonScanner js(json);

				size_t codeVal = 0;
				int64_t code = -1;
				if (!js.FindKeyInSlice(0, json.size(), "code", codeVal) ||
					!js.ParseInt64At(codeVal, code) || code != 0)
				{
					return;
				}

				size_t dataVal = 0, dataEnd = 0;
				size_t listVal = 0, listEnd = 0;
				if (!js.FindKeyInSlice(0, json.size(), "data", dataVal) ||
					!js.ExtractBlockBounds(dataVal, '{', '}', dataEnd) ||
					!js.FindKeyInSlice(dataVal, dataEnd, "result", listVal) ||
					!js.ExtractBlockBounds(listVal, '[', ']', listEnd))
				{
					return;
				}

				auto objs = js.SplitArrayObjects(listVal, listEnd);
				for (const auto &obj : objs)
				{
					BiliItem it;
					size_t v = 0;
					if (!js.FindKeyInSlice(obj.first, obj.second, "bvid", v) ||
						!js.ParseStringAt(v, it.bvid) || it.bvid.empty())
					{
						continue;
					}

					int durSec = -1;
					if (js.FindKeyInSlice(obj.first, obj.second, "duration", v))
					{
						std::string durStr;
						int64_t durInt = 0;
						if (js.ParseStringAt(v, durStr))
						{
							durSec = ParseDurationSeconds(durStr);
						}
						else if (js.ParseInt64At(v, durInt))
						{
							durSec = static_cast<int>(durInt);
						}
					}

					if (js.FindKeyInSlice(obj.first, obj.second, "title", v))
					{
						std::string rawTitle;
						if (js.ParseStringAt(v, rawTitle))
						{
							it.title = SanitizeTitle(StripHtmlAndDecodeEntities(rawTitle));
						}
					}
					if (it.title.empty())
					{
						it.title = it.bvid;
					}

					if (durSec >= 15 && durSec <= 480)
					{
						primary.push_back(std::move(it));
					}
					else if (durSec < 0 || (durSec >= 5 && durSec <= 900))
					{
						relaxed.push_back(std::move(it));
					}
				}
			};

			std::uniform_int_distribution<int> pagePct(1, 100);
			int initPage = (pagePct(rng) <= 70) ? 1 : 2;

			std::vector<BiliItem> primary;
			std::vector<BiliItem> relaxed;
			fetchSearchPage(initPage, primary, relaxed);

			if (initPage == 2 && primary.empty() && relaxed.empty() && !cancelFlag.load(std::memory_order_acquire))
			{
				fetchSearchPage(1, primary, relaxed);
			}

			std::vector<BiliItem> &chosen = !primary.empty() ? primary : relaxed;
			if (chosen.empty())
			{
				errOut = "No Bilibili videos found for tag: " + tag;
				return false;
			}

			std::shuffle(chosen.begin(), chosen.end(), rng);
			size_t limit = std::min<size_t>(chosen.size(), 6);
			for (size_t i = 0; i < limit; ++i)
			{
				const auto &it = chosen[i];
				RollCandidate cand;
				cand.title = prefix + it.title;
				cand.urls.push_back("bili://" + it.bvid);
				cand.referer = "https://www.bilibili.com/";
				outCandidates.push_back(std::move(cand));
			}
			return !outCandidates.empty();
		}

		// Untagged: roll from Bilibili rankings + popular list
		std::uniform_int_distribution<int> popDist(1, 5);
		std::vector<std::string> endpoints = {
			"https://api.bilibili.com/x/web-interface/ranking/v2?rid=3&type=all",
			"https://api.bilibili.com/x/web-interface/ranking/v2?rid=3&type=all",
			"https://api.bilibili.com/x/web-interface/ranking/v2?rid=119&type=all",
			"https://api.bilibili.com/x/web-interface/ranking/v2?rid=129&type=all",
			"https://api.bilibili.com/x/web-interface/popular?pn=" + std::to_string(popDist(rng)) + "&ps=50"
		};
		std::shuffle(endpoints.begin(), endpoints.end(), rng);

		std::vector<BiliItem> items;
		size_t tried = 0;
		for (size_t i = 0; i < endpoints.size() && items.empty() && tried < 2; ++i)
		{
			if (i > 0 && endpoints[i] == endpoints[i - 1])
			{
				continue;
			}
			++tried;

			if (cancelFlag.load(std::memory_order_acquire))
			{
				return false;
			}

			HttpFetchResult res = FetchUrlToMemory(endpoints[i], 4 * 1024 * 1024, cancelFlag, "https://www.bilibili.com/");
			if (!res.success || res.body.empty())
			{
				continue;
			}

			std::string json(reinterpret_cast<const char *>(res.body.data()), res.body.size());
			JsonScanner js(json);

			size_t codeVal = 0;
			int64_t code = -1;
			if (!js.FindKeyInSlice(0, json.size(), "code", codeVal) ||
				!js.ParseInt64At(codeVal, code) || code != 0)
			{
				continue;
			}

			size_t dataVal = 0, dataEnd = 0;
			size_t listVal = 0, listEnd = 0;
			if (!js.FindKeyInSlice(0, json.size(), "data", dataVal) ||
				!js.ExtractBlockBounds(dataVal, '{', '}', dataEnd) ||
				!js.FindKeyInSlice(dataVal, dataEnd, "list", listVal) ||
				!js.ExtractBlockBounds(listVal, '[', ']', listEnd))
			{
				continue;
			}

			auto objs = js.SplitArrayObjects(listVal, listEnd);
			for (const auto &obj : objs)
			{
				BiliItem it;
				int64_t duration = 0;
				size_t v = 0;

				if (!js.FindKeyInSlice(obj.first, obj.second, "bvid", v) ||
					!js.ParseStringAt(v, it.bvid) || it.bvid.empty())
				{
					continue;
				}
				if (js.FindKeyInSlice(obj.first, obj.second, "duration", v))
				{
					js.ParseInt64At(v, duration);
				}
				if (duration < 15 || duration > 420)
				{
					continue;
				}
				if (js.FindKeyInSlice(obj.first, obj.second, "title", v))
				{
					js.ParseStringAt(v, it.title);
					it.title = SanitizeTitle(it.title);
				}
				if (it.title.empty())
				{
					it.title = it.bvid;
				}
				items.push_back(std::move(it));
			}
		}

		if (items.empty())
		{
			errOut = "Failed to roll Bilibili list";
			return false;
		}

		std::shuffle(items.begin(), items.end(), rng);
		size_t limit = std::min<size_t>(items.size(), 5);
		for (size_t i = 0; i < limit; ++i)
		{
			const auto &it = items[i];
			RollCandidate cand;
			cand.title = prefix + it.title;
			cand.urls.push_back("bili://" + it.bvid);
			cand.referer = "https://www.bilibili.com/";
			outCandidates.push_back(std::move(cand));
		}

		return !outCandidates.empty();
	}
} // namespace

bool ValidateRollUri(const std::string &rollUri, std::string &errOut)
{
	std::string target, tag, tpl;
	if (!ParseRollUri(rollUri, target, tag, tpl))
	{
		errOut = "Invalid roll URI";
		return false;
	}

	if (target != "osu" && target != "wy" && target != "bili")
	{
		errOut = "Unsupported roll target";
		return false;
	}

	if (!tpl.empty())
	{
		std::string testUrl = ApplyTemplate(tpl, "1");
		if (!ValidateExternalHttpUrl(testUrl, errOut))
		{
			return false;
		}
	}

	return true;
}

bool ResolveRollCandidates(
	const std::string &rollUri,
	const std::atomic<bool> &cancelFlag,
	std::vector<RollCandidate> &outCandidates,
	std::string &errOut)
{
	outCandidates.clear();
	errOut.clear();

	std::string target, tag, tpl;
	if (!ParseRollUri(rollUri, target, tag, tpl))
	{
		errOut = "Invalid roll URI";
		return false;
	}

	if (target == "osu")
	{
		return ResolveOsuRoll(tpl, tag, cancelFlag, outCandidates, errOut);
	}
	if (target == "wy")
	{
		return ResolveNeteaseRoll(tpl, tag, cancelFlag, outCandidates, errOut);
	}
	if (target == "bili")
	{
		return ResolveBiliRoll(tag, cancelFlag, outCandidates, errOut);
	}

	errOut = "Unsupported roll target";
	return false;
}
