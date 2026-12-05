// COOP: carsync2 - the pose of a car (all its physics elements) inside the update packet.
// CCar::SyncRead/SyncWrite and CSE_ALifeCar::SyncRead/SyncWrite use these two functions, so the writer and the reader cannot disagree.
// Why: the block of one object in an update packet is limited to 255 bytes (the length is one byte). With 20 bytes per element
// (position 12 + quaternion 8) a car with 13 or more elements did not fit: BRDM without a turret (14 elements), BTR (15), fatal "Beer from the creator".
// Format: u16 count (at most MAX_ELEMENTS); element 0 = position (3 floats) + quaternion (4 x u16);
// every other element = offset from element 0 + quaternion (4 x u16). The offset is 3 x s16 (step 1/2048 m, range +-16 m) and it is kept
// in the frame of element 0 (rotated by its quaternion): a part rigid to the body gets the SAME numbers in every packet, so it does not flicker
// (carsync1 rounded WORLD offsets: the rounding of a moving car changed from packet to packet and the joints of the remote copy shook).
// The quaternions use our own 16 bit codec, so the writer and the reader build the same frame from the same numbers.
// The whole car block = 9 bytes of header + 20 + 14 * (N - 1); at most 253 bytes for N = 17.
#pragma once
#include "PHNetState.h"

namespace coop_car_pose
{
	constexpr u32 MAX_ELEMENTS = 17;
	constexpr float OFFSET_STEP = 1.0f / 2048.0f;

	inline s16 PackOffset(float d)
	{
		int v = iFloor(d / OFFSET_STEP + 0.5f);
		if (v > 32767) v = 32767;
		if (v < -32768) v = -32768;
		return (s16)v;
	}

	inline u16 QuantizeUnit(float a)
	{
		int v = iFloor((a + 1.0f) * 32767.5f + 0.5f);
		if (v < 0) v = 0;
		if (v > 65535) v = 65535;
		return (u16)v;
	}

	inline float DequantizeUnit(u16 v)
	{
		return float(v) / 32767.5f - 1.0f;
	}

	// the 3 x 3 rotation matrix of a quaternion (any convention works: Write uses ToLocal, Read uses ToWorld, they are inverse to each other)
	struct Basis
	{
		float m[3][3];
	};

	inline Basis MakeBasis(const Fquaternion& q)
	{
		const float n = q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w;
		const float s = n > 1.0e-12f ? 2.0f / n : 0.0f;
		const float xx = q.x * q.x * s, yy = q.y * q.y * s, zz = q.z * q.z * s;
		const float xy = q.x * q.y * s, xz = q.x * q.z * s, yz = q.y * q.z * s;
		const float wx = q.w * q.x * s, wy = q.w * q.y * s, wz = q.w * q.z * s;
		Basis b;
		b.m[0][0] = 1.0f - (yy + zz); b.m[0][1] = xy - wz;          b.m[0][2] = xz + wy;
		b.m[1][0] = xy + wz;          b.m[1][1] = 1.0f - (xx + zz); b.m[1][2] = yz - wx;
		b.m[2][0] = xz - wy;          b.m[2][1] = yz + wx;          b.m[2][2] = 1.0f - (xx + yy);
		return b;
	}

	inline void ToLocal(const Basis& b, const Fvector& d, float& lx, float& ly, float& lz)
	{
		lx = b.m[0][0] * d.x + b.m[1][0] * d.y + b.m[2][0] * d.z;
		ly = b.m[0][1] * d.x + b.m[1][1] * d.y + b.m[2][1] * d.z;
		lz = b.m[0][2] * d.x + b.m[1][2] * d.y + b.m[2][2] * d.z;
	}

	inline void ToWorld(const Basis& b, float lx, float ly, float lz, Fvector& d)
	{
		d.x = b.m[0][0] * lx + b.m[0][1] * ly + b.m[0][2] * lz;
		d.y = b.m[1][0] * lx + b.m[1][1] * ly + b.m[1][2] * lz;
		d.z = b.m[2][0] * lx + b.m[2][1] * ly + b.m[2][2] * lz;
	}

