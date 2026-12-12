#include "audio_decoder.h"

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <chrono>
#include <cstring>

#define DR_MP3_IMPLEMENTATION
#include "third_party/dr_mp3.h"

#define STB_VORBIS_HEADER_ONLY
#include "third_party/stb_vorbis.c"

#include "neaacdec.h"

namespace
{
	inline uint16_t ReadBE16(const uint8_t *p)
	{
		return static_cast<uint16_t>((uint16_t(p[0]) << 8) | uint16_t(p[1]));
	}

	inline uint32_t ReadBE32(const uint8_t *p)
	{
		return (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16) |
		       (uint32_t(p[2]) << 8) | uint32_t(p[3]);
	}

	inline uint64_t ReadBE64(const uint8_t *p)
	{
		return (uint64_t(ReadBE32(p)) << 32) | uint64_t(ReadBE32(p + 4));
	}

	inline bool FourCCEq(const uint8_t *p, const char *fourcc)
	{
		return p[0] == fourcc[0] && p[1] == fourcc[1] && p[2] == fourcc[2] && p[3] == fourcc[3];
	}

	struct BoxHeader
	{
		uint32_t type = 0;
		const char *name = "";
		size_t boxStart = 0;
		size_t payloadStart = 0;
		size_t boxEnd = 0;
	};

	bool ReadBoxHeader(const uint8_t *buf, size_t offset, size_t limit, BoxHeader &out)
	{
		if (offset + 8 > limit)
		{
			return false;
		}
		uint64_t sz = ReadBE32(buf + offset);
		size_t hdrLen = 8;
		if (sz == 1)
		{
			if (offset + 16 > limit) return false;
			sz = ReadBE64(buf + offset + 8);
			hdrLen = 16;
		}
		else if (sz == 0)
		{
			sz = limit - offset;
		}
		if (sz < hdrLen || sz > limit - offset)
		{
			return false;
		}
		out.type = ReadBE32(buf + offset + 4);
		out.boxStart = offset;
		out.payloadStart = offset + hdrLen;
		out.boxEnd = offset + static_cast<size_t>(sz);
		return true;
	}

	bool ExtractAscFromEsds(const uint8_t *p, size_t len, std::vector<uint8_t> &ascOut)
	{
		if (len < 4) return false;
		size_t pos = 4; // skip FullBox version + flags

		auto readDescLen = [&](size_t &cur, size_t end) -> int {
			uint32_t val = 0;
			for (int k = 0; k < 4 && cur < end; ++k)
			{
				uint8_t b = p[cur++];
				val = (val << 7) | (b & 0x7F);
				if ((b & 0x80) == 0)
				{
					return static_cast<int>(val);
				}
			}
			return -1;
		};

		while (pos < len)
		{
			uint8_t tag = p[pos++];
			int dlen = readDescLen(pos, len);
			if (dlen < 0 || pos + static_cast<size_t>(dlen) > len)
			{
				break;
			}
			size_t descEnd = pos + static_cast<size_t>(dlen);

			if (tag == 0x03) // ES_Descriptor
			{
				if (pos + 3 > descEnd) break;
				uint8_t flags = p[pos + 2];
				pos += 3;
				if ((flags & 0x80) != 0) pos += 2; // dependsOn_ES_ID
				if ((flags & 0x40) != 0 && pos < descEnd)
				{
					uint8_t urlLen = p[pos++];
					pos += urlLen;
				}
				if ((flags & 0x20) != 0) pos += 2; // OCR_ES_Id
				continue; // parse child descriptors inside ES_Descriptor
			}
			else if (tag == 0x04) // DecoderConfigDescriptor
			{
				if (pos + 13 > descEnd) break;
				pos += 13;
				continue; // parse child DecoderSpecificInfo
			}
			else if (tag == 0x05) // DecoderSpecificInfo -> AudioSpecificConfig
			{
				if (dlen > 0)
				{
					ascOut.assign(p + pos, p + descEnd);
					return true;
				}
				return false;
			}
			else
			{
				pos = descEnd;
			}
		}
		return false;
	}

