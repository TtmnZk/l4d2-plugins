#ifndef _INCLUDE_VOICE_NETMSG_H_
#define _INCLUDE_VOICE_NETMSG_H_

#include <cstdint>
#include <cstdio>
#include <cstring>

#include "inetmessage.h"
#include "inetchannelinfo.h"
#include "tier1/bitbuf.h"

// L4D2 network message ID for svc_VoiceData (verified against engine.dll)
#ifndef svc_VoiceData
#define svc_VoiceData 15
#endif

#ifndef NETMSG_TYPE_BITS
#define NETMSG_TYPE_BITS 6
#endif

/**
 * Exact INetMessage vtable interface matching L4D2 engine.dll / engine_srv.so.
 * hl2sdk-l4d2/public/inetmessage.h omits BIncomingMessageForProcessing and GetSize,
 * which are present in L4D2's actual compiled engine binaries.
 */
class IL4D2NetMessage
{
public:
	virtual ~IL4D2NetMessage() {}
	virtual void SetNetChannel(INetChannel *netchan) = 0;
	virtual void SetReliable(bool state) = 0;
	virtual bool Process(void) = 0;
	virtual bool BIncomingMessageForProcessing(double dblNetTime, int numBytes) = 0;
	virtual bool ReadFromBuffer(bf_read &buffer) = 0;
	virtual bool WriteToBuffer(bf_write &buffer) = 0;
	virtual bool IsReliable(void) const = 0;
	virtual int GetType(void) const = 0;
	virtual int GetGroup(void) const = 0;
	virtual const char *GetName(void) const = 0;
	virtual INetChannel *GetNetChannel(void) const = 0;
	virtual const char *ToString(void) const = 0;
	virtual size_t GetSize(void) const = 0;
};

/**
 * Custom voice packet message matching L4D2's SVC_VoiceData wire layout.
 */
class CVoiceDataMessage : public IL4D2NetMessage
{
public:
	CVoiceDataMessage()
		: m_bReliable(false)
		, m_pNetChannel(nullptr)
		, m_nFromClient(0)
		, m_bProximity(false)
		, m_nLengthBits(0)
		, m_pData(nullptr)
	{
		m_bAudible[0] = true;
		m_bAudible[1] = true;
		m_bAudible[2] = true;
		m_bAudible[3] = true;
		m_szToString[0] = '\0';
	}

	virtual ~CVoiceDataMessage() {}

	void SetNetChannel(INetChannel *netchan) override
	{
		m_pNetChannel = netchan;
	}

	void SetReliable(bool state) override
	{
		m_bReliable = state;
	}

	bool Process(void) override
	{
		return false;
	}

	bool BIncomingMessageForProcessing(double dblNetTime, int numBytes) override
	{
		(void)dblNetTime;
		(void)numBytes;
		return true;
	}

	bool ReadFromBuffer(bf_read &buffer) override
	{
		(void)buffer;
		return false;
	}

	bool WriteToBuffer(bf_write &buffer) override
	{
		buffer.WriteUBitLong(GetType(), NETMSG_TYPE_BITS);
		buffer.WriteByte(m_nFromClient);
		buffer.WriteByte(m_bProximity ? 1 : 0);
		buffer.WriteWord(m_nLengthBits);

		// L4D2 split-screen audibility bits (4 slots)
		for (int i = 0; i < 4; ++i)
		{
			buffer.WriteOneBit(m_bAudible[i] ? 1 : 0);
		}

		if (m_nLengthBits > 0 && m_pData != nullptr)
		{
			buffer.WriteBits(m_pData, m_nLengthBits);
		}

		return !buffer.IsOverflowed();
	}

	bool IsReliable(void) const override
	{
		return m_bReliable;
	}

	int GetType(void) const override
	{
		return svc_VoiceData;
	}

	int GetGroup(void) const override
	{
		return INetChannelInfo::VOICE;
	}

	const char *GetName(void) const override
	{
		return "svc_VoiceData";
	}

	INetChannel *GetNetChannel(void) const override
	{
		return m_pNetChannel;
	}

	const char *ToString(void) const override
	{
		snprintf(const_cast<char *>(m_szToString), sizeof(m_szToString),
			"svc_VoiceData: %d bytes (from %d)", (m_nLengthBits + 7) >> 3, m_nFromClient);
		return m_szToString;
	}

	size_t GetSize() const override
	{
		return sizeof(*this);
	}

public:
	bool m_bReliable;
	INetChannel *m_pNetChannel;
	int m_nFromClient;
	bool m_bProximity;
	int m_nLengthBits;
	bool m_bAudible[4];
	const void *m_pData;
	mutable char m_szToString[128];
};

#endif // _INCLUDE_VOICE_NETMSG_H_