	// writes the quaternion as 4 x u16 and returns the numbers the reader will get (the reader builds its frame from them)
	inline Fquaternion WriteQuaternion(NET_Packet& P, const Fquaternion& q)
	{
		const u16 cx = QuantizeUnit(q.x), cy = QuantizeUnit(q.y), cz = QuantizeUnit(q.z), cw = QuantizeUnit(q.w);
		P.w_u16(cx);
		P.w_u16(cy);
		P.w_u16(cz);
		P.w_u16(cw);
		Fquaternion r;
		r.x = DequantizeUnit(cx);
		r.y = DequantizeUnit(cy);
		r.z = DequantizeUnit(cz);
		r.w = DequantizeUnit(cw);
		return r;
	}

	inline void ReadQuaternion(NET_Packet& P, Fquaternion& q)
	{
		u16 cx, cy, cz, cw;
		P.r_u16(cx);
		P.r_u16(cy);
		P.r_u16(cz);
		P.r_u16(cw);
		q.x = DequantizeUnit(cx);
		q.y = DequantizeUnit(cy);
		q.z = DequantizeUnit(cz);
		q.w = DequantizeUnit(cw);
	}

	// get(i) returns the state of element i (SPHNetState or a reference to it)
	template <typename GetState>
	inline void Write(NET_Packet& P, u32 total, GetState get)
	{
		const u32 cnt = total > MAX_ELEMENTS ? MAX_ELEMENTS : total;
		if (total > MAX_ELEMENTS)
		{
			static bool s_warned = false;
			if (!s_warned)
			{
				s_warned = true;
				Msg("[coop] a car has %u physics elements, only the first %u are synchronised (carsync2)", total, MAX_ELEMENTS);
			}
		}
		P.w_u16((u16)cnt);
		Fvector origin;
		origin.set(0.0f, 0.0f, 0.0f);
		Basis basis = { { { 1.0f, 0.0f, 0.0f }, { 0.0f, 1.0f, 0.0f }, { 0.0f, 0.0f, 1.0f } } };
		for (u32 i = 0; i < cnt; ++i)
		{
			const SPHNetState& s = get(i);
			if (i == 0)
			{
				origin = s.position;
				P.w_vec3(s.position);
				basis = MakeBasis(WriteQuaternion(P, s.quaternion));
			}
			else
			{
				Fvector d;
				d.set(s.position.x - origin.x, s.position.y - origin.y, s.position.z - origin.z);
				float lx, ly, lz;
				ToLocal(basis, d, lx, ly, lz);
				P.w_s16(PackOffset(lx));
				P.w_s16(PackOffset(ly));
				P.w_s16(PackOffset(lz));
				WriteQuaternion(P, s.quaternion);
			}
		}
	}

	// push(state) gets every element in order (position absolute again, quaternion)
	template <typename PushState>
	inline void Read(NET_Packet& P, PushState push)
	{
		u16 cnt;
		P.r_u16(cnt);
		Fvector origin;
		origin.set(0.0f, 0.0f, 0.0f);
		Basis basis = { { { 1.0f, 0.0f, 0.0f }, { 0.0f, 1.0f, 0.0f }, { 0.0f, 0.0f, 1.0f } } };
		for (u16 i = 0; i < cnt; ++i)
		{
			SPHNetState state{ 0 };
			if (i == 0)
			{
				P.r_vec3(state.position);
				origin = state.position;
				ReadQuaternion(P, state.quaternion);
				basis = MakeBasis(state.quaternion);
			}
			else
			{
				s16 dx, dy, dz;
				P.r_s16(dx);
				P.r_s16(dy);
				P.r_s16(dz);
				Fvector d;
				ToWorld(basis, float(dx) * OFFSET_STEP, float(dy) * OFFSET_STEP, float(dz) * OFFSET_STEP, d);
				state.position.set(origin.x + d.x, origin.y + d.y, origin.z + d.z);
				ReadQuaternion(P, state.quaternion);
			}
			push(state);
		}
	}
}