	struct Mp4ParsedData
	{
		const std::chrono::steady_clock::time_point deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
		size_t budget = 500000;
		void Consume(size_t count)
		{
			if (count > budget || std::chrono::steady_clock::now() > deadline)
				throw std::runtime_error("MP4 parsing budget exceeded");
			budget -= count;
		}
		std::vector<uint8_t> asc;
		uint32_t trexDefaultSampleSize = 0;
		std::vector<AudioDecoder::AacSampleSlice> samples;

		// Non-fragmented stbl fallback
		uint32_t stszUniformSize = 0;
		std::vector<uint32_t> stszSizes;
		std::vector<uint64_t> stcoOffsets;
		struct StscEntry
		{
			uint32_t firstChunk;
			uint32_t samplesPerChunk;
		};
		std::vector<StscEntry> stscEntries;
	};

	void ParseBoxTree(const uint8_t *buf, size_t start, size_t end, size_t currentMoofStart, Mp4ParsedData &out, unsigned depth = 0)
	{
		if (depth > 16) throw std::runtime_error("MP4 nesting limit exceeded");
		size_t pos = start;
		BoxHeader box;
		while (ReadBoxHeader(buf, pos, end, box))
		{
			out.Consume(1);
			const uint8_t *typePtr = buf + box.boxStart + 4;
			const size_t pStart = box.payloadStart;
			const size_t pLen = box.boxEnd - box.payloadStart;

			if (FourCCEq(typePtr, "moov") || FourCCEq(typePtr, "trak") ||
				FourCCEq(typePtr, "mdia") || FourCCEq(typePtr, "minf") ||
				FourCCEq(typePtr, "stbl") || FourCCEq(typePtr, "mvex"))
			{
				ParseBoxTree(buf, pStart, box.boxEnd, currentMoofStart, out, depth + 1);
			}
			else if (FourCCEq(typePtr, "moof"))
			{
				ParseBoxTree(buf, pStart, box.boxEnd, box.boxStart, out, depth + 1);
			}
			else if (FourCCEq(typePtr, "traf"))
			{
				uint64_t baseDataOffset = static_cast<uint64_t>(currentMoofStart);
				uint32_t defaultSampleSize = out.trexDefaultSampleSize;
				uint64_t curSampleOffset = baseDataOffset;
				bool hasBaseOffset = false;

				size_t tpos = pStart;
				BoxHeader child;
				while (ReadBoxHeader(buf, tpos, box.boxEnd, child))
				{
					out.Consume(1);
					const uint8_t *ct = buf + child.boxStart + 4;
					const size_t cp = child.payloadStart;
					const size_t clen = child.boxEnd - child.payloadStart;

					if (FourCCEq(ct, "tfhd") && clen >= 8)
					{
						uint32_t flags = ReadBE32(buf + cp) & 0x00FFFFFF;
						size_t c = cp + 8; // skip version/flags + track_ID
						if ((flags & 0x000001) && c + 8 <= child.boxEnd)
						{
							baseDataOffset = ReadBE64(buf + c);
							hasBaseOffset = true;
							c += 8;
						}
						if (!hasBaseOffset)
						{
							baseDataOffset = static_cast<uint64_t>(currentMoofStart);
						}
						if ((flags & 0x000002) && c + 4 <= child.boxEnd) c += 4;
						if ((flags & 0x000008) && c + 4 <= child.boxEnd) c += 4;
						if ((flags & 0x000010) && c + 4 <= child.boxEnd)
						{
							defaultSampleSize = ReadBE32(buf + c);
							c += 4;
						}
						curSampleOffset = baseDataOffset;
					}
					else if (FourCCEq(ct, "trun") && clen >= 8)
					{
						uint32_t flags = ReadBE32(buf + cp) & 0x00FFFFFF;
						uint32_t sampleCount = ReadBE32(buf + cp + 4);
						out.Consume(sampleCount);
						size_t c = cp + 8;

						if ((flags & 0x000001) && c + 4 <= child.boxEnd)
						{
							int32_t dataOffset = static_cast<int32_t>(ReadBE32(buf + c));
							curSampleOffset = static_cast<uint64_t>(static_cast<int64_t>(baseDataOffset) + dataOffset);
							c += 4;
						}
						if ((flags & 0x000004) && c + 4 <= child.boxEnd)
						{
							c += 4;
						}

						for (uint32_t si = 0; si < sampleCount; ++si)
						{
							if (flags & 0x000100)
							{
								if (c + 4 > child.boxEnd) break;
								c += 4;
							}
							uint32_t ssz = defaultSampleSize;
							if (flags & 0x000200)
							{
								if (c + 4 > child.boxEnd) break;
								ssz = ReadBE32(buf + c);
								c += 4;
							}
							if (flags & 0x000400)
							{
								if (c + 4 > child.boxEnd) break;
								c += 4;
							}
							if (flags & 0x000800)
							{
								if (c + 4 > child.boxEnd) break;
								c += 4;
							}

							if (ssz > 0)
							{
								if (curSampleOffset > UINT32_MAX) throw std::runtime_error("MP4 offset overflow");
								out.samples.push_back({ static_cast<size_t>(curSampleOffset), static_cast<size_t>(ssz) });
								curSampleOffset += ssz;
							}
						}
					}

					tpos = child.boxEnd;
				}
			}
			else if (FourCCEq(typePtr, "trex") && pLen >= 20)
			{
				out.trexDefaultSampleSize = ReadBE32(buf + pStart + 16);
			}
			else if (FourCCEq(typePtr, "stsd") && pLen >= 8)
			{
				uint32_t entryCount = ReadBE32(buf + pStart + 4);
				size_t epos = pStart + 8;
				for (uint32_t ei = 0; ei < entryCount; ++ei)
				{
					out.Consume(1);
					BoxHeader entry;
					if (!ReadBoxHeader(buf, epos, box.boxEnd, entry)) break;
					const uint8_t *et = buf + entry.boxStart + 4;
					if (FourCCEq(et, "mp4a") && (entry.boxEnd - entry.payloadStart) >= 28)
					{
						uint16_t version = ReadBE16(buf + entry.payloadStart + 8);
						size_t extra = (version == 1) ? 16 : ((version == 2) ? 36 : 0);
						size_t subStart = entry.payloadStart + 28 + extra;
						if (subStart < entry.boxEnd)
						{
							ParseBoxTree(buf, subStart, entry.boxEnd, currentMoofStart, out, depth + 1);
						}
					}
					epos = entry.boxEnd;
				}
			}
			else if (FourCCEq(typePtr, "esds"))
			{
				if (out.asc.empty())
				{
					ExtractAscFromEsds(buf + pStart, pLen, out.asc);
				}
			}
			else if (FourCCEq(typePtr, "stsz") && pLen >= 12)
			{
				uint32_t uniformSz = ReadBE32(buf + pStart + 4);
				uint32_t count = ReadBE32(buf + pStart + 8);
				out.Consume(count);
				out.stszUniformSize = uniformSz;
				if (uniformSz == 0)
				{
					out.stszSizes.clear();
					out.stszSizes.reserve(std::min<uint32_t>(count, 500000));
					for (uint32_t i = 0; i < count && pStart + 12 + (i + 1) * 4 <= box.boxEnd; ++i)
					{
						out.stszSizes.push_back(ReadBE32(buf + pStart + 12 + i * 4));
					}
				}
				else
				{
					out.stszSizes.assign(std::min<uint32_t>(count, 500000), uniformSz);
				}
			}
			else if (FourCCEq(typePtr, "stco") && pLen >= 8)
			{
				uint32_t count = ReadBE32(buf + pStart + 4);
				out.Consume(count);
				out.stcoOffsets.clear();
				out.stcoOffsets.reserve(std::min<uint32_t>(count, 500000));
				for (uint32_t i = 0; i < count && pStart + 8 + (i + 1) * 4 <= box.boxEnd; ++i)
				{
					out.stcoOffsets.push_back(ReadBE32(buf + pStart + 8 + i * 4));
				}
			}
			else if (FourCCEq(typePtr, "co64") && pLen >= 8)
			{
				uint32_t count = ReadBE32(buf + pStart + 4);
				out.Consume(count);
				out.stcoOffsets.clear();
				out.stcoOffsets.reserve(std::min<uint32_t>(count, 500000));
				for (uint32_t i = 0; i < count && pStart + 8 + (i + 1) * 8 <= box.boxEnd; ++i)
				{
					out.stcoOffsets.push_back(ReadBE64(buf + pStart + 8 + i * 8));
				}
			}
			else if (FourCCEq(typePtr, "stsc") && pLen >= 8)
			{
				uint32_t count = ReadBE32(buf + pStart + 4);
				out.Consume(count);
				out.stscEntries.clear();
				for (uint32_t i = 0; i < count && pStart + 8 + (i + 1) * 12 <= box.boxEnd; ++i)
				{
					uint32_t fc = ReadBE32(buf + pStart + 8 + i * 12);
					uint32_t spc = ReadBE32(buf + pStart + 8 + i * 12 + 4);
					out.stscEntries.push_back({ fc, spc });
				}
			}

			pos = box.boxEnd;
		}
	}
} // namespace

