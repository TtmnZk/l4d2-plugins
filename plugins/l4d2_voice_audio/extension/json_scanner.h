#ifndef _INCLUDE_JSON_SCANNER_H_
#define _INCLUDE_JSON_SCANNER_H_

#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <utility>
#include <vector>

// Minimal lightweight JSON scanner for API responses
class JsonScanner
{
public:
	explicit JsonScanner(const std::string &src)
		: m_Src(src)
	{
	}

	size_t SkipWs(size_t pos, size_t end) const
	{
		while (pos < end && (m_Src[pos] == ' ' || m_Src[pos] == '\t' || m_Src[pos] == '\r' || m_Src[pos] == '\n'))
		{
			++pos;
		}
		return pos;
	}

	bool FindKeyInSlice(size_t start, size_t end, const std::string &key, size_t &valStart) const
	{
		size_t i = start;
		int depth = 0;
		bool inStr = false;

		while (i < end)
		{
			char c = m_Src[i];
			if (inStr)
			{
				if (c == '\\')
				{
					i += 2;
					continue;
				}
				if (c == '"')
				{
					inStr = false;
				}
				++i;
				continue;
			}

			if (c == '{' || c == '[')
			{
				++depth;
				++i;
				continue;
			}
			if (c == '}' || c == ']')
			{
				if (depth > 0) --depth;
				++i;
				continue;
			}

			if (c == '"')
			{
				std::string parsed;
				size_t afterStr = i;
				if (!ParseRawString(i, afterStr, parsed))
				{
					return false;
				}
				size_t k = SkipWs(afterStr, end);
				if (depth == 1 && k < end && m_Src[k] == ':' && parsed == key)
				{
					valStart = SkipWs(k + 1, end);
					return valStart < end;
				}
				i = afterStr;
				continue;
			}
			++i;
		}
		return false;
	}

	bool ExtractBlockBounds(size_t start, char openCh, char closeCh, size_t &outEnd) const
	{
		if (start >= m_Src.size() || m_Src[start] != openCh)
		{
			return false;
		}
		int depth = 0;
		bool inStr = false;
		for (size_t i = start; i < m_Src.size(); ++i)
		{
			char c = m_Src[i];
			if (inStr)
			{
				if (c == '\\') { ++i; continue; }
				if (c == '"') inStr = false;
				continue;
			}
			if (c == '"')
			{
				inStr = true;
			}
			else if (c == openCh)
			{
				++depth;
			}
			else if (c == closeCh)
			{
				--depth;
				if (depth == 0)
				{
					outEnd = i + 1;
					return true;
				}
			}
		}
		return false;
	}

	bool ParseStringAt(size_t pos, std::string &out) const
	{
		size_t dummy = 0;
		return ParseRawString(pos, dummy, out);
	}

	bool ParseInt64At(size_t pos, int64_t &out) const
	{
		if (pos >= m_Src.size()) return false;
		char *endPtr = nullptr;
		long long v = std::strtoll(m_Src.c_str() + pos, &endPtr, 10);
		if (endPtr == m_Src.c_str() + pos) return false;
		out = static_cast<int64_t>(v);
		return true;
	}

	std::vector<std::pair<size_t, size_t>> SplitArrayObjects(size_t arrStart, size_t arrEnd) const
	{
		std::vector<std::pair<size_t, size_t>> items;
		if (arrStart + 3 <= arrEnd &&
			static_cast<unsigned char>(m_Src[arrStart]) == 0xEF &&
			static_cast<unsigned char>(m_Src[arrStart + 1]) == 0xBB &&
			static_cast<unsigned char>(m_Src[arrStart + 2]) == 0xBF)
		{
			arrStart += 3;
		}
		arrStart = SkipWs(arrStart, arrEnd);
		if (arrStart >= arrEnd || m_Src[arrStart] != '[') return items;

		size_t i = arrStart + 1;
		while (i < arrEnd)
		{
			i = SkipWs(i, arrEnd);
			if (i >= arrEnd || m_Src[i] == ']') break;
			if (m_Src[i] == ',') { ++i; continue; }
			if (m_Src[i] == '{')
			{
				size_t objEnd = 0;
				if (!ExtractBlockBounds(i, '{', '}', objEnd)) break;
				items.emplace_back(i, objEnd);
				i = objEnd;
			}
			else
			{
				++i;
			}
		}
		return items;
	}

