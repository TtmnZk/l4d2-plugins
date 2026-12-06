#include "bilibili_resolver.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstdint>
#include <cstring>

#include "http_fetcher.h"
#include "json_scanner.h"

namespace
{
	bool ExtractBvidOrAidFromText(const std::string &text, std::string &bvid, std::string &aid, int &pageNum)
	{
		bvid.clear();
		aid.clear();
		pageNum = 1;

		// Check ?p=N or &p=N
		for (size_t i = 0; i + 2 < text.size(); ++i)
		{
			if ((text[i] == '?' || text[i] == '&') && (text[i + 1] == 'p' || text[i + 1] == 'P') && text[i + 2] == '=')
			{
				int p = std::atoi(text.c_str() + i + 3);
				if (p > 0) pageNum = p;
			}
		}

		// Search for BV + 10 alnum
		for (size_t i = 0; i + 12 <= text.size(); ++i)
		{
			if (text[i] == 'B' && text[i + 1] == 'V')
			{
				bool ok = true;
				for (size_t k = 2; k < 12; ++k)
				{
					if (!std::isalnum(static_cast<unsigned char>(text[i + k])))
					{
						ok = false;
						break;
					}
				}
				if (ok)
				{
					bvid = text.substr(i, 12);
					return true;
				}
			}
		}

		// Search for av + digits (case-insensitive)
		for (size_t i = 0; i + 3 <= text.size(); ++i)
		{
			if ((text[i] == 'a' || text[i] == 'A') && (text[i + 1] == 'v' || text[i + 1] == 'V') &&
				std::isdigit(static_cast<unsigned char>(text[i + 2])))
			{
				size_t j = i + 2;
				while (j < text.size() && std::isdigit(static_cast<unsigned char>(text[j])))
				{
					++j;
				}
				aid = text.substr(i + 2, j - (i + 2));
				return !aid.empty();
			}
		}

		return false;
	}

	struct DashAudioTrack
	{
		int64_t id = 0;
		int64_t bandwidth = 0;
		std::string codecs;
		std::vector<std::string> urls;
	};
} // namespace