AudioDecoder::AudioDecoder()
	: m_Type(Format_None)
	, m_Mp3(nullptr)
	, m_Vorbis(nullptr)
	, m_Aac(nullptr)
	, m_AacSampleIndex(0)
	, m_AacCarryPos(0)
	, m_SrcSampleRate(0)
	, m_SrcChannels(0)
	, m_TargetSampleRate(11025)
{
}

AudioDecoder::~AudioDecoder()
{
	Close();
}

bool AudioDecoder::OpenMp4Aac(std::string &errOut)
{
	Mp4ParsedData parsed;
	try
	{
		ParseBoxTree(m_Data.data(), 0, m_Data.size(), 0, parsed);
	}
	catch (const std::runtime_error &ex)
	{
		errOut = ex.what();
		return false;
	}

	if (parsed.asc.empty())
	{
		errOut = "MP4/M4S missing AAC AudioSpecificConfig (esds)";
		return false;
	}

	// If fragmented samples weren't found, reconstruct from stbl (stsz + stco + stsc)
	if (parsed.samples.empty() && !parsed.stszSizes.empty() && !parsed.stcoOffsets.empty() && !parsed.stscEntries.empty())
	{
		size_t sampleIdx = 0, run = 0;
		const size_t totalSamples = parsed.stszSizes.size();
		const size_t numChunks = parsed.stcoOffsets.size();

		for (size_t chunkIdx = 0; chunkIdx < numChunks && sampleIdx < totalSamples; ++chunkIdx)
		{
			uint32_t oneBasedChunk = static_cast<uint32_t>(chunkIdx + 1);
			while (run + 1 < parsed.stscEntries.size() && parsed.stscEntries[run + 1].firstChunk <= oneBasedChunk)
				++run;
			uint32_t spc = parsed.stscEntries[run].samplesPerChunk;
			uint64_t offset = parsed.stcoOffsets[chunkIdx];
			for (uint32_t k = 0; k < spc && sampleIdx < totalSamples; ++k)
			{
				uint32_t sz = parsed.stszSizes[sampleIdx++];
				if (sz > 0)
				{
					if (offset > m_Data.size() || sz > m_Data.size() - offset)
					{
						errOut = "AAC sample outside file";
						return false;
					}
					parsed.samples.push_back({ static_cast<size_t>(offset), static_cast<size_t>(sz) });
					offset += sz;
				}
			}
		}
	}

	if (parsed.samples.empty())
	{
		errOut = "MP4/M4S contains no AAC audio frames";
		return false;
	}

	NeAACDecHandle hDec = NeAACDecOpen();
	if (!hDec)
	{
		errOut = "NeAACDecOpen failed";
		return false;
	}

	NeAACDecConfigurationPtr cfg = NeAACDecGetCurrentConfiguration(hDec);
	if (cfg)
	{
		cfg->outputFormat = FAAD_FMT_16BIT;
		cfg->downMatrix = 1;
		NeAACDecSetConfiguration(hDec, cfg);
	}

	unsigned long sr = 0;
	unsigned char ch = 0;
	char initRes = NeAACDecInit2(
		hDec,
		parsed.asc.data(),
		static_cast<unsigned long>(parsed.asc.size()),
		&sr,
		&ch
	);
	if (initRes < 0 || sr == 0 || ch == 0)
	{
		NeAACDecClose(hDec);
		errOut = "NeAACDecInit2 failed for AAC stream";
		return false;
	}

	m_Aac = hDec;
	m_AacSamples = std::move(parsed.samples);
	m_AacSampleIndex = 0;
	m_AacCarry.clear();
	m_AacCarryPos = 0;
	m_SrcSampleRate = static_cast<int>(sr);
	m_SrcChannels = static_cast<int>(ch);
	m_Type = Format_MP4_AAC;
	return true;
}