	std::vector<std::string> ParseStringArray(size_t arrStart, size_t arrEnd) const
	{
		std::vector<std::string> res;
		if (arrStart >= arrEnd || m_Src[arrStart] != '[') return res;
		size_t i = arrStart + 1;
		while (i < arrEnd)
		{
			i = SkipWs(i, arrEnd);
			if (i >= arrEnd || m_Src[i] == ']') break;
			if (m_Src[i] == ',') { ++i; continue; }
			if (m_Src[i] == '"')
			{
				std::string s;
				size_t next = i;
				if (!ParseRawString(i, next, s)) break;
				res.push_back(std::move(s));
				i = next;
			}
			else
			{
				++i;
			}
		}
		return res;
	}

private:
	static void AppendUtf8(uint32_t cp, std::string &out)
	{
		if (cp <= 0x7F)
		{
			out.push_back(static_cast<char>(cp));
		}
		else if (cp <= 0x7FF)
		{
			out.push_back(static_cast<char>(0xC0 | ((cp >> 6) & 0x1F)));
			out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
		}
		else if (cp <= 0xFFFF)
		{
			out.push_back(static_cast<char>(0xE0 | ((cp >> 12) & 0x0F)));
			out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
			out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
		}
		else if (cp <= 0x10FFFF)
		{
			out.push_back(static_cast<char>(0xF0 | ((cp >> 18) & 0x07)));
			out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
			out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
			out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
		}
	}

	bool ParseHex4(size_t pos, uint32_t &out) const
	{
		if (pos + 4 > m_Src.size()) return false;
		uint32_t v = 0;
		for (int k = 0; k < 4; ++k)
		{
			char ch = m_Src[pos + k];
			v <<= 4;
			if (ch >= '0' && ch <= '9') v |= static_cast<uint32_t>(ch - '0');
			else if (ch >= 'a' && ch <= 'f') v |= static_cast<uint32_t>(10 + ch - 'a');
			else if (ch >= 'A' && ch <= 'F') v |= static_cast<uint32_t>(10 + ch - 'A');
			else return false;
		}
		out = v;
		return true;
	}

	bool ParseRawString(size_t pos, size_t &afterPos, std::string &out) const
	{
		if (pos >= m_Src.size() || m_Src[pos] != '"') return false;
		out.clear();
		size_t i = pos + 1;
		while (i < m_Src.size())
		{
			char c = m_Src[i++];
			if (c == '"')
			{
				afterPos = i;
				return true;
			}
			if (c == '\\')
			{
				if (i >= m_Src.size()) return false;
				char esc = m_Src[i++];
				switch (esc)
				{
					case '"':  out.push_back('"'); break;
					case '\\': out.push_back('\\'); break;
					case '/':  out.push_back('/'); break;
					case 'b':  out.push_back('\b'); break;
					case 'f':  out.push_back('\f'); break;
					case 'n':  out.push_back('\n'); break;
					case 'r':  out.push_back('\r'); break;
					case 't':  out.push_back('\t'); break;
					case 'u':
					{
						uint32_t cp = 0;
						if (!ParseHex4(i, cp)) return false;
						i += 4;
						if (cp >= 0xD800 && cp <= 0xDBFF && i + 6 <= m_Src.size() && m_Src[i] == '\\' && m_Src[i + 1] == 'u')
						{
							uint32_t low = 0;
							if (ParseHex4(i + 2, low) && low >= 0xDC00 && low <= 0xDFFF)
							{
								i += 6;
								cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
							}
						}
						AppendUtf8(cp, out);
						break;
					}
					default:
						out.push_back(esc);
						break;
				}
			}
			else
			{
				out.push_back(c);
			}
		}
		return false;
	}

	const std::string &m_Src;
};

#endif // _INCLUDE_JSON_SCANNER_H_