bool ResolveBilibiliAudio(
	const std::string &biliUri,
	const std::atomic<bool> &cancelFlag,
	BilibiliResolvedAudio &out,
	std::string &errOut)
{
	out = BilibiliResolvedAudio{};
	if (biliUri.rfind("bili://", 0) != 0)
	{
		errOut = "Invalid Bilibili URI";
		return false;
	}

	std::string spec = biliUri.substr(7);
	std::string bvid, aid;
	int pageNum = 1;

	if (spec.rfind("b23/", 0) == 0)
	{
		std::string shortUrl = spec.substr(4);
		std::string resolvedUrl;
		if (!ResolveRedirectLocation(shortUrl, cancelFlag, resolvedUrl, errOut))
		{
			if (errOut.empty()) errOut = "Failed to resolve b23.tv link";
			return false;
		}
		if (!ExtractBvidOrAidFromText(resolvedUrl, bvid, aid, pageNum))
		{
			errOut = "No BV/av ID found in redirected URL";
			return false;
		}
	}
	else if (!ExtractBvidOrAidFromText(spec, bvid, aid, pageNum))
	{
		errOut = "Missing BV/av ID";
		return false;
	}

	// 1. Fetch video metadata (cid + title)
	std::string viewUrl = !bvid.empty()
		? ("https://api.bilibili.com/x/web-interface/view?bvid=" + bvid)
		: ("https://api.bilibili.com/x/web-interface/view?aid=" + aid);

	HttpFetchResult viewRes = FetchUrlToMemory(viewUrl, 2 * 1024 * 1024, cancelFlag, "https://www.bilibili.com/");
	if (!viewRes.success)
	{
		errOut = "Bilibili view API failed: " + viewRes.error;
		return false;
	}

	std::string viewJson(reinterpret_cast<const char *>(viewRes.body.data()), viewRes.body.size());
	JsonScanner vj(viewJson);

	size_t codeVal = 0;
	int64_t apiCode = -1;
	if (!vj.FindKeyInSlice(0, viewJson.size(), "code", codeVal) || !vj.ParseInt64At(codeVal, apiCode))
	{
		errOut = "Invalid Bilibili view response";
		return false;
	}
	if (apiCode != 0)
	{
		std::string msg;
		size_t msgVal = 0;
		if (vj.FindKeyInSlice(0, viewJson.size(), "message", msgVal))
		{
			vj.ParseStringAt(msgVal, msg);
		}
		errOut = "Bilibili video unavailable (" + std::to_string(apiCode) + (msg.empty() ? "" : (": " + msg)) + ")";
		return false;
	}

	size_t dataVal = 0, dataEnd = 0;
	if (!vj.FindKeyInSlice(0, viewJson.size(), "data", dataVal) || !vj.ExtractBlockBounds(dataVal, '{', '}', dataEnd))
	{
		errOut = "Missing data in Bilibili view response";
		return false;
	}

	size_t titleVal = 0;
	if (vj.FindKeyInSlice(dataVal, dataEnd, "title", titleVal))
	{
		vj.ParseStringAt(titleVal, out.title);
	}

	int64_t cid = 0;
	size_t cidVal = 0;
	if (vj.FindKeyInSlice(dataVal, dataEnd, "cid", cidVal))
	{
		vj.ParseInt64At(cidVal, cid);
	}

	// Support ?p=N via pages[]
	if (pageNum > 1)
	{
		size_t pagesVal = 0, pagesEnd = 0;
		if (vj.FindKeyInSlice(dataVal, dataEnd, "pages", pagesVal) &&
			vj.ExtractBlockBounds(pagesVal, '[', ']', pagesEnd))
		{
			auto objs = vj.SplitArrayObjects(pagesVal, pagesEnd);
			for (const auto &obj : objs)
			{
				size_t pVal = 0;
				int64_t pNo = 0;
				if (vj.FindKeyInSlice(obj.first, obj.second, "page", pVal) && vj.ParseInt64At(pVal, pNo) && pNo == pageNum)
				{
					size_t pCidVal = 0;
					if (vj.FindKeyInSlice(obj.first, obj.second, "cid", pCidVal))
					{
						vj.ParseInt64At(pCidVal, cid);
					}
					size_t partVal = 0;
					std::string partName;
					if (vj.FindKeyInSlice(obj.first, obj.second, "part", partVal) && vj.ParseStringAt(partVal, partName) && !partName.empty())
					{
						out.title += " [P" + std::to_string(pageNum) + " " + partName + "]";
					}
					break;
				}
			}
		}
	}

	if (cid <= 0)
	{
		errOut = "Could not find video CID";
		return false;
	}

	// 2. Fetch DASH audio tracks
	std::string playUrl = !bvid.empty()
		? ("https://api.bilibili.com/x/player/playurl?bvid=" + bvid + "&cid=" + std::to_string(cid) + "&qn=64&fnval=16")
		: ("https://api.bilibili.com/x/player/playurl?avid=" + aid + "&cid=" + std::to_string(cid) + "&qn=64&fnval=16");

	HttpFetchResult playRes = FetchUrlToMemory(playUrl, 2 * 1024 * 1024, cancelFlag, "https://www.bilibili.com/");
	if (!playRes.success)
	{
		errOut = "Bilibili playurl API failed: " + playRes.error;
		return false;
	}

	std::string playJson(reinterpret_cast<const char *>(playRes.body.data()), playRes.body.size());
	JsonScanner pj(playJson);

	size_t pCodeVal = 0;
	int64_t pCode = -1;
	if (!pj.FindKeyInSlice(0, playJson.size(), "code", pCodeVal) || !pj.ParseInt64At(pCodeVal, pCode) || pCode != 0)
	{
		errOut = "Bilibili playurl error (" + std::to_string(pCode) + ")";
		return false;
	}

	size_t pDataVal = 0, pDataEnd = 0;
	size_t dashVal = 0, dashEnd = 0;
	size_t audioVal = 0, audioEnd = 0;
	if (!pj.FindKeyInSlice(0, playJson.size(), "data", pDataVal) || !pj.ExtractBlockBounds(pDataVal, '{', '}', pDataEnd) ||
		!pj.FindKeyInSlice(pDataVal, pDataEnd, "dash", dashVal) || !pj.ExtractBlockBounds(dashVal, '{', '}', dashEnd) ||
		!pj.FindKeyInSlice(dashVal, dashEnd, "audio", audioVal) || !pj.ExtractBlockBounds(audioVal, '[', ']', audioEnd))
	{
		errOut = "No DASH audio stream found for this video";
		return false;
	}

	auto trackObjs = pj.SplitArrayObjects(audioVal, audioEnd);
	std::vector<DashAudioTrack> tracks;

	for (const auto &obj : trackObjs)
	{
		DashAudioTrack tr;
		size_t v = 0;
		if (pj.FindKeyInSlice(obj.first, obj.second, "id", v)) pj.ParseInt64At(v, tr.id);
		if (pj.FindKeyInSlice(obj.first, obj.second, "bandwidth", v)) pj.ParseInt64At(v, tr.bandwidth);
		if (pj.FindKeyInSlice(obj.first, obj.second, "codecs", v)) pj.ParseStringAt(v, tr.codecs);

		// Prefer backupUrl (official bilivideo.com CDN) before baseUrl (which is often PCDN)
		size_t buEnd = 0;
		if (pj.FindKeyInSlice(obj.first, obj.second, "backupUrl", v) && pj.ExtractBlockBounds(v, '[', ']', buEnd))
		{
			auto arr = pj.ParseStringArray(v, buEnd);
			tr.urls.insert(tr.urls.end(), arr.begin(), arr.end());
		}
		else if (pj.FindKeyInSlice(obj.first, obj.second, "backup_url", v) && pj.ExtractBlockBounds(v, '[', ']', buEnd))
		{
			auto arr = pj.ParseStringArray(v, buEnd);
			tr.urls.insert(tr.urls.end(), arr.begin(), arr.end());
		}

		std::string baseUrl;
		if (pj.FindKeyInSlice(obj.first, obj.second, "baseUrl", v) && pj.ParseStringAt(v, baseUrl) && !baseUrl.empty())
		{
			tr.urls.push_back(baseUrl);
		}
		else if (pj.FindKeyInSlice(obj.first, obj.second, "base_url", v) && pj.ParseStringAt(v, baseUrl) && !baseUrl.empty())
		{
			tr.urls.push_back(baseUrl);
		}

		if (!tr.urls.empty())
		{
			tracks.push_back(std::move(tr));
		}
	}

	if (tracks.empty())
	{
		errOut = "Bilibili returned empty DASH audio list";
		return false;
	}

	// Sort: mp4a.40.2 (AAC-LC) first, then lowest bandwidth (smallest download for voice quality)
	std::sort(tracks.begin(), tracks.end(), [](const DashAudioTrack &a, const DashAudioTrack &b) {
		bool aLc = (a.codecs.find("mp4a.40.2") != std::string::npos);
		bool bLc = (b.codecs.find("mp4a.40.2") != std::string::npos);
		if (aLc != bLc) return aLc > bLc;
		return a.bandwidth < b.bandwidth;
	});

	for (const auto &tr : tracks)
	{
		for (const auto &u : tr.urls)
		{
			if (std::find(out.candidateUrls.begin(), out.candidateUrls.end(), u) == out.candidateUrls.end())
			{
				out.candidateUrls.push_back(u);
			}
		}
	}

	if (out.title.empty())
	{
		out.title = !bvid.empty() ? bvid : ("av" + aid);
	}
	return !out.candidateUrls.empty();
}