bool AudioDecoder::OpenMemory(std::vector<uint8_t> &&encodedBytes, int targetSampleRate, std::string &errOut)
{
	Close();

	if (encodedBytes.size() < 16)
	{
		errOut = "Downloaded audio buffer too small";
		return false;
	}

	m_Data = std::move(encodedBytes);
	m_TargetSampleRate = std::max(8000, std::min(22050, targetSampleRate));

	const bool isOgg = (m_Data.size() >= 4 &&
		m_Data[0] == 'O' && m_Data[1] == 'g' && m_Data[2] == 'g' && m_Data[3] == 'S');
	const bool isMp4 = (m_Data.size() >= 12 &&
		m_Data[4] == 'f' && m_Data[5] == 't' && m_Data[6] == 'y' && m_Data[7] == 'p');

	if (isMp4)
	{
		if (!OpenMp4Aac(errOut))
		{
			Close();
			return false;
		}
	}
	else if (isOgg)
	{
		int vorbisErr = 0;
		stb_vorbis *v = stb_vorbis_open_memory(
			m_Data.data(),
			static_cast<int>(m_Data.size()),
			&vorbisErr,
			nullptr
		);
		if (v == nullptr)
		{
			errOut = "Failed to open OGG Vorbis stream (err " + std::to_string(vorbisErr) + ")";
			Close();
			return false;
		}
		stb_vorbis_info info = stb_vorbis_get_info(v);
		if (info.sample_rate <= 0 || info.channels <= 0)
		{
			stb_vorbis_close(v);
			errOut = "Invalid OGG stream metadata";
			Close();
			return false;
		}
		m_Vorbis = v;
		m_SrcSampleRate = static_cast<int>(info.sample_rate);
		m_SrcChannels = info.channels;
		m_Type = Format_OGG;
	}
	else
	{
		auto *mp3 = new drmp3();
		if (!drmp3_init_memory(mp3, m_Data.data(), m_Data.size(), nullptr))
		{
			delete mp3;
			errOut = "Failed to decode MP3 stream (unsupported format or invalid response)";
			Close();
			return false;
		}
		if (mp3->sampleRate == 0 || mp3->channels == 0)
		{
			drmp3_uninit(mp3);
			delete mp3;
			errOut = "Invalid MP3 stream metadata";
			Close();
			return false;
		}
		m_Mp3 = mp3;
		m_SrcSampleRate = static_cast<int>(mp3->sampleRate);
		m_SrcChannels = static_cast<int>(mp3->channels);
		m_Type = Format_MP3;
	}

	m_ScratchInterleaved.resize(2048 * static_cast<size_t>(std::max(1, m_SrcChannels)));
	m_InputPos = 0;
	m_Eof = false;
	return true;
}

void AudioDecoder::Close()
{
	if (m_Mp3 != nullptr)
	{
		auto *mp3 = static_cast<drmp3 *>(m_Mp3);
		drmp3_uninit(mp3);
		delete mp3;
		m_Mp3 = nullptr;
	}
	if (m_Vorbis != nullptr)
	{
		stb_vorbis_close(static_cast<stb_vorbis *>(m_Vorbis));
		m_Vorbis = nullptr;
	}
	if (m_Aac != nullptr)
	{
		NeAACDecClose(static_cast<NeAACDecHandle>(m_Aac));
		m_Aac = nullptr;
	}
	m_Type = Format_None;
	m_Data.clear();
	m_Data.shrink_to_fit();
	m_AacSamples.clear();
	m_AacSamples.shrink_to_fit();
	m_AacSampleIndex = 0;
	m_AacCarry.clear();
	m_AacCarryPos = 0;
	m_ScratchInterleaved.clear();
	m_Input.clear();
	if (m_Resampler) speex_resampler_destroy(m_Resampler);
	m_Resampler = nullptr;
	m_FilterRate = 0;
}

int AudioDecoder::ReadDecodedMonoChunk(int16_t *outMono, int maxFrames)
{
	if (m_Type == Format_MP3)
	{
		auto *mp3 = static_cast<drmp3 *>(m_Mp3);
		drmp3_uint64 got = drmp3_read_pcm_frames_s16(
			mp3,
			static_cast<drmp3_uint64>(maxFrames),
			m_ScratchInterleaved.data()
		);
		if (got == 0)
		{
			return 0;
		}
		for (drmp3_uint64 i = 0; i < got; ++i)
		{
			int32_t sum = 0;
			for (int ch = 0; ch < m_SrcChannels; ++ch)
			{
				sum += m_ScratchInterleaved[static_cast<size_t>(i) * m_SrcChannels + ch];
			}
			outMono[i] = static_cast<int16_t>(sum / m_SrcChannels);
		}
		return static_cast<int>(got);
	}
	else if (m_Type == Format_OGG)
	{
		auto *v = static_cast<stb_vorbis *>(m_Vorbis);
		int got = stb_vorbis_get_samples_short_interleaved(
			v,
			m_SrcChannels,
			m_ScratchInterleaved.data(),
			maxFrames * m_SrcChannels
		);
		if (got <= 0)
		{
			return 0;
		}
		for (int i = 0; i < got; ++i)
		{
			int32_t sum = 0;
			for (int ch = 0; ch < m_SrcChannels; ++ch)
			{
				sum += m_ScratchInterleaved[static_cast<size_t>(i) * m_SrcChannels + ch];
			}
			outMono[i] = static_cast<int16_t>(sum / m_SrcChannels);
		}
		return got;
	}
	else if (m_Type == Format_MP4_AAC)
	{
		auto hDec = static_cast<NeAACDecHandle>(m_Aac);
		int attempts = 0;
		while (m_AacCarryPos >= m_AacCarry.size())
		{
			m_AacCarry.clear();
			m_AacCarryPos = 0;

			if (m_AacSampleIndex >= m_AacSamples.size())
			{
				return 0;
			}

			if (++attempts > 64) return -1;
			const AacSampleSlice &sl = m_AacSamples[m_AacSampleIndex++];
			if (sl.offset > m_Data.size() || sl.size > m_Data.size() - sl.offset || sl.size == 0)
			{
				continue;
			}

			NeAACDecFrameInfo frameInfo {};
			void *pcm = NeAACDecDecode(
				hDec,
				&frameInfo,
				m_Data.data() + sl.offset,
				static_cast<unsigned long>(sl.size)
			);
			if (frameInfo.error != 0 || pcm == nullptr || frameInfo.samples == 0 || frameInfo.channels == 0)
			{
				continue;
			}

			if (frameInfo.samplerate > 0 && static_cast<int>(frameInfo.samplerate) != m_SrcSampleRate)
			{
				// Handle SBR/HE-AAC implicit 2x sample rate update if reported by decoder
				m_SrcSampleRate = static_cast<int>(frameInfo.samplerate);
			}

			const int ch = static_cast<int>(frameInfo.channels);
			const size_t frames = static_cast<size_t>(frameInfo.samples) / static_cast<size_t>(ch);
			const int16_t *samples16 = static_cast<const int16_t *>(pcm);
			m_AacCarry.resize(frames);
			for (size_t fi = 0; fi < frames; ++fi)
			{
				int32_t sum = 0;
				for (int c = 0; c < ch; ++c)
				{
					sum += samples16[fi * ch + c];
				}
				m_AacCarry[fi] = static_cast<int16_t>(sum / ch);
			}
		}

		size_t avail = m_AacCarry.size() - m_AacCarryPos;
		int take = static_cast<int>(std::min<size_t>(avail, static_cast<size_t>(maxFrames)));
		std::memcpy(outMono, m_AacCarry.data() + m_AacCarryPos, static_cast<size_t>(take) * sizeof(int16_t));
		m_AacCarryPos += static_cast<size_t>(take);
		return take;
	}
	return -1;
}

int AudioDecoder::ReadMonoResampled(int16_t *outSamples, int maxOutSamples, float volume)
{
	if (m_Type == Format_None || !outSamples || maxOutSamples <= 0 || !std::isfinite(volume))
		return -1;

	int produced = 0;
	while (produced < maxOutSamples)
	{
		if (m_InputPos == m_Input.size())
		{
			if (m_Eof) break;
			int16_t mono[2048];
			int got = ReadDecodedMonoChunk(mono, 2048);
			if (got < 0 || m_SrcSampleRate < 4000 || m_SrcSampleRate > 192000) return -1;
			// HE-AAC may report the actual sample rate only after its first frame.
			if (!m_Resampler)
			{
				if (!got) return 0;
				int err = 0;
				m_Resampler = speex_resampler_init(1, m_SrcSampleRate, m_TargetSampleRate, 9, &err);
				if (!m_Resampler || err) return -1;
				speex_resampler_skip_zeros(m_Resampler);
				m_FilterRate = m_SrcSampleRate;
			}
			if (m_FilterRate != m_SrcSampleRate)
			{
				if (speex_resampler_set_rate(m_Resampler, m_SrcSampleRate, m_TargetSampleRate)) return -1;
				m_FilterRate = m_SrcSampleRate;
			}
			m_InputPos = 0;
			if (got) m_Input.assign(mono, mono + got);
			else
			{
				m_Eof = true;
				m_Input.assign(speex_resampler_get_input_latency(m_Resampler), 0.0f);
				if (m_Input.empty()) break;
			}
		}

		float filtered[512];
		unsigned in = static_cast<unsigned>(m_Input.size() - m_InputPos);
		unsigned out = std::min(512, maxOutSamples - produced);
		if (speex_resampler_process_float(m_Resampler, 0, m_Input.data() + m_InputPos,
			&in, filtered, &out) || (!in && !out)) return -1;
		m_InputPos += in;
		for (unsigned i = 0; i < out; ++i)
		{
			float sample = filtered[i] * volume;
			constexpr float knee = 28000.0f;
			constexpr float headroom = 32767.0f - knee;
			if (std::fabs(sample) > knee)
				sample = std::copysign(knee + headroom * std::tanh((std::fabs(sample) - knee) / headroom), sample);
			outSamples[produced++] = static_cast<int16_t>(std::lround(sample));
		}
	}
	return produced;
}
